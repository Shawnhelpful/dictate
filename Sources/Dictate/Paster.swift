import AppKit

enum Paster {
    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// Puts text at the cursor of whatever app is in front, then gives the clipboard back what it had.
    static func paste(_ text: String) {
        let board = NSPasteboard.general
        let before: [NSPasteboardItem] = (board.pasteboardItems ?? []).map { old in
            let item = NSPasteboardItem()
            for type in old.types { if let d = old.data(forType: type) { item.setData(d, forType: type) } }
            return item
        }
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        // Asks clipboard managers not to keep it.
        item.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        board.clearContents()
        board.writeObjects([item])
        let ours = board.changeCount

        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: down)  // V
            e?.flags = .maskCommand
            e?.setIntegerValueField(.eventSourceUserData, value: Hotkey.ours)
            e?.post(tap: .cghidEventTap)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            guard board.changeCount == ours else { return }  // something was copied since: leave it
            board.clearContents()
            if !before.isEmpty { board.writeObjects(before) }
        }
    }
}
