// How Sanad answers. It reads the request, searches, reads each page by itself, compares them, and searches again until they agree.
// The model only reads and writes. Dates, numbers, sources and the verdict are checked by code.
import Foundation
import Observation

/// The shape of an answer: one answer, an overview in parts, or a direct reply without a search. Sanad picks it, not the person.
enum Way: String, Codable { case fact, report, direct }

/// The run on the screen: which steps are done, and what each page said.
@MainActor @Observable final class Live {
    struct Turn: Identifiable { let id: Int, role: String, from: Double, meter = Meter(); var to: Double?, says: Two? }
    /// A page that is being read, and what it says.
    struct Look: Identifiable { let id: Int, site: String, title: String; var says: String?, done = false }
    var turns: [Turn] = []
    var looks: [Look] = []
    /// What is happening now, in a few words.
    var line = Two("Understanding", "يفهم الطلب")
    /// The person does not want to wait for more: the answer is written from what was read.
    var enough = false
    /// Something was found already, so an answer can be written at once.
    var ready = false
    /// The news in a file is checked on the web, so this run searches.
    var web = false
    var over = false
    var trouble: Trouble?
    @ObservationIgnored let begun = Date()
    var clock: Double { Date().timeIntervalSince(begun) * 1000 }
    func begin(_ role: String) -> Int { turns.append(Turn(id: turns.count, role: role, from: clock)); return turns.count - 1 }
    func end(_ i: Int, _ says: Two) { turns[i].says = says; turns[i].to = clock }
}
enum Steps {
    private static let names: [String: Two] = [
        "router": Two("Understand", "الفهم"), "search": Two("Search", "البحث"), "read": Two("Read", "القراءة"),
        "facts": Two("Facts", "الحقائق"), "write": Two("Write", "الكتابة"), "check": Two("Check", "التدقيق"), "plan": Two("Plan", "الخطة"), "compare": Two("Compare", "المقارنة"),
        "claims": Two("Claims", "الادعاءات"), "open": Two("Open", "الفتح"), "lead": Two("Plan", "الخطة"), "one": Two("Part 1", "الجزء 1"),
        "two": Two("Part 2", "الجزء 2"), "three": Two("Part 3", "الجزء 3"), "join": Two("Join", "الجمع"), "merge": Two("Join", "الجمع")
    ]
    static func name(_ role: String) -> Two {
        let base = String(role.split(separator: "#").first ?? ""); return names[base] ?? Two(base.capitalized)
    }
}

/// What a run gives back.
struct Answer {
    var way: Way, head: String, tone: Tone, summary: String, points: [Point], sources: [Source], limited = false
    /// How many pages were read, and how many sites agree, and how many say the opposite.
    var read = 0, agree = 0, against = 0
}

@MainActor final class Flow {
    typealias Page = Web.Page
    typealias Fact = (text: String, n: Int, part: String?)
    var question: String, file: Paper?
    let live: Live, tag: String, key: String?
    var aim: Aim, arabic: Bool
    /// What a person wants done. Auto reads it from the words.
    enum Aim { case auto, sum, claims, search }
    /// The question and the answer before this one, when it is a follow-up.
    var before: (question: String, answer: String)?
    /// The pages that were read, in their order. `pool` has the ones that were only found.
    var pages: [Page] = [], pool: [Page] = []
    var wanted: Set<String> = [], who: Set<String> = [], recent: Int?, meant = "", stated = "", claim = false, heard = false, yes = false, happened = false,
        lately = false, death = false, event = false, coming = false, limited = false, spent = false
    /// The pages that really disagree with the others.
    var weighed: Set<[Int]> = []
    /// The searches so far, so none is done twice.
    var asked: [String] = []

