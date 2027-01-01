// Turns speech into text with Cohere Transcribe 2 Nano, in the same engine as the other model. The voice never leaves this Mac.
import Foundation

enum Ear {
    static let name = "Cohere Transcribe 2 Nano"
    /// Two files: one writes, and one hears.
    static let shelf = Shelf(files: [
        .init(
            name: "cohere-transcribe-2.0-nano-Q8_0.gguf", from: "ggml-org/cohere-transcribe-2.0-nano-GGUF/resolve/main", bytes: 89_564_544,
            sum: "f74c2d3aad7fd4d21a35d4f073c52f773174f23f08e45714310defbc5ca711b7"),
        .init(
            name: "mmproj-cohere-transcribe-2.0-nano-Q8_0.gguf", from: "ggml-org/cohere-transcribe-2.0-nano-GGUF/resolve/main",
            bytes: 383_457_888, sum: "8d63b09ac86cea21f190e35a3e7dabd0a1357499590fa9c7984c6e72c51ef90c")
    ])
    static let size = "470 MB"
    static var here: Bool { shelf.paths != nil }

    enum Bad: Error { case closed, missing, quiet, download, full, broken }

    /// It loads while a person speaks, so the words come right after.
    @discardableResult static func load() async throws -> Engine.Line {
        guard let files = shelf.paths else { throw Bad.download }
        do { return try await Engine.ear.open(["-m", files[0], "--mmproj", files[1], "-np", "1", "-c", "2048", "--no-warmup"]) } catch {
            throw error is CancellationError ? error : Bad.broken
        }
    }
    /// The words that were said, in the language they were said in.
    static func write(_ voice: [Int16]) async throws -> String {
        let line = try await load()
        await Engine.ear.begin()
        var said: [String] = []
        do { for part in pieces(voice) { said.append(try await ask(line, part)) } } catch { await done(); throw error }
        await done()
        var text = said.filter { !$0.isEmpty }.joined(separator: " ")
        // As if it was typed: a question keeps its mark, a last full stop goes.
        while text.hasSuffix(".") { text.removeLast() }
        guard text.contains(where: \.isLetter) else { throw Bad.quiet }
        return text
    }
    /// On a small Mac its memory goes straight back, for the model that answers.
    private static func done() async { await Engine.ear.end(); if Brain.small { await Engine.ear.stop() } }
    private static func ask(_ line: Engine.Line, _ sound: [Int16]) async throws -> String {
        var r = Engine.request(line, "/v1/audio/transcriptions", nil, wait: 120); let mark = "sanad-\(UUID().uuidString)"
        r.httpMethod = "POST"; r.setValue("multipart/form-data; boundary=\(mark)", forHTTPHeaderField: "Content-Type")
        var body = Data()
        for (name, value) in [("temperature", "0"), ("max_tokens", "500")] {
            body.append(Data("--\(mark)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))
        }
        body.append(
            Data("--\(mark)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"voice.wav\"\r\nContent-Type: audio/wav\r\n\r\n".utf8))
        body.append(wav(sound)); body.append(Data("\r\n--\(mark)--\r\n".utf8)); r.httpBody = body
        do {
            let (data, answer) = try await URLSession.shared.data(for: r)
            guard (answer as? HTTPURLResponse)?.statusCode == 200,
                let all = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let text = all["text"] as? String
            else { throw Bad.broken }
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch let why as URLError { throw why.code == .cancelled ? CancellationError() : Bad.broken }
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
