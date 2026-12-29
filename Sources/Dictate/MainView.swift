import SwiftUI

enum Page: String, CaseIterable, Identifiable {
    case home = "Home", words = "My words", settings = "Settings"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .home: return "house.fill"
        case .words: return "text.book.closed.fill"
        case .settings: return "gearshape.fill"
        }
    }
}

struct MainView: View {
    @ObservedObject var app: Dictation
    @ObservedObject var store: Store
    @ObservedObject var engine: Engine
    @State private var page: Page

    init(_ app: Dictation, page: Page = .home) {
        self.app = app
        store = app.store
        engine = app.engine
        _page = State(initialValue: page)
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 196)
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if engine.state == .missing {
                        SetupView(setup: app.setup)
                    } else {
                        setup
                        switch page {
                        case .home: HomeView(app: app, store: store)
                        case .words: WordsView(store: store)
                        case .settings: SettingsView(app: app, store: store)
                        }
                    }
                }
                .page()
            }
            .id(page)  // each page starts at its top
            .background(Look.panel)
            .clipShape(RoundedRectangle(cornerRadius: 22))
            .padding([.vertical, .trailing], 10)
        }
        .background(Look.back)
        .ignoresSafeArea()
        .frame(minWidth: 880, minHeight: 480)
        .foregroundStyle(.white)
        .fontDesign(.rounded)
        .preferredColorScheme(.dark)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 9) {
                // The app's own icon. Its file has an empty edge of a tenth all round, so it is drawn larger than its place.
                Image(nsImage: NSApplication.shared.applicationIconImage).resizable().interpolation(.high)
                    .frame(width: 42.5, height: 42.5).frame(width: 34, height: 34)
                    .overlay(RoundedRectangle(cornerRadius: 7.65).strokeBorder(.white.opacity(0.14)))
                Text("Dictate").font(.system(size: 19, weight: .bold))
            }
            .padding(.leading, 6).padding(.bottom, 20)
            ForEach(Page.allCases) { p in SidebarRow(page: p, chosen: p == page) { page = p } }
            Spacer()
            HStack(spacing: 8) {
                Circle().fill(engine.state == .ready ? Color.green : Look.alert).frame(width: 7, height: 7)
                Text(status).font(.system(size: 12)).foregroundStyle(Look.soft)
            }
            .padding(.leading, 10)
        }
        .padding(.horizontal, 12).padding(.top, 58).padding(.bottom, 22)
    }

    private var status: String {
        switch engine.state {
        case .ready: return "Ready"
        case .loading: return "Getting ready…"
        case .missing: return "Not set up yet"
        case .failed: return "Stopped"
        }
    }

    /// Whatever still stands between the user and dictating.
    @ViewBuilder private var setup: some View {
        if app.micAccess != .authorized, !Store.preview {
            notice("Dictate needs to hear you", "Allow the microphone.", "Allow") { app.askForMicrophone() }
        }
        if !app.canType, !Store.preview {
            notice("Dictate needs to type for you", "In System Settings, add Dictate under System & App Protection Override (called Accessibility before macOS 27.3). It is how the key works in every app and how your words get pasted.", "Open") { app.askForAccessibility() }
        }
        if engine.state == .failed {
            notice("Dictate stopped listening", "Start it again and carry on.", "Start") { engine.retry() }
        }
    }

    private func notice(_ title: String, _ detail: String, _ button: String, _ action: @escaping () -> Void) -> some View {
        HStack(spacing: 16) {
            Image(systemName: "hand.wave.fill").font(.system(size: 20)).foregroundStyle(Look.alert)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 14, weight: .semibold))
                Text(detail).font(.system(size: 13)).foregroundStyle(Look.soft).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button(button, action: action).buttonStyle(PillButton())
        }
        .padding(20).card()
    }
}

