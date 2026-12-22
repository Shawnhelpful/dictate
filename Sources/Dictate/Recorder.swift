import AVFoundation

/// Records the microphone as 16 kHz mono, which is what the speech model takes.
final class Recorder: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
    var onLevel: ((Float) -> Void)?
    /// The sound as it comes in, a tenth of a second at a time, on the main thread.
    var onAudio: ((Data) -> Void)?

    private let work = DispatchQueue(label: "dictate.recorder")
    private let samples = DispatchQueue(label: "dictate.samples")
    private var session: AVCaptureSession?
    private var sessionMic = ""
    private var pcm = Data()
    private var collecting = false
    private var sent = 0
    private var stopAt: CMTime?
    private let heardAll = DispatchSemaphore(value: 0)

    static func microphones() -> [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone], mediaType: .audio, position: .unspecified).devices
    }

    func start(micID: String, failed: @escaping (String) -> Void) {
        work.async {
            self.samples.sync { self.pcm = Data(); self.sent = 0; self.collecting = true }
            do {
                // The chosen microphone, or the Mac's current one when it is unplugged or none was chosen.
                guard let mic = AVCaptureDevice(uniqueID: micID) ?? AVCaptureDevice.default(for: .audio) else {
                    throw NSError(domain: "Dictate", code: 1, userInfo: [NSLocalizedDescriptionKey: "No microphone found"])
                }
                if self.session == nil || self.sessionMic != mic.uniqueID {
                    let s = AVCaptureSession()
                    let input = try AVCaptureDeviceInput(device: mic)
                    let output = AVCaptureAudioDataOutput()
                    output.audioSettings = [
                        AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16000, AVNumberOfChannelsKey: 1,
                        AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
                        AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
                    ]
                    output.setSampleBufferDelegate(self, queue: self.samples)
                    guard s.canAddInput(input), s.canAddOutput(output) else {
                        throw NSError(domain: "Dictate", code: 2, userInfo: [NSLocalizedDescriptionKey: "Can't use \(mic.localizedName)"])
                    }
                    s.addInput(input)
                    s.addOutput(output)
                    self.session = s
                    self.sessionMic = mic.uniqueID
                }
                self.session?.startRunning()
                if self.session?.isRunning != true {
                    self.session = nil
                    throw NSError(domain: "Dictate", code: 3, userInfo: [NSLocalizedDescriptionKey: "The microphone didn't start"])
                }
            } catch {
                DispatchQueue.main.async { failed(error.localizedDescription) }
            }
        }
    }

    /// Stops and hands back the 16-bit samples. Sound reaches us a little after it is made, so this first waits until
    /// everything up to 40 ms after this moment is in: the last word isn't clipped and no time is wasted.
    func stop(keep: Bool, done: @escaping (Data) -> Void) {
        let end = CMTimeAdd(CMClockGetTime(CMClockGetHostTimeClock()), CMTime(value: 40, timescale: 1000))
        work.async {
            if keep {
                while self.heardAll.wait(timeout: .now()) == .success {}
                self.samples.sync { self.stopAt = end }
                _ = self.heardAll.wait(timeout: .now() + 0.15)
            }
            let data: Data = self.samples.sync {
                self.collecting = false
                self.stopAt = nil
                defer { self.pcm = Data() }
                return self.pcm
            }
            DispatchQueue.main.async { done(data) }
            self.session?.stopRunning()  // slow, so only once the sound is on its way
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard collecting, let block = CMSampleBufferGetDataBuffer(buffer) else { return }
        let n = CMBlockBufferGetDataLength(block)
        guard n > 0 else { return }
        var chunk = Data(count: n)
        let status = chunk.withUnsafeMutableBytes { CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: n, destination: $0.baseAddress!) }
        guard status == kCMBlockBufferNoErr else { return }
        pcm.append(chunk)
        let level = Recorder.rms(chunk)
        var fresh: Data?
        if pcm.count - sent >= 3200 {
            fresh = pcm.subdata(in: sent..<pcm.count)
            sent = pcm.count
        }
        DispatchQueue.main.async {
            self.onLevel?(level)
            if let fresh { self.onAudio?(fresh) }
        }
        if let stopAt, let clock = session?.synchronizationClock {
            let start = CMSyncConvertTime(CMSampleBufferGetPresentationTimeStamp(buffer), from: clock, to: CMClockGetHostTimeClock())
            if CMTimeAdd(start, CMSampleBufferGetDuration(buffer)) >= stopAt {
                self.stopAt = nil
                heardAll.signal()
            }
        }
    }

    static func rms(_ pcm: Data) -> Float {
        pcm.withUnsafeBytes { raw in
            let s = raw.bindMemory(to: Int16.self)
            guard !s.isEmpty else { return 0 }
            var sum: Float = 0
            for v in s { let f = Float(v) / 32768; sum += f * f }
            return (sum / Float(s.count)).squareRoot()
        }
    }

    /// The loudest tenth of a second, to tell speech from an empty recording.
    static func loudest(_ pcm: Data) -> Float {
        stride(from: 0, to: pcm.count, by: 3200).map { rms(Data(pcm[$0..<min($0 + 3200, pcm.count)])) }.max() ?? 0
    }

    static func wav(_ pcm: Data) -> Data {
        var d = Data()
        func u32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { d.append(contentsOf: $0) } }
        d.append(Data("RIFF".utf8)); u32(36 + pcm.count); d.append(Data("WAVEfmt ".utf8))
        u32(16); u16(1); u16(1); u32(16000); u32(32000); u16(2); u16(16)
        d.append(Data("data".utf8)); u32(pcm.count); d.append(pcm)
        return d
    }
}