    init(question: String, file: Paper? = nil, live: Live, tag: String, key: String?, aim: Aim = .auto, before: (String, String)? = nil) {
        self.question = Request.short(question); self.file = file; self.live = live; self.tag = tag; self.key = key; self.aim = aim
        self.before = before; arabic = question.mostlyArabic
    }
    var tongue: String { arabic ? "Write everything in simple Arabic (العربية)." : "Write everything in simple English." }
    static let long: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_GB"); f.dateFormat = "EEEE d MMMM yyyy"; return f
    }()
    static var today: String { "Today is \(long.string(from: Date()))." }
    /// Good answers can take a while, but not forever: after this many seconds, no new search starts.
    static let patience = ProcessInfo.processInfo.environment["SANAD_PATIENCE"].flatMap(Double.init) ?? 75
    var late: Bool { live.enough || live.clock > Self.patience * 1000 }

    /// One step, with its time on the screen.
    func turn<T>(_ role: String, _ line: Two, _ work: (Meter) async throws -> (T, Two)) async throws -> T {
        try Task.checkCancellation()
        live.line = line
        let i = live.begin(role), (out, says) = try await work(live.turns[i].meter)
        live.end(i, says); return out
    }
    func fill(_ rules: String, _ user: String, _ fields: [(String, String)], _ tokens: Int, _ meter: Meter) async throws -> [String: Any] {
        try await Brain.form(tag, system: "\(Self.today)\n\(rules)", user: user, Form.object(fields), tokens: tokens, meter: meter)
    }

    func go() async throws -> Answer {
        if let before { try await complete(before) }
        // A link is opened, and then read like a file. A long text without a question is a file too.
        if file == nil, let link = Self.link(question) {
            try await open(link)
        } else if file == nil, before == nil, aim == .sum || aim == .claims || Self.long(question) {
            let words = question; if aim == .auto { aim = .claims }
            file = Paper(name: arabic ? "نصك" : "Your text", url: URL(string: "sanad:text")!, pieces: Paper.pieces(words))
            question = Two("Summarize this text", "لخص هذا النص")[arabic ? .ar : .en]
        }
        if aim == .claims { return try await claims() }
        if file == nil, let told = Request.heard(question) { question = told; heard = true }
        let words = Request(question)
        // A greeting or a sum needs no Router and no search.
        if file == nil, aim == .auto, words.talk { return try await direct() }
        if file == nil, aim == .auto, let some = words.news { return try await news(some) }
        // "Is the news in this photo true?" The photo can't prove itself, so its news is checked on the web.
        let doubt = file != nil && Request.doubts(question)
        let route = try await turn("router", Two("Understanding", "يفهم الطلب")) { meter in
            let r = doubt ? try await self.told(in: self.file!, meter) : try await self.route(words, meter)
            return (
                r,
                r.way == .report
                    ? Two("An overview", "نظرة شاملة") : r.claim ? Two("A claim to check", "ادعاء يحتاج تحققًا") : Two("A question", "سؤال")
            )
        }
        if !route.place.isEmpty, file == nil, let sky = try? await weather(route.place, ahead: route.ahead) { return sky }
        var a = route.way == .report ? try await report(route) : try await hunt(route)
        // The reader sees which news was checked.
        if live.web { a.summary = (arabic ? "الخبر في الملف: «\(question)». " : "The file says: “\(question)” ") + a.summary }
        return a
    }
    /// The link in a request. Posts on X can't be opened.
    static func link(_ text: String) -> URL? {
        text.range(of: "https?://[^\\s<>\"«»]+", options: [.regularExpression, .caseInsensitive]).flatMap {
            URL(string: String(text[$0]).trimmingCharacters(in: CharacterSet(charactersIn: ".,،؛;)؟!")))
        }
    }
    /// A text to read, and not a question.
    static func long(_ text: String) -> Bool {
        text.count > 300 && text.split(whereSeparator: \.isWhitespace).count > 60 && !text.suffix(200).contains { "?؟".contains($0) }
    }
    private func open(_ link: URL) async throws {
        let rest = question.replacingOccurrences(of: "https?://\\S+", with: " ", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let (title, text) = try await turn("open", Two("Opening the page", "يفتح الصفحة")) { _ in
            if let host = link.host?.lowercased(), ["x.com", "twitter.com"].contains(where: { host == $0 || host.hasSuffix("." + $0) }) {
                throw Trouble.page
            }
            let page = try await Web.page(link); return (page, Two(Match.cut(page.title, 9)))
        }
        file = Paper(name: title, url: link, pieces: Paper.pieces(text))
        arabic = (rest.isEmpty ? text : rest).mostlyArabic
        if rest.count > 2 { question = rest } else {
            if aim == .auto { aim = .sum }
            question = Two("Summarize this page", "لخص هذه الصفحة")[arabic ? .ar : .en]
        }
    }
    /// "And in Jeddah?" becomes a question that can be searched by itself.
    func complete(_ last: (question: String, answer: String)) async throws {
        let full = try await turn("router", Two("Understanding", "يفهم الطلب")) { meter -> (String, Two) in
            let a = try await self.fill(
                """
                A person asked a question, got an answer, and now writes again. Write their new message as one full question that can be understood alone.
                question: the new message with the names, places and things it needs from before. Keep what it asks. If it is already clear alone, copy it. Don't answer it. Write it in \(self.arabic ? "Arabic" : "English").
                """, "Before: \(Match.cut(last.question, 80))\nAnswer: \(Match.cut(last.answer, 120))\n\nNew message: \(Match.cut(self.question, 120))",
                [("question", Form.text(260))], 120, meter)
            let full = self.clean(a["question"]); return (full, Two(Match.cut(full, 12)))
        }
        if full.count > 5, full.mostlyArabic == arabic { question = Request.short(full) }
    }

    /// A greeting, a sum, or work on the person's own text. The model answers alone, and the answer says so.
    func direct() async throws -> Answer {
        let text = try await turn("write", Two("Writing", "يكتب")) { meter in
            let said = try await Brain.say(
                self.tag,
                system:
                    "You are Sanad, a helpful assistant that runs on this Mac. Answer the request directly, in the language it is written in unless they ask for another. Keep it short, warm and correct. Write plain text, without markdown. You can't search here: if it needs facts or news, say that they can ask it as a question.",
                user: self.question, tokens: 900, meter: meter)
            return (
                said.replacingOccurrences(of: "[*#`]{1,3}", with: "", options: .regularExpression).trimmingCharacters(
                    in: .whitespacesAndNewlines), Two("Written", "كُتب")
            )
        }
        if text.isEmpty { throw Trouble.broken("The model gave an empty answer.") }
        return Answer(way: .direct, head: "", tone: .none, summary: text, points: [], sources: [])
    }

    func answer(_ way: Way, _ d: Draft) -> Answer {
        var sources: [Source] = [], points: [Point] = []
        for p in d.points {
            let page = pages[p.n - 1], line = Match.quote(p.text, title: page.title, text: page.text)
            // Parts of one web page are one source.
            let source = Source(title: Two(page.title), place: Two(page.site), date: page.date, url: page.url)
            if !sources.contains(source) { sources.append(source) }
            points.append(Point(text: Two(p.text), from: sources.firstIndex(of: source)! + 1, quote: line.map { Two($0) }, part: p.part, tone: nil))
        }
        return Answer(
            way: way, head: d.head.isEmpty ? Match.cut(d.summary, 10) : d.head, tone: d.tone, summary: d.summary, points: points,
            sources: sources, limited: limited)
    }
    /// No answer: it says so, and still shows what was read.
    func nothing(_ d: Draft? = nil) -> Answer {
        var a =
            d.map { answer(.fact, $0) }
            ?? Answer(
                way: .fact, head: "", tone: .none,
                summary: arabic ? "بحث سند ولم يجد مصدرًا يجيب عن هذا." : "Sanad searched and found no source that answers this.",
                points: [], sources: [], limited: limited)
        a.head = arabic ? "لم أجد جوابًا" : "No answer found"; a.tone = .none
        if file != nil { a.points = []; a.sources = []; a.summary = arabic ? "الملف لا يذكر هذا." : "The file doesn't say this." }
        return a
    }
}
