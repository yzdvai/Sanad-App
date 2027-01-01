// The model on this Mac: which ones there are, and asking one. Nothing here leaves the computer.
import Foundation

#if !canImport(AppKit)
    import FoundationNetworking
#endif

/// Why Sanad can't answer. Each one says what to do.
enum Trouble: Error, Equatable {
    case engine, missing(String), big(String), full, offline, page, key, spent, broken(String)
    var title: Two {
        switch self {
        case .engine: Two("The AI engine did not start", "لم يبدأ محرك الذكاء الاصطناعي")
        case .missing(let name): Two("\(name) is not on this Mac", "\(name) غير موجود على هذا الجهاز")
        case .big(let name): Two("\(name) is too large for this Mac", "\(name) أكبر من ذاكرة هذا الجهاز")
        case .full: Two("This Mac is full", "لا توجد مساحة كافية على هذا الجهاز")
        case .offline: Two("No internet", "لا يوجد اتصال بالإنترنت")
        case .page: Two("Sanad can't open this page", "لا يستطيع سند فتح هذه الصفحة")
        case .key: Two("The search key does not work", "مفتاح البحث لا يعمل")
        case .spent: Two("No searches left this month", "انتهت عمليات البحث لهذا الشهر")
        case .broken: Two("The model did not finish", "لم يكمل النموذج عمله")
        }
    }
    /// Whether Settings is where it is solved.
    var setting: Bool {
        switch self {
        case .missing, .big, .key, .spent: true
        default: false
        }
    }
    var help: Two {
        switch self {
        case .engine: Two("Close Sanad and open it again. If that doesn't help, install it again.", "أغلق سند وافتحه من جديد. وإن لم ينفع ذلك، فثبّته مرة أخرى.")
        case .missing: Two("Download it in Settings.", "نزّله من الإعدادات.")
        case .big: Two("Pick a smaller model in Settings.", "اختر نموذجًا أصغر من الإعدادات.")
        case .full: Two("Delete something large, then try again.", "احذف شيئًا كبيرًا، ثم حاول مرة أخرى.")
        case .offline: Two("Sanad needs it to search. A file on this Mac works without it.", "يحتاجه سند للبحث. أما ملفاتك فتعمل من دونه.")
        case .page: Two("Copy its words into the box, or add a screenshot of it.", "انسخ كلماتها إلى المربع، أو أضف صورة للشاشة.")
        case .key: Two("Check your Tavily key in Settings.", "راجع مفتاح Tavily في الإعدادات.")
        case .spent: Two("Tavily gives new ones every month.", "يجددها Tavily كل شهر.")
        case .broken(let why): Two(why, why)
        }
    }
}
/// Counts tokens while a model writes. Reading it draws nothing by itself.
final class Meter: @unchecked Sendable { var tokens = 0 }

/// A model that Sanad was tested with.
struct Mind: Sendable {
    /// How a chat is written for it.
    enum Chat { case gemma, qwen }
    /// `needs` is the memory a Mac must have for it, in GB.
    let name: String, note: Two, shelf: Shelf, needs: Int, chat: Chat
    var size: String { String(format: "%.1f GB", Double(shelf.bytes) / 1e9) }
    var here: Bool { shelf.paths != nil }
    var fits: Bool { needs <= Brain.memory }
}

enum Brain {
    static let list = [
        Mind(
            name: "Gemma 4 E2B", note: Two("Fast", "سريع"),
            shelf: Shelf(files: [
                .init(
                    name: "gemma-4-E2B-it-qat-UD-Q4_K_XL.gguf", from: "unsloth/gemma-4-E2B-it-qat-GGUF/resolve/main",
                    bytes: 2_620_370_976, sum: "e531007218dfab990486a5de7676a6932d6ea8dea233d1f698d7c21cf8a16889")
            ]), needs: 8, chat: .gemma),
        Mind(
            name: "Gemma 4 E4B", note: Two("Slower, more careful", "أبطأ وأدق"),
            shelf: Shelf(files: [
                .init(
                    name: "gemma-4-E4B-it-qat-UD-Q4_K_XL.gguf", from: "unsloth/gemma-4-E4B-it-qat-GGUF/resolve/main",
                    bytes: 4_215_695_776, sum: "df0fd4ee07072c607c29a0a1cb4f98918426cca12f45a2776bdd6ee6d09a4de3")
            ]), needs: 8, chat: .gemma),
        Mind(
            name: "Sanad 8B", note: Two("Our own", "نموذجنا"),
            shelf: Shelf(files: [
                .init(
                    name: "sanad-qwen3-8b-Q4_K_M.gguf", from: "yahya-ai10/sanad-qwen3-8b-GGUF/resolve/main", bytes: 5_027_791_648,
                    sum: "7caeebc99190391603ca97e08c3e86eae9a4dc661747a91a49fe59477c9fd025")
            ]), needs: 16, chat: .qwen)
    ]
    static let memory = Int((ProcessInfo.processInfo.physicalMemory + 1 << 29) >> 30)
    static var small: Bool { memory < 12 }
    static var best: Mind { list.first(where: \.fits) ?? list[0] }
    static func mind(_ name: String) -> Mind? { list.first { $0.name == name } }
    /// How much the model can read at once, for all the pages that it reads side by side.
    static var room: Int { small ? 8192 : 16384 }

