import AppKit
import ServiceManagement

struct Entry: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    var text: String
    var seconds: Double
    var app: String?
    /// Set only when transcription failed: the recording is kept so it can be tried again.
    var failedAudio: String?
}

struct Replacement: Codable, Identifiable, Equatable {
    var id = UUID()
    var heard = ""
    var write = ""
}

let languages: [(String, String)] = [
    ("en", "English"), ("auto", "Detect automatically"), ("ar", "Arabic"), ("zh", "Chinese"), ("nl", "Dutch"),
    ("fr", "French"), ("de", "German"), ("el", "Greek"), ("it", "Italian"), ("ja", "Japanese"), ("ko", "Korean"),
    ("pl", "Polish"), ("pt", "Portuguese"), ("es", "Spanish"), ("vi", "Vietnamese"),
]

final class Store: ObservableObject {
    /// Drawing pictures of the window (--pictures): made-up history, nothing read or saved.
    static var preview = false
    /// The user's home, or another folder when testing the first run (DICTATE_HOME).
    static let home = ProcessInfo.processInfo.environment["DICTATE_HOME"].map { URL(fileURLWithPath: $0) }
        ?? FileManager.default.homeDirectoryForCurrentUser
    static let folder = home.appendingPathComponent("Library/Application Support/Dictate")

    // Pictures get settings of their own, so they can never write over the real ones.
    private let d = Store.preview ? UserDefaults(suiteName: "com.shawnmichael.dictate.pictures")! : .standard
    private let historyFile = Store.folder.appendingPathComponent("history.json")

    @Published var hold: Shortcut { didSet { d.set(try? JSONEncoder().encode(hold), forKey: "hold") } }
    /// Nil when the user took it away, saved as empty.
    @Published var handsFree: Shortcut? { didSet { d.set((try? JSONEncoder().encode(handsFree)) ?? Data(), forKey: "handsFree") } }
    @Published var doubleTap: Bool { didSet { d.set(doubleTap, forKey: "doubleTap") } }
    @Published var language: String { didSet { d.set(language, forKey: "language") } }
    @Published var clean: Bool { didSet { d.set(clean, forKey: "clean") } }
    @Published var devWords: Bool { didSet { d.set(devWords, forKey: "devWords") } }
    @Published var micID: String { didSet { d.set(micID, forKey: "micID") } }
    @Published var keepHistory: Bool { didSet { d.set(keepHistory, forKey: "keepHistory") } }
    @Published var replacements: [Replacement] {
        didSet { d.set(try? JSONEncoder().encode(replacements), forKey: "replacements") }
    }
    @Published private(set) var history: [Entry] = []

    init() {
        try? FileManager.default.createDirectory(at: Store.folder, withIntermediateDirectories: true)
        // Before keys could be recorded only a name was saved.
        let old: [String: Shortcut] = ["fn": .fn, "rightControl": .rightControl, "rightCommand": .rightCommand]
        let hold = d.data(forKey: "hold").flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) }
            ?? old[d.string(forKey: "holdKey") ?? ""] ?? .rightOption
        self.hold = hold
        handsFree = d.data(forKey: "handsFree").map { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? hold.plusSpace
        doubleTap = d.object(forKey: "doubleTap") as? Bool ?? true
        language = d.string(forKey: "language") ?? "en"
        clean = d.object(forKey: "clean") as? Bool ?? true
        devWords = d.object(forKey: "devWords") as? Bool ?? true
        micID = d.string(forKey: "micID") ?? ""
        keepHistory = d.object(forKey: "keepHistory") as? Bool ?? true
        replacements = d.data(forKey: "replacements").flatMap { try? JSONDecoder().decode([Replacement].self, from: $0) } ?? []
        if Store.preview {
            history = [("Can you send the invoice over by Friday? I'd like to close the month before the holidays.", 300.0),
                       ("Sounds good.", 1500),
                       ("The new caption style works, but the second line sits too low on small phones. Let's move it up a little and check it on the shortest screen we support before it goes out to everyone.", 4000),
                       ("Remind me to call the dentist.", 90000), ("Let's push the meeting to three.", 93000)]
                .map { Entry(date: Date().addingTimeInterval(-$0.1), text: $0.0, seconds: 3) }
            history.insert(Entry(date: Date().addingTimeInterval(-2000), text: "", seconds: 3, failedAudio: "/none"), at: 2)
            replacements = [Replacement(heard: "claude code", write: "Claude Code"), Replacement(heard: "yap and done", write: "Yap & Done")]
        } else if let data = try? Data(contentsOf: historyFile) {
            history = (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
        }
    }

    func add(_ e: Entry) {
        guard keepHistory || e.failedAudio != nil else { return }
        history.insert(e, at: 0)
        while history.count > 1000 { drop(history.removeLast()) }
        save()
    }

    func remove(_ id: UUID) {
        guard let i = history.firstIndex(where: { $0.id == id }) else { return }
        drop(history.remove(at: i))
        save()
    }

    func clear() {
        history.forEach(drop)
        history = []
        save()
    }

    private func drop(_ e: Entry) {
        if let f = e.failedAudio { try? FileManager.default.removeItem(atPath: f) }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(history) else { return }
        try? data.write(to: historyFile, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: historyFile.path)
    }

    /// What the engine heard, as it should be written. The user's own words come last, so they win.
    func finished(_ raw: String) -> String {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ["en", "auto"].contains(language) else { return fixWords(text) }
        return fixWords(AppNames.fix(devWords ? DevWords.fix(text) : text))
    }

    /// The user's own words: every whole-word match of `heard`, whatever its capitals, becomes `write`.
    func fixWords(_ text: String) -> String {
        replacements.reduce(text) { t, r in
            let heard = r.heard.trimmingCharacters(in: .whitespaces)
            guard !heard.isEmpty,
                  let re = try? NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: heard) + "(?![\\p{L}\\p{N}])", options: .caseInsensitive)
            else { return t }
            return re.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t),
                                               withTemplate: NSRegularExpression.escapedTemplate(for: r.write))
        }
    }

    var opensAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            objectWillChange.send()
            do { newValue ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() }
            catch { NSLog("Open at login: \(error)") }
        }
    }
}
