// What a computer without macOS needs: the key in a file, text files only, and answers from Ollama line by line.
import Foundation

extension Keys {
    /// For a computer without a screen, the key can also come from its settings.
    static var given: String? { ProcessInfo.processInfo.environment["TAVILY_API_KEY"].flatMap { $0.isEmpty ? nil : $0 } }
}

#if !canImport(AppKit)
    import FoundationNetworking

    /// The search key, in a file that only this user can read.
    enum Keys {
        private static let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".sanad/key")
        static func save(_ key: String) {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: file.path, contents: Data(key.utf8), attributes: [.posixPermissions: 0o600])
        }
        static func read() -> String? {
            let key = given ?? (try? String(contentsOf: file, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
            return key?.isEmpty == false ? key : nil
        }
    }
    extension Paper {
        static func takes(_ url: URL) -> Bool { ["txt", "md", "html", "htm", "csv"].contains(url.pathExtension.lowercased()) }
        static func read(_ url: URL) async throws -> Paper {
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { throw Bad.empty }
            let words = url.pathExtension.lowercased().hasPrefix("htm") ? page(text) : text,
                pieces = Match.pieces(words, 70).map { Piece(page: nil, text: $0, words: $0.split(whereSeparator: \.isWhitespace).count) }
            guard pieces.contains(where: { $0.words > 2 }) else { throw Bad.empty }
            return Paper(name: url.lastPathComponent, url: url, pieces: pieces)
        }
    }
    /// The microphone is only in the Mac app.
    enum Ear { static func owns(_ model: String) -> Bool { false } }
    struct Lines: AsyncSequence, AsyncIteratorProtocol {
        var lines: Lines { self }
        var left: [Substring]
        mutating func next() async throws -> String? { left.isEmpty ? nil : String(left.removeFirst()) }
        func makeAsyncIterator() -> Lines { self }
    }
    extension URLSession {
        private static let patient: URLSession = {
            let c = URLSessionConfiguration.ephemeral; c.timeoutIntervalForRequest = 3600; return URLSession(configuration: c)
        }()
        func bytes(for request: URLRequest) async throws -> (Lines, URLResponse) {
            // A small server can need minutes before its first word.
            var request = request; request.timeoutInterval = 3600
            let (all, answer) = try await Self.patient.data(for: request)
            return (Lines(left: String(decoding: all, as: UTF8.self).split(separator: "\n")), answer)
        }
    }
#endif
