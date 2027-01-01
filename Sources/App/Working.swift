// While Sanad works: what it is doing, and each page it reads with what that page says.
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
                if let trouble = live.trouble { problem(trouble) } else { calm(live) }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            if live.trouble == nil {
                HStack(spacing: 12) {
                    LineButton(Two("Stop", "إيقاف")) { store.stop() }
                    // For a person who does not want to wait for more sources.
                    if live.ready, !live.enough { big(Two("Answer now", "أجب الآن"), true) { live.enough = true }.transition(.opacity) }
                }.padding(.bottom, 30).animation(.easeOut(duration: 0.2), value: live.ready)
            }
        }.padding(.horizontal, 36)
    }
    /// The button that matters most is gold.
    private func big(_ t: Two, _ gold: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Words(t, weight: .medium).lineLimit(1).padding(.horizontal, 20).frame(height: 40) }.buttonStyle(
            Key(kind: gold ? .gold : .window))
    }
    /// The eye, one line, and the pages. The eye gets smaller when there are pages to show.
    private func calm(_ live: Live) -> some View {
        let some = !live.looks.isEmpty
        return VStack(spacing: some ? 18 : 34) {
            EyeMark(width: some ? 92 : 176, busy: true)
            ZStack { Words(live.line, size: 18, weight: .medium).lineLimit(1).id(live.line).transition(.opacity) }.animation(
                .easeOut(duration: 0.25), value: live.line)
            if store.technical {
                StepsView(done: live.turns.map(StepsView.Card.init), begun: live.begun).frame(maxWidth: 620)
            } else if some {
                Looks(all: live.looks).frame(maxWidth: 640).transition(.opacity)
            }
        }.padding(.vertical, 18).animation(.spring(response: 0.45, dampingFraction: 0.85), value: some)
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
/// The pages that are being read, the newest at the bottom, and what each one says.
private struct Looks: View {
    let all: [Live.Look]
    @Environment(\.palette) private var c
    var body: some View {
        ScrollViewReader { to in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(all) { one in
                        HStack(spacing: 12) {
                            Group {
                                if !one.done {
                                    ProgressView().controlSize(.small).scaleEffect(0.7).environment(\.colorScheme, .dark)
                                } else if one.says != nil {
                                    Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.gold)
                                } else {
                                    Image(systemName: "minus").font(.system(size: 11, weight: .bold)).foregroundStyle(c.soft.opacity(0.7))
                                }
                            }.frame(width: 18)
                            Say1(text: one.site, arabic: false, size: 13, weight: .medium).lineLimit(1).frame(width: 150, alignment: .leading)
                            Say1(text: one.says ?? one.title, arabic: (one.says ?? one.title).mostlyArabic, size: 14).lineLimit(1)
                                .foregroundStyle(one.says == nil ? c.soft : c.ink).frame(maxWidth: .infinity, alignment: .leading)
                        }.frame(height: 32).opacity(one.done && one.says == nil ? 0.55 : 1).id(one.id).accessibilityElement(children: .combine)
                    }
                }.padding(.horizontal, 18).padding(.vertical, 8)
            }.background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(c.field)).onChange(of: all.count) {
                withAnimation(.easeOut(duration: 0.3)) { to.scrollTo(all.last?.id, anchor: .bottom) }
            }
        }.frame(maxHeight: min(CGFloat(all.count) * 32 + 16, 272)).scrollBounceBehavior(.basedOnSize)
    }
}
/// The steps, one line for each: what it did, how long it took, and how much the model wrote.
struct StepsView: View {
    struct Card { let name: Two, says: Two?, from: Double, to: Double?, tokens: () -> Int }
    let done: [Card]
    /// When the run began, while it is still going.
    var begun: Date?
    @Environment(\.palette) private var c
    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(done.enumerated()), id: \.offset) { i, one in
                if i > 0 { Rule() }
                HStack(spacing: 14) {
                    Words(one.name, size: 14, weight: .bold).lineLimit(1).frame(width: 110, alignment: .leading)
                    Words(one.says ?? Two("Working", "يعمل"), size: 14).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    if let to = one.to {
                        numbers(to - one.from, one.tokens())
                    } else if let begun {
                        TimelineView(.periodic(from: begun, by: 0.5)) { now in
                            numbers(max(0, now.date.timeIntervalSince(begun) * 1000 - one.from), one.tokens())
                        }
                    }
                }.frame(height: 34).accessibilityElement(children: .combine)
            }
        }.padding(.horizontal, 18).padding(.vertical, 4).background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(c.field))
    }
    /// 2 s · 48 tokens
    private func numbers(_ ms: Double, _ tokens: Int) -> some View {
        let time = Say.seconds(ms), n = Say.number(tokens)
        return Words(
            tokens > 0 ? Two("\(time.en) s · \(n.en) tokens", "\(time.ar) ث، \(n.ar) رمزًا") : Two("\(time.en) s", "\(time.ar) ث"), size: 13
        ).monospacedDigit().lineLimit(1).fixedSize().foregroundStyle(c.soft)
    }
}
extension StepsView.Card {
    init(_ t: Live.Turn) { self.init(name: Steps.name(t.role), says: t.says, from: t.from, to: t.to, tokens: { t.meter.tokens }) }
    init(_ s: Step) { self.init(name: s.title, says: s.says, from: s.start, to: s.end, tokens: { s.tokens }) }
}
