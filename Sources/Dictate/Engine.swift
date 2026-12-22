import Foundation

/// Runs engine/worker.py and keeps it running, so the model is always loaded.
final class Engine: ObservableObject {
    enum State: Equatable { case missing, loading, ready, failed }
    @Published private(set) var state: State = .loading

    static let python = Store.home
        .appendingPathComponent(".dictate-python/root/envs/dictate/bin/python")
    /// Cohere Transcribe 2.0, put there by scripts/setup-engine.sh.
    static let model = Store.folder.appendingPathComponent("engine/models/large")
    static let log = Store.folder.appendingPathComponent("engine.log")

    private var process: Process?
    private var input: FileHandle?
    /// Writing waits when the engine is busy, so never on the main thread.
    private let writer = DispatchQueue(label: "dictate.engine")
    private var buffer = Data()
    private var waiting: [String: (Result<String, Error>) -> Void] = [:]
    private var crashes = 0

    struct Failure: LocalizedError { let errorDescription: String? }

    func start() {
        stop()
        guard FileManager.default.fileExists(atPath: Engine.model.appendingPathComponent(".complete").path), FileManager.default.isExecutableFile(atPath: Engine.python.path),
              let worker = Bundle.main.url(forResource: "worker", withExtension: "py") else {
            state = .missing
            return
        }
        state = .loading
        let p = Process(), toWorker = Pipe(), fromWorker = Pipe()
        p.executableURL = Engine.python
        p.arguments = ["-I", worker.path, Engine.model.path]
        p.standardInput = toWorker
        p.standardOutput = fromWorker
        FileManager.default.createFile(atPath: Engine.log.path, contents: nil)
        p.standardError = try? FileHandle(forWritingTo: Engine.log)
        fromWorker.fileHandleForReading.readabilityHandler = { [weak self, weak p] h in
            let data = h.availableData
            if data.isEmpty { h.readabilityHandler = nil; return }
            DispatchQueue.main.async { if let self, self.process === p { self.read(data) } }
        }
        p.terminationHandler = { [weak self] p in
            DispatchQueue.main.async { self?.ended(p) }
        }
        do {
            try p.run()
            process = p
            input = toWorker.fileHandleForWriting
        } catch {
            state = .failed
        }
    }

    func stop() {
        let p = process
        process = nil
        if let input { writer.async { try? input.close() } }
        input = nil
        buffer = Data()
        p?.terminate()
        failAll("The speech engine was restarted")
    }

    /// Sound of a recording still going on, so the engine can get ahead. `id` is the one later given to transcribe.
    func stream(_ id: String, _ pcm: Data, language: String, clean: Bool) {
        send(["stream": id, "pcm": pcm.base64EncodedString(), "language": language == "auto" ? NSNull() : language, "clean": clean])
    }

    func cancel(_ id: String) { send(["cancel": id]) }

    private func send(_ job: [String: Any], failed: ((Error) -> Void)? = nil) {
        guard let input, let line = try? JSONSerialization.data(withJSONObject: job) else { return }
        writer.async {
            do { try input.write(contentsOf: line + Data("\n".utf8)) }
            catch { DispatchQueue.main.async { failed?(error) } }
        }
    }

    func transcribe(_ wav: URL, id: String = UUID().uuidString, language: String, clean: Bool, done: @escaping (Result<String, Error>) -> Void) {
        // While the model is still loading the job simply waits in the pipe.
        guard input != nil, state == .ready || state == .loading else {
            done(.failure(Failure(errorDescription: "The speech engine isn't running")))
            return
        }
        let job: [String: Any] = ["id": id, "wav": wav.path, "language": language == "auto" ? NSNull() : language, "clean": clean]
        waiting[id] = done
        send(job) { [weak self] in self?.waiting.removeValue(forKey: id)?(.failure($0)) }
    }

    private func read(_ data: Data) {
        buffer.append(data)
        while let end = buffer.firstIndex(of: 10) {
            let line = Data(buffer[buffer.startIndex..<end])
            buffer = Data(buffer[(end + 1)...])
            guard let o = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
            if o["ready"] != nil { state = .ready; continue }
            guard let id = o["id"] as? String, let done = waiting.removeValue(forKey: id) else { continue }
            if let text = o["text"] as? String {
                crashes = 0
                done(.success(text))
            } else {
                done(.failure(Failure(errorDescription: o["error"] as? String ?? "Unknown error")))
            }
        }
    }

    private func ended(_ p: Process) {
        guard p === process else { return }  // we stopped it ourselves
        process = nil
        input = nil
        failAll("The speech engine stopped")
        crashes += 1
        if crashes <= 3 { start() } else { state = .failed }
    }

    func retry() { crashes = 0; start() }

    private func failAll(_ why: String) {
        let all = waiting.values
        waiting = [:]
        all.forEach { $0(.failure(Failure(errorDescription: why))) }
    }
}