private struct SidebarRow: View {
    let page: Page, chosen: Bool
    let action: () -> Void
    @State private var over = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: page.icon).font(.system(size: 14)).frame(width: 20)
                Text(page.rawValue).font(.system(size: 15, weight: .semibold))
                Spacer()
            }
            .foregroundStyle(chosen ? Color.white : Look.soft)
            .padding(.horizontal, 12).frame(height: 42)
            .background(RoundedRectangle(cornerRadius: 13).fill(Color.white.opacity(chosen ? 0.1 : over ? 0.05 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { over = $0 }
    }
}

struct HomeView: View {
    @ObservedObject var app: Dictation
    @ObservedObject var store: Store
    @State private var search = ""

    private var days: [(day: Date, entries: [Entry])] {
        let shown = search.isEmpty ? store.history : store.history.filter { $0.text.localizedCaseInsensitiveContains(search) }
        return Dictionary(grouping: shown) { Calendar.current.startOfDay(for: $0.date) }
            .map { ($0.key, $0.value) }.sorted { $0.day > $1.day }
    }

    private var more: String {
        let ways = [store.doubleTap ? "Double-tap it" : nil, store.handsFree.map { "\(store.doubleTap ? "press" : "Press") \($0.label)" }].compactMap { $0 }
        return (ways.isEmpty ? "" : ways.joined(separator: " or ") + " to go hands-free. ") + "Press esc to cancel."
    }

    private func name(_ day: Date) -> String {
        if Calendar.current.isDateInToday(day) { return "Today" }
        if Calendar.current.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide).month(.wide).day())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 11) {
                Text("Hold")
                KeyCaps(shortcut: store.hold, big: store.hold.caps.count == 1)
                Text("and talk")
            }
            .font(.system(size: 27, weight: .bold))
            Text("Let go, and your words appear where you're typing.").font(.system(size: 15)).foregroundStyle(.white.opacity(0.75))
            Text(more).frame(maxWidth: 400, alignment: .leading).fixedSize(horizontal: false, vertical: true).font(.system(size: 13)).foregroundStyle(Look.soft)
        }
        .padding(28).frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .trailing) {
            HStack(spacing: 7) {
                ForEach([26, 54, 88, 46, 104, 70, 34, 60, 22], id: \.self) { h in Capsule().frame(width: 8, height: CGFloat(h)) }
            }
            .foregroundStyle(Look.glow).opacity(store.hold.caps.count > 2 ? 0 : 0.9).padding(.trailing, 32)
        }
        .background(RadialGradient(colors: [Look.accent.opacity(0.28), .clear], center: .trailing, startRadius: 0, endRadius: 420))
        .card()
        if !store.history.isEmpty {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass").font(.system(size: 13, weight: .semibold)).foregroundStyle(Look.faint)
                TextField("Search what you've said", text: $search).textFieldStyle(.plain).font(.system(size: 14))
                    .onExitCommand { search = "" }
                if !search.isEmpty {
                    Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Look.soft) }
                        .buttonStyle(.plain).accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 16).frame(height: 42).background(Capsule().fill(Look.field))
        }
        if store.history.isEmpty {
            Text("What you say will be listed here.").font(.system(size: 14)).foregroundStyle(Look.faint)
                .frame(maxWidth: .infinity).padding(.vertical, 70).card()
        } else if days.isEmpty {
            Text("Nothing matches “\(search)”.").font(.system(size: 14)).foregroundStyle(Look.soft)
        }
        LazyVStack(alignment: .leading, spacing: 10) {
            ForEach(days, id: \.day) { d in
                Text(name(d.day)).font(.system(size: 17, weight: .bold)).padding(.top, 10).padding(.leading, 4)
                LazyVStack(spacing: 0) {
                    ForEach(d.entries) { e in
                        if e.id != d.entries.first?.id { Rectangle().fill(Look.line).frame(height: 1) }
                        EntryRow(entry: e, app: app, store: store)
                    }
                }
                .card()
            }
        }
    }
}

private struct EntryRow: View {
    let entry: Entry
    let app: Dictation
    let store: Store
    @State private var over = Store.preview
    @State private var copied = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 18) {
            Text(entry.date.formatted(date: .omitted, time: .shortened)).font(.system(size: 12)).monospacedDigit()
                .foregroundStyle(Look.faint).frame(width: 62, alignment: .leading)
            Group {
                if entry.failedAudio != nil {
                    Text("This one didn't come through. Try it again?").foregroundStyle(Look.alert)
                } else {
                    Text(entry.text).textSelection(.enabled).lineSpacing(3)
                }
            }
            .font(.system(size: 15)).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            Color.clear.frame(width: 66, height: 1)  // where the buttons appear
        }
        .padding(.horizontal, 22).padding(.vertical, 17)
        .background(Color.white.opacity(over ? 0.035 : 0))
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 6) {
                if entry.failedAudio != nil {
                    IconButton(icon: "arrow.clockwise", help: "Try again") { app.retry(entry) }
                } else {
                    IconButton(icon: copied ? "checkmark" : "doc.on.doc", help: "Copy") {
                        Paster.copy(entry.text)
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copied = false }
                    }
                }
                IconButton(icon: "trash", help: "Delete") { store.remove(entry.id) }
            }
            .padding(.top, 11).padding(.trailing, 14)
            .opacity(over || entry.failedAudio != nil ? 1 : 0)
        }
        .onHover { over = $0 }
    }
}

