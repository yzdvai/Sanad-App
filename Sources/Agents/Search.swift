// Finds pages, puts the best first, and keeps only the parts about the question.
import Foundation

extension Flow {
    /// One search: what it is for, and a few short ways to type it. `part` is the question or the heading that it belongs to.
    struct Job { var aim: String, phrases: [String], part = 0 }

    /// The first searches for a request.
    func jobs(_ way: Route) -> [Job] {
        let parts = way.parts.isEmpty ? [question] : way.parts
        var all = parts.enumerated().map { i, one in
            Job(aim: one + when, phrases: (parts.count > 1 ? [Match.cut(one, 8)] : []) + way.searches, part: i)
        }
        guard claim else { return all }
        // A denial, or a fact check, is often on another page than the claim.
        let en = way.searches.first { !$0.isArabic }, ar = way.searches.first(where: \.isArabic)
        all.append(
            Job(
                aim: "Was this denied, corrected or fact-checked? \(question)",
                phrases: [en.map { "\(Match.cut($0, 6)) fact check false" }, ar.map { "\(Match.cut($0, 6)) حقيقة نفي" }].compactMap { $0 }))
        // "Is she dead?" What she did this week tells more than any page about her death.
        let mine = way.searches.first ?? question,
            name = mine.replacingOccurrences(
                of: Self.dead + "|\\b(news|hoax|rumou?rs?|false|confirmed|اخبار|أخبار|خبر|شائعة|اشاعة|حقيقة)\\b", with: " ",
                options: [.regularExpression, .caseInsensitive]
            ).split(separator: " ").joined(separator: " ")
        if name != mine, name.count > 2, Self.dies(mine), Self.dies(question) {
            death = true; who = Match.words(name).filter { Int($0) == nil }
            all.append(Job(aim: "The newest news about \(name), from the last days", phrases: [name, "\(name) today"]))
        }
        return all
    }
    /// What the search should know about the time.
    var when: String {
        let now = Self.day.string(from: Date())
        if recent == 3 { return " (today is \(now): news from today and the last days)" }
        if recent != nil { return " (today is \(now): news from the last \(recent == 7 ? "week" : "month"))" }
        if coming { return " (today is \(now): the next date, still to come)" }
        return lately || asksWho || asksStill ? " (today is \(now): the newest information)" : ""
    }

    /// Several searches at once. What they find goes into the pool.
    func gather(_ jobs: [Job]) async throws {
        let key = spent ? nil : key, recent = recent
        struct Found: Sendable { let part: Int, main: Bool, pages: [Page], why: Error? }
        var found: [Page] = [], failed = 0, why: Error?
        await withTaskGroup(of: Found.self) { group in
            for job in jobs {
                let part = job.part, aim = job.aim, phrases = job.phrases
                group.addTask {
                    do { let some = try await Web.open(aim, phrases); return Found(part: part, main: true, pages: some, why: nil) } catch {
                        return Found(part: part, main: true, pages: [], why: error)
                    }
                }
                // With a key of your own, Tavily looks too.
                if let key {
                    group.addTask {
                        do {
                            let some = try await Web.search(phrases.first ?? aim, key: key, recent: recent)
                            return Found(part: part, main: false, pages: some, why: nil)
                        } catch { return Found(part: part, main: false, pages: [], why: error) }
                    }
                }
                group.addTask { let some = await Web.papers(phrases); return Found(part: part, main: false, pages: some, why: nil) }
            }
            for await one in group {
                found += one.pages.map { var p = $0; p.part = one.part; return p }
                guard let e = one.why else { continue }
                why = e; if one.main { failed += 1 } else if [.spent, .key].contains(e as? Trouble) { spent = true }
            }
        }
        try Task.checkCancellation()
        if failed == jobs.count {
            if (why as? URLError)?.code == .notConnectedToInternet { throw Trouble.offline }
            // The free search did not answer: Wikipedia and the newspapers take over, and the answer says so.
            if key == nil || found.isEmpty {
                limited = true
                for job in jobs { found += try await Web.spare(job.phrases).map { var p = $0; p.part = job.part; return p } }
            }
        }
        let today = Web.days.string(from: Date())
        for i in found.indices {
            // A page from 2009 can't tell what happened in 2024: then its date is wrong.
            if let day = Web.days.date(from: found[i].date), let last = Self.dates(found[i].text).filter({ $0 <= today }).max(),
                last > Web.days.string(from: day.addingTimeInterval(400 * 86400))
            {
                found[i].date = ""
            }
            // A number at a cut ("5.8 ...") has lost its unit, and the model would invent one.
            found[i].text = found[i].text.replacingOccurrences(
                of: "\\S{0,20}[0-9٠-٩][0-9٠-٩.,٫٬]*%? ?(\\.{3,}|…)", with: "…", options: .regularExpression)
        }
        let had = Set(pool.map(\.url)); pool += found.filter { !had.contains($0.url) }
        asked += jobs.flatMap(\.phrases)
    }

