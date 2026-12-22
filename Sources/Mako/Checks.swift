import AppKit

/// `Mako --ui-check folder` drives the real popup with key presses and saves pictures. Quit Mako first.
/// `Mako --check` tests the plain code. `Mako --eval file.tsv` tests the model. `Mako --try "..."` shows a result without opening it.
enum Checks {
    static func run() -> Bool {
        var failed = 0, total = 0
        func check(_ name: String, _ ok: Bool) { total += 1; if !ok { failed += 1; print("FAIL", name) } }
        var cal = Calendar(identifier: .gregorian); cal.timeZone = .current
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 10))!   // a Tuesday
        func day(_ text: String) -> Int? { DateWords.extract(from: words(text), now: now, calendar: cal).0.map { cal.component(.day, from: $0.start) } }
        func q(_ c: String, _ t: String = "") -> FileQuery { FileQuery(command: c, target: t, now: now) }
        func m(_ n: String, _ t: Double = 0) -> Match { Match(path: "/x/" + n, date: Date(timeIntervalSince1970: t)) }

        check("kahapon", day("yung file kahapon") == 21)
        check("today", day("pdf kanina") == 22)
        check("lunes", day("deck nung lunes") == 21)
        check("same weekday means last week", day("deck nung martes") == 15)
        check("nung linggo is Sunday", day("deck nung linggo") == 20)
        check("last month", day("invoice last month") == 1)
        check("no date", day("capstone deck") == nil)

        let y = q("open the pdf I downloaded yesterday")
        check("date survives an empty target", y.dates != nil && y.kinds == ["pdf"] && y.downloaded && y.keywords.isEmpty)
        check("taglish filler dropped", q("hanapin mo yung notes ko sa terraform", "terraform").keywords == ["terraform"])
        check("invented words ignored", q("open my budget", "secret plan").keywords == ["budget"])
        check("nothing to search", q("open file").isEmpty)

        let deck = q("open my capstone deck", "capstone deck")
        check("one match opens", FileFinder.pick([m("Capstone Deck.pdf"), m("capstone.txt")], deck) == .open(m("Capstone Deck.pdf")))
        if case .choose(let c, _)? = FileFinder.pick((1...5).map { m("capstone \($0).pptx", Double($0)) }, deck) {
            check("top 3, newest first", c.map(\.name) == ["capstone 5.pptx", "capstone 4.pptx", "capstone 3.pptx"])
        } else { check("top 3, newest first", false) }
        let usual = { (p: String) in p == "/x/capstone 2.pptx" ? 4 : 0 }
        if case .choose(let c, _)? = FileFinder.pick((1...5).map { m("capstone \($0).pptx", Double($0)) }, deck, opens: usual) {
            check("usual file first", c.map(\.name) == ["capstone 2.pptx", "capstone 5.pptx", "capstone 4.pptx"])
        } else { check("usual file first", false) }
        check("latest opens newest", FileFinder.pick([m("a.pdf", 1), m("b.pdf", 2)], q("open latest pdf")) == .open(m("b.pdf", 2)))
        check("no match", FileFinder.pick([m("other.pdf")], deck) == nil)
        check("short word", !FileFinder.nameHas("escape.txt", "cap") && FileFinder.nameHas("cap_table.xlsx", "cap"))
        check("runnable files hidden", !FileFinder.allowed("/h/Downloads/x.command", home: "/h") && !FileFinder.allowed("/h/A.app/Contents/r.txt", home: "/h"))
        check("cloud drives allowed", FileFinder.allowed("/h/Library/CloudStorage/G/x.pdf", home: "/h") && !FileFinder.allowed("/h/Library/Caches/x.pdf", home: "/h"))

        let apps = ["Slack", "Google Chrome", "Visual Studio Code", "Notes", "Notion", "Notion Calendar"].map { Match(path: "/Applications/\($0).app") }
        func app(_ c: String, _ t: String) -> Outcome? { AppFinder.find(command: c, target: t, apps: apps) }
        check("app exact", app("open Notion", "Notion") == .open(apps[4]))
        check("app partial", app("launch chrome", "chrome") == .open(apps[1]))
        check("app alias", app("open vs code", "vs code") == .open(apps[2]))
        check("missing app", app("open Figma", "Figma") == nil)

        let long = (1...400).map { "Sentence number \($0) is here." }.joined(separator: " ")
        let parts = Writer.split(long, size: 1000)
        check("splitting loses nothing", parts.joined() == long && parts.count > 5 && parts.allSatisfy { $0.count <= 1000 })
        let fixed = "I have a pen", diff = Writer.changes(from: "I has a pen", to: fixed)
        check("changed word marked", diff.count == 1 && diff.ranges.map { String(fixed[$0]) } == ["have"])
        check("lost Tagalog noticed", Writer.lostTagalog(from: "pwede ba bukas", to: "can we tomorrow") && !Writer.lostTagalog(from: "ok na yung file", to: "Ok na yung file."))
        check("rewrite noticed", Writer.changedALot(from: "write me a email to my boss", to: "Dear boss, I hope this message finds you well today."))

        let board = NSPasteboard.withUniqueName()   // private, not the user's clipboard
        board.setString("hello there", forType: .string)
        check("reads copied text", (try? Copied.read(board))?.text == "hello there")
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("mako-check.txt")
        try? "from a file".write(to: file, atomically: true, encoding: .utf8)
        board.clearContents(); board.writeObjects([file as NSURL])
        let source = try? Copied.read(board)
        check("reads a copied file", source?.text == "from a file" && source?.name == "mako-check.txt")
        try? FileManager.default.removeItem(at: file)
        board.clearContents(); board.setString("hunter2", forType: .string); board.setString("", forType: .init("org.nspasteboard.ConcealedType"))
        check("skips copied passwords", (try? Copied.read(board)) == nil)
        board.clearContents()
        let rich = NSPasteboardItem(); rich.setString("bold", forType: .string); rich.setData(Data([1, 2, 3]), forType: .init("local.mako.test"))
        board.writeObjects([rich])
        MainActor.assumeIsolated {
            let saved = HighlightReader.snapshot(board)
            board.clearContents(); board.setString("highlighted", forType: .string)
            check("reads the highlight", HighlightReader.item(on: board) == .text("highlighted"))
            HighlightReader.restore(saved, to: board)
        }
        check("clipboard put back in full", board.string(forType: .string) == "bold" && board.data(forType: .init("local.mako.test")) == Data([1, 2, 3]))
        board.releaseGlobally()

        let more = apps + ["Brave Browser", "Mail", "Maps", "Spotify"].map { Match(path: "/Applications/\($0).app") }
        func first(_ c: String) -> String? { AppFinder.suggest(c, apps: more).first?.name }
        for c in ["brave", "Brave", "BRAVE", "open brave", "brave browser", "buksan mo yung brave", "brav"] { check("suggests Brave for \(c)", first(c) == "Brave Browser.app") }
        check("usual app first", AppFinder.suggest("no", apps: more) { $0.contains("Notion Calendar") ? 3 : 0 }.first?.name == "Notion Calendar.app")
        check("exact name first", first("notion") == "Notion.app" && first("vscode") == "Visual Studio Code.app")
        check("requests aren't apps", ["summarize this", "fix my grammar", "capstone deck", "open my", "o"].allSatisfy { AppFinder.suggest($0, apps: more).isEmpty })
        for c in ["brvae", "bravr", "brve", "open bravee"] { check("typo \(c)", AppFinder.typos(c, apps: more).first?.name == "Brave Browser.app") }
        check("typo spotfy", AppFinder.typos("spotfy", apps: more).first?.name == "Spotify.app")
        check("real words aren't typos", ["summarize this", "budget", "terraform"].allSatisfy { AppFinder.typos($0, apps: more).isEmpty })

        check("drops chatty opening", Writer.withoutPreamble("Sure, here is the text:\n\nHello Ana.", original: "hey ana") == "Hello Ana." && Writer.withoutPreamble("Notes:\nbuy milk", original: "notes:\nbuy milk") == "Notes:\nbuy milk")
        check("to-do sentences", Writer.sentences("Hi all. 1) send it 2) back up now\n- fix the bug, and call Leo") == ["Hi all.", "send it", "back up now", "fix the bug", "and call Leo"])
        for t in ["Send the budget", "Review PR 42", "Book the venue", "Back up your laptops", "Update the README", "Fill in the survey", "Email the client"] { check("task: \(t)", Writer.startsWithVerb(t)) }
        for t in ["Sales increased", "We decided to use Postgres", "Data from Cebu is missing", "Revenue increased", "Hi team!", "Nobody owns the alerting", "none"] { check("not a task: \(t)", !Writer.startsWithVerb(t)) }
        check("subject removed", Writer.asAction("Marco will follow up (tomorrow)") == "follow up (Marco, tomorrow)" && Writer.asAction("We must buy rice") == "buy rice" && Writer.asAction("Let's compare two vendors") == "compare two vendors")
        check("a date isn't a list number", Writer.sentences("Renew it before January 5. I can't join.") == ["Renew it before January 5.", "I can't join."])
        check("invented task dropped", Writer.grounded("Book a room (by Friday)", in: "The demo went well. Sales were up 5% this quarter.") == nil)
        check("real task kept", Writer.grounded("Review PR 42 (before Monday)", in: "Can you please review PR 42 before Monday?") == "Review PR 42 (before Monday)")
        check("invented owner dropped", Writer.grounded("Migrate the old tables (Ana)", in: "Someone still has to migrate the old tables.") == "Migrate the old tables")
        check("changed number noticed", Writer.missingNumbers(from: "at 3pm on March 14", in: "at 3 PM on March 15") == ["14"])
        check("tone from your words", Writer.toneRule("gawin mong mas formal") == Writer.Tone.professional.rule && Writer.toneRule("make it sound excited").contains("excited"))

        check("reply: plain", Router.parse("open_file | x").target == "x")
        check("reply: labelled", Router.parse("action | target: open_app | Slack").action == .openApp)
        check("reply: junk", Router.parse("Sure!").action == .unsupported)
        print("checks: \(total - failed)/\(total)")
        return failed == 0
    }

    /// Tone rows: request, text, phrases to keep. To-do rows: number of tasks, text, phrases to find.
    static func evalPairs(_ path: String, tone: Bool) async throws -> Bool {
        var ok = 0, total = 0
        for line in try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n") where !line.hasPrefix("#") {
            let f = line.components(separatedBy: "\t")
            var out: String, right = true
            do {
                if tone {
                    out = try await Writer.changeTone(f[1], rule: Writer.toneRule(f[0]))
                    right = Writer.missingNumbers(from: f[1], in: out).isEmpty && words(out) != words(f[1]) && !Writer.lostTagalog(from: f[1], to: out)
                } else {
                    let list = try await Writer.todos(f[1])
                    out = list.joined(separator: " / "); right = String(list.count) == f[0]
                }
            } catch { out = "ERROR \(error.localizedDescription)"; right = false }
            let missing = f[2].isEmpty ? [] : f[2].components(separatedBy: ";").filter { w in !w.components(separatedBy: "|").contains { out.lowercased().contains($0.lowercased()) } }
            total += 1; if right && missing.isEmpty { ok += 1 }
            print(right && missing.isEmpty ? "ok  " : "FAIL", "[\(f[0])]", f[1], "\n     ->", out, missing.isEmpty ? "" : "\n     missing \(missing)")
        }
        print("\(tone ? "tone" : "to-dos"): \(ok)/\(total)")
        return ok * 10 >= total * 8
    }

    static func evalWriting(_ path: String) async throws -> Bool {
        var ok = 0, total = 0
        func has(_ text: String, _ wants: String) -> [String] {   // returns what's missing
            let flat = text.lowercased().replacingOccurrences(of: "’", with: "'")
            return wants.components(separatedBy: ";").filter { w in !w.components(separatedBy: "|").contains { flat.contains($0.lowercased()) } }
        }
        for line in try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n") where !line.hasPrefix("#") {
            let f = line.components(separatedBy: "\t")
            let out: String
            do { out = try await Writer.fixGrammar(f[0]) } catch { out = "ERROR \(error.localizedDescription)" }
            let missing = has(out, f[1])
            total += 1
            if missing.isEmpty { ok += 1 } else { print("FAIL", f[0], "\n  ->", out, "\n  missing", missing) }
        }
        print("grammar: \(ok)/\(total)")
        // One fact near the start, middle and end, so losing a part of a long text shows up.
        let filler = (1...150).map { "Paragraph \($0). The team talked about everyday office matters and agreed that nothing needed to change." }
        var doc = filler
        doc[4] = "The launch date was moved to March 14."; doc[75] = "The project budget was cut to 80,000 pesos."; doc[146] = "Security approval is still missing and blocks the launch."
        let t = Date(), long = try await Writer.summarize(doc.joined(separator: "\n\n"))
        let missing = has(long, "march 14;80,000;security")
        print("long summary (\(Writer.split(doc.joined(separator: "\n\n"), size: Writer.chunkSize).count) parts, \(Int(Date().timeIntervalSince(t)))s):", missing.isEmpty ? "ok" : "FAIL missing \(missing)", "\n" + long)
        return ok * 10 >= total * 8 && missing.isEmpty
    }

    static func eval(_ path: String) async throws -> Bool {
        var ok = 0, total = 0
        for line in try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n") where !line.hasPrefix("#") {
            let f = line.components(separatedBy: "\t")
            let r = try await Router.route(f[0])
            // Score what the search would really use, not just the model's words.
            let q = FileQuery(command: f[0], target: r.target)
            let used = r.action == .openApp ? r.target : (q.keywords + q.kinds + (q.dates == nil ? [] : ["<date>"])).joined(separator: " ")
            let want = f.count > 2 ? f[2].split(separator: " ").map(String.init) : []
            let pass = r.action.rawValue == f[1] && want.allSatisfy(used.contains)
            total += 1; if pass { ok += 1 } else { print("FAIL", f[0], "->", r.action.rawValue, "[\(used)]") }
        }
        print("eval: \(ok)/\(total)")
        return ok * 10 >= total * 9
    }
}

