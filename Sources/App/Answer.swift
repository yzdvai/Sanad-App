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
    var groups: [(title: String?, points: [Point])] {
        r.points.reduce(into: []) { out, p in
            if let i = out.indices.last, out[i].title == p.part { out[i].points.append(p) } else { out.append((p.part, [p])) }
        }
    }
    func source(_ p: Point) -> Source? { r.sources.indices.contains(p.from - 1) ? r.sources[p.from - 1] : nil }
}

struct AnswerView: View {
    let report: Report
    @Environment(Store.self) private var store
    @Kept private var sharing = false
    @Kept private var copied = false
    @Kept private var asking = false
    var body: some View {
        let parts = Parts(r: report), lang = report.shown(store.lang)
        Page(width: 720) {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    parts.question.padding(.bottom, 16)
                    if report.verdict.en.isEmpty {
                        parts.summary
                    } else {
                        parts.headline.padding(.bottom, 22)
                        parts.summary.padding(.bottom, 20)
                        ForEach(Array(parts.groups.enumerated()), id: \.offset) { _, group in
                            if let title = group.title { Words(Two(title), size: 15, weight: .bold).padding(.top, 18).padding(.bottom, 10) }
                            ForEach(Array(group.points.enumerated()), id: \.offset) { _, p in fact(p, parts.source(p)) }
                        }
                    }
                }.textSelection(.enabled).speaking(lang)
                if let note {
                    HStack(spacing: 12) {
                        Words(note, size: 13).foregroundStyle(Color.soft)
                        // Without a key, this is how to get better answers.
                        if report.limited == true, !Keys.saved {
                            Act("key", Two("Add a free key", "أضف مفتاحًا مجانيًا")) { store.go(.settings) }
                        }
                    }.padding(.top, 18)
                }
                actions.padding(.top, 26)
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
            // Free sources can be old, and then the reader should know.
            let newest = report.sources.map(\.date).max() ?? "",
                old = !newest.isEmpty && newest < Web.days.string(from: report.date.addingTimeInterval(-60 * 86400)), day = Say.day(newest)
            return Two(
                "Limited search: only free sources were used." + (old ? " The newest is from \(day.en)." : ""),
                "بحث محدود: استُخدمت المصادر المجانية فقط." + (old ? " أحدثها من \(day.ar)." : ""))
        }
        if report.file != nil, checked { return Two("The news in your file, checked on the web.", "خبر ملفك بعد البحث عنه في الويب.") }
        if report.file != nil { return Two("Answered from your file, on this Mac.", "أُجيب من ملفك، على هذا الجهاز.") }
        return nil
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
                Act("arrow.clockwise", Two("Ask again", "أعد السؤال")) { store.ask(report, as: report.way) }
                if report.way == .fact { Act("doc.text", Two("Make it a report", "اجعله تقريرًا")) { store.ask(report, as: .report) } }
                if report.way == .report {
                    Act("magnifyingglass", Two("Find one answer", "ابحث عن جواب واحد")) { store.ask(report, as: .fact) }
                }
                if report.way == .direct { Act("magnifyingglass", Two("Search for it", "ابحث عنه")) { store.ask(report, as: .fact) } }
            }
            Spacer()
            Act("trash", help: Two("Delete", "حذف")) { asking = true }
        }
    }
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
        let known = Set(report.steps.map(\.role)),
            flow = Steps.of(report.way, file: report.file != nil && !checked).map { $0.filter(known.contains) }.filter { !$0.isEmpty }
        // Answers from older versions had other steps: those are shown one after the other.
        let columns =
            Set(flow.flatMap { $0 }) == known
            ? flow : report.steps.map { [$0.role] }.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
        return VStack(alignment: .leading, spacing: 14) {
            Rule()
            Words(
                Two("\(model) · \(time.en) s · \(n.en) tokens", "\u{200F}\(model)\u{200F}، \(time.ar) ث، \(n.ar) رمزًا"), size: 14,
                weight: .medium)
            StepsView(columns: columns.count > 5 ? Array(columns.prefix(5)) : columns, done: report.steps.map(StepsView.Card.init))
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
