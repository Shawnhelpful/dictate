import AppKit
import SwiftUI
import Combine

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    let app = Dictation()
    private var status: NSStatusItem!
    private var window: NSWindow?
    private var watch: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ n: Notification) {
        buildMainMenu()
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        status.menu = menu
        app.$recording.sink { [weak self] on in
            self?.status.button?.image = NSImage(systemSymbolName: on ? "waveform.circle.fill" : "waveform", accessibilityDescription: "Dictate")
        }.store(in: &watch)
        app.start()
        if app.engine.state == .missing || !app.canType || app.micAccess != .authorized || app.store.history.isEmpty { showWindow() }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func item(_ title: String, _ action: Selector?, _ key: String = "") {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
            i.target = self
            menu.addItem(i)
        }
        item(app.recording ? "Stop and write it" : "Start hands-free", #selector(toggle))
        item("Hold \(app.store.hold.label) to talk", nil)
        menu.addItem(.separator())
        if app.store.history.contains(where: { $0.failedAudio == nil }) { item("Copy last dictation", #selector(copyLast)) }
        item("Open Dictate", #selector(showWindow))
        menu.addItem(.separator())
        item("Quit Dictate", #selector(quit), "q")
    }

    @objc func toggle() { app.recording ? app.hotkey.finish() : app.hotkey.startHandsFree() }
    @objc func copyLast() { if let e = app.store.history.first(where: { $0.failedAudio == nil }) { Paster.copy(e.text) } }
    @objc func quit() { NSApp.terminate(nil) }

    @objc func showWindow() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 920, height: 660),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.title = "Dictate"
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
            w.isMovableByWindowBackground = true
            w.appearance = NSAppearance(named: .darkAqua)
            w.backgroundColor = NSColor(white: 0.045, alpha: 1)
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: MainView(app))
            w.delegate = self
            w.center()
            w.setFrameAutosaveName("main")
            window = w
        }
        NSApp.setActivationPolicy(.regular)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // Recording a shortcut takes every key press, so it ends when the user goes elsewhere.
    func applicationDidResignActive(_ n: Notification) { app.stopRecordingShortcut() }

    // In the Dock only while its window is open; otherwise just the menu bar.
    func windowWillClose(_ n: Notification) { app.stopRecordingShortcut(); NSApp.setActivationPolicy(.accessory) }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool { showWindow(); return true }
    func applicationWillTerminate(_ n: Notification) { app.engine.stop(); app.setup.stop() }

    private func buildMainMenu() {
        let main = NSMenu()
        func sub(_ title: String, _ items: [(String, Selector, String)]) {
            let holder = NSMenuItem(), m = NSMenu(title: title)
            items.forEach { m.addItem(withTitle: $0.0, action: $0.1, keyEquivalent: $0.2) }
            holder.submenu = m
            main.addItem(holder)
        }
        sub("Dictate", [("Quit Dictate", #selector(NSApplication.terminate(_:)), "q")])
        sub("Edit", [("Undo", Selector(("undo:")), "z"), ("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"),
                     ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a")])
        sub("Window", [("Close", #selector(NSWindow.performClose(_:)), "w")])
        NSApp.mainMenu = main
    }
}

signal(SIGPIPE, SIG_IGN)  // the engine going away mid-write is an error to handle, not a reason to quit
let arguments = CommandLine.arguments
if arguments.contains("--check-keys") { exit(Hotkey.check() ? 0 : 1) }
if arguments.contains("--check-words") { exit(DevWords.check() ? 0 : 1) }
if arguments.count == 3, arguments[1] == "--fix-words" {
    // Dictate --fix-words file.txt: each line with the developer words and app names fixed.
    let lines = (try? String(contentsOfFile: arguments[2], encoding: .utf8))?.components(separatedBy: "\n") ?? []
    lines.forEach { print(AppNames.fix(DevWords.fix($0))) }
    exit(0)
}
if arguments.count == 3, arguments[1] == "--check" {
    // Dictate --check file.wav: runs a recording through the app's own engine code, for testing.
    let store = Store(), engine = Engine()
    engine.start()
    engine.transcribe(URL(fileURLWithPath: arguments[2]), language: store.language, clean: store.clean) { r in
        switch r {
        case .success(let t): print(store.finished(t)); exit(0)
        case .failure(let e): print("FAILED: \(e.localizedDescription)"); exit(1)
        }
    }
    RunLoop.main.run()
} else if arguments.count == 2, arguments[1] == "--setup" {
    // Dictate --setup: the first-run download without the window. With DICTATE_HOME=/some/folder it is a test.
    let setup = Setup()
    setup.done = { print("done"); exit(0) }
    setup.start()
    Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { _ in
        print(String(format: "%3.0f%%  ", setup.progress * 100) + setup.note)
        fflush(stdout)
        if let p = setup.problem { print("PROBLEM: \(p)"); exit(1) }
    }
    signal(SIGTERM, SIG_IGN)
    let quit = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
    quit.setEventHandler { setup.stop(); exit(2) }
    quit.resume()
    RunLoop.main.run()
} else if arguments.count == 3, arguments[1] == "--pictures" {
    // Dictate --pictures folder: draws each tab to a PNG, for looking at the design.
    NSApplication.shared.setActivationPolicy(.accessory)
    Store.preview = true
    let app = Dictation()
    for (tab, page) in (Page.allCases + [.settings]).enumerated() {
        if tab == 3 {  // while recording a shortcut
            app.setHold(Shortcut(modifiers: [59, 58], key: 2, keyName: "D"))
            app.recordingSlot = .handsFree
            app.keysDown = Shortcut(modifiers: [59, 56])
        }
        let w = NSWindow(contentRect: NSRect(x: -5000, y: 0, width: 920, height: page == .settings ? 1080 : 660), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        let v = NSHostingView(rootView: MainView(app, page: page))
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.appearance = NSAppearance(named: .darkAqua)
        w.contentView = v
        w.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.8))
        let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: arguments[2]).appendingPathComponent("tab\(tab).png"))
    }
    let list = NSHostingView(rootView: ChoiceList(options: languages.map { ($0.0, $0.1) }, chosen: "en") { _ in }.background(Look.card).preferredColorScheme(.dark))
    let lw = NSWindow(contentRect: NSRect(x: -5000, y: 0, width: 260, height: 340), styleMask: [.borderless], backing: .buffered, defer: false)
    lw.appearance = NSAppearance(named: .darkAqua)
    lw.contentView = list
    lw.orderFrontRegardless()
    RunLoop.main.run(until: Date().addingTimeInterval(0.5))
    let rep = list.bitmapImageRepForCachingDisplay(in: list.bounds)!
    list.cacheDisplay(in: list.bounds, to: rep)
    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: arguments[2]).appendingPathComponent("list.png"))
    for (n, name) in ["welcome", "setup"].enumerated() {
        let setup = Setup()
        if n == 1 { setup.pretend() }
        let v = NSHostingView(rootView: SetupView(setup: setup).frame(width: 720, height: 600).background(Look.panel).foregroundStyle(.white).fontDesign(.rounded))
        let w = NSWindow(contentRect: NSRect(x: -5000, y: 0, width: 720, height: 600), styleMask: [.borderless], backing: .buffered, defer: false)
        w.contentView = v
        w.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.8))
        let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: arguments[2]).appendingPathComponent(name + ".png"))
    }
    // The pill: quiet, talking, hands-free, finishing, a message.
    let pills = (0..<5).map { n -> OverlayModel in
        let m = OverlayModel()
        m.phase = n == 3 ? .writing : n == 4 ? .message("Didn't hear anything") : .recording
        m.handsFree = n == 2
        if n > 0 { for (k, v) in [0.5, 0.7, 0.4, 0.8, 0.95].enumerated() { m.hear(v, at: 100 + Double(k) * 0.05) } }
        return m
    }
    let pv = NSHostingView(rootView: HStack(spacing: 0) { ForEach(0..<5) { OverlayView(model: pills[$0]).frame(width: 190, height: 60) } }.background(Color(white: 0.4)))
    let pw = NSWindow(contentRect: NSRect(x: -5000, y: 0, width: 950, height: 60), styleMask: [.borderless], backing: .buffered, defer: false)
    pw.contentView = pv
    pw.orderFrontRegardless()
    RunLoop.main.run(until: Date().addingTimeInterval(0.5))
    let pr = pv.bitmapImageRepForCachingDisplay(in: pv.bounds)!
    pv.cacheDisplay(in: pv.bounds, to: pr)
    try? pr.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: arguments[2]).appendingPathComponent("pill.png"))
    UserDefaults.standard.removePersistentDomain(forName: "com.shawnmichael.dictate.pictures")
} else {
    let delegate = AppDelegate()
    NSApplication.shared.delegate = delegate
    NSApplication.shared.setActivationPolicy(.accessory)
    NSApplication.shared.run()
}
