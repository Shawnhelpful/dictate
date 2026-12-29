import AppKit
import AVFoundation
import os

/// Ties it together: key down, record, transcribe, paste.
final class Dictation: ObservableObject {
    let store = Store()
    let engine = Engine()
    let hotkey = Hotkey()
    let setup = Setup()
    private let recorder = Recorder()
    let overlay = Overlay()

    @Published private(set) var recording = false
    @Published private(set) var canType = AXIsProcessTrusted()
    @Published private(set) var micAccess = AVCaptureDevice.authorizationStatus(for: .audio)
    private var session = 0
    private var writing = 0
    private var permissionTimer: Timer?
    private var recordingID = ""
    /// Timings only, never what was said: log show --predicate 'subsystem == "com.shawnmichael.dictate"' --info
    private let log = Logger(subsystem: "com.shawnmichael.dictate", category: "speed")

    func start() {
        useShortcuts()
        hotkey.onStart = { [weak self] in self?.begin() }
        hotkey.onFinish = { [weak self] in self?.finish() }
        hotkey.onCancel = { [weak self] in self?.cancel() }
        hotkey.onLock = { [weak self] in self?.overlay.model.handsFree = true }
        recorder.onLevel = { [weak self] in self?.overlay.level($0) }
        recorder.onAudio = { [weak self] in
            guard let self, self.recording, self.engine.state == .ready else { return }
            self.engine.stream(self.recordingID, $0, language: self.store.language, clean: self.store.clean)
        }
        setup.done = { [weak self] in self?.engine.start() }
        engine.start()
        checkPermissions()
        // macOS doesn't announce when the user flips the switch in System Settings.
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.checkPermissions() }
    }

    private func checkPermissions() {
        let type = AXIsProcessTrusted(), mic = AVCaptureDevice.authorizationStatus(for: .audio)
        if type != canType { canType = type }
        if mic != micAccess { micAccess = mic }
        if type { hotkey.start() }
    }

    func askForMicrophone() {
        if micAccess == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { _ in DispatchQueue.main.async { self.checkPermissions() } }
        } else {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
        }
    }

    func askForAccessibility() {
        // Puts Dictate in the list, but macOS shows its own prompt only the first time, so also open the page itself.
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    // MARK: Shortcuts

    enum Slot { case hold, handsFree }
    /// The shortcut being recorded, the keys down so far, and why the last try couldn't be used.
    @Published var recordingSlot: Slot?
    @Published var keysDown: Shortcut?
    @Published var shortcutProblem: String?
    private var recordingTurn = 0

    private func useShortcuts() {
        hotkey.hold = store.hold
        hotkey.handsFree = store.handsFree
        hotkey.doubleTap = store.doubleTap
    }

    func setHold(_ s: Shortcut) {
        // "The same plus space" follows the key it belongs to.
        if store.handsFree == store.hold.plusSpace || store.handsFree == s { store.handsFree = s.plusSpace }
        store.hold = s
        useShortcuts()
    }
    func setHandsFree(_ s: Shortcut?) { store.handsFree = s; useShortcuts() }
    func setDoubleTap(_ on: Bool) { store.doubleTap = on; useShortcuts() }

    func recordShortcut(_ slot: Slot) {
        guard canType else { askForAccessibility(); return }
        guard !recording else { return }
        recordingTurn += 1
        let turn = recordingTurn
        recordingSlot = slot
        keysDown = nil
        shortcutProblem = nil
        hotkey.record { [weak self] s, done in
            guard let self else { return }
            guard done else { self.keysDown = s; return }
            guard let s else { self.stopRecordingShortcut(); return }
            self.keysDown = nil
            let other = slot == .hold ? self.store.handsFree : self.store.hold
            if let why = s.problem ?? (slot == .handsFree && s == other ? "That's already your key for holding. Try another." : nil) {
                self.shortcutProblem = why  // still listening, so they can try again
                return
            }
            self.stopRecordingShortcut()
            slot == .hold ? self.setHold(s) : self.setHandsFree(s)
        }
        // While this is on, keys don't reach other apps, so never leave it on.
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
            if let self, self.recordingTurn == turn { self.stopRecordingShortcut() }
        }
    }

    func stopRecordingShortcut() {
        guard recordingSlot != nil else { return }
        recordingTurn += 1
        recordingSlot = nil
        keysDown = nil
        shortcutProblem = nil
        hotkey.stopRecording()
    }


    private func begin() {
        guard micAccess == .authorized else { hotkey.reset(); overlay.show(.message("Dictate needs the microphone")); return }
        guard engine.state == .ready || engine.state == .loading else {
            hotkey.reset(); overlay.show(.message(engine.state == .missing ? "Open Dictate to finish setting up" : "Open Dictate and press Start")); return
        }
        session += 1
        let mine = session
        recordingID = UUID().uuidString
        recording = true
        overlay.model.handsFree = false
        overlay.model.quiet()
        overlay.show(.recording)
        recorder.start(micID: store.micID) { [weak self] why in
            guard let self, self.session == mine, self.recording else { return }
            self.hotkey.reset()
            self.cancel()
            self.overlay.show(.message(why))
        }
        // A recording nobody ended.
        DispatchQueue.main.asyncAfter(deadline: .now() + 900) { [weak self] in
            if let self, self.session == mine, self.recording { self.hotkey.finish() }
        }
    }

    private func cancel() {
        recording = false
        overlay.show(writing > 0 ? .writing : .hidden)
        engine.cancel(recordingID)
        recorder.stop(keep: false) { _ in }
    }

    private func finish() {
        recording = false
        overlay.show(.writing)
        let id = recordingID, letGo = Date()
        recorder.stop(keep: true) { [weak self] pcm in self?.write(pcm, id, letGo) }
    }

    private func write(_ pcm: Data, _ id: String, _ letGo: Date) {
        let heard = Date()
        let seconds = Double(pcm.count) / 32000
        // A tap of the key, or nothing said. On silence a speech model makes words up, so don't ask it.
        guard seconds > 0.4 else { settle(nil); return }
        let loudest = Recorder.loudest(pcm)
        guard loudest > 0.002 else {
            settle(loudest == 0 ? "No sound from the microphone" : "Didn't hear anything")
            return
        }
        let folder = Store.folder.appendingPathComponent("recordings")
        let file = folder.appendingPathComponent(UUID().uuidString + ".wav")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try Recorder.wav(pcm).write(to: file)
        } catch {
            settle("Couldn't save the recording")
            return
        }
        transcribe(file, id: id, seconds: seconds, paste: true) { [log] in
            let mic = Int(heard.timeIntervalSince(letGo) * 1000), all = Int(Date().timeIntervalSince(letGo) * 1000)
            log.notice("\(seconds, format: .fixed(precision: 1), privacy: .public) s of speech pasted \(all, privacy: .public) ms after letting go, \(mic, privacy: .public) ms of it the microphone")
        }
    }

    private func transcribe(_ file: URL, id: String = UUID().uuidString, seconds: Double, paste: Bool, pasted: @escaping () -> Void = {}) {
        writing += 1
        engine.transcribe(file, id: id, language: store.language, clean: store.clean) { [weak self] result in
            guard let self else { return }
            self.writing -= 1
            switch result {
            case .success(let raw):
                try? FileManager.default.removeItem(at: file)
                let text = self.store.finished(raw)
                guard !text.isEmpty else { self.settle("Didn't hear anything"); return }
                if paste { Paster.paste(text + " ") } else { Paster.copy(text) }
                pasted()
                self.store.add(Entry(text: text, seconds: seconds, app: NSWorkspace.shared.frontmostApplication?.localizedName))
                self.settle(paste ? nil : "Copied")
            case .failure(let error):
                NSLog("Transcription failed: \(error.localizedDescription)")
                self.store.add(Entry(text: "", seconds: seconds, failedAudio: file.path))
                self.settle("That didn't work. The recording is saved in Dictate.")
            }
        }
    }

    /// Tries a failed recording again; the text goes to the clipboard, since the cursor has moved on.
    func retry(_ e: Entry) {
        guard let f = e.failedAudio else { return }
        // Out of the way of remove(), which deletes the entry's recording.
        let file = URL(fileURLWithPath: f).deletingLastPathComponent().appendingPathComponent(UUID().uuidString + ".wav")
        guard (try? FileManager.default.moveItem(atPath: f, toPath: file.path)) != nil else { store.remove(e.id); return }
        store.remove(e.id)
        if engine.state == .failed { engine.retry() }
        overlay.show(.writing)
        transcribe(file, seconds: e.seconds, paste: false)
    }

    private func settle(_ message: String?) {
        guard !recording else { return }
        if let message { overlay.show(.message(message)) } else { overlay.show(writing > 0 ? .writing : .hidden) }
    }
}
