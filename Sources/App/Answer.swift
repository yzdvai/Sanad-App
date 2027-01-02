// The answer: the question, a clear headline, a short summary, then each fact with the source it came from.
import AppKit
import SwiftUI

/// The parts of an answer. The screen and the PDF are both built from these.
struct Parts {
    let r: Report
    var question: some View {
        Say1(text: r.ask.text, arabic: r.ask.text.mostlyArabic, size: 20, weight: .bold).lineLimit(6).fixedSize(
            horizontal: false, vertical: true
        ).frame(maxWidth: .infinity, alignment: .leading).environment(
            \.layoutDirection, r.ask.text.mostlyArabic ? .rightToLeft : .leftToRight)
    }
    var headline: some View {
        Words(r.verdict, size: 30, weight: .bold).fixedSize(horizontal: false, vertical: true).frame(
            maxWidth: .infinity, alignment: .leading
        )
        .foregroundStyle(.white).padding(.horizontal, 26).padding(.vertical, 24).background(
            RoundedRectangle(cornerRadius: 22, style: .continuous).fill(r.judged ? r.tone.slab : .brand))
    }
    var summary: some View {
        Words(r.summary, size: 17, gap: 7).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
    }
    /// The facts, under their headings when a report has them.
    var groups: [(title: String?, tone: Tone?, points: [Point])] {
        r.points.reduce(into: []) { out, p in
            if let i = out.indices.last, out[i].title == p.part { out[i].points.append(p) } else { out.append((p.part, p.tone, [p])) }
        }
    }
    /// The heading of a group. A claim has its verdict before it.
    @ViewBuilder func heading(_ title: String, _ tone: Tone?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 11) {
            if let tone {
                Words(Say.verdict(tone), size: 13, weight: .bold).lineLimit(1).fixedSize().foregroundStyle(.white).padding(.horizontal, 10)
                    .frame(height: 25).background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(tone.slab))
            }
            Words(Two(title), size: tone == nil ? 15 : 16, weight: .bold).fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    func source(_ p: Point) -> Source? { r.sources.indices.contains(p.from - 1) ? r.sources[p.from - 1] : nil }
}

