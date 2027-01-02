// Checks the answer with plain code, not AI: numbers, names, dates, and yes or no.
import Foundation

extension Flow {
    nonisolated static func west(_ text: String) -> String {
        String(
            text.map { c -> Character in
                if let v = c.unicodeScalars.first?.value, (0x660...0x669).contains(v) { return Character(String(v - 0x660)) }; return c
            })
    }
    /// Numbers as they are compared: 1,200 and ١٢٠٠ are the same.
    nonisolated static func numbers(_ text: String) -> Set<String> {
        let west = Self.west(text).replacingOccurrences(of: "(?<=[0-9])[,٬](?=[0-9]{3})", with: "", options: .regularExpression)
        let find = try! NSRegularExpression(pattern: "[0-9]+(?:[.٫][0-9]+)?"), all = west as NSString
        return Set(
            find.matches(in: west, range: NSRange(location: 0, length: all.length)).map {
                all.substring(with: $0.range).replacingOccurrences(of: "٫", with: ".")
            })
    }
    func holds(_ text: String, _ p: Page, line: Bool = false) -> [String] {
        // The right day with the wrong year is a mistake too.
        if line {
            // A date alone on its line, from a menu or a calendar, belongs to nothing.
            var real = Set<String>(), alone = Set<String>()
            for one in "\(p.title)\n\(told(p))".components(separatedBy: "\n") {
                if Match.words(one).filter({ Int($0) == nil }).count >= 4 {
                    real.formUnion(Self.dates(one))
                } else {
                    alone.formUnion(Self.dates(one))
                }
            }
            if let bad = Self.dates(text).first(where: { d in
                !real.contains(d) && (alone.contains(d) || real.contains { $0.suffix(5) == d.suffix(5) })
            }) {
                return [bad]
            }
        }
        let there = Self.numbers("\(p.title) \(told(p)) \(p.date) \(question) \(line ? "" : Web.days.string(from: Date()))").reduce(
            into: Set<String>()
        ) {
            $0.insert($1); if let n = Int($1) { $0.insert(String(n)) }
        }
        return Self.numbers(text).filter { n in !there.contains(n) && !there.contains(String(Int(n) ?? -1)) && (Int(n) ?? 99) > 10 }
            .sorted()
    }
    /// The names in an English line: OpenAI, GPT-6, Riyadh. Not the first word of a sentence, unless it can only be a name.
    static func names(_ text: String) -> Set<String> {
        let find = try! NSRegularExpression(pattern: "(^|[.!?:] +)?\\b([A-Z][A-Za-z0-9]*(?:[-.][A-Za-z0-9]+)*)"), all = text as NSString
        let plain: Set<String> = [
            "the", "a", "an", "in", "on", "it", "this", "that", "he", "she", "they", "january", "february", "march", "april", "may", "june",
            "july", "august", "september", "october", "november", "december", "sunday", "monday", "tuesday", "wednesday", "thursday",
            "friday", "saturday", "ai", "saudi", "arabia", "kingdom", "us", "uk", "uae"
        ]
        return Set(
            find.matches(in: text, range: NSRange(location: 0, length: all.length)).compactMap { m in
                let word = all.substring(with: m.range(at: 2)), first = m.range(at: 1).location != NSNotFound
                return first && word.dropFirst().allSatisfy(\.isLowercase) || plain.contains(word.lowercased()) ? nil : word.lowercased()
            })
    }
    /// A line and its source share their names. Two languages write names in two ways, so those are not compared.
    func named(_ text: String, _ p: Page) -> Bool {
        let all = Self.names(text); if all.isEmpty || p.text.mostlyArabic != text.mostlyArabic { return true }
        let there = "\(p.title) \(p.text) \(question)".lowercased()
        return all.filter { !there.contains($0) }.count * 2 <= all.count
    }
    /// Most words of a line are on its page. Two languages can't be compared.
    func close(_ text: String, _ p: Page) -> Bool {
        p.text.mostlyArabic != text.mostlyArabic
            || Match.missing(text, in: "\(p.title) \(told(p)) \(question)").count * 2 <= Match.words(text).count
    }
    /// Whether two lines say the same thing.
    func same(_ a: String, _ b: String) -> Bool {
        let x = Match.words(a), y = Match.words(b)
        return max(Match.share(x, y), Match.share(y, x)) > 0.55 && Self.numbers(a).isSubset(of: Self.numbers(b))
    }
    /// Each number and name must be in the source of its line. A line that names the wrong source gets the right one; a line with a made-up number goes. If nothing is left, it says why.
    func sound(_ points: [Fact], _ use: [Page]) -> ([Fact], String) {
        var kept: [Fact] = [], lost: [String] = []
        for var p in points {
            guard let page = use.first(where: { $0.n == p.n }) else { continue }
            // A line that was cut off can end in half a number.
            if p.text.count >= 250, let last = p.text.last, !".!?؟»\"”)".contains(last), let space = p.text.lastIndex(of: " ") {
                p.text = String(p.text[..<space])
            }
            let bad = holds(p.text, page, line: true)
            var one = p
            if !bad.isEmpty || !named(p.text, page) || !close(p.text, page) {
                guard
                    let other = use.first(where: {
                        holds(p.text, $0, line: true).isEmpty && named(p.text, $0) && close(p.text, $0)
                            && Match.share(Match.words(p.text), Match.words($0.title + " " + $0.text)) > 0.3
                    })
                else { lost += bad; continue }
                one.n = other.n
            }
            if !kept.contains(where: { same(one.text, $0.text) }) {
                one.text = dated(one); one.text = noYear(one.text, use); kept.append(one)
            }
        }
        // Lines in the reader's language, when there are any. The one that says "biggest" stays in any language.
        func most(_ f: Fact) -> Bool { f.text.range(of: Self.most, options: [.regularExpression, .caseInsensitive]) != nil }
        let own = kept.filter { $0.text.mostlyArabic == arabic }
        if !own.isEmpty, !asks(Self.most) || own.contains(where: most) || !kept.contains(where: most) { kept = own }
        return (
            kept,
            lost.isEmpty
                ? "it named the wrong source for its facts."
                : "these numbers are not in the source you named: \(lost.joined(separator: ", "))."
        )
    }
    static let relative =
        "\\b(today|tomorrow|tonight|yesterday)\\b|(^| )(اليوم|غدا|غدًا|غداً|الليلة|أمس|امس)( |[،,.:؛]|$)"
    /// Words that mean nothing without the day they were written: "on Sunday", "last month".
    static let loose = relative
        + "|\\b(this|last|next) (week|month|year|january|february|march|april|may|june|july|august|september|october|november|december)\\b|\\b(sun|mon|tues|wednes|thurs|fri|satur)day\\b|هذا (الشهر|الأسبوع|العام)|(الأسبوع|الشهر|العام|يناير|فبراير|مارس|أبريل|مايو|يونيو|يوليو|أغسطس|سبتمبر|أكتوبر|نوفمبر|ديسمبر) (الماضي|المقبل|القادم)|يوم (الأحد|الاثنين|الإثنين|الثلاثاء|الأربعاء|الخميس|الجمعة|السبت)"
    /// "Exams are postponed today", from a page of 2022: the line gets the date of its page.
    func dated(_ f: Fact) -> String {
        let p = pages[f.n - 1]
        guard file == nil, recent == nil, Self.dates(f.text).isEmpty, let day = Web.days.date(from: p.date),
            Date().timeIntervalSince(day) > 3 * 86400
        else { return f.text }
        func has(_ words: String) -> Bool { f.text.range(of: words, options: [.regularExpression, .caseInsensitive]) != nil }
        // "On Sunday, 21 May", from a page of 1 June 2023: only the year is missing. "Every year on 11 March" needs none.
        if let told = Day.read(f.text).days.first(where: { $0.m != nil && $0.d != nil }) {
            guard told.y == nil, !has("\\b(every|each) year|annual|yearly|كل (عام|سنة)|سنوي"), !told.hijri, let year = Int(p.date.prefix(4)), String(format: "%02d-%02d", told.m!, told.d!) <= p.date.suffix(5) else { return f.text }
            return Self.withYear(f.text, year)
        }
        guard has(Self.loose), !has("اليوم الوطني|\\b[a-z]+ today magazine") else { return f.text }
        let date = (f.text.mostlyArabic ? Self.arabicDay : Self.day).string(from: day), end = f.text.hasSuffix(".") ? "." : ""
        return (end.isEmpty ? f.text : String(f.text.dropLast())) + " (\(date))" + end
    }
    /// "15 December" in a source, "15 December 2025" in the answer: the model added the year, so it goes.
    func noYear(_ text: String, _ use: [Page]) -> String {
        let
            find = try! NSRegularExpression(
                pattern: "([0-9٠-٩]{1,2} \\p{L}{3,9}|\\p{L}{3,9} [0-9٠-٩]{1,2}(?:st|nd|rd|th)?)[,،]? 20[0-9]{2}"), all = text as NSString
        var out = text
        for m in find.matches(in: text, range: NSRange(location: 0, length: all.length)).reversed() {
            guard let day = Self.dates(all.substring(with: m.range)).first, day != Web.days.string(from: Date()) else { continue }
            let there = use.map { "\($0.title)\n\(told($0))" }
            // The full date is somewhere, or a page of that year names the day.
            guard !there.contains(where: { Self.dates($0).contains(day) }), !use.contains(where: { $0.date == day }),
                case let named = zip(use, there).filter({ Self.monthDays($0.1).contains(String(day.dropFirst(5))) }), !named.isEmpty,
                !named.contains(where: { $0.0.date.hasPrefix(day.prefix(4)) }), let range = Range(m.range, in: out)
            else { continue }
            out.replaceSubrange(range, with: all.substring(with: m.range(at: 1)))
        }
        return out
    }
    /// "Who was the first?" needs no date, and one that only a single site gives can be wrong: it leaves the headline. And "on 24 June" gets the year that the sites give.
    static func noDay(_ head: String, _ most: Camp) -> String {
        let told = most.notes.flatMap { Day.read($0.answer).days }, days = Day.read(head).days
        if told.isEmpty {
            let end = ",? (on|in|since) ([a-z]+ [0-9]{1,2},? [0-9]{4}|[0-9]{1,2} [a-z]+ [0-9]{4})$|،? (في|بتاريخ|يوم) [0-9٠-٩]{1,2} \\p{L}+ [0-9٠-٩]{4}م?$"
            guard let day = days.last, most.notes.filter({ Day.read($0.text).days.contains(day) }).count < 2 else { return head }
            return head.replacingOccurrences(of: end, with: "", options: [.regularExpression, .caseInsensitive])
        }
        let years = Set(told.filter { one in days.contains { $0.y == nil && $0.d != nil && $0.m == one.m && $0.d == one.d } }.compactMap(\.y))
        guard days.count == 1, years.count == 1, let year = years.first, told.allSatisfy({ $0.y == nil || $0.y == year }) else { return head }
        return withYear(head, year)
    }
    /// "24 June" becomes "24 June 2018", when it is the only date there.
    static func withYear(_ text: String, _ year: Int) -> String {
        let find = "([0-9٠-٩]{1,2}(?:st|nd|rd|th)?(?: of| من)? \\p{L}{3,9}|\\b[A-Z][a-z]{2,8} [0-9]{1,2}(?:st|nd|rd|th)?)(?=[ ,،.]|$)"
        // Not "40 people" or "Line 5": only the words that are a date.
        let all = text as NSString, found = try! NSRegularExpression(pattern: find).matches(in: text, range: NSRange(location: 0, length: all.length))
            .filter { Day.read(all.substring(with: $0.range)).days.contains { $0.m != nil && $0.d != nil } }
        guard found.count == 1 else { return text }
        let date = all.substring(with: found[0].range)
        return all.replacingCharacters(in: found[0].range, with: "\(date)\(date.first?.isLetter == true ? "," : "") \(year)")
    }
    /// Days without a year, like "2 March" and "٢ مارس": 3-2.
    static func monthDays(_ text: String) -> Set<String> {
        let year = " \(thisYear)"
        let t = text.replacingOccurrences(of: "([0-9٠-٩]) ?(st|nd|rd|th)\\b", with: "$1", options: [.regularExpression, .caseInsensitive])
        let all = t as NSString
        // Each day gets a year, so one reader of dates is enough.
        return Set(
            ["[0-9٠-٩]{1,2} \\p{L}{3,9}", "\\p{L}{3,9} [0-9٠-٩]{1,2}(?![0-9٠-٩])"].flatMap { pattern in
                try! NSRegularExpression(pattern: pattern).matches(in: t, range: NSRange(location: 0, length: all.length)).flatMap {
                    dates(all.substring(with: $0.range) + year)
                }
            }.map { String($0.dropFirst(5)) })
    }
    static let already = "\\b(already|now|yet|done|finished|completed?|open)\\b|(^| )(الآن|الان|الحين|خلص|انتهى|اكتمل|جاهز|مفتوح)( |[؟?]|$)"
    static let later =
        "\\b(will|going to|expected to|set to|due to|scheduled to|planned to)\\b|(^| )(سوف|راح|من المتوقع|من المقرر|س[يت](صبح|كون|فتتح|فتح|كتمل|نتهي))"
    /// The summary and the headline may only use numbers and dates that are in the sources. What is wrong is returned.
    func check(_ d: inout Draft, _ use: [Page], _ most: Camp? = nil) -> String? {
        if file == nil { d.head = noYear(d.head, use); d.summary = noYear(d.summary, use) }
        if file == nil, !claim, !sided, let most { d.head = Self.noDay(d.head, most) }
        // "Is it the tallest?" is not a yes when it only will be.
        if file == nil, d.tone == .yes, yes || claim, asks(Self.most) || asks(Self.already), !asks(Self.later),
            d.head.range(of: Self.later, options: [.regularExpression, .caseInsensitive]) != nil
        {
            d.tone = .no; d.head = (arabic ? "ليس بعد. " : "Not yet. ") + Self.bare(d.head)
        }
        // "Exams postponed today" from years ago: the headline says when.
        if file == nil, recent == nil,
            let first = d.points.first(where: { $0.text.range(of: Self.relative, options: [.regularExpression, .caseInsensitive]) != nil }),
            d.head.range(of: Self.relative, options: [.regularExpression, .caseInsensitive]) != nil, !d.head.contains("الوطني"),
            Self.dates(d.head).isEmpty, let day = Web.days.date(from: pages[first.n - 1].date), Date().timeIntervalSince(day) > 3 * 86400
        {
            let names = "(الأحد|الاثنين|الإثنين|الثلاثاء|الأربعاء|الخميس|الجمعة|السبت)"
            d.head = d.head.replacingOccurrences(
                of: "( ?المجدولة)? (اليوم|غدًا|غداً|غدا|أمس|الليلة)( \(names))?|,? \\b(today|tomorrow|tonight|yesterday)\\b", with: "",
                options: [.regularExpression, .caseInsensitive])
            d.head += " (\((arabic ? Self.arabicDay : Self.day).string(from: day)))"
        }
        // Yes or no about today needs a source from today. Without one, code writes the headline.
        var sure = false
        if file == nil, recent == 3, yes, happened || d.tone == .yes,
            !d.points.contains(where: { p in use.first { $0.n == p.n }?.date == Web.days.string(from: Date()) })
        {
            sure = d.tone == .yes || Self.bare(d.summary) != d.summary
            d.tone = .mixed; d.head = arabic ? "لا يوجد خبر عن ذلك اليوم" : "No report of it today"
        }
        // "The price today" from a page of last week must say so.
        else if file == nil, recent == 3, !yes, !claim, let day = d.points.compactMap({ p in use.first { $0.n == p.n }?.date }).max(),
            day < Web.days.string(from: Date()), let date = Web.days.date(from: day), Self.dates(d.head).isEmpty
        {
            d.head += arabic ? " (بتاريخ \(Self.arabicDay.string(from: date)))" : " (\(Self.day.string(from: date)))"
        }
        if file == nil, !claim {
            // The facts are about another company: its name must not be swapped for the one in the question.
            let told = d.points.map { "\($0.text) \(pages[$0.n - 1].title)" }.joined(separator: " ").lowercased(),
                asked = Self.names(question)
            if let name = Self.names(d.head).first(where: { asked.contains($0) && !told.contains($0) && !told.mostlyArabic }) {
                return "no source says this about \(name). Say in short_answer that the sources don't say it, and set found to false."
            }
        }
        // "Opened on 2 March?" The day in the question proves nothing: the answer may name it only when a source does.
        if file == nil, case let asked = Self.monthDays(question), !asked.isEmpty {
            let told = Self.monthDays(use.map { "\($0.title)\n\($0.text)" }.joined(separator: "\n")),
                bad = Self.monthDays(d.head).intersection(asked).subtracting(told)
            if !bad.isEmpty, d.tone != .no {
                return
                    "no source names the day in the question. Don't repeat that day: say on which date it really happened, if the sources say it."
            }
        }
        let made = Self.numbers(d.summary + " " + d.head).filter { n in use.allSatisfy { holds(n, $0) == [n] } }
        let told = Set(d.points.flatMap { Self.dates($0.text) } + use.map(\.date)),
            extra = Self.dates(d.summary).filter { day in !told.contains(day) && !use.contains { holds(d.summary, $0, line: true).isEmpty }
            }
        if !extra.isEmpty { return "these numbers are dates that belong to nothing in the sources: \(extra.joined(separator: ", "))." }
        if !made.isEmpty { return "these numbers are not in any source: \(made.sorted().joined(separator: ", "))." }
        if file == nil, !claim, asksNumber {
            func plain(_ t: String) -> Set<String> {
                let days = Set(Self.dates(t).flatMap { $0.split(separator: "-").map { String(Int($0) ?? 0) } })
                return Self.numbers(
                    t.replacingOccurrences(
                        of: "عيار ?[0-9٠-٩]+|[0-9]+[- ]?(k|karat|carat)\\b", with: "", options: [.regularExpression, .caseInsensitive])
                ).filter { !days.contains($0) }
            }
            if plain(d.head).isEmpty, d.points.contains(where: { !plain($0.text).isEmpty }) {
                return "the question asks for a number, and short_answer has none. Put the number that answers it in short_answer."
            }
        }
        // "Two were killed and 24 injured" must not become "26 were injured".
        func says(_ t: String, _ words: String) -> Bool { t.range(of: words, options: [.regularExpression, .caseInsensitive]) != nil }
        let dead = "kill|\\bdea(d|ths?)\\b|\\bdied\\b|قتل|قُتل|مقتل|وفاة|توفي", hurt = "injur|wound|hurt|إصاب|اصاب|أصيب|جرح|جريح|مصاب"
        if says(d.summary + d.head, hurt), !says(d.summary + d.head, dead),
            d.points.contains(where: { says($0.text, dead) && says($0.text, hurt) })
        {
            return "it says who was injured and leaves out who was killed."
        }
        if file == nil {
            if sure {
                return
                    "no source is from today, so the answer must be that there is no report of it today. The summary must say when and where it last happened."
            }
            if coming, case let dates = Self.dates(d.head + " " + d.summary), let last = dates.max(), last < Web.days.string(from: Date()) {
                return
                    "every date in it has passed, and today is \(Self.long.string(from: Date())). Say in short_answer that the next date is not in the sources, and in the summary when the last one was. Set found to false."
            }
        }
        if !d.summary.isEmpty && d.summary.mostlyArabic != arabic { return "it was in the wrong language. \(tongue)" }
        // The headline says what most sites say, when that is a date or a number.
        if let most, !yes, case let day = Day.read(most.answer),
            !day.days.isEmpty || !Self.numbers(day.rest).isEmpty
                ? !most.notes.contains(where: { Self.says($0.answer, in: d.head) })
                // A name: not one of its words is there.
                : most.answer.mostlyArabic == d.head.mostlyArabic && most.answer.split(separator: " ").count < 7
                    && most.notes.allSatisfy({ Match.share(Match.words($0.answer), Match.words(d.head)) == 0 })
        {
            return "most sites answer \"\(most.answer)\" (\(most.sites.count) sites), and short_answer does not. Put that in short_answer."
        }
        // "Since 2018", when the sites know that it was 24 June 2018.
        if let most, !yes, let full = Self.fullest(most), case let said = Day.read(d.head).days, !said.contains(where: { $0.fits(full) && $0.known == full.known }),
            let date = full.full.flatMap(Web.days.date)
        {
            return "most sites answer \"\((arabic ? Self.arabicDay : Self.day).string(from: date))\", and short_answer does not give that full date. Put it in short_answer."
        }
        return nil
    }
    /// The full date that a group of sites gives together, when at least two of them name the day: "24 June" from one, and "June 2018" from others.
    static func fullest(_ most: Camp) -> Day? {
        let days = most.notes.flatMap { Day.read($0.answer).days }
        guard var best = days.filter({ $0.m != nil && $0.d != nil }).max(by: { $0.known < $1.known }) else { return nil }
        let years = Set(days.filter { $0.fits(best) || $0.m == nil }.compactMap(\.y))
        if best.y == nil, years.count == 1 { best.y = years.first }
        let named = most.notes.filter { n in Day.read(n.answer + " " + n.text).days.contains { $0.m == best.m && $0.d == best.d } }
        return best.full != nil && named.count > 1 ? best : nil
    }
    /// Yes or no against what nearly all sites say.
    func against(_ d: Draft, _ notes: [Note]) -> String? {
        guard sided, !claim, d.found else { return nil }
        let yes = sites(notes, .yes).count, no = sites(notes, .no).count, side = judge(notes)
        guard side == .yes && d.tone == .no || side == .no && d.tone == .yes else { return nil }
        return "\(max(yes, no)) sites say \(side == .yes ? "yes" : "no") to this question and \(min(yes, no)) say \(side == .yes ? "no" : "yes"), but your answer says the opposite."
    }
    static let over =
        "\\bleft\\b(?! (wing|foot|back|side|leg|arm|knee|ankle))|\\b(leaves|leaving|departed|departure|ended|expired|terminat\\w+|cancel\\w+|no longer|retired|resigned|stepped down|sacked|dismissed|released|sold|closed|shut|stopped|abolished|scrapped|replaced|renamed|swapped|changed|increased|raised|reduced|lowered|died|used to|former|joined|now (plays|at|with))\\b|انضم|السابق|الماضية|غادر|رحل|رحيل|أنهى|انهى|إنهاء|انتهى|انتهت|فسخ|انتقل|اعتزل|لم يعد|لم تعد|توقف|أغلق|إغلاق|استقال|أقيل|إقالة|ألغي|ألغت|إلغاء|توفي|وفاة|رفع|زيادة|خفض|تخفيض|تغير|تغيير"
    static let closest = [
        "Sanad found no source that answers this. This is the closest it found.", "لم يجد سند مصدرًا يجيب عن هذا. وهذا أقرب ما وجده."
    ]
    static let past = ["Sanad only found dates that have passed, and not the next one.", "وجد سند مواعيد مضت فقط، ولم يجد الموعد القادم."]
    /// The second try is still wrong: code takes out what can't be trusted.
    func mend(_ d: inout Draft, _ why: String, _ most: Camp? = nil) {
        guard let first = d.points.first else { return }
        if why.hasPrefix("most sites"), why.contains("full date") {
            // The short date is right too.
        } else if why.hasPrefix("most sites"), let most {
            // The short answer itself, in the reader's language.
            let same = most.notes.filter { $0.answer.mostlyArabic == arabic || !$0.answer.contains(where: \.isLetter) }
            if let one = same.max(by: { $0.answer.count < $1.answer.count }) {
                let said = one.answer.prefix(1).uppercased() + one.answer.dropFirst()
                // "No" alone tells too little.
                d.head = said.count > 4 || said.contains(where: \.isNumber) ? said : "\(said). \(Match.cut(one.text, 14))"
            }
        } else if why.hasPrefix("no source says this about") {
            d.found = false
        } else if why.hasPrefix("no source names the day") {
            d.tone = .mixed; d.head = arabic ? "لا مصدر يذكر هذا التاريخ" : "No source gives this date"
        } else if why.hasPrefix("no source is from today") {
            d.summary = Self.bare(d.summary)
        } else if why.hasPrefix("every date") {
            d.found = false; d.points = d.points.filter { !Self.dates($0.text).isEmpty }; d.summary = Self.past[arabic ? 1 : 0]
        } else if ["these numbers", "it says who", "it was in the wrong"].contains(where: why.hasPrefix) {
            d.summary = d.points.prefix(2).map(\.text).joined(separator: " "); if !fits(d.head) { d.head = Match.cut(first.text, 12) }
        }
    }
    func fits(_ head: String) -> Bool { !head.isEmpty && Self.numbers(head).allSatisfy { n in pages.contains { holds(n, $0).isEmpty } } }
}
