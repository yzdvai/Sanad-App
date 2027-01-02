// The AI engine: llama.cpp, in a small process of its own. It starts when it is needed and ends when it is not, so its memory goes back to the Mac.
import Foundation

#if !canImport(AppKit)
    import FoundationNetworking
#endif

actor Engine {
    /// One that answers, and one that listens.
    static let brain = Engine(), ear = Engine()

    struct Line { let url: URL, key: String }
    private var process: Process?, pipe: Pipe?, line: Line?, running = "", starting: Task<Line, Error>?
    private var busy = 0, used = Date(), watch: Task<Void, Never>?

    /// Where the engine is: inside the app, beside the command, or in the folder where it was built.
    private static let program: URL? = {
        let me = URL(fileURLWithPath: Bundle.main.executablePath ?? CommandLine.arguments[0]).resolvingSymlinksInPath()
            .deletingLastPathComponent()
        let given = ProcessInfo.processInfo.environment["SANAD_ENGINE"].map { [URL(fileURLWithPath: $0)] } ?? []
        return (given + [me.appendingPathComponent("sanad-engine"), URL(fileURLWithPath: "engine/sanad-engine")]).first {
            FileManager.default.isExecutableFile(atPath: $0.path)
        }
    }()
    /// A Mac inside another computer has no real graphics chip, so there the processor does the work.
    private static let virtual: Bool = {
        #if canImport(AppKit)
            var yes: Int32 = 0, size = MemoryLayout<Int32>.size
            return sysctlbyname("kern.hv_vmm_present", &yes, &size, nil, 0) == 0 && yes == 1
        #else
            return true
        #endif
    }()
    /// Set when the graphics chip could not do it.
    private var plain = Engine.virtual

    /// A running engine with these files. `settings` are the ones of llama.cpp's server.
    func open(_ settings: [String]) async throws -> Line {
        let name = settings.joined(separator: " ")
        if name == running {
            if let line, process?.isRunning == true { return line }
            if let starting { return try await starting.value }
        }
        stop(); running = name
        let start = Task { try await self.start(settings) }
        starting = start
        defer { if running == name { starting = nil } }
        return try await start.value
    }
    private func start(_ settings: [String]) async throws -> Line {
        for _ in 0..<4 {
            try Task.checkCancellation()
            if let line = try await launch(settings) { self.line = line; rest(); return line }
            // It ended by itself. The second time, without the graphics chip.
            if !plain { plain = true }
        }
        throw Trouble.engine
    }
    private func launch(_ settings: [String]) async throws -> Line? {
        guard let program = Self.program else { throw Trouble.engine }
        let port = Int.random(in: 20000...60000), key = UUID().uuidString, one = Process(), hold = Pipe()
        one.executableURL = program
        one.arguments =
            settings + ["--host", "127.0.0.1", "--port", "\(port)", "--no-ui", "--no-slots", "--offline", "--cache-ram", "0", "-ngl"]
            + [plain ? "0" : "99"]
        // Nothing of the person's own settings for llama.cpp, and a key, so no other app can use it.
        var around = ["LLAMA_API_KEY": key, "HOME": NSHomeDirectory(), "XDG_CONFIG_HOME": NSTemporaryDirectory() + "sanad-engine"]
        if plain { around["GGML_METAL_DEVICES"] = "0" }
        one.environment = around; one.standardInput = hold; one.standardError = FileHandle.nullDevice
        one.standardOutput = FileHandle.nullDevice
        do { try one.run() } catch { throw Trouble.engine }
        // A command that closes the window of a child would stop it: the engine ends when this end of the pipe is gone.
        process = one; pipe = hold
        let line = Line(url: URL(string: "http://127.0.0.1:\(port)")!, key: key)
        for _ in 0..<1200 {
            guard one.isRunning else { return nil }
            if await Self.healthy(line) { return await works(line) ? line : nil }
            try? await Task.sleep(for: .milliseconds(100))
            if Task.isCancelled { stop(); throw CancellationError() }
        }
        stop(); return nil
    }
    private static func healthy(_ line: Line) async -> Bool {
        guard let (_, answer) = try? await URLSession.shared.data(for: request(line, "/health", nil, wait: 2)) else { return false }
        return (answer as? HTTPURLResponse)?.statusCode == 200
    }
    /// A graphics chip can load a model and still not run it, so one word is asked before the first question.
    private func works(_ line: Line) async -> Bool {
        if plain || running.contains("--mmproj") { return true }
        let ask = Self.request(line, "/completion", "{\"prompt\":\"1 2 3\",\"n_predict\":1}", wait: 60)
        guard let (data, answer) = try? await URLSession.shared.data(for: ask), (answer as? HTTPURLResponse)?.statusCode == 200,
            let said = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], (said["content"] as? String)?.isEmpty == false
        else { process?.terminate(); return false }
        return true
    }
    static func request(_ line: Line, _ path: String, _ body: String?, wait: Double = 600) -> URLRequest {
        var r = URLRequest(url: line.url.appendingPathComponent(path), timeoutInterval: wait)
        r.setValue("Bearer \(line.key)", forHTTPHeaderField: "Authorization")
        if let body {
            r.httpMethod = "POST"; r.httpBody = Data(body.utf8); r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return r
    }

    /// It is never stopped in the middle of an answer.
    func begin() { busy += 1 }
    func end() { busy -= 1; used = Date() }
    /// Ends after some minutes without a question.
    private func rest() {
        used = Date(); watch?.cancel()
        watch = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                if Task.isCancelled { return }
                if busy == 0, Date().timeIntervalSince(used) > (Brain.small ? 180 : 600) { stop(); return }
            }
        }
    }
    /// All of its memory goes back to the Mac.
    func stop() {
        watch?.cancel(); try? pipe?.fileHandleForWriting.close(); pipe = nil
        if process?.isRunning == true { process?.terminate() }
        process = nil; line = nil; running = ""
    }
}

