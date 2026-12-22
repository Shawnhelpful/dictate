import SwiftUI

/// The first time the app is opened: downloads the speech engine by running setup-engine.sh, and says how far it is.
final class Setup: ObservableObject {
    @Published private(set) var running = false
    @Published private(set) var progress = 0.0
    @Published private(set) var note = ""
    @Published private(set) var problem: String?
    var done: () -> Void = {}

    static let log = Store.folder.appendingPathComponent("setup.log")
    private static let modelBytes = 4_294_823_566.0
    private static let toolsBytes = 1_150_000_000.0
    private var process: Process?
    private var step = "", said = ""
    private var timer: Timer?
    private var samples: [(time: Date, bytes: Double)] = []

    func start() {
        guard !running, let script = Bundle.main.url(forResource: "setup-engine", withExtension: "sh") else { return }
        try? FileManager.default.createDirectory(at: Store.folder, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: Setup.log.path, contents: nil)
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = [script.path]
        p.standardOutput = out
        p.standardError = try? FileHandle(forWritingTo: Setup.log)
        out.fileHandleForReading.readabilityHandler = { [weak self] h in
            let data = h.availableData
            if data.isEmpty { h.readabilityHandler = nil; return }
            let lines = String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
            DispatchQueue.main.async { lines.forEach { self?.heard($0) } }
        }
        p.terminationHandler = { [weak self] p in
            // A moment for its last words to arrive.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self?.ended(p) }
        }
        problem = nil
        said = ""
        step = "tools"
        samples = []
        do { try p.run() } catch { problem = "Setup couldn't start. Please try again."; return }
        process = p
        running = true
        look()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.look() }
    }

    /// Quitting the app: what is downloaded stays and the next start carries on from there.
    func stop() {
        guard let p = process else { return }
        process = nil
        // The script's downloads are its children; end them with it.
        let kill = Process()
        kill.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
        kill.arguments = ["-P", "\(p.processIdentifier)"]
        try? kill.run()  // first the children: once the script is gone they can't be found by its number
        kill.waitUntilExit()
        p.terminate()
    }

    private func heard(_ line: String) {
        if line.hasPrefix("STEP ") { step = String(line.dropFirst(5)); samples = [] }
        if line.hasPrefix("PROBLEM ") { said = String(line.dropFirst(8)) }
    }

    private func ended(_ p: Process) {
        guard p === process else { return }
        process = nil
        timer?.invalidate()
        running = false
        if p.terminationStatus == 0 { progress = 1; done() }
        else { problem = said.isEmpty ? "The download stopped. Check your internet connection, then carry on where it left off." : said }
    }

    private func look() {
        if step == "tools" {
            let tools = Engine.python.deletingLastPathComponent().deletingLastPathComponent()
            DispatchQueue.global(qos: .utility).async {
                let size = Setup.size(of: tools)
                DispatchQueue.main.async {
                    guard self.running, self.step == "tools" else { return }
                    self.progress = max(self.progress, min(0.15, 0.15 * size / Setup.toolsBytes))
                    self.note = "Getting the basics in place"
                }
            }
            return
        }
        let bytes = (["model.part", "model.safetensors"].compactMap {
            try? FileManager.default.attributesOfItem(atPath: Engine.model.appendingPathComponent($0).path)[.size] as? Double
        }).max() ?? 0
        progress = max(progress, 0.15 + 0.84 * min(1, bytes / Setup.modelBytes))
        samples.append((Date(), bytes))
        if samples.count > 20 { samples.removeFirst() }
        if bytes >= Setup.modelBytes { note = "Checking everything"; return }
        note = String(format: "%.1f of 4.3 GB", bytes / 1e9)
        if let a = samples.first, let b = samples.last, samples.count > 4, b.bytes > a.bytes {
            let left = (Setup.modelBytes - bytes) / ((b.bytes - a.bytes) / b.time.timeIntervalSince(a.time)) / 60
            note += left < 1 ? ", less than a minute left" : left < 90 ? ", about \(Int(left.rounded(.up))) min left" : ", more than an hour left"
        }
    }

    private static func size(of folder: URL) -> Double {
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey])
        var sum = 0.0
        while let f = files?.nextObject() as? URL { sum += Double((try? f.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
        return sum
    }

    /// For drawing pictures.
    func pretend() { running = true; progress = 0.52; note = "1.9 of 4.3 GB, about 6 min left" }
}

struct SetupView: View {
    @ObservedObject var setup: Setup
    var body: some View {
        VStack(spacing: 22) {
            Image(nsImage: NSApplication.shared.applicationIconImage).resizable().interpolation(.high).frame(width: 120, height: 120)
            VStack(spacing: 8) {
                Text(setup.running ? "Getting Dictate ready" : "Welcome to Dictate").font(.system(size: 30, weight: .bold))
                Text(setup.running ? "You can keep using your Mac. Just leave Dictate open."
                     : "Hold a key, talk, and your words appear where you're typing. Everything you say stays on this Mac.")
                    .font(.system(size: 15)).foregroundStyle(Look.soft).multilineTextAlignment(.center).frame(maxWidth: 400)
            }
            if setup.running {
                VStack(spacing: 10) {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.1))
                            Capsule().fill(Look.glow).frame(width: max(10, g.size.width * setup.progress))
                        }
                    }
                    .frame(width: 360, height: 10).animation(.easeOut(duration: 0.6), value: setup.progress)
                    Text(setup.note).font(.system(size: 13)).monospacedDigit().foregroundStyle(Look.soft)
                }
            } else {
                if let p = setup.problem {
                    Text(p).font(.system(size: 14)).foregroundStyle(Look.alert).multilineTextAlignment(.center).frame(maxWidth: 400)
                }
                Button(setup.problem == nil ? "Set up Dictate" : "Carry on") { setup.start() }.buttonStyle(PillButton())
                Text("This downloads about 5 GB, once. After that it works without internet.").font(.system(size: 13)).foregroundStyle(Look.faint)
            }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 60)
    }
}