    private func rank(_ p: Page) -> Double {
        let now = Date()
        var s = p.score + (Web.good(p.site) ? 0.15 : 0) + (claim && Web.checks(p.site) ? 0.25 : 0)
        if p.text.prefix(600).description.mostlyArabic == arabic { s += 0.05 }  // a source the reader can read
        // It knows a date that is still coming.
        if coming, let next = Self.dates(p.title + " " + p.text).max(), next >= Web.days.string(from: now) { s += p.date.isEmpty ? 0.1 : 0.25 }
        guard let d = Web.days.date(from: p.date) else { return recent != nil ? s - 0.25 : s }
        let age = now.timeIntervalSince(d) / 86400
        if recent != nil {
            s += recent == 3 ? max(-0.5, 0.25 - 0.1 * age) : age < 1.5 ? 0.15 : age < 8 ? 0.05 : recent == 30 && age < 32 ? 0 : -0.4
        } else if asksWho || asksStill || lately || asksNumber {
            s += age < 90 ? 0.2 : age < 400 ? 0.1 : 0
        }
        return s
    }
    /// The best pages that were not read yet: one from each site first, and from each page only the parts about the question.
    func sift(_ part: Int, most: Int, words: Int, about: Set<String>? = nil, apart: Bool = false) -> [Page] {
        let read = Set(pages.map(\.url))
        var all = pool.filter { $0.part == part && !read.contains($0.url) }
        guard !all.isEmpty else { return [] }
        // For news, a page without a date is left out: "Monday" means nothing there. So is a topic page: its date is always new, and its stories are not.
        if let recent {
            let dated = all.filter {
                !$0.date.isEmpty
                    && $0.url.range(
                        of: "/(tags?|topics?|category|hub|authors?)/[^/]+/?$|/(overview|latest)/?$",
                        options: [.regularExpression, .caseInsensitive]) == nil
            }
            if !dated.isEmpty { all = dated }
            let from = Web.days.string(from: Date().addingTimeInterval(Double(-recent - 3) * 86400)), new = all.filter { $0.date >= from }
            // "Did it happen today?" also needs the last time it happened.
            if new.count >= 2, recent != 3 { all = new }
        }
        if recent == 7 {  // a look back at the whole year is not this week's news
            let new = all.filter {
                $0.title.range(
                    of: "\\b(in|of|for) 20[0-9]{2}|year in review|predictions|عام 20[0-9]{2}|توقعات",
                    options: [.regularExpression, .caseInsensitive]) == nil
            }
            if new.count >= 2 { all = new }
        }
        // Only the parts of each page that are about the question. A page with none of its words is dropped.
        let cut = all.map { Match.pieces($0.text) }, bags = cut.map { $0.map(Match.words) },
            weights = Match.weights(about ?? wanted, in: bags.flatMap { $0 }), full = weights.values.reduce(0, +)
        var some: [Page] = []
        for (i, p) in all.enumerated() {
            var one = p
            let scores = bags[i].enumerated().map { n, bag in Match.score(bag, weights) * (n < 4 ? 1.25 : 1) }  // the first pieces are the ones the search picked
            // The first piece is always read: a page says there what it is about, and the search picked it. Of Wikipedia, all the opening lines.
            let lead =
                p.site.hasSuffix("wikipedia.org")
                ? max(1, cut[i].firstIndex { $0.contains("==") }.map { cut[i][$0].hasPrefix("==") ? $0 : $0 + 1 } ?? 1) : 1
            var left = words, take: [Int] = []
            func before(_ a: Int, _ b: Int) -> Bool {
                a != b && (a == 0 || b != 0 && ((a < lead) != (b < lead) ? a < lead : scores[a] > scores[b]))
            }
            for n in scores.indices.sorted(by: before) where left > 15 && (scores[n] > 0 || take.isEmpty) {
                take.append(n); left -= cut[i][n].split(separator: " ").count
            }
            one.text = take.sorted().map {
                Match.cut(cut[i][$0].replacingOccurrences(of: "\n", with: " ⏎ "), 90).replacingOccurrences(of: " ⏎ ", with: "\n")
            }.joined(separator: "\n")
            if full > 0 { one.score += 0.35 * min(1, (scores.max() ?? 0) / full) }
            some.append(one)
        }
        var titles = Set(pages.map(\.title.plain)), sites: [String: Int] = [:], out: [Page] = []
        for p in pages where p.part == part { sites[p.site, default: 0] += 1 }
        let best = some.sorted { rank($0) > rank($1) }
        // Each site once. Twice only when there are not enough sites.
        for most2 in [1, 2] {
            for p in best where out.count < most {
                guard sites[p.site, default: 0] < most2, !p.text.isEmpty, !out.contains(where: { $0.url == p.url }),
                    !titles.contains(p.title.plain)
                else { continue }
                // An overview needs different stories, not one story from five sites.
                let title = Match.words(p.title)
                if apart,
                    (pages + out).contains(where: {
                        let other = Match.words($0.title); return max(Match.share(title, other), Match.share(other, title)) > 0.6
                    })
                {
                    continue
                }
                titles.insert(p.title.plain); sites[p.site, default: 0] += 1
                var one = p; one.n = pages.count + 1; pages.append(one); out.append(one)
            }
        }
        return out
    }
    /// "20 December 2026, 9 days ago"
    func age(_ date: String) -> String {
        guard let d = Web.days.date(from: date), let now = Web.days.date(from: Web.days.string(from: Date())) else { return "date unknown" }
        let n = Int((now.timeIntervalSince(d) / 86400).rounded()), day = (arabic ? Self.arabicDay : Self.day).string(from: d)
        return n <= 0 ? "\(day), today" : n == 1 ? "\(day), yesterday" : "\(day), \(n) days ago"
    }
    static func dayFormat(_ place: String) -> DateFormatter {
        let f = DateFormatter(); f.locale = Locale(identifier: place); f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "d MMMM yyyy"; return f
    }
    static let day = dayFormat("en_GB"), arabicDay = dayFormat("ar_SA@numbers=latn;calendar=gregorian")

