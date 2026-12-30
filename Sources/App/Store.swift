// Everything the screens show, and the history on this Mac.
import AppKit
import Observation
import SwiftUI

@MainActor @Observable final class Store {
    enum Screen: Equatable { case home, working, answer(String), history, settings }
    private(set) var screen = Screen.home {
        didSet {
            if case .answer(let id) = screen, id == arrived { arrived = nil }; if screen == .working || screen == .home { lost = false }
            if screen != oldValue { mic.cancel(); mic.forget() }
        }
    }
    /// An answer that came while another page was open. The button at the top leads to it.
    private(set) var arrived: String?
    /// The search went wrong while another page was open.
    private(set) var lost = false
    /// The pages behind this one, for the Back button.
    @ObservationIgnored private var trail: [Screen] = []

    /// What is in the box on Home.
    var text = "" { didSet { if oldValue.isEmpty, !text.isEmpty { bad = nil; mic.forget(); warm() } } }
    var file: Paper?
    var lang = Lang(rawValue: UserDefaults.standard.string(forKey: "language") ?? "") ?? .en {
        didSet { UserDefaults.standard.set(lang.rawValue, forKey: "language") }
    }
    /// Technical shows the steps, and lets a person choose the way and the model.
    var technical = UserDefaults.standard.bool(forKey: "technical") { didSet { UserDefaults.standard.set(technical, forKey: "technical") } }
    /// The way a person chose. None is Auto: the Router decides.
    var way: Way?
    var search = ""

    // MARK: The history

    private var db: Database
    /// Newest first. Examples from older versions stay in the file, and are not shown.
    var reports: [Report] { db.reports.filter { $0.sample != true } }
    nonisolated static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Sanad", isDirectory: true)
    nonisolated static var path: URL { folder.appendingPathComponent("database.json") }

    init() {
        db = Database(reports: [], trust: [:])
        guard FileManager.default.fileExists(atPath: Self.path.path) else { return }
        if let data = try? Data(contentsOf: Self.path), let saved = try? JSONDecoder().decode(Database.self, from: data) {
            db = saved; tidy(); return
        }
        // Never write over a file that can't be read: keep it beside the new one.
        try? FileManager.default.moveItem(
            at: Self.path, to: Self.folder.appendingPathComponent("database-unreadable-\(Int(Date().timeIntervalSince1970)).json"))
    }
    /// Changes are written together a moment later, away from the screen.
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var unsaved = false
    private static let disk = DispatchQueue(label: "app.sanad.disk", qos: .utility)
    private func change(_ edit: (inout Database) -> Void) {
        edit(&db); unsaved = true; saving?.cancel()
        saving = Task {
            try? await Task.sleep(for: .milliseconds(300)); if !Task.isCancelled { save() }
        }
    }
    private func save() {
        guard unsaved else { return }
        unsaved = false
        let db = db
        Self.disk.async {
            do {
                try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
                try JSONEncoder().encode(db).write(to: Self.path, options: .atomic)
            } catch {
                DispatchQueue.main.async {
                    self.unsaved = true; NSAlert(error: error).runModal()
                }
            }
        }
    }
    /// Before the app closes: write what is left, and give the model's memory back to the Mac.
    func close() { saving?.cancel(); save(); Self.disk.sync {}; if let tag, warmed { Brain.rest(tag) } }

    func report(_ id: String) -> Report? { db.reports.first { $0.id == id } }
    func delete(_ id: String) {
        change { $0.reports.removeAll { $0.id == id } }; ready[id] = nil; if arrived == id { arrived = nil }
        trail.removeAll { $0 == .answer(id) }
        if screen == .answer(id) { back() }
    }
    /// The words of each request, ready to search. They are prepared once.
    @ObservationIgnored private var ready: [String: NSString] = [:]
    func find(_ text: String, most: Int = .max) -> [Report] {
        let words = text.plain.split(whereSeparator: \.isWhitespace).map(String.init)
        if words.isEmpty { return reports }
        var out: [Report] = []
        for r in reports where out.count < most {
            let all = ready[r.id] ?? [r.ask.text, r.verdict.en, r.summary.en, r.file ?? ""].joined(separator: " ").plain as NSString
            ready[r.id] = all
            if words.allSatisfy({ all.range(of: $0, options: .literal).location != NSNotFound }) { out.append(r) }
        }
        return out
    }

