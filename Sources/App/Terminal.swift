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
        sanad report.txt "question"  ask about a file or a link. Without a question, it is summarized
        sanad check report.txt       check every claim in a file, a link or a text
        sanad model                  choose the AI model
        sanad key                    add a free key from tavily.com, for more sources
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
        if words.first == "model", words.count < 3 { return await choose(words.dropFirst().first.flatMap { Int($0) }) }
        do {
            let name = try await model()
            if words.isEmpty { await talk(name); return true }
            let check = words.count > 1 && words[0] == "check", rest = Array(words.dropFirst(check ? 1 : 0))
            // The first word can be a file.
            let url = URL(fileURLWithPath: (rest[0] as NSString).expandingTildeInPath),
                file = Paper.takes(url) && FileManager.default.fileExists(atPath: url.path)
            return await answer(rest.dropFirst(file ? 1 : 0).joined(separator: " "), file ? url : nil, name, check ? .claims : .auto) != nil
        } catch { fail(error); return false }
    }
    /// The model that is used in the app, or the best one that is here. The first time, it is downloaded.
    private static func model() async throws -> String {
        let chosen = UserDefaults.standard.string(forKey: "model").flatMap(Brain.mind)
        if let one = ([chosen].compactMap { $0 } + Brain.list).first(where: { $0.here && $0.fits }) { return one.name }
        try await get(Brain.best); return Brain.best.name
    }
    private static func get(_ one: Mind) async throws {
        var last = -1
        try await one.shelf.get { part in
            let now = Int(part * 100)
            if now > last, moves || now % 10 == 0 {
                last = now; note("\(moves ? "\r\u{1B}[2K" : "")Downloading \(one.name) once, \(one.size): \(now)%\(moves ? "" : "\n")")
            }
        }
        note("\n")
    }
    /// The models that can be used, or a change to one of them.
    private static func choose(_ n: Int?) async -> Bool {
        if let n, Brain.list.indices.contains(n - 1) {
            let one = Brain.list[n - 1]
            if !one.fits { fail(Trouble.big(one.name)); return false }
            do { if !one.here { try await get(one) } } catch { fail(error); return false }
            UserDefaults.standard.set(one.name, forKey: "model"); UserDefaults.standard.synchronize()
        }
        let now = UserDefaults.standard.string(forKey: "model") ?? Brain.list.first { $0.here && $0.fits }?.name
        for (i, one) in Brain.list.enumerated() {
            let state = !one.fits ? "needs \(one.needs) GB of memory" : one.name == now && one.here ? "in use" : one.here ? "here" : one.size
            print("\(i + 1). \(one.name)  " + dim("\(one.note.en), \(state)"))
        }
        if n == nil { print(dim("Choose one with its number: sanad model 1")) }
        return true
    }
    private static func talk(_ name: String) async {
        print(bold("Sanad") + dim("  Ask a question or paste a claim. Press Return on an empty line to leave."))
        var before: (String, String)?
        while true {
            print(bold("\n› "), terminator: ""); fflush(stdout)
            guard let line = readLine()?.trimmingCharacters(in: .whitespaces), !line.isEmpty else { return }
            if let a = await answer(line, nil, name, .auto, before) { before = (line, a.head + " " + a.summary) }
        }
    }
    private static func answer(
        _ question: String, _ url: URL?, _ name: String, _ aim: Flow.Aim, _ before: (String, String)? = nil
    ) async -> Answer? {
        let live = Live(), screen = Task { await watch(live, question.mostlyArabic) }
        defer { screen.cancel() }
        do {
            var file: Paper?
            if let url { file = try await Paper.read(url) }
            let empty = question.isEmpty, asked = empty ? file.map { Flow.alone($0, aim) } ?? "" : question
            let a = try await Flow(
                question: asked, file: file, live: live, tag: name, key: Keys.read(), aim: empty && aim == .auto ? .sum : aim, before: before
            ).go()
            live.over = true; await screen.value; show(a, (a.head + a.summary).mostlyArabic, file: file != nil && a.read == 0)
            return a
        } catch { note("\n"); fail(error); return nil }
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
        if !a.summary.isEmpty { print(wrap(a.summary).joined(separator: "\n")) }
        var part: String?
        for (i, p) in a.points.enumerated() {
            if p.part != part, let title = p.part {
                let verdict = p.tone.map { paint(Say.verdict($0)[arabic ? .ar : .en] + ": ", $0 == .yes ? "1;32" : $0 == .no ? "1;31" : "1;33") }
                print("\n" + (verdict ?? "") + bold(title))
            } else if i == 0 {
                print()
            }
            part = p.part; print(wrap("• \(p.text.en)" + (p.from > 0 ? " [\(p.from)]" : ""), under: "  ").joined(separator: "\n"))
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
        let not = Report.opposite(a.against)
        if a.agree > 1 { print(dim(say("Sanad read \(a.read) pages. \(a.agree) sites agree.\(not.en)", "قرأ سند \(a.read) صفحة، واتفق \(a.agree) منها.\(not.ar)"))) }
        if a.limited {
            print(
                dim(
                    say(
                        "The web search did not answer, so only Wikipedia and two newspapers were used.",
                        "لم يستجب البحث في الويب، فاستُخدمت ويكيبيديا وصحيفتان فقط.")))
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
