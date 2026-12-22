import AppKit
import CoreServices

struct Match: Identifiable, Equatable {
    var path: String
    var date: Date = .distantPast   // most recent of used / modified / added
    var id: String { path }
    var url: URL { URL(fileURLWithPath: path) }
    var name: String { url.lastPathComponent }
}

enum Outcome: Equatable {
    case open(Match)
    case choose([Match], note: String)
    case message(String)
    case text(Written)
    case pickTone
}

/// Text Mako wrote. It replaces highlighted text only when the user presses Replace.
struct Written: Equatable {
    var title: String
    var body: String
    var changed: [Range<String.Index>] = []
    var canReplace = false   // a grammar fix of highlighted text that looks safe
}

/// How many slips (wrong, missing, extra or swapped letters) turn `a` into `b`; nil when too many to be a typo.
func typoDistance(_ a: String, _ b: String) -> Int? {
    let x = Array(a), y = Array(b), limit = x.count < 4 ? 0 : x.count < 7 ? 1 : 2
    guard abs(x.count - y.count) <= limit else { return nil }
    if limit == 0 { return a == b ? 0 : nil }
    var d = (0...x.count).map { i in (0...y.count).map { j in i == 0 ? j : j == 0 ? i : 0 } }
    for i in 1...x.count { for j in 1...max(y.count, 1) where j <= y.count {
        d[i][j] = min(d[i-1][j] + 1, d[i][j-1] + 1, d[i-1][j-1] + (x[i-1] == y[j-1] ? 0 : 1))
        if i > 1, j > 1, x[i-1] == y[j-2], x[i-2] == y[j-1] { d[i][j] = min(d[i][j], d[i-2][j-2] + 1) }
    } }
    return d[x.count][y.count] <= limit ? d[x.count][y.count] : nil
}

enum FileFinder {
    /// Recently used files whose names are a small typo away.
    static func typos(_ q: FileQuery) -> [Match] {
        guard !q.keywords.isEmpty, q.keywords.contains(where: { $0.count >= 4 }) else { return [] }
        return run("kMDItemLastUsedDate >= $time.today(-180)", folders: q.wantsFolder)
            .filter { f in let name = words(f.name); return q.keywords.allSatisfy { k in name.contains { typoDistance(k, $0) != nil } } }
            .sorted { $0.date > $1.date }
    }

    // Opening these would run something, so they never show up as "files".
    static let runnable: Set = ["app", "command", "tool", "terminal", "pkg", "mpkg", "dmg", "workflow", "action", "jar", "scpt", "applescript", "webloc", "inetloc", "fileloc", "shortcut", "prefpane", "mobileconfig"]
    static let skippedFolders: Set = ["node_modules", "site-packages", "__pycache__", "venv", "DerivedData"]

    static func find(_ q: FileQuery) -> Outcome {
        guard !q.isEmpty else { return .message("Which file? Add a word from its name or a day.") }
        let strict = pick(search(q, all: true), q)
        if strict != nil || q.keywords.count < 2 { return strict ?? .message("No matching file found.") }
        // Nothing had every word. Show the closest names, but never open one automatically.
        let loose = search(q, all: false).map { m in (m, q.keywords.filter { nameHas(m.name, $0) }.count) }
            .filter { $0.1 > 0 }.sorted { ($0.1, $0.0.date) > ($1.1, $1.0.date) }.map(\.0)
        return loose.isEmpty ? .message("No matching file found.") : .choose(Array(loose.prefix(3)), note: "No exact match. Closest:")
    }

    /// Pure ranking step: nil when nothing matches.
    static func pick(_ found: [Match], _ q: FileQuery, opens: (String) -> Int = Habits.count) -> Outcome? {
        var m = found.filter { f in q.keywords.allSatisfy { nameHas(f.name, $0) } }
        for kind in q.kinds {
            let ofKind = m.filter { FileQuery.kindExtensions[kind]!.contains($0.url.pathExtension.lowercased()) || nameHas($0.name, kind) }
            if ofKind.isEmpty && q.keywords.isEmpty { return nil }
            if !ofKind.isEmpty { m = ofKind }
        }
        m.sort { q.latest ? $0.date > $1.date : (opens($0.path), $0.date) > (opens($1.path), $1.date) }
        guard let first = m.first else { return nil }
        if m.count == 1 || q.latest { return .open(first) }
        return .choose(Array(m.prefix(3)), note: m.count <= 3 ? "Which one?" : opens(first.path) > 0 && !q.latest ? "\(m.count) matches. Your usual first:" : "\(m.count) matches. Most recent:")
    }

