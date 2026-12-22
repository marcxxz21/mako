import AppKit
import ApplicationServices
import ServiceManagement

/// What was highlighted in the app you were using when Mako opened.
struct Highlight: Equatable {
    enum Item: Equatable { case text(String), file(URL) }
    var item: Item
    var pid: pid_t = 0

    var label: String {
        switch item {
        case .text(let t): let n = words(t).count; return "\(n) highlighted \(n == 1 ? "word" : "words")"
        case .file(let url): return url.lastPathComponent
        }
    }
    func read() throws -> Source {
        switch item {
        case .text(let t): return Source(text: t, name: nil, highlighted: true)
        case .file(let url): return Source(text: try Copied.text(of: url), name: url.lastPathComponent)
        }
    }
}

/// Reads the highlight. Needs the Accessibility permission; without it Mako still works on copied text.
@MainActor enum HighlightReader {
    static var allowed: Bool { AXIsProcessTrusted() }
    static func askPermission() { _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) }

    enum Look { case found(Highlight), nothing, askToCopy(pid_t) }

    /// Call before the popup takes the keyboard.
    static func look() -> Look {
        guard allowed, let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid() else { return .nothing }
        let pid = app.processIdentifier, element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, 0.15)
        if app.bundleIdentifier == "com.apple.finder" { return copyEnabled(element) ? .askToCopy(pid) : .nothing }   // avoids an alert sound
        guard let focused = value(element, kAXFocusedUIElementAttribute) else { return .askToCopy(pid) }
        let field = focused as! AXUIElement
        AXUIElementSetMessagingTimeout(field, 0.15)
        if value(field, kAXSubroleAttribute) as? String == kAXSecureTextFieldSubrole { return .nothing }
        guard let text = value(field, kAXSelectedTextAttribute) as? String else { return .askToCopy(pid) }   // browsers and Slack often don't say
        if !words(text).isEmpty { return .found(Highlight(item: .text(text), pid: pid)) }
        return value(field, kAXRoleAttribute) as? String == "AXWebArea" ? .askToCopy(pid) : .nothing
    }

    /// Presses Command-C in the app, reads what arrives, then puts the clipboard back.
    static func copyFrom(_ pid: pid_t) async -> Highlight? {
        let board = NSPasteboard.general, saved = snapshot(board), before = board.changeCount
        press(8)
        for _ in 0..<20 {
            try? await Task.sleep(for: .milliseconds(20))
            guard board.changeCount != before else { continue }
            try? await Task.sleep(for: .milliseconds(20))   // let the app finish writing
            let mine = board.changeCount, item = item(on: board)
            if board.changeCount == mine { restore(saved, to: board) }
            return item.map { Highlight(item: $0, pid: pid) }
        }
        return nil
    }

    static func item(on board: NSPasteboard) -> Highlight.Item? {
        if board.types?.contains(.init("org.nspasteboard.ConcealedType")) == true { return nil }
        if let url = (board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.first { return .file(url) }
        guard let text = board.string(forType: .string), !words(text).isEmpty else { return nil }
        return .text(text)
    }
    static func snapshot(_ board: NSPasteboard) -> [[NSPasteboard.PasteboardType: Data]] {
        (board.pasteboardItems ?? []).map { item in
            Dictionary(item.types.compactMap { t in item.data(forType: t).map { (t, $0) } }, uniquingKeysWith: { a, _ in a })
        }
    }
    static func restore(_ saved: [[NSPasteboard.PasteboardType: Data]], to board: NSPasteboard) {
        board.clearContents()
        board.writeObjects(saved.map { types in
            let item = NSPasteboardItem()
            for (type, data) in types { item.setData(data, forType: type) }
            return item
        })
    }

    static func paste() { press(9) }

    /// Command plus a key: 8 is C, 9 is V.
    private static func press(_ key: CGKeyCode) {
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down)
            event?.flags = .maskCommand
            event?.post(tap: .cgSessionEventTap)
        }
    }
    private static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var out: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &out) == .success ? out : nil
    }
    private static func copyEnabled(_ app: AXUIElement) -> Bool {
        guard let bar = value(app, kAXMenuBarAttribute) else { return false }
        for menu in (value(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement] ?? []).dropFirst(2).prefix(2) {
            for list in value(menu, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
                for item in value(list, kAXChildrenAttribute) as? [AXUIElement] ?? []
                where value(item, kAXMenuItemCmdCharAttribute) as? String == "C" && (value(item, kAXMenuItemCmdModifiersAttribute) as? Int ?? 0) == 0 {
                    return value(item, kAXEnabledAttribute) as? Bool ?? false
                }
            }
        }
        return false
    }
}

/// Counts what you open through Mako, so your usual files and apps come first. Stays on this Mac.
enum Habits {
    private static let key = "opened"
    static func count(_ path: String) -> Int { (UserDefaults.standard.dictionary(forKey: key)?[path] as? Int) ?? 0 }
    static func record(_ path: String) {
        var all = UserDefaults.standard.dictionary(forKey: key) as? [String: Int] ?? [:]
        all[path, default: 0] += 1
        if all.values.max()! > 40 || all.count > 300 { all = all.mapValues { $0 / 2 }.filter { $0.value > 0 } }   // old habits fade
        UserDefaults.standard.set(all, forKey: key)
    }
    static func forget() { UserDefaults.standard.removeObject(forKey: key) }
}

enum Login {
    static var on: Bool { SMAppService.mainApp.status == .enabled }
    static var status: String {
        switch SMAppService.mainApp.status {
        case .enabled: "enabled"
        case .notRegistered: "not registered"
        case .requiresApproval: "turned off in System Settings"
        case .notFound: "not found"
        @unknown default: "unknown"
        }
    }
    static func set(_ on: Bool) throws {
        on ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister()
        UserDefaults.standard.set(on, forKey: "startAtLogin")
    }
    /// Reinstalling can make macOS forget the setting. Puts it back, unless you turned it off here or in System Settings.
    static func repair() {
        let wanted = UserDefaults.standard.object(forKey: "startAtLogin") as? Bool ?? true
        guard wanted, [.notRegistered, .notFound].contains(SMAppService.mainApp.status) else { return }
        do { try set(true) } catch { NSLog("Mako could not start at login: \(error.localizedDescription)") }
    }
}
