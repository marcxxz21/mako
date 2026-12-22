import AppKit
import Carbon.HIToolbox
import SwiftUI

@MainActor final class PopupModel: ObservableObject {
    @Published var text = ""
    @Published var note = ""
    @Published var choices: [Match] = []
    @Published var selected = 0
    @Published var busy = false
    @Published var focusTick = 0
    @Published var written: Written?
    @Published var justCopied = false
    var close: () -> Void = {}
    var opener: (URL) -> Bool = { url in
        guard NSWorkspace.shared.open(url) else { return false }
        Habits.record(url.path); return true
    }   // swapped out by --ui-check
    var readCopied: () throws -> Source = Copied.read
    var copier: (String) -> Void = { NSPasteboard.general.clearContents(); NSPasteboard.general.setString($0, forType: .string) }
    private var task: Task<Void, Never>?
    private var answered = ""   // the command the current choices belong to

    @Published var highlight: Highlight?
    var paster: () -> Void = HighlightReader.paste
    @Published var pickingTone = false

    struct Quick { var name: String; var icon: String; var action: Action; var tone: Writer.Tone? }
    var quick: [Quick] {
        pickingTone ? [Quick(name: "Polite", icon: "hands.clap", action: .changeTone, tone: .polite),
                       Quick(name: "Professional", icon: "briefcase", action: .changeTone, tone: .professional),
                       Quick(name: "Casual", icon: "bubble.left", action: .changeTone, tone: .casual),
                       Quick(name: "Shorter", icon: "scissors", action: .changeTone, tone: .shorter)]
                    : [Quick(name: "Fix grammar", icon: "text.badge.checkmark", action: .fixGrammar),
                       Quick(name: "Change tone", icon: "slider.horizontal.3", action: .changeTone),
                       Quick(name: "Summarize", icon: "text.alignleft", action: .summarize),
                       Quick(name: "List to-dos", icon: "checklist", action: .todos)]
    }
    func choose(_ item: Quick) {
        if item.action == .changeTone, item.tone == nil { pickingTone = true; selected = 0 } else { run(item.action, tone: item.tone) }
    }

    /// Something is highlighted and nothing is typed yet, so offer what can be done with it.
    var offersQuick: Bool { !busy && written == nil && note.isEmpty && (pickingTone || (highlight != nil && text.isEmpty)) }

    func submit() {
        let command = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if busy { return }
        if command == answered, let written { return written.canReplace ? replaceHighlight() : copyWritten() }
        if offersQuick, quick.indices.contains(selected) { return choose(quick[selected]) }
        if command.isEmpty { return }
        if command == answered, choices.indices.contains(selected) { return open(choices[selected]) }
        let highlight = highlight, readCopied = readCopied
        work(for: command) { try await Assistant.handle(command, copied: { try highlight?.read() ?? readCopied() }, progress: $0) }
    }

    /// Fix or summarize the highlight, or the copied text if nothing is highlighted.
    func run(_ action: Action, tone: Writer.Tone? = nil) {
        let highlight = highlight, readCopied = readCopied
        work(for: text.trimmingCharacters(in: .whitespacesAndNewlines)) { try await Assistant.write(action, try highlight?.read() ?? readCopied(), $0, command: tone?.rawValue ?? "") }
    }

    private func work(for command: String, _ job: @escaping (@escaping Writer.Progress) async throws -> Outcome) {
        reset()
        busy = true
        task = Task {
            let result: Outcome
            do {
                result = try await job { [weak self] note, partial in
                    guard let self, !Task.isCancelled else { return }
                    self.note = note
                    self.written = partial.isEmpty ? nil : Written(title: note, body: partial)
                }
            }
            catch let problem as Problem { result = .message(problem.localizedDescription) }
            catch { result = .message("The on-device model couldn't answer: \(error.localizedDescription)") }
            guard !Task.isCancelled else { return }   // closed or retyped meanwhile: do nothing
            busy = false; note = ""; written = nil
            switch result {
            case .open(let m): open(m)
            case .choose(let ms, let n): choices = ms; note = n; answered = command
            case .message(let s): note = s
            case .text(let w): written = w; answered = command
            case .pickTone: pickingTone = true
            }
        }
    }