    /// Short words must start a word in the name, so "cap" doesn't match "escape".
    static func nameHas(_ name: String, _ word: String) -> Bool {
        words(name).contains { $0.hasPrefix(word) } || (word.count >= 4 && name.lowercased().contains(word))
    }

    static func search(_ q: FileQuery, all: Bool) -> [Match] {
        var parts: [String] = []
        if !q.keywords.isEmpty {   // keywords are letters and digits only, so they can't break the query
            parts.append("(" + q.keywords.map { "kMDItemFSName == \"*\($0)*\"cd" }.joined(separator: all ? " && " : " || ") + ")")
        } else if !q.kinds.isEmpty {
            let exts = q.kinds.flatMap { FileQuery.kindExtensions[$0]! }
            parts.append("(" + exts.map { "kMDItemFSName == \"*.\($0)\"c" }.joined(separator: " || ") + ")")
        }
        if let d = q.dates {
            let iso = ISO8601DateFormatter()
            let range = { (key: String) in "(\(key) >= $time.iso(\(iso.string(from: d.start))) && \(key) < $time.iso(\(iso.string(from: d.end))))" }
            let keys = q.downloaded ? ["kMDItemDateAdded"] : ["kMDItemFSContentChangeDate", "kMDItemLastUsedDate", "kMDItemDateAdded"]
            parts.append("(" + keys.map(range).joined(separator: " || ") + ")")
        }
        if parts.isEmpty { parts.append("kMDItemLastUsedDate >= $time.today(-30)") }

        return run(parts.joined(separator: " && "), folders: q.wantsFolder)
    }

    private static func run(_ expression: String, folders: Bool) -> [Match] {
        guard let query = MDQueryCreate(nil, expression as CFString, nil, nil) else { return [] }
        let home = NSHomeDirectory()
        MDQuerySetSearchScope(query, [home] as CFArray, 0)
        guard MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue)) else { return [] }
        return (0..<MDQueryGetResultCount(query)).compactMap { i in
            guard let raw = MDQueryGetResultAtIndex(query, i) else { return nil }
            let item = Unmanaged<MDItem>.fromOpaque(raw).takeUnretainedValue()
            guard let path = MDItemCopyAttribute(item, kMDItemPath) as? String, allowed(path, home: home) else { return nil }
            let tree = MDItemCopyAttribute(item, kMDItemContentTypeTree) as? [String] ?? []
            guard tree.contains("public.folder") == folders else { return nil }
            let dates = [kMDItemLastUsedDate, kMDItemFSContentChangeDate, kMDItemDateAdded].compactMap { MDItemCopyAttribute(item, $0) as? Date }
            return Match(path: path, date: dates.max() ?? .distantPast)
        }
    }

    static func allowed(_ path: String, home: String) -> Bool {
        let relative = path.hasPrefix(home + "/") ? String(path.dropFirst(home.count + 1)) : path
        let parts = relative.components(separatedBy: "/")
        if parts.first == "Library" && !["CloudStorage", "Mobile Documents"].contains(parts.dropFirst().first ?? "") { return false }
        if parts.contains(where: { $0.hasPrefix(".") || skippedFolders.contains($0) }) { return false }
        return !parts.contains { runnable.contains(($0 as NSString).pathExtension.lowercased()) }
    }
}

enum AppFinder {
    static let aliases = ["vscode": "visual studio code", "vs code": "visual studio code", "settings": "system settings", "word": "microsoft word", "excel": "microsoft excel"]

    static func installed() -> [Match] {
        let fm = FileManager.default
        let roots = ["/Applications", "/System/Applications", "/System/Applications/Utilities", NSHomeDirectory() + "/Applications"]
        var paths = ["/System/Library/CoreServices/Finder.app"]
        for root in roots {
            for item in (try? fm.contentsOfDirectory(atPath: root)) ?? [] {
                let path = root + "/" + item
                if item.hasSuffix(".app") { paths.append(path) }
                else if root == "/Applications" {   // e.g. /Applications/Utilities, vendor folders
                    paths += ((try? fm.contentsOfDirectory(atPath: path)) ?? []).filter { $0.hasSuffix(".app") }.map { path + "/" + $0 }
                }
            }
        }
        // Safari is listed through a system link that directory listing can miss.
        if let safari = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Safari")?.path, !paths.contains(where: { $0.hasSuffix("/Safari.app") }) { paths.append(safari) }
        return paths.map { Match(path: $0) }
    }