/// The files of a model. They are downloaded once, and checked.
struct Shelf: Sendable {
    /// `sum` is the SHA-256 of the file, so a broken or another file is never used.
    struct File: Sendable { let name: String, from: String, bytes: Int64, sum: String }
    let files: [File]
    var bytes: Int64 { files.reduce(0) { $0 + $1.bytes } }

    static let folder: URL = {
        #if canImport(AppKit)
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Sanad/Models")
        #else
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".sanad/models")
        #endif
    }()
    private static func size(_ url: URL) -> Int64 {
        ((try? FileManager.default.attributesOfItem(atPath: url.resolvingSymlinksInPath().path))?[.size] as? NSNumber)?.int64Value ?? 0
    }
    /// Where a file is: in Sanad's own folder, or where Ollama put the same one before.
    private static func place(_ f: File) -> URL? {
        let mine = folder.appendingPathComponent(f.name)
        if size(mine) == f.bytes { return mine }
        let old = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ollama/models/blobs/sha256-\(f.sum)")
        return size(old) == f.bytes ? old : nil
    }
    /// The files in their order, when all of them are here.
    var paths: [String]? { let all = files.compactMap { Self.place($0)?.path }; return all.count == files.count ? all : nil }

    /// Downloads what is missing, and goes on where an earlier download stopped.
    func get(_ step: @escaping @MainActor (Double) -> Void) async throws {
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        var done: Int64 = 0
        for f in files {
            defer { done += f.bytes }
            if Self.place(f) != nil { continue }
            let part = Self.folder.appendingPathComponent(f.name + ".part"), before = done
            let free = (try? FileManager.default.attributesOfFileSystem(forPath: Self.folder.path))?[.systemFreeSize] as? NSNumber
            if let free, free.int64Value < f.bytes - Self.size(part) + 500_000_000 { throw Trouble.full }
            for last in [false, true] {
                try await Self.run(
                    "/usr/bin/curl", ["-fsSL", "--retry", "5", "-C", "-", "-o", part.path, "https://huggingface.co/" + f.from + "/" + f.name]
                ) { await step(min(1, Double(before + Self.size(part)) / Double(bytes))) }
                if Self.size(part) == f.bytes, await Self.sum(part) == f.sum { break }
                try? FileManager.default.removeItem(at: part)
                if last { throw Trouble.broken(Two("The download was not complete.", "لم يكتمل التنزيل.").en) }
            }
            try FileManager.default.moveItem(at: part, to: Self.folder.appendingPathComponent(f.name))
        }
        await step(1)
    }
    func delete() { for f in files { try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(f.name)) } }

    private static func sum(_ url: URL) async -> String {
        let out = Pipe(), one = Process()
        #if canImport(AppKit)
            one.executableURL = URL(fileURLWithPath: "/usr/bin/shasum"); one.arguments = ["-a", "256", url.path]
        #else
            one.executableURL = URL(fileURLWithPath: "/usr/bin/env"); one.arguments = ["sha256sum", url.path]
        #endif
        one.standardOutput = out
        guard (try? one.run()) != nil else { return "" }
        while one.isRunning { try? await Task.sleep(for: .milliseconds(200)) }
        return String(decoding: out.fileHandleForReading.readDataToEndOfFile().prefix(64), as: UTF8.self)
    }
    /// Runs a command, and looks at it twice a second.
    private static func run(_ path: String, _ words: [String], _ look: () async -> Void) async throws {
        let one = Process(); one.executableURL = URL(fileURLWithPath: path); one.arguments = words
        one.standardOutput = FileHandle.nullDevice; one.standardError = FileHandle.nullDevice
        try one.run()
        while one.isRunning {
            if Task.isCancelled { one.terminate(); throw CancellationError() }
            await look(); try? await Task.sleep(for: .milliseconds(500))
        }
        // 33 means that the file was already complete.
        if ![0, 33].contains(one.terminationStatus) { throw Trouble.offline }
    }
}