    /// Pastes the fix over the highlighted text. It also stays on the clipboard.
    func replaceHighlight() {
        guard let written, written.canReplace, !busy, let highlight, case .text(let original) = highlight.item else { return }
        let lead = original.prefix { $0.isWhitespace }, trail = original.reversed().prefix { $0.isWhitespace }.reversed()
        copier(lead + written.body + String(trail))
        let paster = paster
        text = ""; close()
        Task {
            try? await Task.sleep(for: .milliseconds(90))   // the keyboard returns to the app first
            if highlight.pid == 0 || NSWorkspace.shared.frontmostApplication?.processIdentifier == highlight.pid { paster() }
        }
    }

    func open(_ match: Match) {
        if opener(match.url) { text = ""; close() }
        else { choices = []; note = "Couldn't open \(match.name)." }
    }

    /// Shows matching apps while typing, so Return opens one without waiting for the model.
    func suggest() {
        choices = Array(AppFinder.suggest(text).prefix(3))
        if !choices.isEmpty { answered = text.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    /// Copies the result, says so, then gets out of the way for pasting.
    func copyWritten() {
        guard let written, !busy, !justCopied else { return }
        copier(written.body)
        justCopied = true
        task = Task {
            try? await Task.sleep(for: .seconds(0.7))
            if !Task.isCancelled { text = ""; close() }
        }
    }

    func move(_ step: Int) {
        let count = offersQuick ? quick.count : choices.count
        if count > 0 { selected = (selected + step + count) % count }
    }

    func reset() {
        task?.cancel(); task = nil
        busy = false; note = ""; choices = []; selected = 0; answered = ""; written = nil; justCopied = false; pickingTone = false
    }
}

struct PopupView: View {
    @ObservedObject var model: PopupModel
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var finX: CGFloat = PopupView.finStart
    @State private var facing: CGFloat = 1
    @State private var surfaced = true
    @State private var hovered: String?
    @State private var bodyHeight: CGFloat = 0
    @Namespace private var space

    static let width: CGFloat = 600
    static let margin: CGFloat = 48          // room for the shadow
    static let finStart: CGFloat = 52
    private static let finEnd = width - 58
    private static let backHeight = FinnedBody.finHeight + 68 + 16
    private static let fontSize: CGFloat = 22

    private var hasAnswer: Bool { !model.note.isEmpty || !model.choices.isEmpty || model.written != nil || model.offersQuick }
    private var shape: FinnedBody { FinnedBody(finX: finX, facing: facing) }

    var body: some View {
        VStack(spacing: 0) {
            input
            if hasAnswer { answer.transition(.opacity) }
        }
        .padding(.top, FinnedBody.finHeight)
        .background(alignment: .top) {   // the back, with light catching it under the fin
            Skin.metal
                .overlay {
                    RadialGradient(colors: [Skin.sheen.opacity(0.42), Skin.sheen.opacity(0)], center: .center, startRadius: 0, endRadius: 190)
                        .frame(width: 380, height: 380).offset(x: finX - Self.width / 2, y: -30)
                }
                .frame(height: Self.backHeight)
        }
        .clipShape(shape)
        .overlay(shape.stroke(LinearGradient(colors: [.white.opacity(0.5), .white.opacity(0.14)], startPoint: .top, endPoint: .center), lineWidth: 1))
        .shadow(color: Skin.ink.opacity(0.40), radius: 18, y: 14)
        .frame(width: Self.width)
        .offset(y: surfaced ? 0 : 14).opacity(surfaced ? 1 : 0)
        .padding(.horizontal, Self.margin)
        .padding(.top, 8)
        .frame(maxHeight: .infinity, alignment: .top)
        .animation(still ? nil : .smooth(duration: 0.26), value: hasAnswer)
        .environment(\.colorScheme, .dark)
        .onChange(of: model.focusTick, initial: true) { surface() }
        .task(id: model.busy) { await swim() }
    }

    private var input: some View {
        HStack(spacing: 16) {
            TextField("", text: $model.text)
                .textFieldStyle(.plain).font(.system(size: Self.fontSize, weight: .medium)).focused($focused)
                .foregroundStyle(Skin.onBack).tint(Skin.onBack)
                .onSubmit { model.submit(); focused = true; styleSelection() }
                .onChange(of: model.text) { model.reset(); model.suggest(); follow() }
                .onKeyPress(.downArrow) { model.move(1); return .handled }
                .onKeyPress(.upArrow) { model.move(-1); return .handled }
                .accessibilityLabel("Open, fix, rewrite or summarize")
                .background(alignment: .leading) {   // a system prompt ignores its colour here
                    if model.text.isEmpty {
                        Text("Open, fix, rewrite or summarize").font(.system(size: Self.fontSize, weight: .medium)).foregroundStyle(Skin.onBackSoft).accessibilityHidden(true)
                    }
                }
            Gills(active: model.busy)
        }
        .padding(.horizontal, 26)
        .frame(height: 68)
    }

    private var answer: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let written = model.written { writing(written) }
            else if !model.note.isEmpty {
                Text(model.note).font(.system(size: 13, weight: .medium)).foregroundStyle(Skin.onDeepSoft)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12).padding(.bottom, 6)
            }
            if model.offersQuick { quickActions }
            ForEach(Array(model.choices.enumerated()), id: \.element.id) { i, match in
                Button { model.open(match) } label: { row(match, selected: i == model.selected) }
                    .buttonStyle(.plain)
                    .onHover { hovered = $0 ? match.id : nil }
                    .accessibilityAddTraits(i == model.selected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 14).padding(.top, 28).padding(.bottom, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Water().fill(LinearGradient(colors: [Skin.deep, Skin.abyss], startPoint: .top, endPoint: .bottom)))
        .animation(still ? nil : .snappy(duration: 0.2), value: model.selected)
    }

    private var quickActions: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text([model.highlight?.label, model.pickingTone ? "Which tone?" : nil].compactMap { $0 }.joined(separator: ". ")).font(.system(size: 13, weight: .medium)).foregroundStyle(Skin.onDeepSoft)
                .lineLimit(1).truncationMode(.middle).padding(.horizontal, 12).padding(.bottom, 6)
            ForEach(Array(model.quick.enumerated()), id: \.element.name) { i, item in
                let selected = i == model.selected
                Button { model.choose(item) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: item.icon).font(.system(size: 15, weight: .medium)).frame(width: 32).foregroundStyle(selected ? Skin.onBack : Skin.changed)
                        Text(item.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(selected ? Skin.onBack : Skin.onDeep)
                        Spacer()
                        if selected { Image(systemName: "return").font(.system(size: 13, weight: .semibold)).foregroundStyle(Skin.onBackSoft).accessibilityHidden(true) }
                    }
                    .padding(.horizontal, 12).frame(height: 42)
                    .background { rowBackground(selected: selected, hovered: hovered == item.name) }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .onHover { hovered = $0 ? item.name : nil }
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    @ViewBuilder private func rowBackground(selected: Bool, hovered: Bool) -> some View {
        if selected {
            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Skin.metal).matchedGeometryEffect(id: "selection", in: space)
        } else if hovered {
            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Skin.backLight.opacity(0.22))
        }
    }

