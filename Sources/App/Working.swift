// While Sanad works: the eye and one line. Technical shows every step.
import SwiftUI

struct Working: View {
    @Environment(Store.self) private var store
    var body: some View {
        let live = store.live
        VStack(spacing: 0) {
            Say1(text: store.asked, arabic: store.asked.mostlyArabic, size: 22, weight: .bold).multilineTextAlignment(.center).lineLimit(3)
                .frame(maxWidth: 700).padding(.top, 26)
            if let file = store.askedFile {
                HStack(spacing: 7) {
                    Image(systemName: "doc.fill").font(.system(size: 11))
                    Say1(text: file.name, arabic: file.name.isArabic, size: 14).lineLimit(1)
                }.foregroundStyle(Palette.window.soft).padding(.top, 8)
            }
            Group {
                if let trouble = live.trouble {
                    problem(trouble)
                } else if store.technical {
                    StepsView(
                        columns: Steps.of(live.way, file: store.askedFile != nil && !live.web), done: live.turns.map(StepsView.Card.init),
                        begun: live.begun
                    ).padding(.horizontal, 4)
                } else {
                    calm(live.line)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            if live.trouble == nil { LineButton(Two("Stop", "إيقاف")) { store.stop() }.padding(.bottom, 34) }
        }.padding(.horizontal, 36)
    }
    /// The button that solves it is gold.
    private func big(_ t: Two, _ gold: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Words(t, weight: .medium).lineLimit(1).padding(.horizontal, 20).frame(height: 40) }.buttonStyle(
            Key(kind: gold ? .gold : .window))
    }
    private func calm(_ line: Two) -> some View {
        VStack(spacing: 34) {
            EyeMark(width: 176, busy: true)
            ZStack { Words(line, size: 18, weight: .medium).lineLimit(1).id(line).transition(.opacity) }.animation(
                .easeOut(duration: 0.25), value: line)
        }.padding(.bottom, 20)
    }
    /// What went wrong, and what to do. Sanad never makes up an answer.
    private func problem(_ t: Trouble) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 30)).foregroundStyle(Color.gold).padding(.bottom, 6)
            Words(t.title, size: 20, weight: .bold)
            Words(t.help).foregroundStyle(Palette.window.soft).multilineTextAlignment(.center).frame(maxWidth: 520)
            HStack(spacing: 10) {
                big(Two("Settings", "الإعدادات"), t.setting) { store.go(.settings) }
                big(Two("Try again", "حاول مرة أخرى"), !t.setting) { store.again() }
            }.padding(.top, 16)
        }.padding(.bottom, 40)
    }
}
/// The steps as cards, from the question to the answer. Those that work at the same stage share a column.
struct StepsView: View {
    struct Card { let role: String, name: Two, says: Two?, from: Double, to: Double?, tokens: () -> Int }
    let columns: [[String]], done: [Card]
    /// When the run began, while it is still going.
    var begun: Date?
    @Environment(\.palette) private var c
    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(columns.enumerated()), id: \.offset) { i, roles in
                if i > 0 {
                    Links(from: columns[i - 1].count, to: roles.count).stroke(
                        c.ink.opacity(0.35), style: StrokeStyle(lineWidth: 2, lineCap: .round)
                    ).frame(minWidth: 12, maxWidth: 30, maxHeight: .infinity).flipsForRightToLeftLayoutDirection(true)
                }
                VStack(spacing: 12) { ForEach(roles, id: \.self) { role in card(role, done.last { $0.role == role }) } }.frame(
                    maxWidth: 190)
            }
        }.fixedSize(horizontal: false, vertical: true)
    }
    private func card(_ role: String, _ one: Card?) -> some View {
        let busy = one != nil && one?.to == nil, ink = busy ? Color(0x2d2208, 0x2d2208) : c.ink
        return VStack(alignment: .leading, spacing: 3) {
            Words(one?.name ?? Steps.name(role), size: 15, weight: .bold).lineLimit(1)
            Words(one?.says ?? (busy ? Two("Working", "يعمل") : Two(" ")), size: 13).lineLimit(1).minimumScaleFactor(0.8)
            Group {
                if let one, let to = one.to {
                    numbers(to - one.from, one.tokens())
                } else if let one, let begun {
                    TimelineView(.periodic(from: begun, by: 0.5)) { now in
                        numbers(max(0, now.date.timeIntervalSince(begun) * 1000 - one.from), one.tokens())
                    }
                } else {
                    Words(Two(" "), size: 12)
                }
            }.opacity(0.75)
        }.foregroundStyle(ink).padding(.horizontal, 14).padding(.vertical, 12).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(busy ? Color.gold : c.field)).opacity(
                one == nil ? 0.5 : 1
            ).animation(.easeOut(duration: 0.25), value: busy).accessibilityElement(children: .combine)
    }
    /// 2 s · 48 tokens
    private func numbers(_ ms: Double, _ tokens: Int) -> some View {
        let time = Say.seconds(ms), n = Say.number(tokens)
        return Words(
            tokens > 0 ? Two("\(time.en) s · \(n.en) tokens", "\(time.ar) ث، \(n.ar) رمزًا") : Two("\(time.en) s", "\(time.ar) ث"), size: 12
        ).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
    }
}
/// The lines from one column of steps to the next.
private struct Links: Shape {
    let from: Int, to: Int
    func path(in box: CGRect) -> Path {
        var path = Path()
        func y(_ i: Int, _ n: Int) -> CGFloat { box.minY + box.height * (CGFloat(i) + 0.5) / CGFloat(n) }
        for i in 0..<max(from, to) {
            let a = CGPoint(x: box.minX, y: y(from == 1 ? 0 : i, from)), b = CGPoint(x: box.maxX, y: y(to == 1 ? 0 : i, to)),
                half = box.width / 2
            path.move(to: a); path.addCurve(to: b, control1: CGPoint(x: a.x + half, y: a.y), control2: CGPoint(x: b.x - half, y: b.y))
        }
        return path
    }
}
extension StepsView.Card {
    init(_ t: Live.Turn) {
        self.init(role: t.role, name: Steps.name(t.role), says: t.says, from: t.from, to: t.to, tokens: { t.meter.tokens })
    }
    init(_ s: Step) { self.init(role: s.role, name: s.title, says: s.says, from: s.start, to: s.end, tokens: { s.tokens }) }
}
