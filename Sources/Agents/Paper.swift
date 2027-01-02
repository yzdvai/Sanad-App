// Reads a file: PDF, Word, text or a picture. It is read here, and never leaves this Mac.
import Foundation

#if canImport(AppKit)
    import AppKit
    import PDFKit
    import UniformTypeIdentifiers
    import Vision
#endif

struct Paper: Equatable, Sendable {
    struct Piece: Equatable, Sendable { let page: Int?, text: String, words: Int }
    var name: String, url: URL, pieces: [Piece]
    var pages: Int { Set(pieces.compactMap(\.page)).count }
    func link(_ page: Int?) -> String { url.absoluteString + (page.map { "#page=\($0)" } ?? "") }
    static func == (a: Paper, b: Paper) -> Bool { a.url == b.url }

    /// A text in pieces, as the reader takes it.
    static func pieces(_ text: String, page: Int? = nil) -> [Piece] {
        Match.pieces(text, 70).map { Piece(page: page, text: $0, words: $0.split(whereSeparator: \.isWhitespace).count) }
    }
    /// The words of a saved web page. Only its text is read, so nothing in it is loaded from the internet.
    static func page(_ html: String) -> String {
        let body = html.replacingOccurrences(
            of: "(?is)<(script|style|head|noscript)\\b.*?</\\1>|<!--.*?-->", with: " ", options: .regularExpression)
        return body.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).replacingOccurrences(
            of: "(?i)<(br|/p|/div|/li|/tr|/h[1-6])\\b[^>]*>", with: "\n", options: .regularExpression
        ).components(separatedBy: "\n").map(Web.plain).filter { !$0.isEmpty }.joined(separator: "\n")
    }
    /// Signs and drawings that were read as letters, like "T=SLR 5177 4 3": no real word, and a word that can't be said.
    static func noise(_ line: String) -> Bool {
        let all = line.split(whereSeparator: \.isWhitespace).map(String.init)
        guard all.count > 1 else { return false }
        func letters(_ w: String) -> String { w.filter(\.isLetter) }
        let real = all.contains { w in
            let l = letters(w);
            return l.isArabic ? l.count > 2 : l.count > 2 && l.range(of: "[aeiouyAEIOUY]", options: .regularExpression) != nil
        }
        return !real && all.contains { w in w.contains("=") || !letters(w).isArabic && letters(w).count > 2 }
    }
    enum Bad: Error { case kind, empty }
}
#if canImport(AppKit)
    extension Paper {
        /// What the box accepts.
        static let kinds: [UTType] =
            [.pdf, .plainText, .rtf, .html, .image] + ["docx", "doc", "md"].compactMap { UTType(filenameExtension: $0) }
        static func takes(_ url: URL) -> Bool {
            guard let t = UTType(filenameExtension: url.pathExtension) else { return false }; return kinds.contains { t.conforms(to: $0) }
        }

        static func picture(_ name: String) -> Bool {
            UTType(filenameExtension: (name as NSString).pathExtension)?.conforms(to: .image) ?? false
        }

        /// Old Arabic text files from Windows.
        private static let windows = String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.windowsArabic.rawValue)))
        /// Reads the words of a file. Pictures and scanned pages are read by macOS itself.
        static func read(_ url: URL) async throws -> Paper {
            guard takes(url), let type = UTType(filenameExtension: url.pathExtension) else { throw Bad.kind }
            return try await Task.detached(priority: .userInitiated) {
                var parts: [(Int?, String)] = []
                if type.conforms(to: .pdf) {
                    guard let pdf = PDFDocument(url: url) else { throw Bad.empty }
                    var seen = 0
                    for i in 0..<min(pdf.pageCount, 500) {
                        guard let page = pdf.page(at: i) else { continue }
                        var text = words(page)
                        // A scanned page has no text: it is read like a photo. The first pages only, because it takes time.
                        if text.count < 20 || broken(text), seen < 30 {
                            seen += 1; text = scan(page.thumbnail(of: NSSize(width: 1700, height: 2200), for: .mediaBox))
                        } else if broken(text) {
                            text = ""
                        }
                        parts.append((i + 1, text))
                    }
                } else if type.conforms(to: .image) {
                    if let image = NSImage(contentsOf: url) { parts.append((nil, scan(image))) }
                } else if type.conforms(to: .html) {
                    if let text = text(url) { parts.append((nil, page(text))) }
                } else if type.conforms(to: .plainText) {
                    if let text = text(url) { parts.append((nil, text)) }
                } else {
                    let kind: NSAttributedString.DocumentType =
                        type.conforms(to: .rtf) ? .rtf : url.pathExtension.lowercased() == "doc" ? .docFormat : .officeOpenXML
                    if let text = try? NSAttributedString(url: url, options: [.documentType: kind], documentAttributes: nil).string {
                        parts.append((nil, text))
                    }
                }
                let pieces = parts.flatMap { Paper.pieces($1, page: $0) }
                guard pieces.contains(where: { $0.words > 2 }) else { throw Bad.empty }
                return Paper(name: url.lastPathComponent, url: url, pieces: pieces)
            }.value
        }
        private static func text(_ url: URL) -> String? {
            guard let data = try? Data(contentsOf: url) else { return nil }
            if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) { return String(data: data, encoding: .utf16) }
            return String(data: data, encoding: .utf8) ?? String(data: data, encoding: windows)
        }
        /// The words of a page. While its file is open, macOS gives Arabic back to front, so the page is taken out of the file first.
        private static func words(_ page: PDFPage) -> String {
            let text = (page.string ?? "").replacingOccurrences(of: "\u{FFFC}", with: "")
            guard text.unicodeScalars.contains(where: { (0x621...0x6FF).contains($0.value) || (0xFB50...0xFEFC).contains($0.value) }),
                let copy = page.copy() as? PDFPage
            else { return text }
            let alone = PDFDocument(); alone.insert(copy, at: 0)
            guard let page = alone.page(at: 0) else { return text }
            alone.removePage(at: 0)
            // Some fonts give letters that only look right, or a mark before its letter.
            return [("\u{FFFC}", ""), ("ھ", "ه"), ("ی", "ي"), ("ک", "ك")].reduce(page.string ?? text) {
                $0.replacingOccurrences(of: $1.0, with: $1.1)
            }.replacingOccurrences(of: " ([\u{64B}-\u{652}])(\\p{L})", with: "$2$1", options: .regularExpression)
        }
        /// Arabic as loose shapes, or still back to front: no word starts with ة. Those pages are read like a photo.
        private static func broken(_ text: String) -> Bool {
            var all = 0, odd = 0
            for v in text.unicodeScalars.lazy.map(\.value) {
                if (0xFB50...0xFDFF).contains(v) || (0xFE70...0xFEFC).contains(v) || [0x66E, 0x66F, 0x6A1, 0x6BA].contains(v) {
                    all += 1; odd += 1
                } else if (0x621...0x64A).contains(v) {
                    all += 1
                }
            }
            // Some hide a wrong letter inside a word, like لCختبار.
            let glued = text.components(separatedBy: .whitespacesAndNewlines).filter {
                $0.range(of: "[\\u0621-\\u064A][A-Za-z^0-9]+[\\u0621-\\u0652]", options: .regularExpression) != nil
            }.count
            return all > 20
                && (glued > 2 || odd * 20 > all || text.split(whereSeparator: \.isWhitespace).filter { $0.first == "ة" }.count > 1)
        }
        /// The words in a picture, in Arabic and English.
        private static func scan(_ image: NSImage) -> String {
            guard let picture = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return "" }
            let ask = VNRecognizeTextRequest(); ask.recognitionLevel = .accurate; ask.usesLanguageCorrection = true
            ask.recognitionLanguages = ["ar-SA", "en-US"]
            try? VNImageRequestHandler(cgImage: picture).perform([ask])
            let lines = (ask.results ?? []).compactMap { $0.topCandidates(1).first }, sure = lines.filter { $0.confidence >= 0.35 }
            return (sure.isEmpty ? lines : sure).map(\.string).filter { !noise($0) }.joined(separator: "\n")
        }
    }
#endif
