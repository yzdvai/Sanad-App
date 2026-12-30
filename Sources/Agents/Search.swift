// Finds pages, puts the best first, and keeps only the parts about the question.
import Foundation

extension Flow {
    /// Several searches at once. The best pages come first, two from one site at most, and from each page only the parts about the question.
    func look(
        _ jobs: [(query: String, recent: Int?)], most: Int, words: Int, about: Set<String>? = nil, fresh: Bool = true, apart: Bool = false
    ) async throws -> [Page] {
        let key = key, about = about ?? wanted
        var all: [Page] = [], why: Error?, paid = false
        if let key, !limited {
            await withTaskGroup(of: (Bool, Result<[Page], Error>).self) { group in
                for job in jobs {
                    group.addTask {
                        do { return (true, .success(try await Web.search(job.query, key: key, recent: job.recent))) } catch {
                            return (true, .failure(error))
                        }
                    }
                }
                // For today, the free sources look too: they cost nothing, and often have today's stories.
                if fresh, recent == 3 {
                    let recent = recent
                    group.addTask { (false, .success((try? await Web.free(jobs.map(\.query), recent: recent, within: 4)) ?? [])) }
                }
                for await (tavily, one) in group {
                    switch one {
                    case .success(let p): all += p; if tavily { paid = true }
                    case .failure(let e): why = e
                    }
                }
            }
            try Task.checkCancellation()
        }
        // No key, or no credits left: the free sources take over, and the answer says so.
        if !paid {
            if (why as? URLError)?.code == .notConnectedToInternet { throw Trouble.offline }
            limited = true
            if all.isEmpty { all = try await Web.free(jobs.map(\.query), recent: jobs.first?.recent) }
            try Task.checkCancellation()
        }
        if all.isEmpty { return [] }
        // A number at a cut ("5.8 ...") has lost its unit, and the model would invent one.
        for i in all.indices {
            all[i].text = all[i].text.replacingOccurrences(
                of: "\\S{0,20}[0-9٠-٩][0-9٠-٩.,٫٬]*%? ?(\\.{3,}|…)", with: "…", options: .regularExpression)
        }
        let now = Date()
        func rank(_ p: Page) -> Double {
            var s = p.score + (Web.good(p.site) ? recent != nil && fresh ? 0.2 : 0.1 : 0)
            if p.text.prefix(600).description.mostlyArabic == arabic { s += 0.1 }  // a source the reader can read
            if coming, let next = Self.dates(p.title + " " + p.text).max(), next >= Web.days.string(from: now) {
                s += p.date.isEmpty ? 0.2 : 0.4
            }  // it knows a date that is still coming
            if recent == nil, asksWho, !p.date.isEmpty, p.date >= Web.days.string(from: now.addingTimeInterval(-90 * 86400)) { s += 0.25 }
            if recent != nil && fresh {
                if let d = Web.days.date(from: p.date) {
                    let age = now.timeIntervalSince(d) / 86400
                    s += recent == 3 ? 0.25 - 0.12 * age : age < 1.5 ? 0.15 : age < 8 ? 0.05 : -0.4
                } else {
                    s -= 0.25
                }
            }
            return s
        }
        // For news, a page without a date is left out: "Monday" means nothing there. So is a topic page: its date is always new, and its stories are not.
        if let recent, recent != Web.year {
            all = all.filter {
                !$0.date.isEmpty
                    && $0.url.range(
                        of: "/(tags?|topics?|category|hub|authors?)/[^/]+/?$|/(overview|latest)/?$",
                        options: [.regularExpression, .caseInsensitive]) == nil
            }
            let from = Web.days.string(from: now.addingTimeInterval(Double(-recent - 3) * 86400)), new = all.filter { $0.date >= from }
            if fresh, !new.isEmpty { all = new }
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
            weights = Match.weights(about, in: bags.flatMap { $0 }), full = weights.values.reduce(0, +)
        var some: [Page] = []
        for (i, p) in all.enumerated() {
            var one = p
            let scores = bags[i].enumerated().map { n, bag in Match.score(bag, weights) * (n < 4 ? 1.25 : 1) }  // the first pieces are the ones the search picked
            // The first piece is always read: a page says there what it is about, and the search picked it. Of Wikipedia, all the opening lines.
            let lead =
                p.site == "wikipedia.org"
                ? max(1, cut[i].firstIndex { $0.contains("==") }.map { cut[i][$0].hasPrefix("==") ? $0 : $0 + 1 } ?? cut[i].count) : 1
            var left = words + (lead > 1 ? 120 : 0), take: [Int] = []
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
        let best = some.filter { Web.good($0.site) && rank($0) > 0.4 }
        // For news, with enough well-known sites, the others are left out.
        if recent != nil, Set(best.map(\.url)).count >= 3 { some = best }
        var links = Set(pages.map(\.url)), titles = Set(pages.map(\.title.plain)), sites: [String: Int] = [:], out: [Page] = []
        for p in some.sorted(by: { rank($0) > rank($1) }) where out.count < most {
            guard sites[p.site, default: 0] < 2, !p.text.isEmpty, links.insert(p.url).inserted, titles.insert(p.title.plain).inserted else {
                continue
            }
            // A report needs different stories, not one story from five sites.
            let title = Match.words(p.title)
            if apart,
                pages.contains(where: {
                    let other = Match.words($0.title); return max(Match.share(title, other), Match.share(other, title)) > 0.6
                })
            {
                continue
            }
            sites[p.site, default: 0] += 1
            var one = p; one.n = pages.count + 1; pages.append(one); out.append(one)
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
    func listing(_ some: [Page]) -> String {
        some.map { "[\($0.n)] \($0.title)" + (file == nil ? "\n(\($0.site), \(age($0.date)))" : "") + "\n\(told($0))" }.joined(
            separator: "\n\n")
    }

    /// The text of a news page, with the date beside each day it names: "Saturday" says little without one. The page itself, and the exact lines, stay as they are.
    func told(_ p: Page) -> String {
        guard recent != nil, let day = Web.days.date(from: p.date) else { return p.text }
        let names = [
            ["Sunday", "الأحد"], ["Monday", "الاثنين", "الإثنين"], ["Tuesday", "الثلاثاء"], ["Wednesday", "الأربعاء"],
            ["Thursday", "الخميس"], ["Friday", "الجمعة"], ["Saturday", "السبت"]
        ]
        let week = Calendar(identifier: .gregorian)
        var text = p.text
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
    /// The searches for one question.
    func find(_ way: Route) async throws -> [Page] {
        var jobs: [(String, Int?)]
        let mine = way.searches.first ?? question, other = way.searches.last ?? question
        if let recent {
            jobs = [(mine, recent)]; if other != mine { jobs.append((other, recent)) }
        } else if claim {  // it is often about something that just happened
            jobs = [(mine, Web.year), (mine, 30)]
            // "Is she dead?" What she did this week tells more than any page about her death.
            let name = mine.replacingOccurrences(
                of: Self.dead + "|\\b(news|hoax|rumou?rs?|false|confirmed|اخبار|أخبار|خبر|شائعة|اشاعة|حقيقة)\\b", with: " ",
                options: [.regularExpression, .caseInsensitive]
            ).split(separator: " ").joined(separator: " ")
            if name != mine, name.count > 2, Self.dies(mine), Self.dies(question) {
                jobs[1] = (name, 7); death = true; who = Match.words(name).filter { Int($0) == nil }
            }
        } else {
            jobs = [(question.count < 200 ? question : mine, Web.year)]
            if coming {  // the newest pages, and pages about this month
                let month = DateFormatter(); month.locale = Locale(identifier: "en_US_POSIX"); month.dateFormat = "MMMM yyyy"
                jobs.append((mine, 30))
                jobs.append(("\(way.searches.first { !$0.isArabic } ?? question) next date \(month.string(from: Date()))", Web.year))
            } else if lately {
                jobs.append((mine, 30))
            }
            // The second search is in English, where most pages are. In Arabic for an English question about an Arab place.
            else if let second = way.searches.first(where: { $0.isArabic == (!arabic && Request(question + " " + mine).local) }) {
                jobs.append((second, Web.year))
            }
        }
        // The free sources cost nothing, and news needs both languages. Any other question starts with one search.
        if jobs.count > 1, key != nil, recent != 7, !claim, !coming { spare = Array(jobs.dropFirst()); jobs = [jobs[0]] }
        var found = try await look(jobs, most: Self.few, words: Self.share)
        // "Did it happen today?" also needs the last time it happened.
        if recent == 3, !found.isEmpty {
            found = Array(found.prefix(Self.few - 1))
            found += (try? await look([(mine, 180)], most: 2, words: Self.share, fresh: false)) ?? []
        }
        if found.isEmpty {
            found = try await look([(question.count < 200 ? question : mine, nil)], most: Self.few, words: Self.share)
        } else if found.count < 3 {
            found +=
                (try? await look([(question.count < 200 ? question : mine, nil)], most: Self.few - found.count, words: Self.share)) ?? []
            try Task.checkCancellation()
        }
        return found
    }
}