    private static let score = try! NSRegularExpression(
        pattern: "((?:[A-Z][\\p{L}.'-]+ ){1,3}|[\\p{Arabic}]+ )([0-9]{1,2}) ?[-–:] ?([0-9]{1,2})((?: [A-Z][\\p{L}.'-]+){1,3}| [\\p{Arabic}]+)")
    /// A small model takes "Argentina 1-2 Saudi Arabia" for a win of Argentina. So code writes "Saudi Arabia beat Argentina 2-1", when the question is about both teams.
    func won(_ text: String) -> String {
        let all = text as NSString
        var out = all
        for m in Self.score.matches(in: text, range: NSRange(location: 0, length: all.length)).reversed() {
            func known(_ w: Substring) -> Bool { !Match.words(String(w)).isDisjoint(with: wanted) }
            // "Saudi Arabia Group C": only the words of the name.
            let a = all.substring(with: m.range(at: 1)).split(separator: " ").reversed().prefix(while: known).reversed().joined(separator: " "),
                b = all.substring(with: m.range(at: 4)).split(separator: " ").prefix(while: known).joined(separator: " ")
            guard let x = Int(all.substring(with: m.range(at: 2))), let y = Int(all.substring(with: m.range(at: 3))), !a.isEmpty, !b.isEmpty else { continue }
            let start = m.range(at: 2).location - 1 - (a as NSString).length, end = m.range(at: 4).location + 1 + (b as NSString).length,
                (up, down) = x > y ? (a, b) : (b, a), goals = "\(max(x, y))-\(min(x, y))"
            let line = a.isArabic ? x == y ? "تعادل \(a) و\(b) \(goals)" : "فوز \(up) على \(down) \(goals)" : x == y ? "\(a) and \(b) drew \(goals)" : "\(up) beat \(down) \(goals)"
            out = out.replacingCharacters(in: NSRange(location: start, length: end - start), with: line) as NSString
        }
        return out as String
    }
    /// The text of a news page, with the date beside each day it names: "Saturday" says little without one. The page itself, and the exact lines, stay as they are.
    func told(_ p: Page) -> String {
        guard recent != nil, let day = Web.days.date(from: p.date) else { return won(p.text) }
        let names = [
            ["Sunday", "الأحد"], ["Monday", "الاثنين", "الإثنين"], ["Tuesday", "الثلاثاء"], ["Wednesday", "الأربعاء"],
            ["Thursday", "الخميس"], ["Friday", "الجمعة"], ["Saturday", "السبت"]
        ]
        let week = Calendar(identifier: .gregorian)
        var text = won(p.text)
        for (i, some) in names.enumerated() {
            let back = (week.component(.weekday, from: day) - 1 - i + 7) % 7, date = week.date(byAdding: .day, value: -back, to: day)!
            for name in some {
                let find =
                    "(?<!next |this |coming |every |last )\\b\(name)\\b(?!،? ?(القادم|المقبل|الماضي|[0-9])|,? (?:[0-9]|January|February|March|April|May|June|July|August|September|October|November|December|Jan|Feb|Mar|Apr|Jun|Jul|Aug|Sep|Oct|Nov|Dec))"
                text = text.replacingOccurrences(
                    of: find, with: "\(name) \((name.isArabic ? Self.arabicDay : Self.day).string(from: date))", options: .regularExpression
                )
            }
        }
        return text
    }
}