    // MARK: Files

    /// Why the last file could not be used.
    private(set) var bad: Two?
    /// The name of the file that is being read. Pictures and scanned pages take a few seconds.
    private(set) var reading: String?
    @ObservationIgnored private var opening: Task<Void, Never>?
    func pick() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = Paper.kinds; panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url { add(url) }
    }
    func add(_ url: URL) {
        bad = nil; reading = url.lastPathComponent
        fresh()
        opening?.cancel()
        opening = Task {
            var bad: Two?, paper: Paper?
            do { paper = try await Paper.read(url) } catch {
                bad =
                    error as? Paper.Bad == .kind
                    ? Two("Sanad reads PDF, Word, text and pictures", "يقرأ سند ملفات PDF وWord والنصوص والصور")
                    : Two("No words found in this file", "لا توجد كلمات في هذا الملف")
            }
            // Another file was added meanwhile: that one counts.
            if Task.isCancelled { return }
            if let paper { file = paper }; self.bad = bad; reading = nil
        }
    }
    /// Takes the file out of the box, also while it is still being read.
    func drop() { opening?.cancel(); reading = nil; file = nil }
    /// Copied pictures are kept beside the history, because an answer links to its file.
    nonisolated static var pasted: URL { folder.appendingPathComponent("Pasted", isDirectory: true) }
    /// Adds a copied file or picture. Copied words are for the box, and then this says no. `only` asks, and adds nothing.
    func paste(_ only: Bool, _ board: NSPasteboard = .general) -> Bool {
        if let url = (board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.first {
            if !only { add(url) }
            return true
        }
        // Word and Excel copy their words as a picture too. A link beside a picture only says where it came from.
        let words = board.string(forType: .string) ?? ""
        guard words.isEmpty || words.range(of: "^https?://\\S+$", options: .regularExpression) != nil,
            board.canReadObject(forClasses: [NSImage.self])
        else { return false }
        if only { return true }
        guard
            let picture = NSImage(pasteboard: board)?.tiffRepresentation.flatMap(NSBitmapImageRep.init)?.representation(
                using: .png, properties: [:])
        else { return false }
        let time = DateFormatter(); time.locale = Locale(identifier: "en_US_POSIX"); time.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let url = Self.pasted.appendingPathComponent("Picture \(time.string(from: Date())).png")
        do { try FileManager.default.createDirectory(at: Self.pasted, withIntermediateDirectories: true); try picture.write(to: url) } catch
        { return false }
        add(url); return true
    }
    /// Removes copied pictures that no answer links to.
    private func tidy() {
        let used = Set(db.reports.flatMap(\.sources).compactMap { $0.link?.lastPathComponent })
        for one in (try? FileManager.default.contentsOfDirectory(at: Self.pasted, includingPropertiesForKeys: nil)) ?? []
        where !used.contains(one.lastPathComponent) { try? FileManager.default.removeItem(at: one) }
    }

    // MARK: Moving between pages

    /// A search goes on while another page is open.
    func go(_ to: Screen) {
        guard to != screen else { return }
        if let i = trail.firstIndex(of: to) { trail.removeSubrange(i...) } else { trail.append(screen) }
        if to == .home { trail = [] }
        screen = to
    }
    func back() {
        if screen == .working { stop(); return }
        while let last = trail.popLast() { if case .answer(let id) = last, report(id) == nil { continue }; screen = last; return }
        screen = .home
    }
    /// Nothing is behind this page but Home, so the button at the top is a house.
    var home: Bool { trail.allSatisfy { $0 == .home } }
    /// Home from an answer is an empty box. From any other page, what was typed is still there.
    func leave() { if home, case .answer = screen { fresh() } else { back() } }
    /// When that button was used. The second click of a double click must not press the button that took its place.
    @ObservationIgnored private(set) var seen = Date.distantPast
    /// A question without its answer yet.
    var running: Bool { work != nil && !live.over && live.trouble == nil }
    /// To the answer that arrived, or to what went wrong.
    func see() { seen = Date(); if let arrived { trail = []; screen = .answer(arrived) } else if lost { trail = []; screen = .working } }
    /// An empty box, ready for the next question. On Home, what is typed stays. While a search runs, it stops and its question is back in the box.
    func fresh() {
        if screen == .home { return }; if work != nil, !live.over { stop(); return }; work?.cancel(); work = nil; arrived = nil; trail = []
        screen = .home; text = ""; file = nil
    }

    // MARK: Asking

    private(set) var live = Live()
    /// The question being answered.
    private(set) var asked = ""
    private(set) var askedFile: Paper?
    @ObservationIgnored private var asking: Way?
    @ObservationIgnored private var work: Task<Void, Never>?

    /// Sends what is in the box.
    func send() {
        if mic.mode == .on { mic.finish() } else if reading == nil, mic.mode == .off { start(text, file, technical ? way : nil) }
    }
    func start(_ question: String, _ file: Paper?, _ way: Way?) {
        var clean = question.trimmingCharacters(in: .whitespacesAndNewlines), way = way
        // A file alone means: what does it say? In the language of the file.
        if clean.isEmpty, let file {
            clean =
                Two("Summarize this file", "لخص هذا الملف")[
                    file.pieces.prefix(20).map(\.text).joined(separator: " ").mostlyArabic ? .ar : .en]
            way = way ?? .report
        }
        guard !clean.isEmpty else { return }
        work?.cancel(); asked = clean; askedFile = file; asking = way; live = Live(); live.way = way
        trail = []; arrived = nil; screen = .working
        work = Task { [live] in await run(clean, file, way, live) }
    }
    func again() { start(asked, askedFile, asking) }
    /// Asks the same thing in another way.
    func ask(_ report: Report, as way: Way?) { start(report.ask.text, report.file == nil ? nil : kept[report.id], way) }
    /// Files of this session, so a question about one can be asked again.
    @ObservationIgnored private var kept: [String: Paper] = [:]
    func canAsk(_ report: Report) -> Bool { report.file == nil || kept[report.id] != nil }
    /// Stop returns the question to the box.
    func stop() { work?.cancel(); work = nil; text = asked; file = askedFile; trail = []; screen = .home }

    private func run(_ question: String, _ file: Paper?, _ way: Way?, _ live: Live) async {
        do {
            guard let all = await Brain.wake() else { try Task.checkCancellation(); throw Trouble.server }
            installed = all; ollama = true
            guard let tag else { throw Trouble.missing(model) }
            if !Brain.fits(all[tag] ?? 0) { throw Trouble.big(model) }
            warmed = true
            let name = model,
                done = try await Flow(
                    question: question, file: file, live: live, tag: tag, key: file == nil || Request.doubts(question) ? Keys.read() : nil,
                    forced: way
                ).go()
            try Task.checkCancellation()
            live.over = true
            let steps = live.turns.map {
                Step(role: $0.role, start: $0.from, end: $0.to ?? live.clock, tokens: $0.meter.tokens, model: name, says: $0.says)
            }
            var r = Report(
                id: UUID().uuidString.lowercased(), ask: .typed(question), at: (Date().timeIntervalSince1970 * 1000).rounded(),
                flow: done.way.rawValue, steps: steps, verdict: Two(done.head), tone: done.tone, grade: 2, summary: Two(done.summary),
                points: done.points, sources: done.sources, topic: "general")
            r.lang = (done.head.isEmpty ? done.summary : question).mostlyArabic ? "ar" : "en"
            r.kind = done.way == .report ? "news" : "question"; r.limited = done.limited ? true : nil; r.file = file?.name
            if let file { kept[r.id] = file }
            change { [r] in $0.reports.insert(r, at: 0) }
            text = ""; self.file = nil
            if screen == .working {
                screen = .answer(r.id)
            } else if let i = trail.firstIndex(of: .working) {
                trail[i] = .answer(r.id); arrived = r.id
            }
            if !NSApp.isActive { NSApp.requestUserAttention(.informationalRequest) }
        } catch {
            if !(error is CancellationError) && !Task.isCancelled {
                live.trouble = error as? Trouble ?? .broken(error.localizedDescription); lost = screen != .working
            }
        }
    }

    // MARK: Speaking instead of typing

    let mic = Mic()
    /// The small window that offers the download of the mic's model.
    var offering = false
    /// How far that download is, from 0 to 1.
    private(set) var hearing: Double?
    var hears: Bool { Ear.here(installed) }
    /// One press listens, the next one ends it. The words land in the box, and are sent only by the person.
    func speak() {
        if screen != .home { if running { return }; fresh() }
        switch mic.mode {
        case .on: mic.finish()
        case .wait: break
        case .off:
            if hearing != nil { return }
            if offering { offering = false; return }
            if !hears { Task { await offer() }; return }
            bad = nil; Task { await look() }
            mic.start { [weak self] words in
                guard let self else { return }
                let before = self.text.trimmingCharacters(in: .whitespacesAndNewlines)
                self.text = before.isEmpty ? words : before + " " + words
            }
        }
    }
    /// Says what is in the way before it offers the download.
    private func offer() async {
        guard await Brain.wake() != nil else { mic.fail(.server); return }
        await look()
        if hears { speak() } else if await Ear.old() { mic.fail(.old) } else { mic.forget(); offering = true }
    }
    func getMic() {
        guard hearing == nil else { return }
        offering = false; hearing = 0; mic.forget()
        Task {
            do { _ = await Brain.wake(); try await Ear.prepare { self.hearing = $0 } } catch { mic.fail(error as? Ear.Bad ?? .broken) }
            hearing = nil; await look()
        }
    }

    // MARK: The model on this Mac

    /// What Ollama has, with sizes. Empty until it answers.
    private(set) var installed: [String: Int64] = [:]
    private(set) var ollama = false
    /// Ollama has been asked once.
    private(set) var checked = false
    /// The model a person chose, by its name.
    private var chosen = UserDefaults.standard.string(forKey: "model")
    /// The chosen model while it is here, or else the best one that is.
    var model: String {
        get {
            if let chosen, Brain.tag(chosen, in: installed) != nil { return chosen }
            return Brain.list.first { Brain.tag($0.name, in: installed) != nil }?.name ?? Brain.best
        }
        set { chosen = newValue; UserDefaults.standard.set(newValue, forKey: "model"); warmed = false; warmedAt = .distantPast }
    }
    private var tag: String? { Brain.tag(model, in: installed) }
    /// Models that can be used now, best first.
    var models: [String] { Brain.list.map(\.name).filter { Brain.tag($0, in: installed) != nil } + Brain.others(installed) }
    var ready4: Bool { tag != nil }
    func look() async {
        let now = await Brain.installed(); if ollama != (now != nil) { ollama = now != nil }
        if let now, now != installed { installed = now }; if !checked { checked = true }
    }
    func open() async { _ = await Brain.wake(); await look() }
    /// The model loads while the question is being typed, so the wait is shorter.
    @ObservationIgnored private var warmed = false
    @ObservationIgnored private var warmedAt = Date.distantPast
    private func warm() {
        guard let tag, Brain.fits(installed[tag] ?? 0), Date().timeIntervalSince(warmedAt) > 200 else { return }
        warmed = true; warmedAt = Date()
        Task.detached(priority: .utility) { await Flow.warm(tag) }
    }
    /// How far the download is, from 0 to 1.
    private(set) var loading: Double?
    private(set) var loadTrouble = false
    func download(_ name: String) {
        guard loading == nil, let tag = Brain.list.first(where: { $0.name == name })?.get else { return }
        loading = 0; loadTrouble = false
        Task {
            do { _ = await Brain.wake(); try await Brain.pull(tag) { self.loading = $0 } } catch { loadTrouble = true }; loading = nil
            await look()
        }
    }
}
