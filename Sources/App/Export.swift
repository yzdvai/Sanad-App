// An answer as text, a PDF or a Word file.
import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor enum Export {
    enum Format: String { case pdf, docx }
    static func save(_ r: Report, _ format: Format, _ app: Lang) {
        let lang = r.shown(app), panel = NSSavePanel()
        panel.nameFieldStringValue = name(r) + "." + format.rawValue; panel.canCreateDirectories = true
        if let type = UTType(filenameExtension: format.rawValue) { panel.allowedContentTypes = [type] }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try (format == .pdf ? pdf(r, lang) : word(r, lang)).write(to: url, options: .atomic) } catch {
            NSAlert(error: error).runModal()
        }
    }
    static func name(_ r: Report) -> String {
        "Sanad - " + String(r.ask.text.filter { !"\\/:*?\"<>|؟\n".contains($0) }.prefix(60)).trimmingCharacters(in: .whitespaces)
    }
    private static func line(_ s: Source, _ l: Lang) -> String {
        [s.title[l], s.place[l], Say.day(s.date)[l]].filter { !$0.isEmpty }.joined(separator: l == .ar ? "، " : ", ")
    }
    /// A fact, and the number of its source.
    private static func line(_ p: Point, _ l: Lang) -> String { p.text[l] + (p.from > 0 ? " [\(p.from)]" : "") }
    /// For pasting in a message: the answer, the facts, and links to the sources.
    static func text(_ r: Report, _ l: Lang) -> String {
        var all = [r.ask.text]
        if !r.verdict[l].isEmpty { all.append(r.verdict[l]) }
        all.append(r.summary[l])
        for group in Parts(r: r).groups {
            let title = group.title.map { (group.tone.map { Say.verdict($0)[l] + ": " } ?? "") + $0 + "\n" } ?? ""
            all.append(title + group.points.map { "• " + line($0, l) }.joined(separator: "\n"))
        }
        if !r.sources.isEmpty {
            all.append(
                r.sources.enumerated().map { i, s in "[\(i + 1)] \(s.place[l]): \(s.url?.hasPrefix("http") == true ? s.url! : s.title[l])" }
                    .joined(separator: "\n"))
        }
        return all.joined(separator: "\n\n")
    }

    // MARK: PDF. The parts of the answer on A4 pages. No part is cut in two.

    static func pdf(_ r: Report, _ l: Lang) -> Data {
        let page = CGSize(width: 595, height: 842), margin: CGFloat = 40, wide: CGFloat = 760, scale = (page.width - margin * 2) / wide,
            parts = Parts(r: r)
        func number(_ n: Int) -> some View {
            Words(Say.number(n), size: 14, weight: .bold).foregroundStyle(Color.accent).frame(width: 28, height: 28).overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.accent, lineWidth: 1.5))
        }
        func title(_ t: Two) -> AnyView {
            AnyView(Words(t, size: 16, weight: .bold).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 14))
        }
        var blocks: [(AnyView, CGFloat)] = [(AnyView(parts.question), 18)]
        if !r.verdict.en.isEmpty { blocks.append((AnyView(parts.headline), 24)) }
        // Each paragraph on its own, so a long text can go on to the next page.
        let paragraphs = r.summary[l].components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .flatMap { p -> [String] in
                let w = p.split(separator: " ")
                return w.count <= 300
                    ? [p] : stride(from: 0, to: w.count, by: 300).map { w[$0..<min($0 + 300, w.count)].joined(separator: " ") }
            }
        for (i, p) in paragraphs.enumerated() {
            blocks.append(
                (
                    AnyView(
                        Words(Two(p), size: 17, gap: 7).fixedSize(horizontal: false, vertical: true).frame(
                            maxWidth: .infinity, alignment: .leading)), i == paragraphs.count - 1 ? 20 : 8
                ))
        }
        for group in parts.groups {
            if let name = group.title { blocks.append((AnyView(parts.heading(name, group.tone).padding(.top, 14)), 10)) }
            for p in group.points {
                blocks.append(
                    (
                        AnyView(
                            VStack(spacing: 0) {
                                Rule()
                                HStack(spacing: 18) {
                                    Words(p.text, size: 16).fixedSize(horizontal: false, vertical: true); Spacer(minLength: 0)
                                    if p.from > 0 { number(p.from) }
                                }.padding(.vertical, 12)
                            }), 0
                    ))
            }
        }
        if !r.sources.isEmpty { blocks.append((title(Two("Sources", "المصادر")), 10)) }
        for (i, s) in r.sources.enumerated() {
            let quotes = r.points.filter { $0.from == i + 1 }.compactMap(\.quote)
            blocks.append(
                (
                    AnyView(
                        VStack(spacing: 0) {
                            Rule()
                            HStack(alignment: .top, spacing: 16) {
                                number(i + 1)
                                VStack(alignment: .leading, spacing: 4) {
                                    Words(s.title, size: 15, weight: .medium).fixedSize(horizontal: false, vertical: true)
                                    Words(
                                        Two(
                                            [s.place.en, Say.day(s.date).en].filter { !$0.isEmpty }.joined(separator: " · "),
                                            [s.place.ar, Say.day(s.date).ar].filter { !$0.isEmpty }.joined(separator: "، ")), size: 13
                                    ).foregroundStyle(Color.soft)
                                    ForEach(quotes, id: \.self) { q in
                                        Words(Two("“\(q.en)”", "«\(q.ar)»"), size: 13).foregroundStyle(Color.soft).fixedSize(
                                            horizontal: false, vertical: true)
                                    }
                                }; Spacer(minLength: 0)
                            }.padding(.vertical, 12)
                        }), 0
                ))
        }
        let day = Say.day(r.date)
        blocks.append(
            (
                AnyView(
                    Words(Two("Sanad · \(day.en)", "سند، \(day.ar)"), size: 13).foregroundStyle(Color.soft).frame(
                        maxWidth: .infinity, alignment: .leading
                    ).padding(.top, 16)), 0
            ))
        let out = NSMutableData()
        var box = CGRect(origin: .zero, size: page)
        guard let consumer = CGDataConsumer(data: out), let pdf = CGContext(consumer: consumer, mediaBox: &box, nil) else { return Data() }
        var y = page.height - margin
        pdf.beginPDFPage(nil)
        for (view, after) in blocks {
            let drawing = ImageRenderer(
                content: view.foregroundStyle(Color.ink).frame(width: wide).environment(\.palette, .sheet).speaking(l).environment(
                    \.colorScheme, .light))
            drawing.render { size, draw in
                let height = size.height * scale
                if y - height < margin, y < page.height - margin { pdf.endPDFPage(); pdf.beginPDFPage(nil); y = page.height - margin }
                pdf.saveGState(); pdf.translateBy(x: margin, y: y - height); pdf.scaleBy(x: scale, y: scale); draw(pdf); pdf.restoreGState()
                y -= height + after * scale
            }
        }
        pdf.endPDFPage(); pdf.closePDF()
        return out as Data
    }

    // MARK: Word. macOS writes the file itself.

    static func word(_ r: Report, _ l: Lang) throws -> Data {
        let out = NSMutableAttributedString()
        func add(_ text: String, _ size: CGFloat, bold: Bool = false, color: NSColor = .black, after: CGFloat = 8) {
            let style = NSMutableParagraphStyle(), arabic = l == .ar; style.paragraphSpacing = after
            style.baseWritingDirection = arabic ? .rightToLeft : .leftToRight; style.alignment = arabic ? .right : .left
            out.append(
                NSAttributedString(
                    string: text + "\n",
                    attributes: [
                        .font: NSFont(name: bold ? "Arial-BoldMT" : "ArialMT", size: size) ?? .systemFont(ofSize: size),
                        .foregroundColor: color, .paragraphStyle: style
                    ]))
        }
        add(r.ask.text, 14, bold: true)
        if !r.verdict[l].isEmpty { add(r.verdict[l], 22, bold: true, color: NSColor(r.judged ? r.tone.slab : .brand), after: 12) }
        add(r.summary[l], 12, after: 14)
        for group in Parts(r: r).groups {
            if let title = group.title { add((group.tone.map { Say.verdict($0)[l] + ": " } ?? "") + title, 13, bold: true) }
            for p in group.points { add("• " + line(p, l), 11) }
        }
        if !r.sources.isEmpty { add(Two("Sources", "المصادر")[l], 13, bold: true) }
        for (i, s) in r.sources.enumerated() {
            add("[\(i + 1)] \(line(s, l))" + (s.url?.hasPrefix("http") == true ? "\u{2028}\(s.url!)" : ""), 10, color: .darkGray)
        }
        return try out.data(
            from: NSRange(location: 0, length: out.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML])
    }
}
