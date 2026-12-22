import Foundation

func words(_ text: String) -> [String] {
    text.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
}

/// What to look for, worked out by plain code from the user's own words.
struct FileQuery {
    var keywords: [String] = []
    var kinds: [String] = []        // kind words the user typed, e.g. "deck"
    var dates: DateInterval?
    var downloaded = false
    var latest = false
    var wantsFolder = false

    static let kindExtensions: [String: Set<String>] = {
        let deck: Set = ["pptx", "ppt", "key", "odp", "gslides"]
        let sheet: Set = ["xlsx", "xls", "csv", "numbers", "tsv", "gsheet"]
        let doc: Set = ["docx", "doc", "pages", "rtf", "txt", "md", "gdoc", "pdf"]
        let image: Set = ["png", "jpg", "jpeg", "heic", "gif", "webp"]
        return ["deck": deck, "slides": deck, "ppt": deck, "pptx": deck, "powerpoint": deck, "presentation": deck,
                "sheet": sheet, "spreadsheet": sheet, "excel": sheet, "xlsx": sheet, "csv": ["csv"],
                "doc": doc, "docx": ["docx"], "document": doc, "word": ["docx", "doc"], "pdf": ["pdf"],
                "image": image, "picture": image, "photo": image, "screenshot": image,
                "video": ["mov", "mp4", "m4v"]]
    }()

    static let stopwords = Set(words("""
    a an the my mine me i we our this that it is of for from in on at to with and or by was were please can you could
    open show find get pull up bring launch start see view look where s wheres locate search give edited edit made
    modified created worked saved used opened file files folder last week month
    ang ng mga sa ko mo yung iyong si ni na nga naman po ba yun iyon ito to nito nung noong ung lang din rin natin namin akin
    buksan bukas pabukas paki pakibukas hanapin hanap pahanap nasaan nasan asan patingin tingnan tignan ginawa inedit in edit ginamit
    download downloaded dinownload nadownload latest newest recent most pinakabago pinakabagong bago
    """))

    init(command: String, target: String, now: Date = Date()) {
        // Only trust target words the user really typed, so the model can't invent a file name.
        let typed = words(command)
        var (range, rest) = DateWords.extract(from: typed, now: now)
        dates = range
        downloaded = typed.contains { ["downloaded", "dinownload", "nadownload"].contains($0) }
        latest = typed.contains { ["latest", "newest", "recent", "pinakabago", "pinakabagong"].contains($0) }
        wantsFolder = typed.contains("folder")
        let targetWords = Set(words(target))
        let useful = { (w: String) in !Self.stopwords.contains(w) && (w.count > 1 || Int(w) != nil) }
        let grounded = rest.filter { targetWords.contains($0) && useful($0) }
        rest = grounded.isEmpty ? rest.filter(useful) : grounded
        for w in rest {
            let singular = w.hasSuffix("s") ? String(w.dropLast()) : w
            if let kind = [w, singular].first(where: { Self.kindExtensions[$0] != nil }) { kinds.append(kind) }
            else if !keywords.contains(w) { keywords.append(w) }
        }
    }

    var isEmpty: Bool { keywords.isEmpty && kinds.isEmpty && dates == nil && !latest }
}

enum DateWords {
    static let weekdays: [String: Int] = [
        "sunday": 1, "monday": 2, "tuesday": 3, "wednesday": 4, "thursday": 5, "friday": 6, "saturday": 7,
        "lunes": 2, "martes": 3, "miyerkules": 4, "huwebes": 5, "biyernes": 6, "sabado": 7,
    ]

    /// Returns the date range the words describe, and the words left over.
    static func extract(from input: [String], now: Date, calendar cal: Calendar = .current) -> (DateInterval?, [String]) {
        func period(_ unit: Calendar.Component, _ offset: Int) -> DateInterval? {
            let step: Calendar.Component = unit == .weekOfYear ? .day : unit
            let amount = unit == .weekOfYear ? offset * 7 : offset
            return cal.date(byAdding: step, value: amount, to: now).flatMap { cal.dateInterval(of: unit, for: $0) }
        }
        // Longest phrases first: "linggo" alone is Sunday, "isang linggo" is a week.
        let phrases: [([String], () -> DateInterval?)] = [
            (["last", "week"], { period(.weekOfYear, -1) }), (["nakaraang", "linggo"], { period(.weekOfYear, -1) }),
            (["isang", "linggo"], { period(.weekOfYear, -1) }), (["this", "week"], { period(.weekOfYear, 0) }),
            (["ngayong", "linggo"], { period(.weekOfYear, 0) }),
            (["last", "month"], { period(.month, -1) }), (["nakaraang", "buwan"], { period(.month, -1) }),
            (["isang", "buwan"], { period(.month, -1) }), (["this", "month"], { period(.month, 0) }),
            (["this", "morning"], { period(.day, 0) }),
            (["nung", "linggo"], { weekday(1) }), (["noong", "linggo"], { weekday(1) }),
            (["today"], { period(.day, 0) }), (["kanina"], { period(.day, 0) }), (["kaninang"], { period(.day, 0) }),
            (["ngayon"], { period(.day, 0) }), (["yesterday"], { period(.day, -1) }), (["kahapon"], { period(.day, -1) }),
        ]
        func weekday(_ target: Int) -> DateInterval? {
            let back = (cal.component(.weekday, from: now) - target + 7) % 7
            return period(.day, back == 0 ? -7 : -back)
        }
        for (phrase, range) in phrases where input.count >= phrase.count {
            for i in 0...(input.count - phrase.count) where Array(input[i..<i + phrase.count]) == phrase {
                return (range(), Array(input[..<i] + input[(i + phrase.count)...]))
            }
        }
        if let i = input.firstIndex(where: { weekdays[$0] != nil }) {
            var rest = input
            let day = rest.remove(at: i)
            return (weekday(weekdays[day]!), rest)
        }
        return (nil, input)
    }
}