struct WordsView: View {
    @ObservedObject var store: Store
    @FocusState private var focus: UUID?

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 8) {
                Text("My words").font(.system(size: 28, weight: .bold))
                Text("Teach it names and phrases it gets wrong.").font(.system(size: 15)).foregroundStyle(Look.soft)
            }
            Spacer()
            Button("Add a word") {
                let r = Replacement()
                store.replacements.insert(r, at: 0)
                DispatchQueue.main.async { focus = r.id }
            }
            .buttonStyle(PillButton())
        }
        if store.replacements.isEmpty {
            Text("Nothing here yet. If it ever spells a name wrong, add it here.").font(.system(size: 14)).foregroundStyle(Look.faint)
                .frame(maxWidth: .infinity).padding(.vertical, 70).card()
        } else {
            VStack(spacing: 10) {
                ForEach($store.replacements) { $r in
                    HStack(spacing: 14) {
                        field("When it writes", "claude code", $r.heard).focused($focus, equals: r.id)
                        Image(systemName: "arrow.right").font(.system(size: 14, weight: .bold)).foregroundStyle(Look.accent).padding(.top, 20)
                        field("Change it to", "Claude Code", $r.write)
                        IconButton(icon: "trash", help: "Delete") { [id = r.id] in store.replacements.removeAll { $0.id == id } }
                            .padding(.top, 20)
                    }
                    .padding(18).card()
                }
            }
        }
    }

    private func field(_ title: String, _ example: String, _ text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(Look.soft).padding(.leading, 4)
            TextField(example, text: text).textFieldStyle(.plain).font(.system(size: 15)).accessibilityLabel(title)
                .padding(.horizontal, 14).frame(height: 40).background(RoundedRectangle(cornerRadius: 12).fill(Look.field))
        }
    }
}

struct SettingsView: View {
    @ObservedObject var app: Dictation
    @ObservedObject var store: Store
    @State private var confirmClear = false

