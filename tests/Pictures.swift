// Only for the test on GitHub: takes a picture of every screen, with sample answers. It is never in the app.
import AppKit
import SwiftUI

@MainActor enum Pictures {
    private static func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    private static func say(_ some: Any...) { print(some.map { "\($0)" }.joined(separator: " ")); fflush(stdout) }
    private static func memory() -> Int {
        var info = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        _ = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) }
        }
        return Int(info.phys_footprint >> 20)
    }
    private static func spent() -> Double {
        var u = rusage(); getrusage(RUSAGE_SELF, &u)
        return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6
    }
    static func start(_ store: Store) async {
        guard let place = ProcessInfo.processInfo.environment["SANAD_PICTURES"] else { return }
        let folder = URL(fileURLWithPath: place, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func shot(_ name: String, _ pause: Double = 0.7) async {
            await wait(pause)
            guard let view = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil })?.contentView?.superview,
                let image = NSBitmapImageRep(
                    bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width) * 2, pixelsHigh: Int(view.bounds.height) * 2, bitsPerSample: 8,
                    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
            else { say("no window for", name); return }
            image.size = view.bounds.size; view.cacheDisplay(in: view.bounds, to: image)
            try? image.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(name + ".png"))
        }
        await wait(1.5); let all = samples(), names = Brain.list.map(\.name)
        for look in ["dark", "light"] {
            NSApp.appearance = NSAppearance(named: look == "dark" ? .darkAqua : .aqua)
            for lang in [Lang.en, .ar] where look == "dark" || lang == .en {
                let p = "\(look)-\(lang.rawValue)-"; store.lang = lang; store.technical = false; store.db.reports = []; store.screen = .home; store.text = ""
                store.here = []; await shot(p + "01-first", 1.4)
                store.loading = (names[0], 0.42); await shot(p + "02-download"); store.loading = nil; store.here = [names[0]]
                await shot(p + "03-home"); store.db.reports = all
                store.text = "https://www.spa.gov.sa/en/sample-news"; await shot(p + "04-link"); store.text = ""
                let live = Live(); store.live = live; store.screen = .working
                store.asked = lang == .en ? "How many Riyadh Metro lines are open?" : "كم عدد مسارات مترو الرياض؟"
                store.work = Task {}; live.line = Two("Searching the web", "يبحث في الويب"); await shot(p + "05-working")
                live.line = Two("Reading 8 pages", "يقرأ 8 صفحات"); live.looks = looks(lang); live.ready = true; await shot(p + "06-reading", 1.2)
                store.technical = true
                for (i, one) in all[0].steps.prefix(3).enumerated() {
                    let t = live.begin(one.role); live.turns[t].meter.tokens = one.tokens; if i < 2 { live.end(t, one.says ?? Two("")) }
                }
                await shot(p + "07-steps"); store.technical = false
                live.trouble = .offline; await shot(p + "08-trouble"); store.work = nil
                for (i, one) in all.enumerated() {
                    store.technical = i == 0; store.screen = .answer(one.id); await shot(p + "09-answer-\(i)")
                }
                store.technical = false; store.screen = .history; await shot(p + "10-history"); store.screen = .settings; await shot(p + "11-settings", 1)
                store.screen = .home; say(p, memory(), "MB")
            }
        }
        store.lang = .en; let board = NSPasteboard(name: .init("sanad-test")); board.clearContents(); board.setString("  Words from another app  ", forType: .string)
        var none: NSString = ""; (NSApp.servicesProvider as? AppDelegate)?.askSanad(board, userData: "", error: &none)
        await wait(0.5); say("from another app:", store.text); await shot("from-another-app")
        for (i, r) in all.enumerated() {
            try? Export.pdf(r, r.shown(.en)).write(to: folder.appendingPathComponent("answer-\(i).pdf"))
            try? Export.word(r, r.shown(.en)).write(to: folder.appendingPathComponent("answer-\(i).docx"))
        }
        store.text = ""
        // What the mic's model makes of these recordings.
        if let list = ProcessInfo.processInfo.environment["SANAD_HEAR"]?.split(separator: " ").map(String.init), !list.isEmpty {
            do { if !Ear.here { try await Ear.shelf.get { _ in } } } catch { say("the mic's model:", error) }
            for file in list {
                let from = Date(), sound = Ear.samples((try? Data(contentsOf: URL(fileURLWithPath: file))) ?? Data())
                do { say("heard:", try await Ear.write(Ear.voice(sound) ?? []), String(format: "(%.1f s for %.1f s)", Date().timeIntervalSince(from), Double(sound.count) / 16000)) } catch { say("heard nothing:", file, error) }
            }
        }
        await wait(1); let a = spent(); await wait(10)
        say("doing nothing:", String(format: "%.2f%% of one core,", (spent() - a) * 10), memory(), "MB")
        say("PICTURES DONE"); exit(0)
    }
    private static func looks(_ lang: Lang) -> [Live.Look] {
        let says =
            lang == .en
            ? ["Six lines are open", "All six lines of the metro are running", nil, "The last line opened on 5 January 2025", nil, "", "", ""]
            : ["ستة مسارات تعمل", "تعمل جميع مسارات المترو الستة", nil, "افتُتح المسار الأخير في 5 يناير 2025", nil, "", "", ""]
        let sites = ["arabnews.com", "rcrc.gov.sa", "example.com", "spa.gov.sa", "wikipedia.org", "sabq.org", "alarabiya.net", "reuters.com"]
        return sites.enumerated().map { i, site in
            Live.Look(
                id: i, site: site, title: lang == .en ? "Sample page about the Riyadh Metro" : "صفحة تجريبية عن مترو الرياض",
                says: says[i]?.isEmpty == false ? says[i] : nil, done: i < 5)
        }
    }
    /// Sample answers, for the pictures only.
    private static func samples() -> [Report] {
        typealias Line = (text: String, part: String?, from: Int, tone: Tone?)
        func make(
            _ i: Int, _ ago: Double, _ ask: String, _ way: Way, _ head: String, _ tone: Tone, _ summary: String, _ lines: [Line],
            _ sites: [(String, String, String)], read: Int? = nil, agree: Int? = nil, parent: Int? = nil, limited: Bool? = nil, file: String? = nil
        ) -> Report {
            var at = 0.0
            let steps: [(String, String, Double, Int)] =
                way == .direct
                ? [("router", "Writing", 1.2, 30), ("write", "Written", 2.4, 40)]
                : [
                    ("router", "A question", 1.9, 64), ("search", "8 sources", 0.9, 0), ("read", "7 of 8 help", 11.2, 480),
                    ("compare", "3 sites agree", 0, 0), ("write", "Every line has a source", 4.9, 190),
                ]
            var r = Report(
                id: "s\(i)", ask: .typed(ask), at: (Date().timeIntervalSince1970 - ago * 3600) * 1000, flow: way.rawValue,
                steps: steps.map { s in
                    let one = Step(role: s.0, start: at, end: at + s.2 * 1000, tokens: s.3, model: "Gemma 4 E2B", says: Two(s.1)); at += s.2 * 1000
                    return one
                }, verdict: Two(head), tone: tone, grade: 2, summary: Two(summary),
                points: lines.map { Point(text: Two($0.text), from: $0.from, quote: Two($0.text), part: $0.part, tone: $0.tone) },
                sources: sites.map { Source(title: Two($0.0), place: Two($0.1), date: $0.2, url: "https://\($0.1)") }, topic: "general")
            r.lang = ask.mostlyArabic ? "ar" : "en"; r.read = read; r.agree = agree; r.parent = parent.map { "s\($0)" }; r.limited = limited
            r.file = file
            return r
        }
        return [
            make(
                0, 0.2, "How many Riyadh Metro lines are open, and what does a ticket cost?", .fact, "Six lines are open, and a ticket costs SAR 4",
                .yes, "Sample answer. The Riyadh Metro has six lines. A two-hour standard ticket costs SAR 4, and first class costs SAR 10.",
                [
                    ("All six lines of the Riyadh Metro have been open since 5 January 2025.", nil, 1, nil),
                    ("A standard two-hour ticket costs SAR 4 and is also valid on Riyadh buses.", nil, 2, nil),
                    ("A first class two-hour ticket costs SAR 10.", nil, 2, nil),
                ], [("Orange Line opens, completing the Riyadh Metro", "arabnews.com", "2025-01-05"), ("Tickets and fares", "rpt.sa", "")], read: 11,
                agree: 4),
            make(
                1, 1, "Provide me a report of the latest developments in AI of this week", .report, "New models and new rules shape the week", .yes,
                "Sample summary. Two companies released new models, a third reported a data breach, and lawmakers set the first hearing on AI.",
                [
                    ("Sample finding: a company released a new open model that runs on a laptop.", "New models", 1, nil),
                    ("Sample finding: a second company updated its assistant with longer memory.", "New models", 2, nil),
                    ("Sample finding: a lab said that code from two of its models was stolen in an attack.", "Security", 3, nil),
                    ("Sample finding: executives will testify in a first hearing on AI in January.", "Rules", 1, nil),
                ],
                [
                    ("Sample article one", "theverge.com", "2026-12-28"), ("Sample article two", "reuters.com", "2026-12-27"),
                    ("Sample article three", "theguardian.com", "2026-12-29"),
                ], read: 14),
            make(
                2, 3, "Check the claims in this file", .report, "3 claims: 1 true, 1 false, 1 not confirmed", .no,
                "Sanad searched for each claim by itself, and compared what the sources say about it.", [
                    ("Sample source line: the metro opened on 1 December 2024.", "The Riyadh Metro opened in December 2024.", 1, .yes),
                    ("Sample source line: a two-hour ticket costs SAR 4.", "A ticket costs SAR 20.", 2, .no),
                    ("No source says it.", "A seventh line opens next month.", 0, .mixed),
                ], [("Sample article", "arabnews.com", "2024-12-01"), ("Tickets and fares", "rpt.sa", "")], read: 9, file: "Sample message.txt"),
            make(
                3, 26, "السعودية تنسحب من استضافة كأس العالم 2034", .fact, "لا. السعودية ما زالت المستضيفة", .no,
                "ملخص تجريبي. تقول المصادر إن السعودية تراجع خطط بعض الملاعب، ولا يذكر أي مصدر انسحابها من الاستضافة.",
                [
                    ("حقيقة تجريبية: أعلن الاتحاد الدولي لكرة القدم فوز السعودية بالاستضافة في 11 ديسمبر 2024.", nil, 1, nil),
                    ("حقيقة تجريبية: تراجع السعودية خطط خمسة ملاعب.", nil, 2, nil),
                ], [("السعودية تستضيف كأس العالم", "aljazeera.net", "2024-12-11"), ("مراجعة خطط الملاعب", "arabic.cnn.com", "2026-12-20")], read: 8,
                agree: 2),
            make(
                4, 50, "Write a short message to thank my team", .direct, "", .none,
                "Thank you all for your work this week. You made a hard project feel possible, and I am proud to be on this team.", [], []),
            make(
                5, 75, "And what time does the match start?", .fact, "No answer found", .none, "Sanad searched and found no source that answers this.",
                [], [], read: 6, parent: 0, limited: true),
        ]
    }
}
