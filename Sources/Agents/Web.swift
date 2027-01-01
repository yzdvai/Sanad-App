// The internet: a free web search, two Saudi newspapers, Wikipedia, your own Tavily key if you have one, and a weather forecast.
import Foundation

#if canImport(Security)
    import Security
#else
    import FoundationNetworking
#endif

enum Web {
    /// A page that was found. `text` is the part of it that is closest to the question.
    struct Page: Sendable {
        var n = 0
        var title: String, text: String, url: String, site: String, date: String, score: Double
        /// Which question, or which heading, it was found for.
        var part = 0
    }

    private static let net: URLSession = {
        let c = URLSessionConfiguration.ephemeral; c.timeoutIntervalForRequest = 15; c.timeoutIntervalForResource = 25
        // The weather service and Wikipedia ask every app for a contact link.
        c.httpAdditionalHeaders = ["User-Agent": "Sanad-App/1.1 (+https://github.com/yzdvai/Sanad-App)"]
        return URLSession(configuration: c)
    }()
    /// Posts, videos and free hosting: mostly noise, and copies of real newsrooms. The last two write their pages by machine.
    private static let skip = [
        "youtube.com", "instagram.com", "facebook.com", "tiktok.com", "x.com", "twitter.com", "reddit.com", "pinterest.com", "linkedin.com",
        "threads.net", "threads.com", "quora.com", "t.me", "snapchat.com", "pages.dev", "onrender.com", "fly.dev", "vercel.app",
        "netlify.app", "github.io", "blogspot.com", "weebly.com", "substack.com", "scribd.com", "translate.google.com", "mediamass.net",
        "custommapposter.com"
    ]
    /// Well-known newsrooms and official sites come first.
    private static let known: Set<String> = [
        "reuters.com", "apnews.com", "bbc.com", "bbc.co.uk", "afp.com", "france24.com", "aljazeera.com", "aljazeera.net", "alarabiya.net",
        "aawsat.com", "arabnews.com", "saudigazette.com.sa", "spa.gov.sa", "sabq.org", "okaz.com.sa", "alriyadh.com", "aleqt.com",
        "argaam.com", "cnn.com", "nytimes.com", "theguardian.com", "washingtonpost.com", "wsj.com", "ft.com", "bloomberg.com", "cnbc.com",
        "economist.com", "npr.org", "cbsnews.com", "nbcnews.com", "abcnews.go.com", "news.sky.com", "dw.com", "axios.com", "politico.com",
        "techcrunch.com", "theverge.com", "wired.com", "arstechnica.com", "technologyreview.com", "venturebeat.com", "nature.com",
        "science.org", "who.int", "un.org", "olympics.com", "fifa.com", "wikipedia.org", "britannica.com", "openai.com", "anthropic.com",
        "blog.google", "deepmind.google", "microsoft.com", "nvidia.com", "mistral.ai", "saudi2034.com.sa", "saudipedia.com",
        "timesofisrael.com", "aa.com.tr", "yahoo.com", "lorientlejour.com", "middleeasteye.net", "al-monitor.com", "skynewsarabia.com",
        "independent.co.uk", "independentarabia.com", "euronews.com", "time.com", "forbes.com", "fortune.com", "businessinsider.com",
        "zdnet.com", "engadget.com", "timeoutriyadh.com", "zawya.com", "arabianbusiness.com", "visitsaudi.com", "deccanchronicle.com",
        "thehindu.com", "hindustantimes.com", "indiatimes.com", "thenationalnews.com", "gulfnews.com", "khaleejtimes.com", "elpais.com",
        "lemonde.fr", "straitstimes.com", "japantimes.co.jp", "independent.ie", "agbi.com", "asharqbusiness.com", "mubasher.info",
        "goal.com", "espn.com", "skysports.com", "kooora.com", "yallakora.com", "365scores.com", "spl.com.sa", "the-afc.com", "uefa.com",
        "formula1.com", "ajel.sa", "misbar.com", "fatabyyano.net", "norumors.net", "factcheck.afp.com", "snopes.com", "politifact.com",
        "fullfact.org", "guinnessworldrecords.com", "worldbank.org", "imf.org", "railwaygazette.com", "meed.com", "worldometers.info"
    ]
    /// Sites whose work is to check news.
    static func checks(_ site: String) -> Bool {
        ["misbar.com", "fatabyyano.net", "norumors.net", "factcheck.afp.com", "snopes.com", "politifact.com", "fullfact.org"].contains {
            site == $0 || site.hasSuffix("." + $0)
        }
    }
    /// Official sites speak for themselves, so one of them is enough.
    static func official(_ site: String) -> Bool {
        [".gov", ".gov.sa", ".int"].contains(where: site.hasSuffix) || ["fifa.com", "the-afc.com", "olympics.com", "un.org"].contains(site)
    }
    static func good(_ site: String) -> Bool {
        if [".gov", ".gov.sa", ".edu", ".edu.sa"].contains(where: site.hasSuffix) { return true }
        // arabic.cnn.com counts as cnn.com
        var rest = Substring(site)
        while true {
            if known.contains(String(rest)) { return true }; guard let dot = rest.firstIndex(of: ".") else { return false }
            rest = rest[rest.index(after: dot)...]
        }
    }

