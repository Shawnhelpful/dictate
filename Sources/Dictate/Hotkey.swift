import AppKit

/// Watches the shortcuts everywhere on the Mac. Needs the Accessibility permission.
///
/// Talking: hold `hold`, let go to finish.
/// Hands-free: double-tap `hold`, or press `handsFree`; pressing either again finishes. When `handsFree` is `hold` plus
/// something (fn, then space), adding it while already talking goes hands-free without losing what was said.
/// Esc cancels. Any other key while holding means it was a normal shortcut, so the recording is dropped.
final class Hotkey {
    var hold = Shortcut.rightOption
    var handsFree: Shortcut?
    var doubleTap = true
    var onStart: () -> Void = {}
    var onFinish: () -> Void = {}
    var onCancel: () -> Void = {}
    var onLock: () -> Void = {}
    var clock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }

    /// Marks the ⌘V we send ourselves, so it is never taken for a shortcut.
    static let ours: Int64 = 0x44494354

    private static let tapTime = 0.3        // held for less than this is a tap, not talking
    private static let betweenTaps = 0.35

    private enum Mode { case idle, holding, handsFree }
    private var mode = Mode.idle
    private var tap: CFMachPort?
    private var held: Set<Int64> = []        // modifiers down now
    private var swallowUp: Set<Int64> = []   // keys whose press we took, so their release is ours too
    private var pressedAt = 0.0
    private var tappedAt = -1.0
    private var doubleTappedAt: Double?
    private var spent = false                // this press already did its job; wait until the keys are up
    private var tapping = false              // `handsFree` is modifiers alone, down, and nothing else pressed since

    private var recording: ((Shortcut?, Bool) -> Void)?
    private var most: Set<Int64> = []

    func start() {
        guard tap == nil else { return }
        let mask = [CGEventType.flagsChanged, .keyDown, .keyUp].reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let t = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
            callback: { _, type, event, me in
                let h = Unmanaged<Hotkey>.fromOpaque(me!).takeUnretainedValue()
                return h.handle(type, event) ? nil : Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return }
        tap = t
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, t, 0), .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
    }

    /// The recording ended some other way (an error, the time limit, the menu).
    func reset() { mode = .idle; spent = !held.isEmpty; doubleTappedAt = nil }

    func startHandsFree() {
        guard mode == .idle else { return }
        mode = .handsFree
        onStart()
        if mode == .handsFree { onLock() }
    }

    func finish() {
        guard mode != .idle else { return }
        mode = .idle
        doubleTappedAt = nil
        onFinish()
    }

    /// The next keys pressed are a new shortcut, not something to act on. `heard` gets what is down so far (false), then
    /// the finished shortcut (true), or nil if the user pressed esc.
    func record(_ heard: @escaping (Shortcut?, Bool) -> Void) { recording = heard; most = [] }
    func stopRecording() { recording = nil; spent = !held.isEmpty }

    /// True when the key press is ours and no other app should see it.
    func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            // Keys may have been let go while we weren't listening.
            held = Shortcut.held(CGEventSource.flagsState(.combinedSessionState))
            swallowUp = []
            let keyUp = hold.key.map { !CGEventSource.keyState(.combinedSessionState, key: CGKeyCode($0)) } ?? false
            if mode == .holding, keyUp || !hold.modifiers.isSubset(of: held) { finish() }
            return false
        }
        if event.getIntegerValueField(.eventSourceUserData) == Hotkey.ours { return false }
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        switch type {
        case .flagsChanged:
            let before = held
            held = Shortcut.held(event.flags)
            if recording != nil { recordModifiers() } else { modifiersChanged(from: before) }
            return false
        case .keyDown:
            if swallowUp.contains(code) { return true }  // key repeat of one we took
            if let recording {
                swallowUp.insert(code)
                if code == Shortcut.escape && held.isEmpty { recording(nil, true) }
                else { recording(Shortcut(modifiers: held, key: code, keyName: Shortcut.name(code, event)), true) }
                most = []
                return true
            }
            guard keyPressed(code) else { return false }
            swallowUp.insert(code)
            return true
        case .keyUp:
            let taken = swallowUp.remove(code) != nil
            if mode == .holding || doubleTappedAt != nil, code == hold.key { letGo() }
            return taken
        default:
            return false
        }
    }

    private func recordModifiers() {
        if held.isSuperset(of: most) {
            most = held
            if !most.isEmpty { recording?(Shortcut(modifiers: most), false) }
        } else if held.isEmpty, !most.isEmpty {
            let all = most
            most = []
            recording?(Shortcut(modifiers: all), true)
        }
    }

    private func modifiersChanged(from before: Set<Int64>) {
        let more = held.count > before.count
        if held.isEmpty {
            if tapping && !spent { tapping = false; startHandsFree(); return }
            tapping = false
            spent = false
        }
        if more {
            tapping = false
            guard !spent else { return }
            if let f = handsFree, f.key == nil, f.modifiers == held {
                switch mode {
                case .idle: tapping = true  // decided when it is let go: it may be the start of another shortcut
                case .holding: mode = .handsFree; onLock()
                case .handsFree: spent = true; finish()
                }
            } else if hold.key == nil, hold.modifiers == held {
                holdPressed()
            }
        } else if mode == .holding || doubleTappedAt != nil, !hold.modifiers.isSubset(of: held) {
            letGo()
        }
    }

    private func keyPressed(_ code: Int64) -> Bool {
        tapping = false
        let pressed = Shortcut(modifiers: held, key: code)
        if pressed == handsFree {
            if spent { return true }  // fn alone already stopped it; this is the space of fn + space
            switch mode {
            case .idle: startHandsFree()
            case .holding: mode = .handsFree; onLock()
            case .handsFree: spent = !held.isEmpty; finish()
            }
            return true
        }
        if pressed == hold {
            holdPressed()
            return true
        }
        guard mode != .idle else { return false }
        if code == Shortcut.escape {
            mode = .idle
            doubleTappedAt = nil
            onCancel()
            return true
        }
        if mode == .holding {
            mode = .idle
            onCancel()
        }
        return false
    }

    private func holdPressed() {
        switch mode {
        case .idle:
            pressedAt = clock()
            if doubleTap, tappedAt >= 0, pressedAt - tappedAt < Hotkey.betweenTaps {
                tappedAt = -1
                doubleTappedAt = pressedAt
                startHandsFree()
            } else {
                mode = .holding
                onStart()
            }
        case .handsFree:
            spent = !held.isEmpty
            finish()
        case .holding: break
        }
    }

    private func letGo() {
        let now = clock()
        if let at = doubleTappedAt {
            // Tapped, then held and talked: they are holding after all.
            doubleTappedAt = nil
            if mode == .handsFree, now - at > 0.8 { finish() }
        } else if mode == .holding {
            if now - pressedAt < Hotkey.tapTime {
                tappedAt = now
                mode = .idle
                onCancel()
            } else {
                finish()
            }
        }
    }

    /// Dictate --check-keys: presses made-up keys and checks what would happen. Nothing reaches the Mac.
    static func check() -> Bool {
        var ok = true
        func run(_ name: String, hold: Shortcut, free: Shortcut?, double: Bool = true, _ steps: String, _ want: String) {
            let h = Hotkey()
            var log: [String] = [], time = 100.0, down: Set<Int64> = []
            h.hold = hold; h.handsFree = free; h.doubleTap = double
            h.clock = { time }
            h.onStart = { log.append("start") }; h.onFinish = { log.append("finish") }
            h.onCancel = { log.append("cancel") }; h.onLock = { log.append("lock") }
            let mods: [String: Int64] = ["fn": 63, "ropt": 61, "opt": 58, "ctl": 59, "cmd": 55, "rcmd": 54, "shift": 56]
            let keys: [String: Int64] = ["space": 49, "esc": 53, "d": 2, "v": 9, "c": 8, "f5": 96, "left": 123]
            for s in steps.split(separator: " ") {
                if let wait = Double(s) { time += wait; continue }
                if s == "record" { h.record { r, done in if done { log.append(r?.label ?? "nothing"); h.stopRecording() } }; continue }
                let isDown = s.first == "+", k = String(s.dropFirst())
                time += 0.01
                let e = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(mods[k] ?? keys[k]!), keyDown: isDown)!
                var type = isDown ? CGEventType.keyDown : .keyUp
                if let m = mods[k] { type = .flagsChanged; if isDown { down.insert(m) } else { down.remove(m) } }
                // Arrow and F keys carry the fn bit even when fn is up.
                e.flags = CGEventFlags(rawValue: Shortcut.bits(down) | (k == "left" || k == "f5" ? 0x800000 : 0))
                if h.handle(type, e), isDown { log.append("took " + k) }
            }
            let got = log.joined(separator: ", ")
            if got != want { ok = false }
            print(got == want ? "ok   " : "FAIL ", name, got == want ? "" : "\n      want: \(want)\n      got:  \(got)")
        }
        let fn = Shortcut.fn, fs = fn.plusSpace, combo = Shortcut(modifiers: [59, 58], key: 2), f5 = Shortcut(key: 96)
        run("hold and let go", hold: fn, free: fs, "+fn 2 -fn", "start, finish")
        run("double tap, talk, press to stop", hold: fn, free: fs, "+fn 0.1 -fn 0.1 +fn 0.1 -fn 5 +fn 0.1 -fn", "start, cancel, start, lock, finish")
        run("stopping isn't half a double tap", hold: fn, free: fs, "+fn 0.1 -fn 0.1 +fn 0.1 -fn 5 +fn 0.1 -fn 0.1 +fn 2 -fn", "start, cancel, start, lock, finish, start, finish")
        run("tap, then hold and talk", hold: fn, free: fs, "+fn 0.1 -fn 0.1 +fn 3 -fn", "start, cancel, start, lock, finish")
        run("two slow taps", hold: fn, free: fs, "+fn 0.1 -fn 1 +fn 0.1 -fn", "start, cancel, start, cancel")
        run("double tap switched off", hold: fn, free: fs, double: false, "+fn 0.1 -fn 0.1 +fn 0.1 -fn", "start, cancel, start, cancel")
        run("fn + space on, fn + space off", hold: fn, free: fs, "+fn 0.1 +space -space -fn 5 +fn 0.1 +space -space -fn", "start, lock, took space, finish, took space")
        run("space while already talking", hold: fn, free: fs, "+fn 2 +space +space -space -fn 5 +fn -fn", "start, lock, took space, took space, finish")
        run("typing while hands-free", hold: fn, free: fs, "+fn 0.1 +space -space -fn +d -d +cmd +c -c -cmd +left -left +fn -fn", "start, lock, took space, finish")
        run("esc cancels", hold: fn, free: fs, "+fn 1 +esc -esc -fn", "start, took esc, cancel".replacingOccurrences(of: "took esc, cancel", with: "cancel, took esc"))
        run("esc cancels hands-free", hold: fn, free: fs, "+fn 0.1 -fn 0.1 +fn 0.1 -fn 2 +esc -esc", "start, cancel, start, lock, cancel, took esc")
        run("fn + left is a normal shortcut", hold: fn, free: fs, "+fn 0.1 +left -left -fn", "start, cancel")
        run("left arrow alone", hold: fn, free: fs, "+left -left", "")
        run("left option isn't right option", hold: .rightOption, free: Shortcut.rightOption.plusSpace, "+opt 1 +space -space -opt", "")
        run("right option after command", hold: .rightOption, free: nil, "+cmd +ropt 1 -ropt -cmd", "")
        run("combination held", hold: combo, free: nil, "+ctl +opt +d 1 +d 1 -d -opt -ctl", "start, took d, took d, finish")
        run("combination, modifier let go first", hold: combo, free: nil, "+ctl +opt +d 2 -opt -d -ctl", "start, took d, finish")
        run("combination double tapped", hold: combo, free: nil, "+ctl +opt +d 0.1 -d 0.1 +d 0.1 -d -opt -ctl 3 +ctl +opt +d -d -opt -ctl", "start, took d, cancel, start, lock, took d, finish, took d")
        run("F5 held", hold: f5, free: nil, "+f5 2 -f5", "start, took f5, finish")
        run("separate hands-free combination", hold: fn, free: combo, "+ctl +opt +d -d -opt -ctl 3 +ctl +opt +d -d -opt -ctl", "start, lock, took d, finish, took d")
        run("hands-free on right command alone", hold: fn, free: .rightCommand, "+rcmd -rcmd 3 +rcmd -rcmd", "start, lock, finish")
        run("right command + C still copies", hold: fn, free: .rightCommand, "+rcmd +c -c -rcmd", "")
        run("fn + control for hands-free", hold: fn, free: Shortcut(modifiers: [63, 59]), "+fn 0.1 +ctl 0.1 -ctl -fn 3 +fn -fn", "start, lock, finish")
        run("records fn", hold: fn, free: fs, "record +fn 0.2 -fn 1 +fn 1 -fn", "fn, start, finish")
        run("records two modifiers", hold: fn, free: fs, "record +ctl +opt -ctl -opt", "control + option")
        run("records a combination", hold: fn, free: fs, "record +ctl +opt +d -d -opt -ctl", "control + option + D, took d")
        run("records the one already set without starting", hold: combo, free: fs, "record +ctl +opt +d +d -d -opt -ctl", "control + option + D, took d, took d")
        run("esc stops recording", hold: fn, free: fs, "record +esc -esc +fn 1 -fn", "nothing, took esc, start, finish")
        for (s, fine) in [(fn, true), (f5, true), (combo, true), (Shortcut(key: 2), false), (Shortcut(modifiers: [56], key: 2), false),
                          (Shortcut(modifiers: [55], key: 9), false), (Shortcut(modifiers: [56]), false), (fs!, true)] where (s.problem == nil) != fine {
            ok = false
            print("FAIL  allowed?", s.label)
        }
        print(ok ? "all fine" : "something failed")
        return ok
    }
}