    /// Read once per popup, because this runs on every key press.
    nonisolated(unsafe) private(set) static var cached: [Match] = installed()
    static func refresh() { cached = installed() }

    static let openers = Set(words("open launch start run please paki pakibuksan buksan bukas pabukas pakibukas mo nga ng yung ang the my app na po"))

    /// The command without words like "open", e.g. "open brave" -> ["brave"].
    static func name(in command: String) -> [String] { words(command).filter { !openers.contains($0) } }

    /// Apps whose name fits what's typed, best first. No model, so it's instant.
    static func suggest(_ command: String, apps: [Match] = cached, opens: (String) -> Int = Habits.count) -> [Match] {
        var wanted = name(in: command)
        guard wanted.joined().count >= 2 else { return [] }
        if let full = aliases[wanted.joined(separator: " ")] { wanted = words(full) }
        let typed = wanted.joined(separator: " ")
        func rank(_ app: Match) -> Int? {
            let title = words(app.url.deletingPathExtension().lastPathComponent), whole = title.joined(separator: " ")
            if whole == typed || title.joined() == wanted.joined() { return 0 }
            if whole.hasPrefix(typed) { return 1 }
            return wanted.allSatisfy { w in title.contains { $0.hasPrefix(w) } } ? 2 : nil
        }
        return apps.compactMap { a in rank(a).map { (a, $0) } }.sorted { ($0.1, -opens($0.0.path), $0.0.name.count) < ($1.1, -opens($1.0.path), $1.0.name.count) }.map(\.0)
    }

    /// Apps that are a small typo away, e.g. "brvae" -> Brave Browser.
    static func typos(_ command: String, apps: [Match] = cached) -> [Match] {
        let wanted = name(in: command)
        guard !wanted.isEmpty, wanted.count <= 3 else { return [] }
        return apps.compactMap { app -> (Match, Int)? in
            let title = words(app.url.deletingPathExtension().lastPathComponent)
            let gaps = wanted.map { w in title.compactMap { typoDistance(w, $0) }.min() }
            return gaps.contains(nil) ? nil : (app, gaps.reduce(0) { $0 + $1! })
        }.sorted { ($0.1, $0.0.name.count) < ($1.1, $1.0.name.count) }.map(\.0)
    }

    /// nil when no installed app has that name.
    static func find(command: String, target: String, apps: [Match] = cached) -> Outcome? {
        let targetWords = Set(words(target))
        var wanted = words(command).filter { targetWords.contains($0) && !["app", "the", "my", "open", "yung", "ng"].contains($0) }
        guard !wanted.isEmpty else { return nil }
        if let full = aliases[wanted.joined(separator: " ")] { wanted = words(full) }
        let title = { (m: Match) in words(m.url.deletingPathExtension().lastPathComponent) }
        if let exact = apps.first(where: { title($0) == wanted }) { return .open(exact) }
        let partial = apps.filter { a in wanted.allSatisfy { w in title(a).contains { $0.hasPrefix(w) } } }
        if partial.isEmpty { return nil }
        return partial.count == 1 ? .open(partial[0]) : .choose(Array(partial.prefix(3)), note: "Which app?")
    }
}

