// The logo: sanad and سند, with an eye as the dot of the ن. Drawn, not an image, so it stays sharp and can move.
import SwiftUI

/// One path from the logo, on the logo's own grid.
struct Trace: Shape {
    let path: Path, box: CGRect
    init(_ d: String, box: CGRect) { path = Trace.read(d); self.box = box }
    func path(in rect: CGRect) -> Path {
        path.applying(
            CGAffineTransform(translationX: -box.minX, y: -box.minY).concatenating(
                CGAffineTransform(scaleX: rect.width / box.width, y: rect.height / box.height)))
    }
    /// Reads the few path commands the logo uses: M, L, H, V, C and Z.
    static func read(_ d: String) -> Path {
        var path = Path(), command: Character = "M", numbers: [CGFloat] = [], word = "", here = CGPoint.zero
        func flush() { if let n = Double(word) { numbers.append(n) }; word = "" }
        func draw() {
            var n = numbers[...]; numbers = []
            func next() -> CGFloat { n.popFirst() ?? 0 }
            func point() -> CGPoint { let x = next(); return CGPoint(x: x, y: next()) }
            if command == "Z" { path.closeSubpath(); return }
            while !n.isEmpty {
                switch command {
                case "M": here = point(); path.move(to: here); command = "L"
                case "L": here = point(); path.addLine(to: here)
                case "H": here.x = next(); path.addLine(to: here)
                case "V": here.y = next(); path.addLine(to: here)
                case "C": let a = point(), b = point(); here = point(); path.addCurve(to: here, control1: a, control2: b)
                default: return
                }
            }
        }
        for c in d {
            if c.isLetter {
                flush(); draw(); command = c
            } else if c == " " || c == "," {
                flush()
            } else if c == "-" {
                flush(); word = "-"
            } else if c == ".", word.contains(".") {
                flush(); word = "."
            } else {
                word.append(c)
            }
        }
        flush(); draw()
        return path
    }
}

struct LogoView: View {
    private static let box = CGRect(x: -24, y: -262, width: 749, height: 503)
    private static let arabic = Trace(
        "M708-100V-50C708-22.39 685.61 0 658 0H658C630.39 0 608-22.39 608-50V-100M608-100V-50C608-22.39 585.61 0 558 0H558C530.39 0 508-22.39 508-50V-100M508-100V-50C508-22.39 485.61 0 458 0H408C380.39 0 358-22.39 358-50V-100M358-100V-50C358-22.39 335.61 0 308 0H0M188 0C188-59.64 153.92-113.6 88.6-142",
        box: box)
    private static let latin = Trace(
        "M76 124H30C16.19 124 5 135.19 5 149 5 162.81 16.19 174 30 174H52C65.81 174 77 185.19 77 199 77 212.81 65.81 224 52 224H0M234 174C234 146.39 211.61 124 184 124 156.39 124 134 146.39 134 174 134 201.61 156.39 224 184 224 211.61 224 234 201.61 234 174M234 124V224M292 124V224M292 174C292 146.39 314.39 124 342 124 369.61 124 392 146.39 392 174V224M550 174C550 146.39 527.61 124 500 124 472.39 124 450 146.39 450 174 450 201.61 472.39 224 500 224 527.61 224 550 201.61 550 174M550 124V224M708 174C708 146.39 685.61 124 658 124 630.39 124 608 146.39 608 174 608 201.61 630.39 224 658 224 685.61 224 708 201.61 708 174M708 56V224",
        box: box)
    private static let eyeBox = CGRect(x: -100, y: -80, width: 200, height: 144)
    private static let lens = Trace("M-82 0C-50-46-24-60 0-60 24-60 50-46 82 0 48 4 18 18 0 44-18 18-48 4-82 0Z", box: eyeBox)
    @MainActor private static var opened = false
    @Environment(\.accessibilityReduceMotion) private var still
    @Kept private var open: CGFloat = 0.06
    let width: CGFloat
    var body: some View {
        let s = width / Self.box.width, line = StrokeStyle(lineWidth: 34 * s, lineJoin: .round), eye = s * 0.85
        ZStack(alignment: .topLeading) {
            Self.arabic.stroke(.white, style: line); Self.latin.stroke(.white, style: line)
            ZStack {
                Self.lens.stroke(.white, style: StrokeStyle(lineWidth: 34 * eye, lineCap: .round, lineJoin: .round)).scaleEffect(y: open)
                Circle().fill(Color.gold).frame(width: 42 * eye, height: 42 * eye).offset(y: -6 * eye).scaleEffect(max(0, open * 1.4 - 0.4))
            }.frame(width: 200 * eye, height: 144 * eye).position(x: (358 - Self.box.minX) * s, y: (-190 - Self.box.minY) * s - 8 * eye)
        }
        .frame(width: width, height: Self.box.height * s).environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .ignore).accessibilityLabel("Sanad سند").accessibilityAddTraits(.isHeader)
        .task {
            if Self.opened || still { open = 1; return }
            Self.opened = true
            try? await Task.sleep(for: .milliseconds(350))
            withAnimation(.spring(response: 0.55, dampingFraction: 0.62)) { open = 1 }
        }
    }
}

/// The eye alone, as on the app icon. It looks around while Sanad works.
struct EyeMark: View {
    private static let box = CGRect(x: -104, y: -84, width: 208, height: 156)
    private static let lid = Trace("M-92-20C-62-54-33-70 0-70 33-70 62-54 92-20", box: box),
        book = Trace("M-92 8C-56 14-24 32 0 58 24 32 56 14 92 8", box: box)
    var width: CGFloat = 40, busy = false, lid = Color.white
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        let s = width / Self.box.width, line = StrokeStyle(lineWidth: 21 * s, lineJoin: .round)
        ZStack {
            Self.lid.stroke(lid, style: line); Self.book.stroke(Color.mint, style: line)
            Group {
                if busy && !still {
                    LookingIris(size: 45 * s, reach: 26 * s)
                } else {
                    Circle().fill(Color.gold).frame(width: 45 * s, height: 45 * s)
                }
            }.offset(y: -7 * s)
        }.frame(width: width, height: width * Self.box.height / Self.box.width).environment(\.layoutDirection, .leftToRight)
            .accessibilityHidden(true)
    }
}
