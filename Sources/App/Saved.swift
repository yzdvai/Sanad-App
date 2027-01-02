// A question, its answer and its sources, as they are saved.
import Foundation

/// A question as it was asked. Some old ones were saved in both languages.
enum Ask: Codable, Hashable {
    case typed(String), both(Two)
    init(from decoder: Decoder) throws {
        if let text = try? decoder.singleValueContainer().decode(String.self) {
            self = .typed(text)
        } else {
            self = .both(try Two(from: decoder))
        }
    }
    func encode(to encoder: Encoder) throws {
        switch self {
        case .typed(let text): var one = encoder.singleValueContainer(); try one.encode(text)
        case .both(let two): try two.encode(to: encoder)
        }
    }
    var text: String {
        switch self {
        case .typed(let text): text
        case .both(let two): two.en.isEmpty ? two.ar : two.en
        }
    }
}
enum Tone: String, Codable { case yes, no, mixed, none }
struct Source: Codable, Hashable {
    var title: Two, place: Two, date: String, url: String?
    var link: URL? { url.flatMap(URL.init).flatMap { ["http", "https", "file"].contains($0.scheme) ? $0 : nil } }
}
/// One line of an answer. `quote` is the exact line in its source, `part` its heading, and `tone` the verdict on that heading when it is a claim. A line without a source has 0.
struct Point: Codable, Hashable { var text: Two, from: Int, quote: Two?, part: String?, tone: Tone? }
struct Step: Codable, Hashable {
    var role: String, start: Double, end: Double, tokens: Int, model: String
    var says: Two?, rating: Rating?, name: String?
    var title: Two { name.map { Two($0) } ?? Steps.name(role) }
}
/// Kept from older versions, so nothing a person saved is lost.
struct Rating: Codable, Hashable { var up: Bool, reason: String?, note: String? }

/// One request and its answer, as it is saved.
struct Report: Codable, Identifiable, Hashable {
    var id: String, ask: Ask, at: Double, flow: String, steps: [Step]
    var verdict: Two, tone: Tone, grade: Int, summary: Two, points: [Point], sources: [Source], topic: String
    var sample: Bool?, lang: String?, limited: Bool?, file: String?
    /// How many pages were read, and how many sites agree on the answer, and how many say the opposite.
    var read: Int?, agree: Int?, against: Int?
    /// The answer that this one goes on from.
    var parent: String?
    var kind: String?, workflow: String?, rating: Rating?, note: String?, tags: [String]?
    var way: Way { Way(rawValue: flow) ?? (kind == "news" ? .report : .fact) }
    var date: Date { Date(timeIntervalSince1970: at / 1000) }
    /// Green and red are only for yes and no, true and false. Any other answer keeps the app's own colour.
    var judged: Bool { tone != .yes || ["Yes", "True", "نعم", "صحيح"].contains(where: verdict.en.hasPrefix) }
    /// The language it was written in.
    /// "1 says the opposite": a reader should see that not every site agrees.
    static func opposite(_ n: Int) -> Two {
        n < 1 ? Two("", "") : Two(n == 1 ? " 1 says the opposite." : " \(n) say the opposite.", n == 1 ? " وموقع واحد يقول العكس." : n == 2 ? " وموقعان يقولان العكس." : " و\(n) مواقع تقول العكس.")
    }
    func shown(_ app: Lang) -> Lang { lang.flatMap(Lang.init) ?? app }
}
struct Database: Codable { var version = 2; var reports: [Report]; var trust: [String: String] }