    private func writing(_ w: Written) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(w.title).font(.system(size: 13, weight: .medium)).foregroundStyle(Skin.onDeepSoft).lineLimit(1).truncationMode(.middle)
            ScrollView {
                Text(marked(w)).font(.system(size: 15)).lineSpacing(4).foregroundStyle(Skin.onDeep)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bodyHeight = $0 }
            }
            .frame(height: min(bodyHeight, 250))
            .scrollBounceBehavior(.basedOnSize)
            if !model.busy {
                HStack(spacing: 10) {
                    if w.canReplace { actionButton("Replace", icon: "return", primary: true) { model.replaceHighlight() } }
                    actionButton(model.justCopied ? "Copied" : "Copy", icon: model.justCopied ? "checkmark" : w.canReplace ? nil : "return", primary: !w.canReplace) { model.copyWritten() }
                }
            }
        }
        .padding(.horizontal, 12).padding(.bottom, 4)
    }

    private func actionButton(_ name: String, icon: String?, primary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(name)
                if let icon { Image(systemName: icon).foregroundStyle(Skin.onBackSoft).accessibilityHidden(true) }
            }
            .font(.system(size: 13, weight: .semibold)).foregroundStyle(Skin.onBack)
            .padding(.horizontal, 16).frame(height: 34)
            .background { RoundedRectangle(cornerRadius: 10, style: .continuous).fill(primary ? AnyShapeStyle(Skin.metal) : AnyShapeStyle(Skin.backLight.opacity(0.22))) }
            .brightness(hovered == name ? 0.08 : 0)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 ? name : nil }
    }

    /// Changed words are blue and underlined, so they don't rely on colour alone.
    private func marked(_ w: Written) -> AttributedString {
        if w.body.hasPrefix("- [ ] ") {   // copied as Markdown checkboxes, shown as boxes
            return AttributedString(w.body.replacingOccurrences(of: "- [ ] ", with: "☐  "))
        }
        var out = AttributedString(), at = w.body.startIndex
        for r in w.changed {
            out += AttributedString(w.body[at..<r.lowerBound])
            var word = AttributedString(w.body[r])
            word.foregroundColor = Skin.changed; word.underlineStyle = .single
            out += word
            at = r.upperBound
        }
        return out + AttributedString(w.body[at...])
    }

    private func row(_ match: Match, selected: Bool) -> some View {
        HStack(spacing: 12) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: match.path)).resizable().frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(match.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(selected ? Skin.onBack : Skin.onDeep)
                Text((match.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
                    .font(.system(size: 12)).foregroundStyle(selected ? Skin.onBackSoft : Skin.onDeepSoft)
            }
            .lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 12)
            if selected { Image(systemName: "return").font(.system(size: 13, weight: .semibold)).foregroundStyle(Skin.onBackSoft).accessibilityHidden(true) }
        }
        .padding(.horizontal, 12).frame(height: 50)
        .background { rowBackground(selected: selected, hovered: hovered == match.id) }
        .contentShape(.rect)
    }

    /// Rise into view. Typing works from the first frame.
    private func surface() {
        focused = true
        styleSelection()
        guard !still else { return }
        surfaced = false
        withAnimation(.smooth(duration: 0.22)) { surfaced = true }
    }

    /// The tint colours both caret and selection, which would hide selected white text.
    private func styleSelection() {
        DispatchQueue.main.async {
            for case let editor as NSTextView in NSApp.windows.map(\.firstResponder) {
                editor.selectedTextAttributes = [.backgroundColor: NSColor(Skin.ink), .foregroundColor: NSColor.white]
            }
        }
    }

    /// The fin keeps pace with the end of the text.
    private func follow() {
        let typed = (model.text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: Self.fontSize, weight: .medium)]).width
        withAnimation(still ? nil : .smooth(duration: 0.3)) {
            finX = min(Self.finStart + typed, Self.finEnd); facing = 1
        }
    }

    /// While the model thinks, the fin patrols the top edge, turning at each end.
    private func swim() async {
        guard model.busy, !still else { return follow() }
        var target = Self.finEnd
        while !Task.isCancelled {
            withAnimation(.smooth(duration: 0.16)) { facing = target > finX ? 1 : -1 }
            withAnimation(.easeInOut(duration: 0.6)) { finX = target }
            try? await Task.sleep(for: .seconds(0.62))
            target = target == Self.finEnd ? Self.finStart : Self.finEnd
        }
    }
}

