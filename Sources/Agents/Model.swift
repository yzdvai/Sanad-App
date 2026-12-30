// Talks to the models on this Mac, through Ollama. Nothing here leaves the computer.
import Foundation

#if canImport(AppKit)
    import AppKit
#else
    import FoundationNetworking
#endif

/// Why Sanad can't answer. Each one says what to do.
enum Trouble: Error, Equatable {
    case server, missing(String), big(String), offline, key, spent, broken(String)
    var title: Two {
        switch self {
        case .server: Two("Ollama is not open", "برنامج Ollama غير مفتوح")
        case .missing(let name): Two("\(name) is not on this Mac", "\(name) غير موجود على هذا الجهاز")
        case .big(let name): Two("\(name) is too large for this Mac", "\(name) أكبر من ذاكرة هذا الجهاز")
        case .offline: Two("No internet", "لا يوجد اتصال بالإنترنت")
        case .key: Two("Web search needs a key", "البحث في الويب يحتاج مفتاحًا")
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
        case .server: Two("Install or open Ollama, then try again.", "ثبّت Ollama أو افتحه، ثم حاول مرة أخرى.")
        case .missing: Two("Download it in Settings.", "نزّله من الإعدادات.")
        case .big: Two("Pick a smaller model in Settings.", "اختر نموذجًا أصغر من الإعدادات.")
        case .offline: Two("Sanad needs it to search. A file on this Mac works without it.", "يحتاجه سند للبحث. أما ملفاتك فتعمل من دونه.")
        case .key: Two("Add your free Tavily key in Settings.", "أضف مفتاح Tavily المجاني من الإعدادات.")
        case .spent: Two("Tavily gives new ones every month.", "يجددها Tavily كل شهر.")
        case .broken(let why): Two(why, why)
        }
    }
}
/// Counts tokens while a model writes. Reading it draws nothing by itself.
final class Meter: @unchecked Sendable { var tokens = 0 }

enum Brain {
    static let home = "http://127.0.0.1:11434"
    /// The models Sanad was tested with, best first: the name on the screen, how Ollama calls it, what to download, and the memory a Mac needs for it, in GB. Without a download, it is used only when it is already here.
    static let list: [(name: String, tags: [String], get: String?, size: String, needs: Int)] = [
        ("Gemma 4 E2B", ["gemma4:e2b"], "gemma4:e2b-it-qat", "4.3 GB", 8),
        ("Gemma 4 E4B", ["gemma4:e4b"], "gemma4:e4b-it-qat", "6.1 GB", 16), ("Qwen3.5 4B", ["qwen3.5:4b"], "qwen3.5:4b", "3.4 GB", 16),
        ("Qwen3 4B", ["qwen3:4b-instruct", "qwen3:4b"], nil, "", 8), ("Gemma 3 4B", ["gemma3:4b"], nil, "", 8)
    ]
    private static let memory = Int(ProcessInfo.processInfo.physicalMemory >> 30)
    /// The ones that can be downloaded for this Mac.
    static var offers: [String] { list.filter { $0.get != nil && $0.needs <= memory }.map(\.name) }
    static let best = list[0].name
    static func tag(_ name: String, in installed: [String: Int64]) -> String? {
        guard let one = list.first(where: { $0.name == name }) else { return installed[name] == nil ? nil : name }
        for start in one.tags {
            if let found = installed.keys.sorted().first(where: {
                $0.lowercased().hasPrefix(start) || $0.lowercased().contains("/" + start)
            }) {
                return found
            }
        }
        return nil
    }
    /// Models in Ollama that have no name of ours.
    static func others(_ installed: [String: Int64]) -> [String] {
        let ours = Set(list.compactMap { tag($0.name, in: installed) })
        return installed.keys.filter { !ours.contains($0) && !$0.contains("embed") && !Ear.owns($0) }.sorted()
    }
    /// Whether a model of this size leaves enough memory for the rest of the Mac.
    static func fits(_ bytes: Int64) -> Bool { Double(bytes) * 1.1 <= Double(ProcessInfo.processInfo.physicalMemory) * 0.7 }