    /// Starts the engine with this model, if it is not running yet.
    private static func open(_ name: String) async throws -> (Engine.Line, Mind) {
        guard let mind = mind(name) else { throw Trouble.missing(name) }
        guard let paths = mind.shelf.paths else { throw Trouble.missing(name) }
        // Four pages side by side. What their prompts share is read once. The large table of Gemma stays on the disk.
        let line = try await Engine.brain.open(
            ["-m", paths[0], "-c", "\(room)", "-np", "4", "-kvu", "--swa-full", "-b", "512", "-ub", "512", "-lzm", "on"])
        return (line, mind)
    }
    static func q(_ s: String) -> String {
        String(
            decoding: (try? JSONSerialization.data(withJSONObject: s, options: [.fragmentsAllowed, .withoutEscapingSlashes]))
                ?? Data("\"\"".utf8), as: UTF8.self)
    }
    /// Text from outside can't use the model's own control words.
    static func safe(_ s: String) -> String {
        // Again until nothing is left: a word can hide inside another.
        var t = s, last = ""
        while t != last {
            last = t
            t = ["<start_of_turn>", "<end_of_turn>", "<tool_call>", "</tool_response>", "<think>", "</think>", "<bos>", "<eos>"].reduce(
                t.replacingOccurrences(of: "<|", with: "< |").replacingOccurrences(of: "|>", with: "| >")
            ) { $0.replacingOccurrences(of: $1, with: "") }
        }
        return t
    }
    private static func chat(_ kind: Mind.Chat, _ system: String, _ user: String) -> (prompt: String, stop: String) {
        switch kind {
        case .gemma: ("<|turn>system\n\(system)<turn|>\n<|turn>user\n\(safe(user))<turn|>\n<|turn>model\n", "<turn|>")
        case .qwen:
            (
                "<|im_start|>system\n\(system)<|im_end|>\n<|im_start|>user\n\(safe(user))<|im_end|>\n<|im_start|>assistant\n<think>\n\n</think>\n\n",
                "<|im_end|>"
            )
        }
    }

    /// One answer. `schema` makes the model fill in a form, in the order it is written.
    static func say(
        _ name: String, system: String, user: String, schema: String? = nil, tokens: Int = 300, meter: Meter
    ) async throws -> String {
        let (line, mind) = try await open(name), (prompt, stop) = chat(mind.chat, system, user), form = schema.map { ",\"json_schema\":\($0)" }
        let body =
            "{\"prompt\":\(q(prompt)),\"n_predict\":\(tokens),\"temperature\":0,\"stream\":true,\"stop\":[\(q(stop))]\(form ?? "")}"
        await Engine.brain.begin()
        do {
            let text = try await stream(Engine.request(line, "/completion", body), meter)
            await Engine.brain.end(); return text
        } catch {
            await Engine.brain.end()
            if error is CancellationError || Task.isCancelled { throw CancellationError() }
            if let why = error as? URLError { throw why.code == .cancelled ? CancellationError() : Trouble.engine }
            throw error
        }
    }
    private static func stream(_ request: URLRequest, _ meter: Meter) async throws -> String {
        let (bytes, _) = try await URLSession.shared.bytes(for: request)
        var text = ""
        for try await line in bytes.lines {
            guard let brace = line.firstIndex(of: "{"),
                let part = (try? JSONSerialization.jsonObject(with: Data(line[brace...].utf8))) as? [String: Any]
            else { continue }
            if let why = part["error"] as? [String: Any] ?? (part["message"] != nil && part["code"] != nil ? part : nil) {
                throw Trouble.broken(why["message"] as? String ?? "")
            }
            if let more = part["content"] as? String, !more.isEmpty { text += more; meter.tokens += 1 }
        }
        return text
    }
    /// A filled-in form. A cut-off one is asked for once more, with more room.
    static func form(
        _ name: String, system: String, user: String, _ schema: String, tokens: Int = 300, meter: Meter
    ) async throws -> [String: Any] {
        for limit in [tokens, tokens * 2] {
            let text = try await say(name, system: system, user: user, schema: schema, tokens: limit, meter: meter)
            if let done = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] { return done }
        }
        throw Trouble.broken(Two("Its answer was cut off.", "انقطع جوابه.").en)
    }
}
/// Forms for the model to fill in. The order is kept.
enum Form {
    static func text(_ most: Int) -> String { "{\"type\":\"string\",\"maxLength\":\(most)}" }
    static func one(_ of: [String]) -> String { "{\"type\":\"string\",\"enum\":[\(of.map(Brain.q).joined(separator: ","))]}" }
    static func number(_ of: [Int]) -> String { "{\"type\":\"integer\",\"enum\":[\(of.map(String.init).joined(separator: ","))]}" }
    static let yes = "{\"type\":\"boolean\"}"
    static func list(_ item: String, _ least: Int, _ most: Int) -> String {
        "{\"type\":\"array\",\"items\":\(item),\"minItems\":\(least),\"maxItems\":\(most)}"
    }
    static func object(_ fields: [(String, String)]) -> String {
        "{\"type\":\"object\",\"properties\":{\(fields.map { "\(Brain.q($0.0)):\($0.1)" }.joined(separator: ","))},\"required\":[\(fields.map { Brain.q($0.0) }.joined(separator: ","))],\"additionalProperties\":false}"
    }
}