    static let days: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f
    }()
    private static let stamp: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"; return f
    }()

    // MARK: Asking

    private static func get(_ link: String, _ query: [(String, String)] = []) async throws -> Data {
        var parts = URLComponents(string: link)
        if !query.isEmpty { parts?.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) } }
        guard let url = parts?.url else { throw URLError(.badURL) }
        let (data, answer) = try await net.data(from: url)
        guard (answer as? HTTPURLResponse)?.statusCode == 200, data.count < 5_000_000 else { throw URLError(.badServerResponse) }
        return data
    }
    private static func json(_ link: String, _ query: [(String, String)]) async throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: try await get(link, query)) as? [String: Any] ?? [:]
    }

    // MARK: Web search

    static let year = 365
    /// Searches of the last minutes, so asking the same thing twice costs one search.
    private actor Kept {
        private var all: [String: (at: Date, pages: [Page])] = [:]
        func find(_ key: String) -> [Page]? { all[key].flatMap { Date().timeIntervalSince($0.at) < 900 ? $0.pages : nil } }
        func keep(_ key: String, _ pages: [Page]) { if all.count > 60 { all = [:] }; all[key] = (Date(), pages) }
    }
    private static let kept = Kept()
    /// One search: one Tavily credit, and the whole text of each page. `recent` looks at the news of the last days only, where every page has its date. `year` looks at all pages from the last year, so an old one doesn't win.
    static func search(_ query: String, key: String, recent: Int? = nil) async throws -> [Page] {
        let name = "\(recent ?? 0) \(query.lowercased())"
        if let old = await kept.find(name) { return old }
        let found: [Page]
        do { found = try await ask(query, key, recent) } catch let why as URLError
            where [.timedOut, .networkConnectionLost, .badServerResponse].contains(why.code)
        { found = try await ask(query, key, recent) }
        await kept.keep(name, found); return found
    }
    private static func ask(_ query: String, _ key: String, _ recent: Int?) async throws -> [Page] {
        var
            body: [String: Any] = [
                "query": String(query.prefix(380)), "max_results": 10, "search_depth": "basic", "include_raw_content": "text",
                "exclude_domains": skip
            ],
            link = "https://api.tavily.com"
        if recent == year { body["time_range"] = "year" } else if let recent { body["topic"] = "news"; body["days"] = recent }
        var r = URLRequest(url: URL(string: link + "/search")!); r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type"); r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, answer) = try await net.data(for: r), code = (answer as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 || code == 403 { throw Trouble.key }
        if code == 429 || code == 432 || code == 433 { throw Trouble.spent }
        guard code == 200, let all = (try JSONSerialization.jsonObject(with: data) as? [String: Any])?["results"] as? [[String: Any]] else {
            throw URLError(.badServerResponse)
        }
        return all.compactMap { a -> Page? in
            guard let title = a["title"] as? String, let url = a["url"] as? String,
                url.range(of: "[?&](oldid|page)=[0-9]", options: .regularExpression) == nil, let site = site(url)
            else { return nil }
            // First the part that was found, then the whole page.
            let text = clean((a["content"] as? String ?? "") + "\n" + String((a["raw_content"] as? String ?? "").prefix(60_000)))
            guard text.count > 60 else { return nil }
            return Page(
                title: clean(title).replacingOccurrences(of: "\n", with: " "), text: text, url: url, site: site,
                date: real((a["published_date"] as? String).flatMap(stamp.date(from:)).map(days.string(from:)) ?? "", url),
                score: (a["score"] as? NSNumber)?.doubleValue ?? 0)
        }
    }
    /// How many searches the key has left this month. Asking costs nothing.
    static func left(_ key: String) async -> Int? {
        var r = URLRequest(url: URL(string: "https://api.tavily.com/usage")!)
        r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        guard let (data, _) = try? await net.data(for: r), let all = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
            let account = all["account"] as? [String: Any], let most = (account["plan_limit"] as? NSNumber)?.intValue,
            let used = (account["plan_usage"] as? NSNumber)?.intValue
        else { return nil }
        return max(0, most - used)
    }
    /// The site of a link, or nothing when it is one we skip.
    private static func site(_ url: String) -> String? {
        guard url.hasPrefix("http"), let host = URL(string: url)?.host?.lowercased() else { return nil }
        let site = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        return skip.contains(where: { site == $0 || site.hasSuffix("." + $0) }) ? nil : site
    }
    /// An old page can come with a new date. Its link often tells the real one.
    private static func real(_ told: String, _ url: String) -> String {
        let link = dated(url); return told.isEmpty ? link.day : !link.last.isEmpty && link.last < told ? link.last : told
    }
    /// Some links carry their date: /2026/12/27/. Others only a month or a year, and then `last` is the last day it can be.
    static func dated(_ url: String) -> (day: String, last: String) {
        func parts(_ find: String) -> [Int]? {
            url.range(of: find, options: .regularExpression).map {
                url[$0].split(whereSeparator: { "/-".contains($0) }).compactMap { Int($0) }
            }
        }
        if let p = parts("20[0-9]{2}[/-][0-9]{1,2}[/-][0-9]{1,2}(?![0-9])"), p.count == 3, (1...12).contains(p[1]), (1...31).contains(p[2])
        {
            let day = String(format: "%04d-%02d-%02d", p[0], p[1], p[2]); return (day, day)
        }
        if let p = parts("/20[0-9]{2}/[0-9]{1,2}/"), p.count == 2, (1...12).contains(p[1]) {
            return ("", String(format: "%04d-%02d-31", p[0], p[1]))
        }
        if let p = parts("-20[0-9]{2}(?![0-9])"), p.count == 1, p[0] >= 2015 { return ("", "\(p[0])-12-31") }
        return ("", "")
    }
    private static func clean(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "(&lt;|<)[a-zA-Z/!][^<>]{0,400}?(&gt;|>)", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "!?\\[([^\\]]*)\\]\\([^)]*\\)", with: "$1", options: .regularExpression)
        t = t.replacingOccurrences(of: "[#*_|`>]{1,}", with: " ", options: .regularExpression).replacingOccurrences(
            of: "[ \\t]+", with: " ", options: .regularExpression)
        var seen = Set<String>()
        return t.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter {
            !$0.isEmpty && $0 != "[...]" && seen.insert($0).inserted
        }.joined(separator: "\n")
    }

    // MARK: Free sources

    /// Parallel's tools are free and need no key. They answer with a list of pages.
    private static func parallel(_ tool: String, _ given: [String: Any]) async throws -> [[String: Any]] {
        var r = URLRequest(url: URL(string: "https://mcp.parallel.ai/mcp")!); r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        r.httpBody = try JSONSerialization.data(withJSONObject: [
            "jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": ["name": tool, "arguments": given]
        ])
        let (data, answer) = try await net.data(for: r)
        // The list is JSON, sometimes after the word "data:".
        let text = String(decoding: data, as: UTF8.self)
        guard (answer as? HTTPURLResponse)?.statusCode == 200, let from = text.firstIndex(of: "{"), let to = text.lastIndex(of: "}"),
            let all = (try? JSONSerialization.jsonObject(with: Data(text[from...to].utf8))) as? [String: Any],
            let result = all["result"] as? [String: Any], result["isError"] as? Bool != true,
            let found = (result["structuredContent"] as? [String: Any])?["results"] as? [[String: Any]]
        else { throw URLError(.badServerResponse) }
        return found
    }
    /// The whole web, without a key. It gets the question, and two or three short searches in both languages.
    static func open(_ aim: String, _ phrases: [String]) async throws -> [Page] {
        let some = phrases.map { Match.cut($0, 9).replacingOccurrences(of: " …", with: "") }.filter { $0.count > 2 },
            name = ([aim] + some).joined(separator: "|")
        if let old = await kept.find(name) { return old }
        let found = try await parallel(
            "web_search", ["objective": String(aim.prefix(600)), "search_queries": some.isEmpty ? [String(aim.prefix(90))] : some])
        let pages = found.enumerated().compactMap { i, a -> Page? in
            guard let url = a["url"] as? String, let site = site(url) else { return nil }
            let text = clean((a["excerpts"] as? [String] ?? []).joined(separator: "\n")), title = clean(a["title"] as? String ?? "")
            guard text.count > 60 else { return nil }
            return Page(
                title: (title.isEmpty ? site : title).replacingOccurrences(of: "\n", with: " "), text: text, url: url, site: site,
                date: real(String((a["publish_date"] as? String ?? "").prefix(10)), url), score: 0.85 - 0.03 * Double(i))
        }
        await kept.keep(name, pages); return pages
    }
    /// Sabq and Ajel: two Saudi newspapers that answer apps. Slow ones are not waited for.
    static func papers(_ phrases: [String], within limit: Double = 5) async -> [Page] {
        await first(phrases.filter(\.isArabic).prefix(2).flatMap { p in [{ try? await sabq(p) }, { try? await ajel(p) }] }, limit).pages
    }
    /// When the free search does not answer: the newspapers and Wikipedia.
    static func spare(_ phrases: [String]) async throws -> [Page] {
        var jobs: [@Sendable () async -> [Page]?] = phrases.prefix(2).map { p in { try? await wikipedia(p) } }
        jobs += phrases.filter(\.isArabic).prefix(1).flatMap { p in [{ try? await sabq(p) }, { try? await ajel(p) }] }
        let (found, failed) = await first(jobs, 9)
        // Not one site answered: the internet is off.
        if !jobs.isEmpty, failed == jobs.count { throw Trouble.offline }
        return found
    }
    private static func first(_ jobs: [@Sendable () async -> [Page]?], _ limit: Double) async -> (pages: [Page], failed: Int) {
        var found: [Page] = [], failed = 0
        await withTaskGroup(of: (late: Bool, pages: [Page]?).self) { group in
            for job in jobs { group.addTask { (false, await job()) } }
            group.addTask {
                try? await Task.sleep(for: .seconds(limit)); return (true, nil)
            }
            var left = jobs.count
            while left > 0, let one = await group.next(), !one.late {
                left -= 1; if let some = one.pages { found += some } else { failed += 1 }
            }
            group.cancelAll()
        }
        return (found, failed)
    }
    /// The words that matter in a phrase. A news feed knows no "latest" or "today": all of it is.
    private static func keys(_ phrase: String) -> [String] {
        let filler: Set<String> = [
            "في", "من", "عن", "على", "هل", "ما", "متى", "كم", "آخر", "اخر", "أحدث", "احدث", "أخبار", "اخبار", "الأخبار", "تطورات",
            "التطورات", "مستجدات", "المستجدات", "الأخيرة", "الجديدة", "جديد", "اليوم", "غدا", "تقرير", "ملخص", "الأسبوع", "هذا", "latest",
            "recent", "newest", "breaking", "report", "summary", "summarize", "overview", "developments", "updates", "update", "about",
            "the", "of", "on", "in", "this", "week", "today", "did", "is", "are", "what", "how"
        ]
        return phrase.components(separatedBy: CharacterSet.alphanumerics.inverted).filter {
            ($0.count > 1 || Int($0) != nil) && !filler.contains($0.lowercased())
        }
    }
    /// Sabq's own search for assistants. Its rules allow short quotes with its name and a link, and no training.
    private static func sabq(_ phrase: String) async throws -> [Page] { try await paper("https://api.sabq.org/api/newsroom/v1/search", "sabq.org", phrase) }
    /// Ajel's search for assistants. Its licence allows summaries with its name and a link.
    private static func ajel(_ phrase: String) async throws -> [Page] { try await paper("https://ajel.sa/api/agents/v1/search", "ajel.sa", phrase) }
    private static func paper(_ link: String, _ site: String, _ phrase: String) async throws -> [Page] {
        // They find words that stand together, so a few words find more than many.
        let words = keys(phrase)
        for n in [3, 2] where n <= words.count {
            let found = try await json(link, [("lang", "ar"), ("limit", "6"), ("q", words.prefix(n).joined(separator: " "))])
            var seen = Set<String>()
            let pages = (found["items"] as? [[String: Any]] ?? []).compactMap { a -> Page? in
                guard let title = a["title"] as? String, let url = a["url"] as? String, url.hasPrefix("https://"),
                    let text = a["summary"] as? String, text.count > 40, seen.insert(title).inserted
                else { return nil }
                return Page(
                    title: clean(title), text: clean(text), url: url, site: site, date: String((a["publishedAt"] as? String ?? "").prefix(10)),
                    score: 0.6)
            }
            if !pages.isEmpty { return pages }
        }
        return []
    }
    /// Wikipedia's search wants every word on the page, so it gets the topic and not the question: "2026 world cup" and not "who won".
    private static func topic(_ phrase: String) -> String {
        let asks: Set<String> = [
            "who", "whom", "when", "where", "why", "which", "won", "win", "winner", "last", "current", "score", "price", "cost", "tall",
            "height", "long", "old", "many", "much", "does", "do", "can", "will", "was", "were", "has", "have", "be", "for", "to", "from",
            "and", "my", "your", "date", "time", "start", "open", "opened", "opening", "with", "by", "at", "it", "its", "an", "between",
            "how", "now", "biggest", "largest", "tallest", "highest", "longest", "oldest", "smallest", "richest", "أكبر", "اكبر", "أطول",
            "اطول", "أعلى", "اعلى", "أقدم", "اقدم", "أكثر", "اكثر", "من", "متى", "كم", "أين", "اين", "كيف", "لماذا", "هو", "هي", "ماهي",
            "ماهو", "فاز", "الفائز", "سعر", "عدد", "موعد", "تاريخ", "الحالي", "القادم", "ستستضيف"
        ]
        let left = keys(phrase).filter { !asks.contains($0.lowercased()) }.map {
            $0.hasPrefix("بال") && $0.count > 5 ? String($0.dropFirst()) : $0
        }
        return left.isEmpty ? phrase : left.prefix(6).joined(separator: " ")
    }
    /// The first two pages: how each begins, and the whole text of the best one.
    private static func wikipedia(_ phrase: String) async throws -> [Page] {
        let host = "https://\(phrase.isArabic ? "ar" : "en").wikipedia.org", api = host + "/w/api.php"
        let found = try await json(
            api,
            [
                ("action", "query"), ("format", "json"), ("generator", "search"), ("gsrsearch", topic(phrase)), ("gsrlimit", "3"),
                ("prop", "extracts"), ("exintro", "1"), ("explaintext", "1"), ("exlimit", "3")
            ])
        let pages = ((found["query"] as? [String: Any])?["pages"] as? [String: [String: Any]] ?? [:]).values.sorted {
            ($0["index"] as? Int ?? 9) < ($1["index"] as? Int ?? 9)
        }
        var out: [Page] = []
        for one in pages.prefix(3) where out.count < 2 {
            guard let title = one["title"] as? String, var text = one["extract"] as? String, text.count > 60, !title.contains("توضيح"),
                !title.contains("disambiguation")
            else { continue }
            if out.isEmpty,
                let all = try? await json(
                    api, [("action", "query"), ("format", "json"), ("prop", "extracts"), ("explaintext", "1"), ("titles", title)]),
                let whole = ((all["query"] as? [String: Any])?["pages"] as? [String: [String: Any]])?.values.first?["extract"] as? String
            {
                text = whole
            }
            out.append(
                Page(
                    title: title, text: String(text.prefix(60_000)),
                    url: host + "/wiki/"
                        + (title.replacingOccurrences(of: " ", with: "_").addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)
                            ?? ""),
                    site: "wikipedia.org", date: "", score: out.isEmpty ? 0.85 : 0.6))
        }
        return out
    }
    static func plain(_ html: String) -> String {
        var t = html.replacingOccurrences(of: "<!\\[CDATA\\[|\\]\\]>", with: "", options: .regularExpression).replacingOccurrences(
            of: "<[^>]+>", with: " ", options: .regularExpression)
        for (a, b) in [
            ("&amp;", "&"), ("&nbsp;", " "), ("&quot;", "\""), ("&rsquo;", "’"), ("&lsquo;", "‘"), ("&ldquo;", "“"), ("&rdquo;", "”"),
            ("&ndash;", "–"), ("&mdash;", "—"), ("&laquo;", "«"), ("&raquo;", "»"), ("&lt;", "<"), ("&gt;", ">")
        ] { t = t.replacingOccurrences(of: a, with: b) }
        // Letters written as numbers: &#171; or &#xAB
        while let r = t.range(of: "&#x?[0-9a-fA-F]{1,6};", options: .regularExpression) {
            let code = t[r].dropFirst(2).dropLast(), n = code.first == "x" ? UInt32(code.dropFirst(), radix: 16) : UInt32(code)
            t.replaceSubrange(r, with: n.flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? " ")
        }
        return t.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }

    // MARK: A link

    /// The words of a page that a person gave. A page that lets no app in is read through the free search.
    static func page(_ url: URL) async throws -> (title: String, text: String) {
        var r = URLRequest(url: url); r.setValue("text/html,application/xhtml+xml,text/plain", forHTTPHeaderField: "Accept")
        if let (data, answer) = try? await net.data(for: r), (answer as? HTTPURLResponse)?.statusCode == 200, data.count < 8_000_000 {
            let html = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self), text = Paper.page(html)
            let title = html.range(of: "<title[^>]*>[^<]+", options: [.regularExpression, .caseInsensitive]).map {
                plain(String(html[$0].drop { $0 != ">" }.dropFirst()))
            }
            if text.split(whereSeparator: \.isWhitespace).count > 60 { return (title ?? url.host ?? "", text) }
        }
        try Task.checkCancellation()
        let found: [[String: Any]]
        do { found = try await parallel("web_fetch", ["urls": [url.absoluteString], "full_content": true]) } catch let why as URLError {
            throw why.code == .badServerResponse ? Paper.Bad.empty : Trouble.offline
        }
        let text = clean(found.first?["full_content"] as? String ?? (found.first?["excerpts"] as? [String] ?? []).joined(separator: "\n"))
        guard text.split(whereSeparator: \.isWhitespace).count > 30 else { throw Paper.Bad.empty }
        return (clean(found.first?["title"] as? String ?? url.host ?? ""), text)
    }

    // MARK: Weather

    /// The forecast for a place, from today to `ahead` days later, written as a page the agents can read.
    static func forecast(_ place: String, ahead: Int, arabic: Bool) async throws -> Page? {
        let found = try await json(
            "https://geocoding-api.open-meteo.com/v1/search", [("name", place), ("count", "5"), ("language", arabic ? "ar" : "en")])
        guard let spots = found["results"] as? [[String: Any]],
            let spot = spots.max(by: { ($0["population"] as? Int ?? 0) < ($1["population"] as? Int ?? 0) }),
            let lat = spot["latitude"] as? Double, let lon = spot["longitude"] as? Double
        else { return nil }
        let name = spot["name"] as? String ?? place, zone = TimeZone(identifier: spot["timezone"] as? String ?? "") ?? .current
        let all = try await json(
            "https://api.met.no/weatherapi/locationforecast/2.0/complete",
            [("lat", String(format: "%.3f", lat)), ("lon", String(format: "%.3f", lon))])
        guard let times = (all["properties"] as? [String: Any])?["timeseries"] as? [[String: Any]] else { return nil }
        var here = Calendar(identifier: .gregorian); here.timeZone = zone
        let read = ISO8601DateFormatter(), today = here.startOfDay(for: Date())
        struct Day { var low = 99.0, high = -99.0, rain = 0.0, wet: [Int] = [], thunder: [Int] = [], until = Date.distantPast }
        var list: [Int: Day] = [:]
        for t in times {
            guard let at = (t["time"] as? String).flatMap(read.date(from:)), let data = t["data"] as? [String: Any] else { continue }
            let n = here.dateComponents([.day], from: today, to: here.startOfDay(for: at)).day ?? 0, hour = here.component(.hour, from: at)
            guard n >= 0, n <= 9 else { continue }
            var d = list[n] ?? Day()
            if let now = ((data["instant"] as? [String: Any])?["details"] as? [String: Any])?["air_temperature"] as? Double {
                d.low = min(d.low, now); d.high = max(d.high, now)
            }
            // Hours for the next two days, then blocks of six hours. Each part of the day is counted once.
            for (part, long) in [("next_1_hours", 1.0), ("next_6_hours", 6.0)] {
                guard at >= d.until, let next = data[part] as? [String: Any] else { continue }
                let mm = (next["details"] as? [String: Any])?["precipitation_amount"] as? Double ?? 0,
                    sky = (next["summary"] as? [String: Any])?["symbol_code"] as? String ?? ""
                d.rain += mm; d.until = at.addingTimeInterval(long * 3600)
                if mm >= 0.1 || sky.contains("rain") { d.wet.append(hour) }
                if sky.contains("thunder") { d.thunder.append(hour) }
                break
            }
            list[n] = d
        }
        let show = DateFormatter(); show.locale = Locale(identifier: arabic ? "ar_SA@numbers=latn;calendar=gregorian" : "en_GB")
        show.calendar = here; show.timeZone = zone; show.dateFormat = "EEEE d MMMM yyyy"
        func hours(_ h: [Int]) -> String { h.prefix(8).map { String(format: "%02d:00", $0) }.joined(separator: arabic ? "، " : ", ") }
        let lines = (0...max(0, min(8, ahead))).compactMap { n -> String? in
            guard let d = list[n], d.high > -99 else { return nil }
            let day = show.string(from: here.date(byAdding: .day, value: n, to: today)!), low = Int(d.low.rounded()),
                high = Int(d.high.rounded()), mm = String(format: "%.1f", d.rain)
            if arabic {
                let when = n == 0 ? "اليوم (\(day))" : n == 1 ? "غدًا (\(day))" : day
                return "\(when): " + (d.thunder.isEmpty ? "لا تتوقع أمطار رعدية؛ " : "متوقع أمطار رعدية عند \(hours(d.thunder))؛ ")
                    + (d.wet.isEmpty ? "لا يتوقع هطول أمطار؛ " : "متوقع هطول أمطار (\(mm) ملم) عند \(hours(d.wet))؛ ")
                    + "الحرارة من \(low) إلى \(high) درجة مئوية."
            }
            let when = n == 0 ? "Today (\(day))" : n == 1 ? "Tomorrow (\(day))" : day
            return "\(when): " + (d.thunder.isEmpty ? "no thunderstorms expected; " : "thunderstorms expected at \(hours(d.thunder)); ")
                + (d.wet.isEmpty ? "no rain expected; " : "rain expected (\(mm) mm) at \(hours(d.wet)); ")
                + "temperature from \(low) to \(high)°C."
        }
        guard !lines.isEmpty else { return nil }
        let link = (spot["id"] as? Int).map { "https://www.yr.no/en/forecast/daily-table/2-\($0)" } ?? "https://www.yr.no/en"
        return Page(
            title: arabic ? "توقعات الطقس في \(name)" : "Weather forecast for \(name)", text: lines.joined(separator: "\n"), url: link,
            site: "yr.no", date: days.string(from: Date()), score: 9)
    }
}

#if canImport(Security)
    /// The Tavily key, in the Mac's own password store.
    enum Keys {
        private static let one: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "app.sanad.mac", kSecAttrAccount as String: "tavily"
        ]
        static func save(_ key: String) {
            SecItemDelete(one as CFDictionary); UserDefaults.standard.set(!key.isEmpty, forKey: "webKey"); known = key.isEmpty ? nil : key
            if !key.isEmpty { SecItemAdd(one.merging([kSecValueData as String: Data(key.utf8)]) { $1 } as CFDictionary, nil) }
        }
        static var saved: Bool { UserDefaults.standard.bool(forKey: "webKey") }
        /// It is read once. Each read can make macOS ask for a password after an update.
        private static var known: String?
        static func read() -> String? {
            if let given = Keys.given { return given }
            guard saved else { return nil }
            if let known { return known }
            var out: AnyObject?
            guard SecItemCopyMatching(one.merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &out) == errSecSuccess,
                let data = out as? Data
            else { return nil }
            known = String(decoding: data, as: UTF8.self)
            return known
        }
    }
#endif