    static func request(_ path: String, _ body: String? = nil, wait: Double = 300) -> URLRequest {
        var r = URLRequest(url: URL(string: home + path)!, timeoutInterval: wait)
        if let body {
            r.httpMethod = "POST"; r.httpBody = Data(body.utf8); r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return r
    }
    /// What is installed, with its size. Nil when Ollama is closed. Ollama's cloud models are left out: they don't run here.
    static func installed() async -> [String: Int64]? {
        guard let (data, _) = try? await URLSession.shared.data(for: request("/api/tags", wait: 4)),
            let all = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let models = all["models"] as? [[String: Any]]
        else { return nil }
        var found: [String: Int64] = [:]
        for m in models {
            if let name = m["name"] as? String, !name.contains("cloud"), m["remote_host"] == nil {
                found[name] = (m["size"] as? NSNumber)?.int64Value ?? 0
            }
        }
        return found
    }
    /// Opens Ollama, and waits a little for it.
    @MainActor static func wake() async -> [String: Int64]? {
        if let now = await installed() { return now }
        #if canImport(AppKit)
            guard
                let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.electron.ollama")
                    ?? ["/Applications/Ollama.app"].map(URL.init(fileURLWithPath:)).first(where: {
                        FileManager.default.fileExists(atPath: $0.path)
                    })
            else { return nil }
            // Without its window. If it is still starting, opening it again would show the window.
            if NSRunningApplication.runningApplications(withBundleIdentifier: "com.electron.ollama").isEmpty {
                let quiet = NSWorkspace.OpenConfiguration(); quiet.activates = false; quiet.arguments = ["hidden"]
                _ = try? await NSWorkspace.shared.openApplication(at: app, configuration: quiet)
            }
        #endif
        for _ in 0..<20 {
            try? await Task.sleep(for: .milliseconds(500)); if Task.isCancelled { return nil }
            if let now = await installed() { return now }
        }
        return nil
    }
    /// Gives the memory of a loaded model back to the Mac, when Sanad closes.
    static func rest(_ tag: String) {
        let done = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: request("/api/generate", "{\"model\":\(q(tag)),\"keep_alive\":0}", wait: 1)) { _, _, _ in
            done.signal()
        }.resume()
        _ = done.wait(timeout: .now() + 1)
    }
    /// Downloads a model, and says how far it is.
    static func pull(_ tag: String, _ step: @escaping @MainActor (Double) -> Void) async throws {
        let (bytes, _) = try await URLSession.shared.bytes(for: request("/api/pull", "{\"model\":\(q(tag))}", wait: 3600))
        // A model comes in a few files, one after another. They count as one download.
        let size = list.first { $0.get == tag }.flatMap { Double($0.size.prefix { $0 != " " }) }.map { $0 * 1e9 } ?? 0
        var files: [String: (done: Double, total: Double)] = [:], far = 0.0
        for try await line in bytes.lines {
            guard let part = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any] else { continue }
            if let why = part["error"] as? String { throw Trouble.broken(why) }
            guard let file = part["digest"] as? String, let done = (part["completed"] as? NSNumber)?.doubleValue,
                let total = (part["total"] as? NSNumber)?.doubleValue
            else { continue }
            files[file] = (done, total)
            let all = files.values.reduce(0) { $0 + $1.total }
            if max(all, size) > 1e8 { far = max(far, files.values.reduce(0) { $0 + $1.done } / max(all, size)); await step(min(far, 1)) }
        }
    }

    /// How much a model can read at once. Less on a small Mac, to save memory.
    static let room = ProcessInfo.processInfo.physicalMemory > 12 << 30 ? 8192 : 4096
    static var small: Bool { room < 8000 }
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
            t = ["<start_of_turn>", "<end_of_turn>", "<tool_call>", "</tool_response>", "<think>", "<bos>", "<eos>"].reduce(
                t.replacingOccurrences(of: "<|", with: "< |").replacingOccurrences(of: "|>", with: "| >")
            ) { $0.replacingOccurrences(of: $1, with: "") }
        }
        return t
    }
    private static func thinks(_ tag: String) -> Bool { !tag.contains("instruct") }
    static func turn(_ who: String, _ text: String) -> String { "<|im_start|>\(who)\n\(text)<|im_end|>\n" }
    static func reply(_ tag: String) -> String { "<|im_start|>assistant\n" + (thinks(tag) ? "<think>\n\n</think>\n\n" : "") }

    /// One answer. `schema` makes the model fill in a form, in the order it is written.
    static func say(
        _ tag: String, system: String, user: String, schema: String? = nil, tokens: Int = 300, meter: Meter
    ) async throws -> String {
        let form = schema.map { ",\"format\":\($0)" } ?? "", settings = "\"num_ctx\":\(room),\"temperature\":0,\"num_predict\":\(tokens)"
        // Qwen gets its own chat format, so a converted model works the same as the original.
        if tag.lowercased().contains("qwen") {
            return try await raw(tag, turn("system", system) + turn("user", safe(user)) + reply(tag), form, settings, meter)
        }
        return try await stream(
            "/api/chat",
            "{\"model\":\(q(tag)),\"think\":false,\"keep_alive\":\"\(small ? 4 : 10)m\",\"options\":{\(settings)},\"messages\":[{\"role\":\"system\",\"content\":\(q(system))},{\"role\":\"user\",\"content\":\(q(safe(user)))}]\(form)}",
            tag, meter)
    }
    static func raw(_ tag: String, _ prompt: String, _ form: String = "", _ settings: String? = nil, _ meter: Meter) async throws -> String
    {
        try await stream(
            "/api/generate",
            "{\"model\":\(q(tag)),\"raw\":true,\"keep_alive\":\"\(small ? 4 : 10)m\",\"options\":{\(settings ?? "\"num_ctx\":\(room),\"temperature\":0,\"num_predict\":300"),\"stop\":[\"<|im_end|>\"]},\"prompt\":\(q(prompt))\(form)}",
            tag, meter)
    }
    private static func stream(_ path: String, _ body: String, _ tag: String, _ meter: Meter) async throws -> String {
        let before = meter.tokens
        do {
            let (bytes, answer) = try await URLSession.shared.bytes(for: request(path, body))
            var text = ""
            for try await line in bytes.lines {
                guard let part = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any] else { continue }
                if let why = part["error"] as? String {
                    throw (answer as? HTTPURLResponse)?.statusCode == 404 ? Trouble.missing(tag) : Trouble.broken(why)
                }
                text += part["response"] as? String ?? (part["message"] as? [String: Any])?["content"] as? String ?? ""
                meter.tokens += 1
                if part["done"] as? Bool == true { meter.tokens = before + ((part["eval_count"] as? NSNumber)?.intValue ?? 0) }
            }
            return text
        } catch let why as URLError {
            if why.code == .cancelled || Task.isCancelled { throw CancellationError() }
            throw why.code == .cannotConnectToHost ? Trouble.server : Trouble.broken(why.localizedDescription)
        }
    }
    /// A filled-in form. A cut-off one is asked for once more, with more room.
    static func form(
        _ tag: String, system: String, user: String, _ schema: String, tokens: Int = 300, meter: Meter
    ) async throws -> [String: Any] {
        for limit in [tokens, tokens * 2] {
            let text = try await say(tag, system: system, user: user, schema: schema, tokens: limit, meter: meter)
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
        "{\"type\":\"object\",\"properties\":{\(fields.map { "\(Brain.q($0.0)):\($0.1)" }.joined(separator: ","))},\"required\":[\(fields.map { Brain.q($0.0) }.joined(separator: ","))]}"
    }
}
