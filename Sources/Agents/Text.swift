// Words, numbers and dates in both languages, and comparing texts.
import Foundation

/// The same words in English and Arabic.
struct Two: Codable, Hashable {
    var en: String, ar: String
    init(_ en: String, _ ar: String) { self.en = en; self.ar = ar }
    /// A text that is the same in both.
    init(_ one: String) { en = one; ar = one }
    init(from decoder: Decoder) throws {
        var list = try decoder.unkeyedContainer(); en = try list.decode(String.self); ar = try list.decode(String.self)
    }
    func encode(to encoder: Encoder) throws { var list = encoder.unkeyedContainer(); try list.encode(en); try list.encode(ar) }
}
/// The app shows one language at a time.
enum Lang: String { case en, ar; var other: Lang { self == .en ? .ar : .en } }
extension Two { subscript(_ l: Lang) -> String { l == .ar ? ar : en } }

extension String {
    var isArabic: Bool { unicodeScalars.contains { (0x600...0x6FF).contains($0.value) } }
    /// Mostly Arabic: an Arabic question can name an English product.
    var mostlyArabic: Bool {
        var a = 0, b = 0
        for c in unicodeScalars { if (0x621...0x64A).contains(c.value) { a += 1 } else if (0x41...0x7A).contains(c.value) { b += 1 } }
        return a > 0 && a * 2 >= b
    }
    /// The text as it is compared: no case, marks or punctuation, and one form for each Arabic letter.
    var plain: String {
        let bare = lowercased().decomposedStringWithCompatibilityMapping.unicodeScalars.filter {
            !((0x64B...0x65F).contains($0.value) || $0.value == 0x670 || $0.value == 0x640 || (0x300...0x36F).contains($0.value)
                || "؟?.,،!".unicodeScalars.contains($0))
        }
        return String(String.UnicodeScalarView(bare)).replacingOccurrences(of: "ى", with: "ي").replacingOccurrences(of: "ة", with: "ه")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Compares words, in Arabic and English.
enum Match {
    private static let small: Set<String> = [
        "the", "and", "for", "are", "was", "were", "with", "that", "this", "from", "what", "who", "when", "where", "how", "why", "which",
        "does", "did", "do", "is", "it", "in", "on", "of", "to", "an", "at", "by", "or", "be", "true", "has", "have", "about", "can",
        "will", "latest", "news", "me", "my", "من", "في", "علي", "الي", "عن", "ما", "ماذا", "هل", "متي", "اين", "كيف", "كم", "هو", "هي",
        "هذا", "هذه", "التي", "الذي", "ان", "او", "مع", "بعد", "قبل", "اخر", "اخبار", "لماذا", "كان", "تم", "صحيح"
    ]
    private static func bare(_ word: String) -> String {
        var w = word
        if w.isArabic {
            for p in ["وال", "بال", "كال", "فال", "لل", "ال"] where w.hasPrefix(p) && w.count - p.count > 2 {
                w.removeFirst(p.count); break
            }
            for s in ["ات", "ين", "ون", "ها", "يه", "ه", "ي"] where w.hasSuffix(s) && w.count - s.count > 2 { w.removeLast(s.count); break }
        } else {
            for s in ["ing", "ed", "es", "s"] where w.hasSuffix(s) && w.count - s.count > 3 { w.removeLast(s.count); break }
        }
        return w
    }
    private static let gaps = CharacterSet.alphanumerics.inverted
    static func words(_ text: String) -> Set<String> {
        let plain = text.plain.replacingOccurrences(of: "[أإآ]", with: "ا", options: .regularExpression)
        return Set(plain.components(separatedBy: gaps).filter { ($0.count > 1 || Int($0) != nil) && !small.contains($0) }.map(bare))
    }
    /// A word down to its strong letters, so تستضيف and استضافة match.
    private static func core(_ word: String) -> String {
        guard word.isArabic else { return word }
        let c = word.filter { !"اأإآويىئؤءةهتنم".contains($0) }.reduce(into: "") { if $0.last != $1 { $0.append($1) } }
        return c.count > 1 ? c : word
    }
    /// The words of the first that the second never uses.
    static func missing(_ a: String, in b: String) -> [String] {
        let there = words(b), cores = Set(there.map(core)),
            filler: Set<String> = ["break", "news", "urgent", "عاجل", "خبر", "صحيح", "real", "fact", "check", "حقا", "فعلا", "ان"]
        return words(a).subtracting(there).filter {
            !filler.contains($0)
                && {
                    let c = core($0); return !cores.contains { $0 == c || c.isArabic && $0.contains(c) }
                }($0)
        }.sorted()
    }
    /// How much of the first is in the second, from 0 to 1.
    static func share(_ a: Set<String>, _ b: Set<String>) -> Double { a.isEmpty ? 0 : Double(a.intersection(b).count) / Double(a.count) }
    static func lines(_ text: String, least: Int = 12) -> [String] {
        text.replacingOccurrences(
            of: "(?<!\\b(?:Jan|Feb|Mar|Apr|Jun|Jul|Aug|Sep|Sept|Oct|Nov|Dec|Mr|Mrs|Dr|St|No|vs|Inc|Co|[A-Z]))([.!؟?])\\s+", with: "$1\n",
            options: .regularExpression
        ).components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.map {
            $0.hasSuffix(" …") ? String($0.dropLast(2)) : $0
        }.filter { $0.count > least }
    }
    /// The line of a source that is closest to a point. It is copied as it is, never written by a model.
    static func quote(_ point: String, title: String, text: String) -> String? {
        let wanted = words(point), best = (lines(text) + [title]).map { ($0, share(wanted, words($0))) }.max { $0.1 < $1.1 }
        guard let best, best.1 >= 0.2, best.0.count <= 420 else { return nil }
        return best.0
    }
    static func cut(_ text: String, _ most: Int) -> String {
        let w = text.split(whereSeparator: \.isWhitespace); return w.prefix(most).joined(separator: " ") + (w.count > most ? " …" : "")
    }

    // MARK: Reading a long text

    private static func short(_ line: String) -> [String] {
        let w = line.split(separator: " "); if w.count <= 90 { return [String(line.prefix(2000))] }
        return stride(from: 0, to: w.count, by: 60).map { String(w[$0..<min($0 + 60, w.count)].joined(separator: " ").prefix(2000)) }
    }
    /// A text in pieces of about fifty words. Lines stay whole.
    static func pieces(_ text: String, _ size: Int = 50) -> [String] {
        var out: [String] = [], now: [String] = [], n = 0
        for line in text.components(separatedBy: .newlines) {
            // One very long line is cut where its sentences end, and a sentence without an end after sixty words.
            for part in (line.count > 500 ? lines(line, least: 0) : [line]).flatMap(short) {
                let t = part.trimmingCharacters(in: .whitespaces), w = t.split(separator: " ").count
                guard w > 0 else { continue }
                if n > 0 && n + w > size * 3 / 2 { out.append(now.joined(separator: "\n")); now = []; n = 0 }
                now.append(t); n += w
                if n >= size { out.append(now.joined(separator: "\n")); now = []; n = 0 }
            }
        }
        if n > 3 { out.append(now.joined(separator: "\n")) }
        return out
    }
    /// How rare each word is in the pieces: a word that is everywhere says little.
    static func weights(_ wanted: Set<String>, in pieces: [Set<String>]) -> [String: Double] {
        wanted.reduce(into: [:]) { out, w in
            let n = pieces.reduce(0) { $0 + ($1.contains(w) ? 1 : 0) }; out[w] = n == 0 ? 0 : log(1 + Double(pieces.count) / Double(n))
        }
    }
    static func score(_ piece: Set<String>, _ weights: [String: Double]) -> Double {
        weights.reduce(0) { $0 + (piece.contains($1.key) ? $1.value : 0) }
    }
}

enum Say {
    private static func dates(_ id: String, _ form: String) -> DateFormatter {
        let f = DateFormatter(); f.locale = Locale(identifier: id); f.calendar = Calendar(identifier: .gregorian); f.dateFormat = form
        return f
    }
    private static let long = (dates("en_GB", "d MMM yyyy"), dates("ar_SA@numbers=latn", "d MMMM yyyy")),
        short = dates("en_US_POSIX", "yyyy-MM-dd"), clock = (dates("en_US", "h:mm a"), dates("ar_SA@numbers=latn", "h:mm a"))
    /// The answers write 2034 in both languages, so the app does too.
    static func number(_ n: Int) -> Two { Two("\(n)") }
    /// 0.4, 7, 82
    static func seconds(_ ms: Double) -> Two {
        let s = ms / 1000; return Two(s < 9.95 && s >= 0.05 ? String(format: "%.1f", s) : "\(Int(s.rounded()))")
    }
    static func percent(_ part: Double) -> Two { let n = number(Int(part * 100)); return Two(n.en + "%", n.ar + "٪") }
    static func day(_ date: Date) -> Two { Two(long.0.string(from: date), long.1.string(from: date)) }
    static func day(_ text: String) -> Two { short.date(from: text).map(day) ?? Two(text) }
    static func time(_ date: Date) -> Two { Two(clock.0.string(from: date), clock.1.string(from: date)) }
    static func sources(_ n: Int) -> Two {
        Two("\(n) source\(n == 1 ? "" : "s")", n == 1 ? "مصدر واحد" : n == 2 ? "مصدران" : "\(number(n).ar) \((3...10).contains(n % 100) ? "مصادر" : "مصدرًا")")
    }
    static func pages(_ n: Int) -> Two {
        Two("\(n) page\(n == 1 ? "" : "s")", n == 1 ? "صفحة واحدة" : n == 2 ? "صفحتان" : "\(number(n).ar) \((3...10).contains(n % 100) ? "صفحات" : "صفحة")")
    }
    static func parts(_ n: Int) -> Two {
        Two("\(n) part\(n == 1 ? "" : "s")", n == 1 ? "جزء واحد" : n == 2 ? "جزآن" : "\(number(n).ar) أجزاء")
    }
    static func sites(_ n: Int) -> Two { Two("\(n) site\(n == 1 ? "" : "s")", n == 1 ? "موقع واحد" : n == 2 ? "موقعان" : "\(number(n).ar) مواقع") }
    static func claims(_ n: Int) -> Two {
        Two("\(n) claim\(n == 1 ? "" : "s")", n == 1 ? "ادعاء واحد" : n == 2 ? "ادعاءان" : "\(number(n).ar) ادعاءات")
    }
    static func verdict(_ tone: Tone) -> Two {
        switch tone {
        case .yes: Two("True", "صحيح")
        case .no: Two("False", "غير صحيح")
        default: Two("Not confirmed", "غير مؤكد")
        }
    }
    static func facts(_ n: Int) -> Two {
        Two("\(n) fact\(n == 1 ? "" : "s")", n == 1 ? "حقيقة واحدة" : n == 2 ? "حقيقتان" : "\(number(n).ar) حقائق")
    }
}