@MainActor enum UICheck {
    static func start(_ app: AppDelegate, savingTo folder: String) {
        app.look = { .nothing }   // before launch finishes, so no real app is ever touched
        Task {
            var failed = 0
            @MainActor func check(_ name: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", name)
                if !ok { failed += 1; print("     text=\(app.model.text.debugDescription) note=\(app.model.note.debugDescription) visible=\(app.panel.isVisible) key=\(app.panel.isKeyWindow) focus=\(type(of: app.panel.firstResponder)) front=\(NSWorkspace.shared.frontmostApplication?.localizedName ?? "-")") } }
            func wait(_ s: Double = 0.4) async { try? await Task.sleep(for: .seconds(s)) }
            @MainActor func key(_ code: UInt16, _ chars: String) {
                for type in [NSEvent.EventType.keyDown, .keyUp] {
                    app.panel.sendEvent(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: app.panel.windowNumber, context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)!)
                }
            }
            @MainActor func ask(_ text: String) async {
                app.show(); app.model.text = text
                await wait(); key(36, "\r"); await wait(0.1)
                for _ in 0..<150 where app.model.busy { await wait(0.1) }
                await wait()
            }
            @MainActor func picture(_ name: String, of view: NSView? = nil) {
                let v = view ?? app.panel.contentView!, rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
                v.cacheDisplay(in: v.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: folder + "/" + name + ".png"))
            }
            await wait(1); picture("idle"); picture("menubar", of: app.statusItem.button)
            app.model.text = "open my caps"; await wait(0.6); picture("typing")
            app.model.busy = true; await wait(0.3); picture("busy"); app.model.busy = false; app.model.text = ""
            var opened: [String] = []
            app.model.opener = { opened.append($0.lastPathComponent); return true }
            await wait(1)
            check("shortcut registered", app.hotKeyWorks)
            check("popup takes the keyboard", app.panel.isKeyWindow)
            key(0, "a"); await wait()
            check("typing goes in the box", app.model.text == "a")
            await ask("open Notes")
            check("one match opens and closes the popup", opened == ["Notes.app"] && !app.panel.isVisible && app.model.text.isEmpty)
            opened = []
            app.show(); app.model.text = "brave"; await wait(0.3); picture("live")
            check("brave shows while typing, before Return", app.model.choices.first?.name.hasPrefix("Brave") == true && opened.isEmpty)
            key(36, "\r"); await wait(0.1)
            check("return opens it at once", opened.first?.hasPrefix("Brave") == true)
            opened = []
            await ask("brvae"); picture("typo")
            check("typo is suggested, not opened", app.model.choices.first?.name.hasPrefix("Brave") == true && opened.isEmpty)
            await ask("open the latest pdf or deck from last month"); picture("latest")
            opened = []
            await ask("buksan yung file kahapon"); picture("choices")
            let choices = app.model.choices
            check("choices shown, nothing opened", choices.count > 1 && opened.isEmpty)
            key(125, "\u{F701}"); await wait(); picture("second")
            check("down arrow moves", app.model.selected == 1)
            key(36, "\r"); await wait()
            check("return opens the selected one", choices.count > 1 && opened == [choices[1].name])
            var copied: [String] = []   // stand-ins, so the user's clipboard is never touched
            app.model.copier = { copied.append($0) }
            app.model.readCopied = { Source(text: "The results was good but the chart are missing. Please confirms by friday.", name: nil) }
            await ask("fix my grammar"); picture("grammar")
            check("grammar shows marked changes", app.model.written?.changed.isEmpty == false && app.model.written?.body.contains("were good") == true)
            key(36, "\r"); await wait(0.2); picture("copied")
            check("return copies the fix", copied.count == 1 && copied[0].contains("were good"))
            await wait(1)
            check("then the popup closes", !app.panel.isVisible)
            app.model.readCopied = { Source(text: (1...60).map { "Item \($0): the data team moved report \($0) to the nightly job on December \($0 % 28 + 1)." }.joined(separator: "\n"), name: "Weekly report.pdf") }
            await ask("summarize this"); picture("summary")
            check("summary shown", app.model.written?.title == "Summary of Weekly report.pdf")
            // A highlight, with stand-ins for the other app.
            var pasted = 0; copied = []
            app.model.paster = { pasted += 1 }
            app.panel.orderOut(nil); app.model.reset(); app.model.text = "old command"; await wait(0.1)
            app.look = { .found(Highlight(item: .text("The results was good but the chart are missing.\n"))) }
            app.show(); await wait(); picture("highlight")
            check("highlight offers actions", app.model.offersQuick)
            key(125, "\u{F701}"); await wait(0.1); check("arrows pick an action", app.model.selected == 1); key(126, "\u{F700}"); await wait(0.1)
            key(36, "\r"); await wait(0.1)
            for _ in 0..<150 where app.model.busy { await wait(0.1) }
            await wait(); picture("replace")
            check("fix can replace, nothing pasted yet", app.model.written?.canReplace == true && pasted == 0 && copied.isEmpty)
            key(36, "\r"); await wait()
            check("return replaces and keeps the line break", pasted == 1 && copied.first?.contains("were good") == true && copied.first?.hasSuffix("\n") == true && !app.panel.isVisible)
            app.fixHighlight(); await wait(0.2)
            for _ in 0..<150 where app.model.busy { await wait(0.1) }
            await wait()
            check("fix shortcut skips typing", app.model.written?.canReplace == true && pasted == 1)
            app.panel.orderOut(nil); app.model.reset(); copied = []
            app.look = { .found(Highlight(item: .text("Send me the file now. I need it before 3pm."))) }
            app.show(); await wait()
            key(125, "\u{F701}"); await wait(0.1); key(36, "\r"); await wait(); picture("tones")
            check("tone picker opens", app.model.pickingTone && app.model.offersQuick && app.model.selected == 0)
            key(36, "\r"); await wait(0.1)
            for _ in 0..<150 where app.model.busy { await wait(0.1) }
            await wait(); picture("polite")
            check("polite rewrite can replace", app.model.written?.canReplace == true && app.model.written?.title == "Made more polite" && pasted == 1)
            app.panel.orderOut(nil); app.model.reset()
            app.look = { .found(Highlight(item: .text("Ben will send the budget by Friday. The demo went well. Please review PR 42 before Monday."))) }
            app.show(); await wait()
            for _ in 0..<3 { key(125, "\u{F701}"); await wait(0.1) }
            key(36, "\r"); await wait(0.1)
            for _ in 0..<150 where app.model.busy { await wait(0.1) }
            await wait(); picture("todos")
            check("to-dos listed, copy only", app.model.written?.title == "2 to-dos" && app.model.written?.canReplace == false)
            app.panel.orderOut(nil); app.model.reset(); app.look = { .nothing }
            app.model.readCopied = { Source(text: "", name: nil) }
            await ask("summarize this please"); picture("message")
            check("nothing copied says so", app.model.note.hasPrefix("Highlight or copy"))
            key(53, "\u{1B}"); await wait()
            check("escape closes", !app.panel.isVisible)
            app.show(); await wait(); picture("reopened")
            let editor = app.panel.firstResponder as? NSTextView
            check("old command is readable when reopened", editor?.selectedTextAttributes[.backgroundColor] as? NSColor == NSColor(Skin.ink))
            app.panel.orderOut(nil); await wait()
            app.statusItem.button?.performClick(nil); await wait()
            check("clicking the icon opens the popup", app.panel.isVisible && app.panel.isKeyWindow)
            app.statusItem.button?.performClick(nil); await wait()
            check("clicking it again closes the popup", !app.panel.isVisible)
            opened = []
            app.show(); app.model.text = "open Notes"; app.model.submit(); app.toggle(); await wait(2)
            check("closing cancels the command", opened.isEmpty)
            exit(failed == 0 ? 0 : 1)
        }
    }
}