final class PopupPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { orderOut(nil) }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    let model = PopupModel()
    var panel: PopupPanel!
    var statusItem: NSStatusItem!
    let menu = NSMenu()
    var hotKeyWorks = false
    var look: () -> HighlightReader.Look = HighlightReader.look   // swapped out by --ui-check
    private let loginItem = NSMenuItem(title: "Start at Login", action: #selector(toggleLogin), keyEquivalent: "")
    private let permissionItem = NSMenuItem(title: "Allow Highlighted Text…", action: #selector(allowHighlight), keyEquivalent: "")

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel = PopupPanel(contentRect: NSRect(x: 0, y: 0, width: PopupView.width + PopupView.margin * 2, height: 540),
                           styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = "Mako"
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false   // the view draws its own, so it follows the fin
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView: PopupView(model: model))
        panel.delegate = self
        model.close = { [weak self] in self?.panel.orderOut(nil); self?.model.reset() }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = MenuBarIcon.image()
        statusItem.button?.toolTip = "Open Mako (⌥Space)"
        statusItem.button?.target = self
        statusItem.button?.action = #selector(iconClicked)
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        menu.addItem(withTitle: "Open Mako (⌥Space)", action: #selector(show), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Fix Highlighted Text (⌥⇧Space)", action: #selector(fixHighlight), keyEquivalent: "").target = self
        menu.addItem(.separator())
        for item in [permissionItem, loginItem] { item.target = self; menu.addItem(item) }
        menu.addItem(withTitle: "Forget What I Open", action: #selector(forgetHabits), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.delegate = self
        menu.addItem(withTitle: "Quit Mako", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        hotKeyWorks = registerHotKey()
        firstRun()
        if !launchedAtLogin { show() }
        if !hotKeyWorks { show(); model.note = "⌥Space is taken by another app. Use the menu bar icon instead." }
    }

    /// Only the installed copy sets itself up, and only once, so turning things off sticks.
    private func firstRun() {
        guard Bundle.main.bundlePath.hasPrefix("/Applications/") else { return }
        Login.repair()
        guard !UserDefaults.standard.bool(forKey: "setUp") else { return }
        UserDefaults.standard.set(true, forKey: "setUp")
        if !HighlightReader.allowed { HighlightReader.askPermission() }
    }

    private var launchedAtLogin: Bool {
        let event = NSAppleEventManager.shared().currentAppleEvent
        return event?.eventID == kAEOpenApplication && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    func menuWillOpen(_ menu: NSMenu) {
        loginItem.state = Login.on ? .on : .off
        permissionItem.isHidden = HighlightReader.allowed
    }
    @objc func toggleLogin() {
        do { try Login.set(!Login.on) }
        catch { show(); model.note = "Couldn't change that. Use System Settings > General > Login Items." }
    }
    @objc func allowHighlight() { HighlightReader.askPermission() }
    @objc func forgetHabits() { Habits.forget() }

    /// Opening the app again also shows the popup.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { show(); return false }

    func windowDidResignKey(_ notification: Notification) { model.close() }

    @objc func show() { present(then: nil) }

    /// Skips typing: opens with the grammar fix already running. Nothing changes until you press Replace.
    @objc func fixHighlight() {
        if !HighlightReader.allowed, UserDefaults.standard.bool(forKey: "setUp") { HighlightReader.askPermission() }
        present(then: .fixGrammar)
    }

    private func present(then action: Action?) {
        let wasOpen = panel.isVisible
        if !wasOpen { model.highlight = nil }
        AppFinder.refresh()
        guard !wasOpen else { surface(); if let action { model.run(action) }; return }
        switch look() {
        case .found(let h): model.text = ""; model.highlight = h; surface(); start(action)
        case .nothing: surface(); start(action)
        case .askToCopy(let pid):
            let old = model.text
            Task {
                async let found = HighlightReader.copyFrom(pid)
                try? await Task.sleep(for: .milliseconds(45))   // Command-C must reach the app before the popup takes the keyboard
                surface()
                let h = await found
                guard panel.isVisible else { return }
                if h != nil, model.text == old { model.text = "" }   // unless you already started typing
                model.highlight = h
                start(action)
            }
        }
    }

    private func start(_ action: Action?) {
        guard let action else { return }
        model.text = ""
        DispatchQueue.main.async { self.model.run(action) }   // after the text change clears old results
    }

    private func surface() {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let f = screen?.visibleFrame {
            panel.setFrameTopLeftPoint(NSPoint(x: f.midX - panel.frame.width / 2, y: f.maxY - f.height * 0.2))
        }
        panel.makeKeyAndOrderFront(nil)
        model.focusTick += 1
    }

    /// Click opens the popup; right-click or Control-click shows the menu.
    @objc func iconClicked() {
        let event = NSApp.currentEvent
        guard event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true else { return toggle() }
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil   // otherwise a normal click would show the menu too
    }

    func toggle() { panel.isVisible ? model.close() : show() }

    /// Carbon hot keys need no Accessibility permission.
    private func registerHotKey() -> Bool {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, me in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let fix = id.id == 2
            let app = Unmanaged<AppDelegate>.fromOpaque(me!).takeUnretainedValue()
            MainActor.assumeIsolated { fix ? app.fixHighlight() : app.toggle() }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil)
        var ref: EventHotKeyRef?, fixRef: EventHotKeyRef?
        RegisterEventHotKey(UInt32(kVK_Space), UInt32(optionKey | shiftKey), EventHotKeyID(signature: 0x4D414B4F, id: 2), GetApplicationEventTarget(), 0, &fixRef)
        return RegisterEventHotKey(UInt32(kVK_Space), UInt32(optionKey), EventHotKeyID(signature: 0x4D414B4F, id: 1),
                                   GetApplicationEventTarget(), 0, &ref) == noErr
    }
}
