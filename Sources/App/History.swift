// Every request, newest first.
import SwiftUI

struct HistoryView: View {
    @Environment(Store.self) private var store
    @Kept private var asking: Report?
    var body: some View {
        @Bindable var store = store
        let days = Self.days(store.find(store.search))
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .medium)).foregroundStyle(Color.soft).padding(
                    .leading, 16)
                Field(
                    hint: Two("Search", "بحث"), text: $store.search, size: 16, ready: true, pad: CGSize(width: 12, height: 8),
                    send: { if !store.search.isEmpty, let first = store.find(store.search, most: 1).first { store.go(.answer(first.id)) } })
            }.background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Color.field)).frame(maxWidth: 720).padding(
                .horizontal, 36
            ).padding(.top, 24).padding(.bottom, 6)
            if days.isEmpty {
                Words(
                    store.reports.isEmpty ? Two("Your questions will be here", "ستظهر أسئلتك هنا") : Two("Nothing found", "لا نتائج"),
                    size: 16
                ).foregroundStyle(Color.soft).frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(days, id: \.name) { day in
                            Words(day.name, size: 13, weight: .bold).foregroundStyle(Color.soft).padding(.top, 18).padding(.bottom, 8)
                            ForEach(day.reports) { report in
                                Rule(); HistoryRow(report: report, delete: { asking = report }) { store.go(.answer(report.id)) }
                            }
                        }
                    }.padding(.bottom, 26).frame(maxWidth: 720).padding(.horizontal, 36).frame(maxWidth: .infinity)
                }.scrollBounceBehavior(.basedOnSize)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
            .alert(
                Two("Delete this answer?", "حذف هذا الجواب؟")[store.lang],
                isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), presenting: asking
            ) { one in
                Button(Two("Delete", "حذف")[store.lang], role: .destructive) { store.delete(one.id) }
                Button(Two("Cancel", "إلغاء")[store.lang], role: .cancel) {}
            }
    }
    /// Today, Yesterday, then dates.
    private static func days(_ reports: [Report]) -> [(name: Two, reports: [Report])] {
        let calendar = Calendar.current
        return reports.reduce(into: [(Date, [Report])]()) { out, r in
            let d = calendar.startOfDay(for: r.date); if out.last?.0 == d { out[out.count - 1].1.append(r) } else { out.append((d, [r])) }
        }
        .map { d, some in
            (calendar.isDateInToday(d) ? Two("Today", "اليوم") : calendar.isDateInYesterday(d) ? Two("Yesterday", "أمس") : Say.day(d), some)
        }
    }
}
/// One request: what it was, its answer in a few words, and when.
struct HistoryRow: View {
    let report: Report
    /// Shows the day instead of the time.
    var day = false
    var delete: (() -> Void)?
    let open: () -> Void
    @Environment(\.lang) private var lang
    @Kept private var over = false
    var body: some View {
        Button(action: open) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.system(size: 14, weight: .medium)).foregroundStyle(Color.accent).frame(width: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Say1(
                        text: report.ask.text.replacingOccurrences(of: "\n", with: " "), arabic: report.ask.text.mostlyArabic, size: 15,
                        weight: .medium
                    ).lineLimit(1)
                    Say1(text: under, arabic: under.mostlyArabic, size: 13).lineLimit(1).foregroundStyle(Color.soft)
                }
                Spacer(minLength: 16)
                ZStack(alignment: .trailing) {
                    Words(day && !Calendar.current.isDateInToday(report.date) ? Say.day(report.date) : Say.time(report.date), size: 13)
                        .foregroundStyle(Color.soft).lineLimit(1).fixedSize().opacity(over && delete != nil ? 0 : 1)
                    if let delete, over { Act("trash", help: Two("Delete", "حذف"), action: delete) }
                }
            }.frame(height: 62)
        }.buttonStyle(Row()).onHover { over = $0 }
            .contextMenu { if let delete { Button(Two("Delete", "حذف")[lang], role: .destructive, action: delete) } }
    }
    private var icon: String {
        report.file != nil ? "doc" : report.way == .report ? "doc.text" : report.way == .direct ? "text.bubble" : "magnifyingglass"
    }
    private var under: String {
        let head = report.verdict[report.shown(lang)]
        return head.isEmpty ? report.summary[report.shown(lang)].replacingOccurrences(of: "\n", with: " ") : head
    }
}
