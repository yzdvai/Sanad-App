// Dates and small numbers as people write them, so "24 June 2018", "٢٤ حزيران" and "10/10/1439" can be compared.
import Foundation

/// A date, as far as a text gives it: the year, the month and the day are each there or not.
struct Day: Hashable {
    var y: Int?, m: Int?, d: Int?, hijri = false
    /// A full date as 2026-12-29.
    var full: String? { if let y, let m, let d, !hijri { String(format: "%04d-%02d-%02d", y, m, d) } else { nil } }
    private var parts: [Int?] { [y, m, d] }
    var known: Int { parts.compactMap { $0 }.count }
    /// "June 2018" and "24 June 2018" can be the same day. "24 June" and "2018" say nothing about each other.
    func fits(_ o: Day) -> Bool {
        guard hijri == o.hijri else { return false }
        let both = zip(parts, o.parts).compactMap { a, b in a.flatMap { a in b.map { (a, $0) } } }
        return !both.isEmpty && both.allSatisfy { $0.0 == $0.1 }
    }

    /// The months of both calendars, as they are written without small marks.
    private static let months: [[String]] = [
        ["january", "jan", "يناير", "كانون الثاني"], ["february", "feb", "فبراير", "شباط"], ["march", "mar", "مارس", "اذار"],
        ["april", "apr", "ابريل", "نيسان"], ["may", "مايو", "ايار"], ["june", "jun", "يونيو", "حزيران"], ["july", "jul", "يوليو", "تموز"],
        ["august", "aug", "اغسطس", "اب"], ["september", "sept", "sep", "سبتمبر", "ايلول"], ["october", "oct", "اكتوبر", "تشرين الاول"],
        ["november", "nov", "نوفمبر", "تشرين الثاني"], ["december", "dec", "ديسمبر", "كانون الاول"]
    ]
    private static let moons: [[String]] = [
        ["محرم", "المحرم", "muharram"], ["صفر", "safar"], ["ربيع الاول", "rabi al-awwal", "rabi' al-awwal", "rabi i"],
        ["ربيع الاخر", "ربيع الثاني", "rabi al-thani", "rabi' al-thani", "rabi al-akhir", "rabi ii"],
        ["جمادي الاولي", "جمادي الاول", "jumada al-awwal", "jumada al-ula", "jumada i"],
        ["جمادي الاخره", "جمادي الثانيه", "جمادي الثاني", "jumada al-thani", "jumada al-akhirah", "jumada ii"], ["رجب", "rajab"],
        ["شعبان", "shaban", "sha'ban"], ["رمضان", "ramadan", "ramadhan"], ["شوال", "shawwal"],
        ["ذو القعده", "ذي القعده", "dhu al-qadah", "dhu al-qi'dah", "dhul qadah"], ["ذو الحجه", "ذي الحجه", "dhu al-hijjah", "dhul hijjah", "dhul-hijjah"]
    ]
    private static let found: [String: (Int, Bool)] = Dictionary(
        months.enumerated().flatMap { i, names in names.map { ($0, (i + 1, false)) } }
            + moons.enumerated().flatMap { i, names in names.map { ($0, (i + 1, true)) } }, uniquingKeysWith: { a, _ in a })
    private static let name = "(" + found.keys.sorted { $0.count > $1.count }.map(NSRegularExpression.escapedPattern).joined(separator: "|") + ")"
    private static func find(_ pattern: String) -> NSRegularExpression { try! NSRegularExpression(pattern: pattern) }
    /// The second name of a month, as in "24 حزيران/يونيو".
    private static let twin = "(?:\\s*[/(\\[-]?\\s*\(name)\\b\\s*[)\\]]?)?", of = "(?:من |شهر |عام |العام |سنه |لعام |لسنه |of |in )*"
    private static let forms: [(NSRegularExpression, y: Int, m: Int, d: Int)] = [
        (find("(?<![0-9])([0-9]{4})[-/.]([0-9]{1,2})[-/.]([0-9]{1,2})(?![0-9])"), 1, 2, 3),
        (find("(?<![0-9])([0-9]{1,2})[-/.]([0-9]{1,2})[-/.]([0-9]{4})(?![0-9])"), 3, 2, 1),
        (find("(?<![0-9.])([0-9]{1,2})(?:st|nd|rd|th)?[ ,-]*\(of)\\b\(name)\\b\(twin)(?:[ .,،-]*\(of)([0-9]{4})(?![0-9]))?"), 4, 2, 1),
        (find("\\b\(name)\\b\\.?\(twin) ([0-9]{1,2})(?:st|nd|rd|th)?(?![0-9:.]?[0-9]|%)(?:[ ,،]*\(of)([0-9]{4})(?![0-9]))?"), 4, 1, 3),
        (find("\\b\(name)\\b\\.?\(twin)[ ,،/]*\(of)([0-9]{4})(?![0-9])"), 3, 1, 0),
        (find("(?<![0-9][.,/]|[0-9])(1[2-9][0-9]{2}|20[0-9]{2})(?![0-9]|[.,/][0-9]| ?[%$])"), 1, 0, 0)
    ]
    private static let marks = find("[\\x{064B}-\\x{0652}\\x{0670}\\x{0640}]"), alef = find("[أإآٱ]")
    private static let units: [(String, Int)] = [
        ("الاول|اول|الحادي", 1), ("الثاني", 2), ("الثالث", 3), ("الرابع", 4), ("الخامس", 5), ("السادس", 6), ("السابع", 7), ("الثامن", 8),
        ("التاسع", 9), ("العاشر", 10), ("العشر(?:ون|ين)", 20), ("الثلاث(?:ون|ين)", 30)
    ]
    private static let spelled = find(
        "(?<!\\p{L})(" + units.map(\.0).joined(separator: "|") + ")(?: (عشر)(?!\\p{L}))?(?: و(العشر(?:ون|ين)|الثلاث(?:ون|ين)))? (?=\(of)\(name)(?!\\p{L}))")
    private static func tidy(_ text: String) -> String {
        var t = Flow.west(text).lowercased()
        func swap(_ f: NSRegularExpression, _ with: String) { t = f.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: with) }
        swap(marks, ""); swap(alef, "ا")
        t = t.replacingOccurrences(of: "ى", with: "ي").replacingOccurrences(of: "ة", with: "ه")
        // "السادس والعشرين من سبتمبر" is 26 September.
        let all = t as NSString
        for m in spelled.matches(in: t, range: NSRange(location: 0, length: all.length)).reversed() {
            func part(_ i: Int) -> String? { m.range(at: i).location == NSNotFound ? nil : all.substring(with: m.range(at: i)) }
            func worth(_ s: String) -> Int { units.first { s.range(of: "^(\($0.0))$", options: .regularExpression) != nil }?.1 ?? 0 }
            let n = worth(part(1) ?? "") + (part(2) != nil ? 10 : 0) + (part(3).map(worth) ?? 0)
            if (1...31).contains(n) { t = (t as NSString).replacingCharacters(in: m.range, with: "\(n) ") }
        }
        return t
    }
    /// Every date in a text, and the text without them.
    static func read(_ text: String) -> (days: [Day], rest: String) {
        var rest = tidy(text), out: [(at: Int, day: Day)] = []
        for form in forms {
            let all = rest as NSString
            for m in form.0.matches(in: rest, range: NSRange(location: 0, length: all.length)).reversed() {
                func part(_ i: Int) -> String? { i == 0 || m.range(at: i).location == NSNotFound ? nil : all.substring(with: m.range(at: i)) }
                // The group of the second name moves the ones after it.
                let word = part(form.m), known = word.flatMap { found[$0] }
                var day = Day(y: part(form.y).flatMap { Int($0) }, m: known?.0 ?? word.flatMap { Int($0) }, d: part(form.d).flatMap { Int($0) })
                day.hijri = known?.1 ?? (day.y.map { (1300..<1500).contains($0) } ?? false)
                // American order: 12/25/2024.
                if known == nil, let a = day.m, let b = day.d, a > 12, b <= 12 { day.m = b; day.d = a }
                guard (1...12).contains(day.m ?? 1), (1...31).contains(day.d ?? 1) else { continue }
                out.append((m.range.location, western(day)))
                rest = (rest as NSString).replacingCharacters(in: m.range, with: String(repeating: " ", count: m.range.length))
            }
        }
        return (out.sorted { $0.at < $1.at }.map(\.day), rest)
    }
    private static let moon = Calendar(identifier: .islamicUmmAlQura), sun = Calendar(identifier: .gregorian)
    /// A full Hijri date as the day that the world calls it.
    private static func western(_ day: Day) -> Day {
        guard day.hijri, let y = day.y, let m = day.m, let d = day.d, let date = moon.date(from: DateComponents(year: y, month: m, day: d, hour: 12))
        else { return day }
        let c = sun.dateComponents([.year, .month, .day], from: date); return Day(y: c.year, m: c.month, d: c.day)
    }
}