struct AnswerView: View {
    let report: Report
    @Environment(Store.self) private var store
    @Kept private var sharing = false
    @Kept private var copied = false
    @Kept private var asking = false
    @Kept private var next = ""
    var body: some View {
        let parts = Parts(r: report), lang = report.shown(store.lang)
        Page(width: 720) {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    // A follow-up shows the question before it.
                    if let id = report.parent, let last = store.report(id) {
                        Button {
                            store.go(.answer(id))
                        } label: {
                            HStack(spacing: 7) {
                                Image(systemName: "arrow.turn.down.right").font(.system(size: 11, weight: .semibold))
                                Say1(text: last.ask.text, arabic: last.ask.text.mostlyArabic, size: 14).lineLimit(1)
                            }
                        }.buttonStyle(Quiet()).padding(.bottom, 8)
                    }
                    parts.question.padding(.bottom, 16)
                    if report.verdict.en.isEmpty {
                        parts.summary
                    } else {
                        parts.headline.padding(.bottom, 22)
                        if !report.summary.en.isEmpty { parts.summary.padding(.bottom, 20) }
                        ForEach(Array(parts.groups.enumerated()), id: \.offset) { _, group in
                            if let title = group.title { parts.heading(title, group.tone).padding(.top, 20).padding(.bottom, 11) }
                            ForEach(Array(group.points.enumerated()), id: \.offset) { _, p in fact(p, parts.source(p)) }
                        }
                    }
                }.textSelection(.enabled).speaking(lang)
                if let note { Words(note, size: 13).foregroundStyle(Color.soft).padding(.top, 18) }
                if store.canAsk(report), !store.running { more.padding(.top, 24) }
                actions.padding(.top, 20)
                if store.technical { made.padding(.top, 34) }
            }.padding(.vertical, 28)
        }
        .task(id: copied) { if copied { try? await Task.sleep(for: .seconds(2)); copied = false } }
        .alert(Two("Delete this answer?", "حذف هذا الجواب؟")[store.lang], isPresented: $asking) {
            Button(Two("Delete", "حذف")[store.lang], role: .destructive) { store.delete(report.id) }
            Button(Two("Cancel", "إلغاء")[store.lang], role: .cancel) {}
        }
    }
    private func fact(_ p: Point, _ source: Source?) -> some View {
        VStack(spacing: 0) {
            Rule()
            HStack(alignment: .firstTextBaseline, spacing: 20) {
                Words(p.text, size: 16).fixedSize(horizontal: false, vertical: true); Spacer(minLength: 0)
                if let source { SourceButton(source: source, quote: p.quote) }
            }.padding(.vertical, 13)
        }
    }
    /// What the reader should know about how this was answered.
    /// The news in a file was checked on the web.
    private var checked: Bool { report.steps.contains { $0.role == "search" } }
    private var note: Two? {
        if report.way == .direct { return Two("Written by the AI on this Mac, without sources.", "كتبه الذكاء على هذا الجهاز، دون مصادر.") }
        if report.limited == true {
            // Without the free search the sources can be old, and then the reader should know.
            let newest = report.sources.map(\.date).max() ?? "",
                old = !newest.isEmpty && newest < Web.days.string(from: report.date.addingTimeInterval(-60 * 86400)), day = Say.day(newest)
            return Two(
                "The web search did not answer, so only Wikipedia and two newspapers were used." + (old ? " The newest is from \(day.en)." : ""),
                "لم يستجب البحث في الويب، فاستُخدمت ويكيبيديا وصحيفتان فقط." + (old ? " أحدثها من \(day.ar)." : ""))
        }
        if let read = report.read {
            let n = Say.pages(read), file = report.file != nil ? Two("The news in your file, checked on the web. ", "خبر ملفك بعد البحث عنه في الويب. ") : Two("")
            guard let agree = report.agree else { return Two("\(file.en)Sanad read \(n.en).", "\(file.ar)قرأ سند \(n.ar).") }
            let not = Report.opposite(report.against ?? 0)
            return Two("\(file.en)Sanad read \(n.en). \(agree) sites agree.\(not.en)", "\(file.ar)قرأ سند \(n.ar)، واتفق \(agree == 2 ? "موقعان" : "\(agree) مواقع").\(not.ar)")
        }
        if report.file != nil { return checked ? Two("The news in your file, checked on the web.", "خبر ملفك بعد البحث عنه في الويب.") : Two("Answered from your file, on this Mac.", "أُجيب من ملفك، على هذا الجهاز.") }
        return nil
    }
    /// Goes on from this answer.
    private var more: some View {
        HStack(alignment: .bottom, spacing: 0) {
            Field(
                hint: Two("Ask more about this", "اسأل أكثر عن هذا"), text: $next, size: 16, lines: 4, pad: CGSize(width: 16, height: 8),
                send: { store.follow(report, next) }
            ).padding(.vertical, 5)
            Button {
                store.follow(report, next)
            } label: {
                Image(systemName: "arrow.up").font(.system(size: 15, weight: .semibold)).frame(width: 36, height: 32)
            }.buttonStyle(Key(kind: .gold, radius: 11)).disabled(next.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).padding(
                [.bottom, .trailing], 6
            ).accessibilityLabel(Two("Ask", "اسأل")[store.lang])
        }.background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(Color.field))
    }
    private var actions: some View {
        HStack(spacing: 10) {
            Act("square.and.arrow.up", Two("Share", "مشاركة")) { sharing.toggle() }
                .pop($sharing, .top) {
                    VStack(spacing: 0) {
                        choice("doc.on.doc", copied ? Two("Copied", "نُسخ") : Two("Copy", "نسخ")) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(Export.text(report, report.shown(store.lang)), forType: .string); copied = true
                        }
                        choice("doc.richtext", Two("Save as PDF", "حفظ بصيغة PDF")) {
                            sharing = false; DispatchQueue.main.async { Export.save(report, .pdf, store.lang) }
                        }
                        choice("doc.text", Two("Save as Word", "حفظ بصيغة Word")) {
                            sharing = false; DispatchQueue.main.async { Export.save(report, .docx, store.lang) }
                        }
                    }.padding(.horizontal, 24).padding(.vertical, 8).frame(width: 220).on(.sheet).speaking(store.lang)
                }
            if store.canAsk(report), !store.running {
                Act("arrow.clockwise", Two("Ask again", "أعد السؤال")) { store.ask(report, aim) }
                if report.way == .direct { Act("magnifyingglass", Two("Search for it", "ابحث عنه")) { store.ask(report, .search) } }
            }
            Spacer()
            Act("trash", help: Two("Delete", "حذف")) { asking = true }
        }
    }
    /// A list of claims is checked again as one. Anything else is read anew.
    private var aim: Flow.Aim { report.points.contains { $0.tone != nil } ? .claims : report.file != nil && report.way == .report ? .sum : .auto }
    private func choice(_ icon: String, _ t: Two, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack(spacing: 11) {
                Image(systemName: icon).font(.system(size: 13)).frame(width: 18); Words(t).lineLimit(1); Spacer(minLength: 0)
            }.frame(height: 38)
        }.buttonStyle(Row())
    }
    /// Technical: every step that made this answer.
    private var made: some View {
        let ms = report.steps.map(\.end).max() ?? 0, tokens = report.steps.reduce(0) { $0 + $1.tokens }, time = Say.seconds(ms),
            n = Say.number(tokens), model = report.steps.first?.model ?? ""
        return VStack(alignment: .leading, spacing: 14) {
            Rule()
            Words(
                Two("\(model) · \(time.en) s · \(n.en) tokens", "\u{200F}\(model)\u{200F}، \(time.ar) ث، \(n.ar) رمزًا"), size: 14,
                weight: .medium)
            StepsView(done: report.steps.map(StepsView.Card.init))
        }
    }
}
/// Where a fact came from. A click shows the exact line, and opens the page.
struct SourceButton: View {
    let source: Source, quote: Two?
    @Kept private var open = false
    @Environment(\.lang) private var lang
    /// The site, or the page of a file.
    private var name: Two {
        source.url?.hasPrefix("file") == true
            ? source.title
            : Two(
                source.place.en.count > 24 ? String(source.place.en.prefix(23)) + "…" : source.place.en,
                source.place.ar.count > 24 ? String(source.place.ar.prefix(23)) + "…" : source.place.ar)
    }
    var body: some View {
        Button {
            open.toggle()
        } label: {
            Words(name, size: 13, weight: .medium).lineLimit(1).fixedSize().padding(.horizontal, 11).frame(height: 26)
        }
        .buttonStyle(Key(kind: .plain, radius: 9)).help(source.title[lang])
        .pop($open, .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                Words(source.title, size: 15, weight: .bold).fixedSize(horizontal: false, vertical: true)
                let day = Say.day(source.date)
                Words(source.date.isEmpty ? source.place : Two("\(source.place.en) · \(day.en)", "\(source.place.ar)، \(day.ar)"), size: 13)
                    .foregroundStyle(Color.soft)
                if let quote {
                    Words(Two("“\(quote.en)”", "«\(quote.ar)»"), size: 14).fixedSize(horizontal: false, vertical: true).padding(
                        .leading, 12
                    ).overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 1.5).fill(Color.gold).frame(width: 3) }.textSelection(
                        .enabled)
                }
                if let link = source.link {
                    Act("arrow.up.right", link.isFileURL ? Two("Open the file", "افتح الملف") : Two("Open the page", "افتح الصفحة")) {
                        NSWorkspace.shared.open(link)
                    }.padding(.top, 4)
                }
            }.padding(20).frame(width: 360, alignment: .leading).on(.sheet).speaking(lang)
        }
    }
}
