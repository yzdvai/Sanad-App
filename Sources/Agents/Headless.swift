// What a computer without macOS needs: the key in a file, text files only, and answers that come as a whole.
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
            let pieces = pieces(url.pathExtension.lowercased().hasPrefix("htm") ? page(text) : text)
            guard pieces.contains(where: { $0.words > 2 }) else { throw Bad.empty }
            return Paper(name: url.lastPathComponent, url: url, pieces: pieces)
        }
    }
    struct Lines: AsyncSequence, AsyncIteratorProtocol {
        var lines: Lines { self }
        var left: [Substring]
        mutating func next() async throws -> String? { left.isEmpty ? nil : String(left.removeFirst()) }
        func makeAsyncIterator() -> Lines { self }
    }
    extension URLSession {
        /// Swift's own network code keeps a processor busy on Linux while it waits for the model, so curl asks the engine.
        func bytes(for request: URLRequest) async throws -> (Lines, URLResponse) {
            func safe(_ t: String) -> String { t.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") }
            let all = (request.allHTTPHeaderFields ?? [:]).map { "header = \"\($0): \(safe($1))\"" } + [
                "url = \"\(request.url!.absoluteString)\"",
                "data-raw = \"\(safe(String(decoding: request.httpBody ?? Data(), as: UTF8.self)))\"",
            ]
            let curl = Process(), into = Pipe(), out = Pipe()
            curl.executableURL = URL(fileURLWithPath: "/usr/bin/env"); curl.arguments = ["curl", "-sS", "--noproxy", "*", "-K", "-"]
            curl.standardInput = into; curl.standardOutput = out; curl.standardError = FileHandle.nullDevice
            let data = try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (done: CheckedContinuation<Data, Error>) in
                    Thread.detachNewThread {
                        do {
                            try curl.run()
                            try into.fileHandleForWriting.write(contentsOf: Data(all.joined(separator: "\n").utf8))
                            try into.fileHandleForWriting.close()
                            let data = try out.fileHandleForReading.readToEnd() ?? Data()
                            curl.waitUntilExit()
                            if curl.terminationStatus == 0 { done.resume(returning: data) } else { done.resume(throwing: URLError(.networkConnectionLost)) }
                        } catch { done.resume(throwing: error) }
                    }
                }
            } onCancel: {
                if curl.isRunning { curl.terminate() }
            }
            return (Lines(left: String(decoding: data, as: UTF8.self).split(separator: "\n")), URLResponse(url: request.url!, mimeType: nil, expectedContentLength: 0, textEncodingName: nil))
        }
    }
#endif