extension Flow {
    /// "On Sunday" and "today" in a page of 1 December 2024 are days that have a date. Nil when the words have none, or the page has no date.
    static func day(_ said: String, on date: String, ahead: Bool) -> String? {
        guard let page = Web.days.date(from: date), Day.read(said).days.isEmpty else { return nil }
        func has(_ words: String) -> Bool { said.range(of: words, options: [.regularExpression, .caseInsensitive]) != nil }
        if has("\\btoday\\b|^(هذا )?اليوم(?! ?(الوطني|العالمي))([ ،,.]|$)") { return date }
        if has("\\byesterday\\b|(^| )[أا]مس( |$)") { return Web.days.string(from: page.addingTimeInterval(-86400)) }
        if has("\\btomorrow\\b|(^| )غد[ًا]*( |$)") { return Web.days.string(from: page.addingTimeInterval(86400)) }
        let names = ["sunday|الأحد|الاحد", "monday|الاثنين|الإثنين", "tuesday|الثلاثاء", "wednesday|الأربعاء|الاربعاء", "thursday|الخميس", "friday|الجمعة", "saturday|السبت"]
        guard let wanted = names.firstIndex(where: has) else { return nil }
        // News of Sunday is about the last one. A plan for Sunday is about the next one.
        let now = Calendar(identifier: .gregorian).component(.weekday, from: page) - 1
        let move = ahead ? (wanted - now + 7) % 7 : -((now - wanted + 7) % 7)
        return Web.days.string(from: page.addingTimeInterval(Double(move) * 86400))
    }
    /// The full dates in a text, as 2026-12-29.
    static func dates(_ text: String) -> [String] { Day.read(text).days.compactMap(\.full) }
    private static let counts: [String: String] = Dictionary(
        [
            "two اثنان اثنين اثنتان اثنتين", "three ثلاث ثلاثه", "four اربع اربعه", "five خمس خمسه", "six ست سته", "seven سبع سبعه",
            "eight ثمان ثمانيه ثماني", "nine تسع تسعه", "ten عشر عشره"
        ].enumerated().flatMap { i, all in all.split(separator: " ").map { (String($0), String(i + 2)) } }, uniquingKeysWith: { a, _ in a })
    /// Whether a sentence gives this short answer: its date, or else its numbers.
    static func says(_ answer: String, in text: String) -> Bool {
        let a = Day.read(answer), b = Day.read(text)
        if numbers(a.rest).isEmpty { return a.days.contains { one in b.days.contains(where: one.fits) } }
        return numbers(a.rest).isSubset(of: numbers(text))
    }
    /// Two short answers are the same when their dates and numbers are, or else when one holds the words of the other.
    static func agree(_ a: String, _ b: String) -> Bool {
        func split(_ t: String) -> (days: [Day], words: Set<String>, numbers: Set<String>) {
            let (days, rest) = Day.read(t)
            let all = rest.components(separatedBy: CharacterSet.letters.inverted).filter { counts[$0] != nil }.reduce(rest) {
                $0.replacingOccurrences(of: $1, with: counts[$1]!)
            }
            // 01 and 1 are one number.
            return (days, Set(Match.words(all).map { Int($0).map(String.init) ?? $0 }), numbers(all))
        }
        let x = split(a), y = split(b)
        if x.numbers.isEmpty, y.numbers.isEmpty, !x.days.isEmpty || !y.days.isEmpty {
            return x.days.contains { one in y.days.contains(where: one.fits) }
        }
        if !x.numbers.isEmpty || !y.numbers.isEmpty {
            // "15%" and "15% since 2020", but not "15%" and "5%, then 15%".
            return x.numbers == y.numbers && (a.mostlyArabic != b.mostlyArabic || max(Match.share(x.words, y.words), Match.share(y.words, x.words)) >= 0.4)
        }
        if x.words.isEmpty || y.words.isEmpty { return a.plain == b.plain }
        return max(Match.share(x.words, y.words), Match.share(y.words, x.words)) >= 0.6
    }
}