enum Assistant {
    /// `copied` is called only for commands that need text.
    static func handle(_ command: String, copied: () throws -> Source = Copied.read, progress: Writer.Progress = { _, _ in }) async throws -> Outcome {
        // An app's name needs no model. This also keeps "brave" as good as "open Brave".
        let apps = AppFinder.suggest(command)
        if apps.count == 1 || (apps.count > 1 && isExact(apps[0], command)) { return .open(apps[0]) }
        if !apps.isEmpty { return .choose(Array(apps.prefix(3)), note: "Which app?") }
        let slips = AppFinder.typos(command)
        if !slips.isEmpty, isNothing(FileFinder.find(FileQuery(command: command, target: ""))) {
            return .choose(Array(slips.prefix(3)), note: "Did you mean?")
        }

        // "fix this: i has a pen" carries its own text after the colon.
        if let colon = command.firstIndex(of: ":") {
            let typed = command[command.index(after: colon)...].trimmingCharacters(in: .whitespacesAndNewlines)
            if words(typed).count >= 3 {
                let route = try await Router.route(String(command[..<colon]))
                if [.summarize, .fixGrammar, .changeTone, .todos].contains(route.action) { return try await write(route.action, Source(text: typed, name: nil), progress, command: String(command[..<colon])) }
            }
        }
        let route = try await Router.route(command)
        switch route.action {
        case .openFile:
            return findFile(command, route.target)
        case .openApp:
            if let app = AppFinder.find(command: command, target: route.target) { return app }
            // The model may have mistaken a file for an app, so look, but let the user confirm.
            switch findFile(command, route.target) {
            case .open(let m): return .choose([m], note: "No app by that name. Did you mean this file?")
            case .choose(let ms, _): return .choose(ms, note: "No app by that name. Did you mean a file?")
            default: return .message("No app or file found by that name.")
            }
        case .changeTone where Set(words(command)).isSubset(of: ["change", "the", "tone", "of", "this", "rewrite", "rephrase", "it", "please", "my", "text"]):
            return .pickTone   // no tone named yet
        case .summarize, .fixGrammar, .changeTone, .todos: return try await write(route.action, try copied(), progress, command: command)
        case .unsupported:
            // Just a name, like "terraform notes". Offer files, but let the user confirm.
            if words(command).count <= 3 {
                switch findFile(command, "") {
                case .open(let m): return .choose([m], note: "Did you mean this file?")
                case .choose(let ms, let note): return .choose(ms, note: note)
                default: break
                }
            }
            return .message("I can open files and apps, fix grammar, change tone, summarize and list to-dos.")
        }
    }

    private static func isExact(_ app: Match, _ command: String) -> Bool {
        let title = words(app.url.deletingPathExtension().lastPathComponent), typed = AppFinder.name(in: command)
        return title.joined() == typed.joined() || AppFinder.aliases[typed.joined(separator: " ")] == title.joined(separator: " ")
    }
    private static func isNothing(_ o: Outcome) -> Bool { if case .message = o { return true }; return false }

    /// Finds a file, or suggests close spellings.
    private static func findFile(_ command: String, _ target: String) -> Outcome {
        let q = FileQuery(command: command, target: target), found = FileFinder.find(q)
        guard isNothing(found) else { return found }
        let close = FileFinder.typos(q)
        return close.isEmpty ? found : .choose(Array(close.prefix(3)), note: "Did you mean?")
    }

    static func write(_ action: Action, _ source: Source, _ progress: Writer.Progress, command: String = "") async throws -> Outcome {
        let text = source.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words(text).isEmpty else { return .message("Highlight or copy some text first, then ask again.") }
        let of = source.name.map { " of \($0)" } ?? ""
        if action == .summarize { return .text(Written(title: "Summary\(of)", body: try await Writer.summarize(text, progress: progress))) }
        if action == .todos {
            let list = try await Writer.todos(text, progress: progress)
            if list.isEmpty { return .message("I found no to-dos in that.") }
            return .text(Written(title: "\(list.count) \(list.count == 1 ? "to-do" : "to-dos")\(of)", body: list.joined(separator: "\n")))
        }
        if action == .changeTone {
            let new = try await Writer.changeTone(text, rule: Writer.toneRule(command), progress: progress)
            let same = words(new) == words(text), number = !Writer.missingNumbers(from: text, in: new).isEmpty || !Writer.missingNumbers(from: new, in: text).isEmpty
            let title = same ? "It came back the same. The model had no better wording."
                : number ? "A number may have changed. Check it first."
                : Writer.lostTagalog(from: text, to: new) ? "Some Tagalog may have been translated. Check it first."
                : Writer.tone(in: command)?.done ?? "Rewritten"
            return .text(Written(title: title, body: new, canReplace: source.highlighted && !same && !number && !Writer.lostTagalog(from: text, to: new)))
        }
        let fixed = try await Writer.fixGrammar(text, progress: progress)
        let (ranges, count) = Writer.changes(from: text, to: fixed)
        let risky = Writer.lostTagalog(from: text, to: fixed) || Writer.changedALot(from: text, to: fixed)
        let title = count == 0 ? "I found nothing to fix"
            : Writer.lostTagalog(from: text, to: fixed) ? "Some Tagalog may have been translated. Check it first."
            : Writer.changedALot(from: text, to: fixed) ? "This changed a lot. Check it first."
            : "\(count) \(count == 1 ? "word" : "words") changed"
        return .text(Written(title: title, body: fixed, changed: ranges, canReplace: source.highlighted && count > 0 && !risky))
    }
}
