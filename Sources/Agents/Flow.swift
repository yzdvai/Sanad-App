// How Sanad answers. The Router chooses the way: a fact, a report, or a direct reply.
// The model only reads and writes. Dates, numbers, sources and exact lines are checked by code.
import Foundation
import Observation

enum Way: String, Codable { case fact, report, direct }

/// The run on the screen: which steps are done, and what each one said.
@MainActor @Observable final class Live {
    struct Turn: Identifiable { let id: Int, role: String, from: Double, meter = Meter(); var to: Double?, says: Two? }
    var turns: [Turn] = []
    /// What is happening now, in a few words.
    var line = Two("Understanding", "يفهم الطلب")
    var way: Way?
    /// The news in a file is checked on the web, so this run searches.
    var web = false
    var over = false
    var trouble: Trouble?
    @ObservationIgnored let begun = Date()
    var clock: Double { Date().timeIntervalSince(begun) * 1000 }
    func begin(_ role: String) -> Int { turns.append(Turn(id: turns.count, role: role, from: clock)); return turns.count - 1 }
    func end(_ i: Int, _ says: Two) { turns[i].says = says; turns[i].to = clock }
}
/// The steps of each way, column by column. The three helpers of a report share one column.
enum Steps {
    static func of(_ way: Way?, file: Bool) -> [[String]] {
        switch way {
        case .report: [["router"], ["plan"], ["one", "two", "three"], ["join"]]
        case .direct: [["router"], ["write"]]
        default: [["router"], [file ? "read" : "search"], ["facts"], ["write"]]
        }
    }
    private static let names: [String: Two] = [
        "router": Two("Router", "الموجّه"), "search": Two("Search", "البحث"), "read": Two("Read", "القراءة"),
        "facts": Two("Facts", "الحقائق"), "write": Two("Write", "الكتابة"), "check": Two("Check", "التدقيق"), "plan": Two("Plan", "الخطة"),
        "lead": Two("Plan", "الخطة"), "one": Two("Part 1", "الجزء 1"), "two": Two("Part 2", "الجزء 2"), "three": Two("Part 3", "الجزء 3"),
        "join": Two("Join", "الجمع"), "merge": Two("Join", "الجمع")
    ]
    static func name(_ role: String) -> Two {
        let base = String(role.split(separator: "#").first ?? ""); return names[base] ?? Two(base.capitalized)
    }
}

/// What a run gives back.
struct Answer { var way: Way, head: String, tone: Tone, summary: String, points: [Point], sources: [Source]; var limited = false }

@MainActor final class Flow {
    typealias Page = Web.Page
    typealias Fact = (text: String, n: Int, part: String?)
    var question: String, file: Paper?
    let live: Live, tag: String, key: String?, forced: Way?
    let arabic: Bool
    var pages: [Page] = [], wanted: Set<String> = [], who: Set<String> = [], recent: Int?, meant = "", claim = false, yes = false,
        happened = false, lately = false, death = false, event = false, coming = false, limited = false
    /// The searches that are left for a question the first one did not answer.
    var spare: [(query: String, recent: Int?)] = []

    init(question: String, file: Paper? = nil, live: Live, tag: String, key: String?, forced: Way?) {
        self.question = Request.short(question); self.file = file; self.live = live; self.tag = tag; self.key = key; self.forced = forced
        arabic = question.mostlyArabic
    }
    var tongue: String { arabic ? "Write everything in simple Arabic (العربية)." : "Write everything in simple English." }
    static let long: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_GB"); f.dateFormat = "EEEE d MMMM yyyy"; return f
    }()
    static var today: String { "Today is \(long.string(from: Date()))." }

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
        let words = Request(question)
        // A greeting or a sum needs no Router and no search.
        if file == nil, forced == nil || forced == .direct, forced == .direct || words.talk {
            live.way = .direct; return try await direct()
        }
        // "Is the news in this photo true?" The photo can't prove itself, so its news is checked on the web.
        let doubt = file != nil && forced != .report && Request.doubts(question)
        let route = try await turn("router", Two("Understanding", "يفهم الطلب")) { meter in
            let r = doubt ? try await self.told(in: self.file!, meter) : try await self.route(words, meter)
            return (
                r,
                r.way == .report
                    ? Two("Report", "تقرير") : r.way == .direct ? Two("Direct reply", "رد مباشر") : Two("Fact finding", "بحث عن حقيقة")
            )
        }
        live.way = route.way
        switch route.way {
        case .report: return try await report(route)
        case .direct: return try await direct()
        case .fact:
            var a = try await fact(route)
            // The reader sees which news was checked.
            if live.web { a.summary = (arabic ? "الخبر في الملف: «\(question)». " : "The file says: “\(question)” ") + a.summary }
            return a
        }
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
        var order: [Int] = [], points: [Point] = []
        for p in d.points {
            if !order.contains(p.n) { order.append(p.n) }
            let page = pages[p.n - 1], line = Match.quote(p.text, title: page.title, text: page.text)
            points.append(Point(text: Two(p.text), from: order.firstIndex(of: p.n)! + 1, quote: line.map { Two($0) }, part: p.part))
        }
        return Answer(
            way: way, head: d.head.isEmpty ? Match.cut(d.summary, 10) : d.head, tone: d.tone, summary: d.summary, points: points,
            sources: order.map {
                let p = pages[$0 - 1]; return Source(title: Two(p.title), place: Two(p.site), date: p.date, url: p.url)
            }, limited: limited)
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
