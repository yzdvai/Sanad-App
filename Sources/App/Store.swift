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
    /// Technical shows every step, with its time.
    var technical = UserDefaults.standard.bool(forKey: "technical") { didSet { UserDefaults.standard.set(technical, forKey: "technical") } }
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
    /// Before the app closes: write what is left. The engine ends with the app, and gives its memory back.
    func close() { saving?.cancel(); save(); Self.disk.sync {} }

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
    @ObservationIgnored private var asking = Flow.Aim.auto
    /// The answer that this question goes on from.
    private(set) var after: Report?
    @ObservationIgnored private var work: Task<Void, Never>?

    /// Sends what is in the box. `aim` is what a person wants done with a file, a link or a long text.
    func send(_ aim: Flow.Aim = .auto) {
        if mic.mode == .on { mic.finish() } else if reading == nil, mic.mode == .off { start(text, file, aim) }
    }
    /// A file, a link or a long text can be summarized or checked. A question is just asked.
    var material: Bool { file != nil || Flow.link(text) != nil || Flow.long(text) }
    func start(_ question: String, _ file: Paper?, _ aim: Flow.Aim = .auto, after: Report? = nil) {
        var clean = question.trimmingCharacters(in: .whitespacesAndNewlines), aim = aim
        // A file alone means: what does it say? In the language of the file.
        if clean.isEmpty, let file {
            let arabic = file.pieces.prefix(20).map(\.text).joined(separator: " ").mostlyArabic
            if aim == .auto { aim = .sum }
            clean =
                (aim == .claims
                    ? Two("Check the claims in this file", "تحقق مما في هذا الملف") : Two("Summarize this file", "لخص هذا الملف"))[
                    arabic ? .ar : .en]
        }
        guard !clean.isEmpty else { return }
        work?.cancel(); asked = clean; askedFile = file; asking = aim; self.after = after; live = Live()
        trail = []; arrived = nil; screen = .working
        work = Task { [live] in await run(clean, file, aim, after, live) }
    }
    func again() { start(asked, askedFile, asking, after: after) }
    /// Asks the same thing again, with the web of today.
    func ask(_ report: Report, _ aim: Flow.Aim = .auto) { start(report.ask.text, kept[report.id], aim, after: report.parent.flatMap(self.report)) }
    /// Goes on from an answer: "And in Jeddah?"
    func follow(_ report: Report, _ text: String) {
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { start(text, kept[report.id], after: report) }
    }
    /// Words from another app land in an empty box. They are searched only when the person says so.
    func take(_ words: String) {
        if running { return }
        fresh(); file = nil; text = words.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    /// Files of this session, so a question about one can be asked again.
    @ObservationIgnored private var kept: [String: Paper] = [:]
    func canAsk(_ report: Report) -> Bool { report.file == nil || kept[report.id] != nil }
    /// Stop returns the question to the box.
    func stop() {
        work?.cancel(); work = nil; trail = []
        // A follow-up goes back to its answer.
        if let after, report(after.id) != nil { screen = .answer(after.id) } else { text = asked; file = askedFile; screen = .home }
    }

    private func run(_ question: String, _ file: Paper?, _ aim: Flow.Aim, _ after: Report?, _ live: Live) async {
        do {
            look()
            let name = model
            guard let mind = Brain.mind(name), mind.here else { throw Trouble.missing(name) }
            if !mind.fits { throw Trouble.big(name) }
            let done = try await Flow(
                question: question, file: file, live: live, tag: name, key: Keys.read(), aim: aim,
                before: after.map { ($0.ask.text, $0.verdict.en + " " + $0.summary.en) }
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
            r.lang = (done.head.isEmpty ? done.summary : done.head).mostlyArabic ? "ar" : "en"
            r.kind = done.way == .report ? "news" : "question"; r.limited = done.limited ? true : nil; r.file = file?.name
            r.read = done.read > 0 ? done.read : nil; r.agree = done.agree > 1 ? done.agree : nil; r.parent = after?.id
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
                live.trouble = error as? Trouble ?? (error is Paper.Bad ? .page : .broken(error.localizedDescription)); lost = screen != .working
            }
        }
    }

    // MARK: Speaking instead of typing

    let mic = Mic()
    /// The small window that offers the download of the mic's model.
    var offering = false
    /// How far that download is, from 0 to 1.
    private(set) var hearing: Double?
    private(set) var hears = Ear.here
    /// One press listens, the next one ends it. The words land in the box, and are sent only by the person.
    func speak() {
        if screen != .home { if running { return }; fresh() }
        switch mic.mode {
        case .on: mic.finish()
        case .wait: break
        case .off:
            if hearing != nil { return }
            if offering { offering = false; return }
            look(); mic.forget()
            if !hears { offering = true; return }
            bad = nil
            mic.start { [weak self] words in
                guard let self else { return }
                let before = self.text.trimmingCharacters(in: .whitespacesAndNewlines)
                self.text = before.isEmpty ? words : before + " " + words
            }
        }
    }
    func getMic() {
        guard hearing == nil else { return }
        offering = false; hearing = 0; mic.forget()
        Task {
            do { try await Ear.shelf.get { self.hearing = $0 } } catch { mic.fail(error as? Trouble == .full ? .full : .download) }
            hearing = nil; look()
        }
    }

    // MARK: The model on this Mac

    /// The models that are here, by name.
    private(set) var here = Brain.list.filter(\.here).map(\.name)
    /// The model a person chose.
    private var chosen = UserDefaults.standard.string(forKey: "model")
    /// The chosen model while it is here, or else the best one that is.
    var model: String {
        get { if let chosen, here.contains(chosen) { chosen } else { Brain.list.first { here.contains($0.name) && $0.fits }?.name ?? Brain.best.name } }
        set {
            chosen = newValue; UserDefaults.standard.set(newValue, forKey: "model"); warmedAt = .distantPast
            if !running { Task { await Engine.brain.stop() } }
        }
    }
    /// Sanad can answer.
    var able: Bool { here.contains(model) }
    func look() {
        let now = Brain.list.filter(\.here).map(\.name); if now != here { here = now }
        if Ear.here != hears { hears.toggle() }
    }
    /// The model loads while the question is being typed, so the wait is shorter.
    @ObservationIgnored private var warmedAt = Date.distantPast
    private func warm() {
        guard able, Brain.mind(model)?.fits == true, Date().timeIntervalSince(warmedAt) > 120 else { return }
        warmedAt = Date(); let name = model
        Task.detached(priority: .utility) { await Flow.warm(name) }
    }
    /// The model that is being downloaded, and how far it is, from 0 to 1.
    private(set) var loading: (name: String, part: Double)?
    /// Why the last download stopped.
    private(set) var loadTrouble: Trouble?
    @ObservationIgnored private var getting: Task<Void, Never>?
    func download(_ name: String) {
        guard loading == nil, let mind = Brain.mind(name) else { return }
        loading = (name, 0); loadTrouble = nil
        getting = Task {
            do { try await mind.shelf.get { self.loading = (name, $0) } } catch {
                if !(error is CancellationError) { loadTrouble = error as? Trouble ?? .offline }
            }
            loading = nil; look()
            // The one that was just downloaded is the one to use.
            if loadTrouble == nil, here.contains(name) { model = name }
        }
    }
    /// What was downloaded so far is kept, so it can go on later.
    func pause() { getting?.cancel() }
    /// Takes a model off this Mac.
    func remove(_ name: String) {
        guard let mind = Brain.mind(name), !running else { return }
        Task {
            await Engine.brain.stop(); mind.shelf.delete(); look()
        }
    }
}