    var body: some View {
        Text("Settings").font(.system(size: 28, weight: .bold))

        section("Hold to talk") {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    ForEach(Shortcut.common, id: \.label) { k in
                        Tile(chosen: store.hold == k && app.recordingSlot != .hold) { app.stopRecordingShortcut(); app.setHold(k) } inside: {
                            tile(k.caps[0].symbol!, k.label)
                        }
                    }
                    Tile(chosen: own || app.recordingSlot == .hold) {
                        app.recordingSlot == .hold ? app.stopRecordingShortcut() : app.recordShortcut(.hold)
                    } inside: { tile(app.recordingSlot == .hold ? "record.circle" : "keyboard", app.recordingSlot == .hold ? "listening…" : "your own") }
                }
                if app.recordingSlot == .hold {
                    listening
                } else if own {
                    HStack(spacing: 12) {
                        KeyCaps(shortcut: store.hold)
                        Text("Hold it while you speak").font(.system(size: 13)).foregroundStyle(Look.soft)
                        Spacer()
                        Button("Change") { app.recordShortcut(.hold) }.buttonStyle(PillButton(strong: false))
                    }
                    .padding(.horizontal, 4)
                }
            }
            .padding(14).card()
            if store.hold == .fn {
                Text("Using Wispr Flow too? Quit it first, or both will type.").font(.system(size: 13)).foregroundStyle(Look.soft).padding(.leading, 4)
            }
        }
        .onDisappear { app.stopRecordingShortcut() }

        section("Hands-free") {
            VStack(spacing: 0) {
                row("hand.tap.fill", "Double-tap \(store.hold.label)", "Then just talk. Press it once to stop.") {
                    Toggle("Double-tap to go hands-free", isOn: Binding(get: { store.doubleTap }, set: app.setDoubleTap))
                }
                line
                if app.recordingSlot == .handsFree {
                    listening.padding(18)
                } else {
                    row("keyboard.fill", "Shortcut", "Press once to start, again to stop") {
                        HStack(spacing: 10) {
                            if let f = store.handsFree {
                                KeyCaps(shortcut: f)
                                IconButton(icon: "pencil", help: "Change this shortcut") { app.recordShortcut(.handsFree) }
                                IconButton(icon: "xmark", help: "Remove this shortcut") { app.setHandsFree(nil) }
                            } else {
                                Button("Add") { app.recordShortcut(.handsFree) }.buttonStyle(PillButton(strong: false))
                            }
                        }
                    }
                }
            }
            .card()
        }

        section("Your voice") {
            VStack(spacing: 0) {
                row("mic.fill", "Microphone") {
                    Choice(name: "Microphone", options: [("", "Automatic")] + Recorder.microphones().map { ($0.uniqueID, $0.localizedName) },
                           chosen: $store.micID, missing: "Automatic")
                }
                line
                row("globe", "Language") { Choice(name: "Language", options: languages, chosen: $store.language) }
                line
                row("sparkles", "Tidy up my speech", "Leaves out ums and repeated words") { Toggle("Tidy up my speech", isOn: $store.clean) }
                line
                row("chevron.left.forwardslash.chevron.right", "Developer words", "Writes git ignore, /videos and --force the way you'd type them") {
                    Toggle("Developer words", isOn: $store.devWords)
                }
            }
            .card()
        }

        section("App") {
            VStack(spacing: 0) {
                row("power", "Open when I log in") {
                    Toggle("Open when I log in", isOn: Binding(get: { store.opensAtLogin }, set: { store.opensAtLogin = $0 }))
                }
                line
                row("clock.fill", "Remember what I say", "Kept only on this Mac") { Toggle("Remember what I say", isOn: $store.keepHistory) }
                line
                row("trash.fill", "Erase my history") {
                    Button("Erase") { confirmClear = true }.buttonStyle(PillButton(strong: false)).disabled(store.history.isEmpty)
                        .confirmationDialog("Erase everything you've said?", isPresented: $confirmClear) {
                            Button("Erase", role: .destructive) { store.clear() }
                        } message: { Text("This can't be undone.") }
                }
            }
            .card()
        }
    }

    /// Holding something that isn't one of the four common keys.
    private var own: Bool { !Shortcut.common.contains(store.hold) }

    private func tile(_ icon: String, _ name: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 24, weight: .medium)).frame(height: 28)
            Text(name).font(.system(size: 13, weight: .medium)).lineLimit(1).minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 6).frame(height: 92)
    }

    /// Shown in place of a shortcut while its new keys are being pressed.
    private var listening: some View {
        HStack(spacing: 12) {
            if let k = app.keysDown {
                KeyCaps(shortcut: k)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.shortcutProblem ?? "Press the keys you want").font(.system(size: 15, weight: .medium))
                        .foregroundStyle(app.shortcutProblem == nil ? .white : Look.alert)
                    Text("One key like F5, or a few together like control + option + D").font(.system(size: 13)).foregroundStyle(Look.soft)
                }
            }
            Spacer()
            Button("Cancel") { app.stopRecordingShortcut() }.buttonStyle(PillButton(strong: false))
        }
        .padding(.horizontal, 4).frame(minHeight: 40)
    }

    private var line: some View { Rectangle().fill(Look.line).frame(height: 1).padding(.leading, 66) }

    private func section<C: View>(_ title: String, @ViewBuilder _ inside: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: 17, weight: .bold)).padding(.leading, 4)
            inside()
        }
    }

    private func row<C: View>(_ icon: String, _ title: String, _ detail: String? = nil, @ViewBuilder _ control: () -> C) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white.opacity(0.85)).frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 10).fill(Look.field))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 15, weight: .medium))
                if let detail { Text(detail).font(.system(size: 13)).foregroundStyle(Look.soft) }
            }
            Spacer()
            control().toggleStyle(BlueSwitch())
        }
        .padding(.horizontal, 18).padding(.vertical, 12).frame(minHeight: 62)
    }
}
