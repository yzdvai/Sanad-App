// The same agents in Terminal: sanad "question". On a Mac it uses the model and the search key that are set in the app.
import Foundation

#if canImport(AppKit)
    import AppKit
#endif

/// With the word "terminal", Sanad answers in Terminal. Without it, this is the app.
@main @MainActor enum Start {
    static func main() {
        var words = Array(CommandLine.arguments.dropFirst())
        #if canImport(AppKit)
            guard words.first == "terminal" else { SanadApp.main(); return }
            // No second icon in the Dock.
            words.removeFirst(); NSApplication.shared.setActivationPolicy(.prohibited)
        #endif
        let asked = words
        Task { exit(await Terminal.run(asked) ? 0 : 1) }
        dispatchMain()
    }
}

@MainActor enum Terminal {
    private static let help = """
        sanad                        ask questions, one after another
        sanad "question"             ask one question, in English or Arabic
        sanad report.txt "question"  ask about a file. Without a question, it is summarized
        sanad key                    save a free search key from tavily.com, for better answers
        """
    static func run(_ words: [String]) async -> Bool {
        if ["help", "-h", "--help"].contains(words.first) { print(help); return true }
        if words == ["key"] {
            print("Paste your Tavily key, then press Return: ", terminator: ""); fflush(stdout)
            guard let key = readLine()?.trimmingCharacters(in: .whitespaces), !key.isEmpty else {
                print("Nothing was saved."); return false
            }
            Keys.save(key); print("Saved."); return true
        }
        do {
            let tag = try await model()
            if words.isEmpty { await talk(tag); return true }
            // The first word can be a file.
            let url = URL(fileURLWithPath: (words[0] as NSString).expandingTildeInPath),
                file = Paper.takes(url) && FileManager.default.fileExists(atPath: url.path)
            return await answer(words.dropFirst(file ? 1 : 0).joined(separator: " "), file ? url : nil, tag)
        } catch { fail(error); return false }
    }
    /// The model that is used in the app, or the best one that is here. The first time, it is downloaded.
    private static func model() async throws -> String {
        guard let all = await Brain.wake() else { throw Trouble.server }
        let chosen = UserDefaults.standard.string(forKey: "model").map { [$0] } ?? []
        if let tag = (chosen + Brain.list.map(\.name)).lazy.compactMap({ Brain.tag($0, in: all) }).first { return tag }
        let best = Brain.list[0], tag = best.get!
        #if canImport(AppKit)
            var last = -1
            try await Brain.pull(tag) { part in
                let now = Int(part * 100);
                if now > last { last = now; note("\r\u{1B}[2KDownloading \(best.name) once, \(best.size): \(now)%") }
            }
        #else
            // Ollama shows its own progress.
            let pull = Process(); pull.executableURL = URL(fileURLWithPath: "/usr/bin/env"); pull.arguments = ["ollama", "pull", tag]
            try pull.run(); pull.waitUntilExit()
            guard pull.terminationStatus == 0 else { throw Trouble.broken("The model was not downloaded.") }
        #endif
        note("\n"); return tag
    }
    private static func talk(_ tag: String) async {
        print(bold("Sanad") + dim("  Ask a question or paste a claim. Press Return on an empty line to leave."))
        while true {
            print(bold("\n› "), terminator: ""); fflush(stdout)
            guard let line = readLine()?.trimmingCharacters(in: .whitespaces), !line.isEmpty else { return }
            _ = await answer(line, nil, tag)
        }
    }
    private static func answer(_ question: String, _ url: URL?, _ tag: String) async -> Bool {
        let live = Live(), screen = Task { await watch(live, question.mostlyArabic) }
        defer { screen.cancel() }
        do {
            var file: Paper?
            if let url { file = try await Paper.read(url) }
            let empty = question.isEmpty, asked = empty ? "Summarize this file" : question
            let a = try await Flow(
                question: asked, file: file, live: live, tag: tag, key: file == nil || Request.doubts(asked) ? Keys.read() : nil,
                forced: empty ? .report : nil
            ).go()
            live.over = true; await screen.value; show(a, asked.mostlyArabic, file: file != nil && !live.web)
            return true
        } catch { note("\n"); fail(error); return false }
    }
    /// Each step as it starts and ends.
    private static func watch(_ live: Live, _ arabic: Bool) async {
        var done = 0, now = -1
        while !Task.isCancelled {
            while done < live.turns.count, let says = live.turns[done].says {
                note(
                    "\(moves ? "\r\u{1B}[2K" : "")✓ \(Steps.name(live.turns[done].role)[arabic ? .ar : .en])  \(says[arabic ? .ar : .en])\n"
                ); done += 1
            }
            if moves, done < live.turns.count, now != done { now = done; note("· \(live.line[arabic ? .ar : .en])…") }
            if live.over { return }
            try? await Task.sleep(for: .milliseconds(80))
        }
    }
    private static func show(_ a: Answer, _ arabic: Bool, file: Bool) {
        func say(_ en: String, _ ar: String) -> String { arabic ? ar : en }
        print()
        if !a.head.isEmpty {
            // Green and red are only for yes and no, true and false.
            let judged = ["Yes", "True", "نعم", "صحيح"].contains(where: a.head.hasPrefix)
            print(
                wrap(a.head).map { paint($0, a.tone == .no ? "1;31" : a.tone == .mixed ? "1;33" : a.tone == .yes && judged ? "1;32" : "1") }
                    .joined(separator: "\n") + "\n")
        }
        print(wrap(a.summary).joined(separator: "\n"))
        var part: String?
        for (i, p) in a.points.enumerated() {
            if p.part != part, let title = p.part { print("\n" + bold(title)) } else if i == 0 { print() }
            part = p.part; print(wrap("• \(p.text.en) [\(p.from)]", under: "  ").joined(separator: "\n"))
        }
        if !a.sources.isEmpty { print("\n" + bold(say("Sources", "المصادر"))) }
        for (i, s) in a.sources.enumerated() {
            print(
                wrap(
                    "\(i + 1). \(s.title.en)"
                        + (file ? "" : dim(" (\([s.place.en, s.date].filter { !$0.isEmpty }.joined(separator: say(", ", "، "))))")),
                    under: "   "
                ).joined(separator: "\n") + (file ? "" : "\n   " + (s.url ?? "")))
        }
        print()
        if a.way == .direct { print(dim(say("The model answered alone, without sources.", "أجاب النموذج وحده، من دون مصادر."))); return }
        if a.limited {
            print(
                dim(
                    say(
                        "Searched without a key, so it may miss things. Add a free one: sanad key",
                        "بحث من دون مفتاح، فقد تفوته أشياء. أضف مفتاحًا مجانيًا: sanad key")))
        }
        print(dim(say("Sanad can be wrong. Open the sources to be sure.", "قد يخطئ سند. افتح المصادر لتتأكد.")))
    }

    // Colours and moving lines are only for a real terminal, so an answer can also go to a file or another program.
    private static let moves = isatty(2) == 1, colours = isatty(1) == 1 && ProcessInfo.processInfo.environment["NO_COLOR"] == nil
    private static func paint(_ s: String, _ code: String) -> String { colours ? "\u{1B}[\(code)m\(s)\u{1B}[0m" : s }
    private static func bold(_ s: String) -> String { paint(s, "1") }
    private static func dim(_ s: String) -> String { paint(s, "2") }
    private static func note(_ s: String) { FileHandle.standardError.write(Data(s.utf8)) }
    private static func fail(_ why: Error) {
        if let why = why as? Trouble {
            note("\(why.title.en). \(why.help.en)\n")
        } else if why is Paper.Bad {
            note("Sanad found no words in this file.\n")
        } else {
            note(why.localizedDescription + "\n")
        }
    }
    /// Lines that end between words, not inside them.
    private static func wrap(_ text: String, under: String = "") -> [String] {
        var size = winsize()
        let most = ioctl(1, UInt(TIOCGWINSZ), &size) == 0 && size.ws_col > 20 ? min(Int(size.ws_col), 100) : 100
        return text.components(separatedBy: "\n").flatMap { line -> [String] in
            var out: [String] = [], now = ""
            for word in line.split(separator: " ") {
                if !now.isEmpty, now.count + word.count + 1 > most {
                    out.append(now); now = under + word
                } else {
                    now += (now.isEmpty ? "" : " ") + word
                }
            }
            return out + [now]
        }
    }
}
