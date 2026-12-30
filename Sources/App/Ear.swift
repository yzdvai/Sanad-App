// Turns speech into text with Cohere Transcribe 2 Nano, through Ollama. The voice never leaves this Mac.
import Foundation

enum Ear {
    static let name = "Cohere Transcribe 2 Nano", size = "470 MB"
    private static let tag = "sanad-ear", get = "hf.co/ggml-org/cohere-transcribe-2.0-nano-GGUF:Q8_0"
    static func here(_ installed: [String: Int64]) -> Bool { installed[tag + ":latest"] != nil }
    /// It can't answer questions, so it is never in the list of models.
    static func owns(_ name: String) -> Bool { name.hasPrefix(tag) || name.contains("cohere-transcribe") }

    enum Bad: Error { case closed, missing, quiet, server, old, download, broken }

    /// Ollama can run it since version 0.40.23. This is asked before the download, not after.
    static func old() async -> Bool {
        guard let all = try? await ask("/api/version"), let version = all["version"] as? String else { return false }
        return early(version)
    }
    static func early(_ version: String) -> Bool {
        let now = version.prefix { $0.isNumber || $0 == "." }.split(separator: ".").compactMap { Int($0) }
        return now.count == 3 && now.lexicographicallyPrecedes([0, 40, 23])
    }
    /// Downloads it once. Ollama guesses its prompt wrong, so it is added again with the right one.
    static func prepare(_ step: @escaping @MainActor (Double) -> Void) async throws {
        if await old() { throw Bad.old }
        do { try await Brain.pull(get, step) } catch Trouble.broken(let why) { throw reason(why) == .old ? Bad.old : .download } catch let
            why as URLError
        { throw why.code == .cannotConnectToHost ? Bad.server : .download }
        _ = try await ask(
            "/api/create",
            "{\"model\":\"\(tag)\",\"from\":\"\(get)\",\"template\":\(Brain.q("{{ .Prompt }}<|startofcontext|><|startoftranscript|><|pnc|>{{ .System }}")),\"parameters\":{\"temperature\":0,\"num_ctx\":2048,\"num_predict\":500,\"stop\":[\"<|endoftext|>\"]},\"stream\":false}"
        )
        try await load()
    }
    /// It loads while a person speaks, so the words come right after.
    static func load() async throws { _ = try await ask("/api/generate", "{\"model\":\"\(tag)\",\"stream\":false,\"keep_alive\":\"90s\"}") }
    /// The words that were said, in the language they were said in.
    static func write(_ voice: [Int16]) async throws -> String {
        var said: [String] = []
        let parts = pieces(voice)
        for (i, part) in parts.enumerated() {
            // On a small Mac its memory goes straight back, for the model that answers.
            let all = try await ask(
                "/api/chat",
                "{\"model\":\"\(tag)\",\"stream\":false,\"keep_alive\":\"\(Brain.small && i == parts.count - 1 ? 0 : 300)s\",\"messages\":[{\"role\":\"system\",\"content\":\"<|clean|><|unklang|>\"},{\"role\":\"user\",\"content\":\"\",\"images\":[\"\(wav(part).base64EncodedString())\"]}]}"
            )
            said.append(((all["message"] as? [String: Any])?["content"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
        }
        var text = said.filter { !$0.isEmpty }.joined(separator: " ")
        // As if it was typed: a question keeps its mark, a last full stop goes.
        while text.hasSuffix(".") { text.removeLast() }
        guard text.contains(where: \.isLetter) else { throw Bad.quiet }
        return text
    }
    private static func ask(_ path: String, _ body: String? = nil) async throws -> [String: Any] {
        do {
            let (data, _) = try await URLSession.shared.data(for: Brain.request(path, body, wait: 120))
            let all = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
            if let why = all["error"] as? String { throw reason(why) }
            return all
        } catch let why as URLError {
            if why.code == .cancelled { throw CancellationError() }; throw why.code == .cannotConnectToHost ? Bad.server : Bad.broken
        }
    }

    private static func reason(_ why: String) -> Bad {
        ["architecture", "newer version", "load model", "unsupported"].contains(where: why.lowercased().contains) ? .old : .broken
    }

    // MARK: Sound: 16,000 numbers a second

    static let rate = 16000
    private static let step = rate / 20
    /// The sound inside a WAV file.
    static func samples(_ file: Data) -> [Int16] {
        let b = [UInt8](file); var at = 12
        func number(_ i: Int) -> Int { (0..<4).reduce(0) { $0 | Int(b[i + $1]) << (8 * $1) } }
        while at + 8 <= b.count {
            let size = number(at + 4), from = at + 8
            if b[at..<at + 4].elementsEqual("data".utf8) {
                let to = min(b.count, size == 0 ? b.count : from + size)
                return stride(from: from, to: to - 1, by: 2).map { Int16(bitPattern: UInt16(b[$0]) | UInt16(b[$0 + 1]) << 8) }
            }
            at = from + size + size % 2
        }
        return []
    }
    static func wav(_ sound: [Int16]) -> Data {
        var d = Data()
        func put(_ s: String) { d.append(contentsOf: s.utf8) }
        func put(_ n: Int, _ bytes: Int) { for i in 0..<bytes { d.append(UInt8(n >> (8 * i) & 255)) } }
        put("RIFF"); put(36 + sound.count * 2, 4); put("WAVEfmt "); put(16, 4); put(1, 2); put(1, 2); put(rate, 4); put(rate * 2, 4)
        put(2, 2); put(16, 2); put("data"); put(sound.count * 2, 4)
        for s in sound { put(Int(UInt16(bitPattern: s)), 2) }
        return d
    }
    /// How loud each twentieth of a second is, in decibels. 0 is the loudest.
    static func loud(_ sound: [Int16]) -> [Float] {
        stride(from: 0, to: sound.count - step + 1, by: step).map { (i: Int) -> Float in
            var sum: Float = 0
            for s in sound[i..<i + step] { sum += Float(s) * Float(s) }
            return 10 * log10(max(1, sum / Float(step)) / (32768 * 32768))
        }
    }
    /// The part with a voice in it. A quiet voice counts too: what matters is how far it is above the room. Nothing when there is none: from silence, the model makes words up.
    static func voice(_ sound: [Int16]) -> [Int16]? {
        let all = loud(sound); guard !all.isEmpty else { return nil }
        let line = max(all.sorted()[all.count / 10] + 10, -72), spoken = all.indices.filter { all[$0] > line }
        guard spoken.count >= 6, let first = spoken.first, let last = spoken.last else { return nil }
        return Array(sound[max(0, first - 6) * step..<min(all.count, last + 9) * step])
    }
    /// The model takes about 35 seconds at once. Longer speech is cut where it is quietest.
    static func pieces(_ sound: [Int16]) -> [[Int16]] {
        var out: [[Int16]] = [], rest = sound[...]
        while rest.count > 30 * rate {
            let all = loud(Array(rest.prefix(30 * rate))),
                cut = (300..<all.count - 2).min { all[$0 - 2...$0 + 2].reduce(0, +) < all[$1 - 2...$1 + 2].reduce(0, +) } ?? 599
            out.append(Array(rest.prefix(cut * step))); rest = rest.dropFirst(cut * step)
        }
        return out + [Array(rest)]
    }
    /// Hears when a person has finished: a voice, then two quiet seconds.
    struct Turn {
        private var floor: Float = -45, spoken = 0.0, quiet = 0.0
        private(set) var time = 0.0
        /// Nobody spoke in the first seconds.
        var empty: Bool { spoken < 0.2 && time > 8 }
        var over: Bool { spoken >= 0.2 && quiet > 2 || time > 60 }
        /// How far the voice is above the room, from 0 to 1. A quiet voice moves the bars too.
        func height(_ now: Float) -> Double { Double(min(1, max(0, (now - floor - 6) / 30))) }
        mutating func hear(_ now: Float, _ seconds: Double) {
            floor = min(max(now, -80), floor + Float(seconds)); time += seconds
            if now > max(floor + 12, -65) { spoken += seconds; quiet = 0 } else if now < max(floor + 9, -68) { quiet += seconds }
        }
    }
}
