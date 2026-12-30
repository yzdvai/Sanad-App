// Colours, type and the pieces every screen is built from.
import AppKit
import SwiftUI

/// SwiftUI's own State, by another name. In the macOS 27 kit `@State` needs a part that only comes with Xcode, and this doesn't.
typealias Kept<Value> = SwiftUI.State<Value>

extension Color {
    init(_ light: UInt32, _ dark: UInt32) {
        func make(_ hex: UInt32) -> NSColor {
            NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
        self.init(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? make(dark) : make(light) })
    }
    static let ground = Color(0x0b2b3a, 0x051620), sheet = Color(0xffffff, 0x162832), field = Color(0xf0f4f6, 0x21363f),
        ink = Color(0x14181b, 0xeef1f2), soft = Color(0x59656c, 0xa3b0b7), rule = Color(0xdbe3e7, 0x32474f)
    static let brand = Color(0x0b2b3a, 0x1d5168), accent = Color(0x14506a, 0x8cc3d8), gold = Color(0xf5bd58, 0xf5bd58),
        mint = Color(0x62d2b8, 0x62d2b8)
}
/// The app has two surfaces: the navy window, like its icon, and the white sheet that reports sit on.
struct Palette {
    var ink, soft, rule, field, well, fill, edge, on: Color
    var key: Key.Kind
    static let sheet = Palette(
        ink: .ink, soft: .soft, rule: .rule, field: .field, well: Color(0xe6ecef, 0x0b1820), fill: .brand, edge: Color(0x041620, 0x0f3546),
        on: .white, key: .plain)
    static let window = Palette(
        ink: .white, soft: Color(0xc5d3da, 0xaebec6), rule: .white.opacity(0.22), field: .white.opacity(0.09),
        well: Color(0x061d29, 0x020c13), fill: Color(0xffffff, 0xe8eef1), edge: Color(0xb5c6ce, 0x9fb0b8), on: Color(0x0b2b3a, 0x0b2b3a),
        key: .window)
}
/// The hand over anything you can click. A button that is off keeps the arrow.
private struct Hand<Inside: View>: View {
    let inside: Inside
    @Environment(\.isEnabled) private var ready
    @Kept private var over = false
    var body: some View {
        #if compiler(>=6.0)
            if #available(macOS 15, *) { inside.pointerStyle(ready ? .link : nil) } else { older }
        #else
            older
        #endif
    }
    private var older: some View {
        inside.onContinuousHover {
            if case .active = $0, ready { over = true; NSCursor.pointingHand.set() } else if over { over = false; NSCursor.arrow.set() }
        }
        .onDisappear { if over { NSCursor.arrow.set() } }
    }
}
extension View { func hand() -> some View { Hand(inside: self) } }
/// A raised button. It sinks when pressed, with a light tap on the trackpad.
struct Key: ButtonStyle {
    enum Kind { case gold, plain, window }
    var kind = Kind.plain, radius: CGFloat = 14
    func makeBody(configuration: Configuration) -> some View { Inside(configuration: configuration, kind: kind, radius: radius) }
    private struct Inside: View {
        let configuration: Configuration, kind: Kind, radius: CGFloat
        @Environment(\.isEnabled) private var ready
        @Environment(\.accessibilityReduceMotion) private var still
        @Kept private var over = false
        private var colors: (face: Color, edge: Color, text: Color) {
            switch kind {
            case .gold: (.gold, Color(0xb98426, 0xa87620), Color(0x2d2208, 0x2d2208))
            case .plain: (Color(0xffffff, 0x2a414c), Color(0xc6d2d8, 0x0a171e), .ink)
            case .window: (Color(0x1c485d, 0x16394b), Color(0x051923, 0x030f16), .white)
            }
        }
        var body: some View {
            let c = colors, down = configuration.isPressed, shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            configuration.label.foregroundStyle(c.text)
                .background {
                    shape.fill(c.face).overlay(shape.fill(.white.opacity(over && !down ? (kind == .plain ? 0 : 0.08) : 0))).overlay(
                        shape.strokeBorder(kind == .plain ? Color.rule : .white.opacity(0.16), lineWidth: kind == .plain ? 1.5 : 1))
                }
                .offset(y: down ? 3 : 0)
                .background { shape.fill(c.edge).offset(y: 3) }
                .padding(.bottom, 3).contentShape(Rectangle()).opacity(ready ? 1 : 0.45)
                .animation(still ? nil : .spring(response: 0.16, dampingFraction: 0.65), value: down).animation(
                    .easeOut(duration: 0.12), value: over
                )
                .onHover { over = $0 }.hand()
                .onChange(of: down) { if down { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) } }
        }
    }
}
private struct PaletteKey: EnvironmentKey { static let defaultValue = Palette.sheet }
extension EnvironmentValues {
    var palette: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}
extension View { func on(_ palette: Palette) -> some View { environment(\.palette, palette).foregroundStyle(palette.ink) } }

/// A small switch. Gold is on.
struct Switch: ToggleStyle {
    @Environment(\.palette) private var c
    func makeBody(configuration: Configuration) -> some View {
        let on = configuration.isOn
        return Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: 10) {
                configuration.label
                Capsule().fill(on ? Color.gold : c.ink.opacity(0.28)).frame(width: 40, height: 23)
                    .overlay(alignment: on ? .trailing : .leading) {
                        Circle().fill(.white).shadow(color: .black.opacity(0.25), radius: 1.5, y: 1).padding(2.5)
                    }
                    .animation(.spring(response: 0.22, dampingFraction: 0.8), value: on)
            }.frame(height: 37)
        }.buttonStyle(Quiet(rest: c.ink, hover: c.ink)).accessibilityAddTraits(on ? .isSelected : [])
    }
}
extension Tone {
    var slab: Color {
        switch self {
        case .yes: Color(0x1c6e4a, 0x217a52)
        case .no: Color(0x9c3226, 0x9c3226)
        case .mixed: Color(0x80560a, 0x80560a)
        case .none: Color(0x555b62, 0x555b62)
        }
    }
}
enum Heft: String { case regular = "", medium = "-Medm", bold = "-SmBld" }
extension Font {
    static func plex(_ size: CGFloat, _ weight: Heft = .regular, arabic: Bool = false) -> Font {
        .custom((arabic ? "IBMPlexSansArabic" : "IBMPlexSans") + weight.rawValue, fixedSize: size)
    }
}

/// One language. Arabic always reads from the right.
struct Say1: View {
    let text: String, arabic: Bool
    var size: CGFloat = 15, weight = Heft.regular, gap: CGFloat = 4
    var body: some View {
        Text(verbatim: text).font(.plex(size, weight, arabic: arabic || text.isArabic)).lineSpacing(gap).environment(
            \.layoutDirection, arabic ? .rightToLeft : .leftToRight)
    }
}
private struct LangKey: EnvironmentKey { static let defaultValue = Lang.en }
extension EnvironmentValues {
    var lang: Lang {
        get { self[LangKey.self] }
        set { self[LangKey.self] = newValue }
    }
}
extension View {
    /// One language, and the direction it is read in.
    func speaking(_ lang: Lang) -> some View {
        environment(\.lang, lang).environment(\.layoutDirection, lang == .ar ? .rightToLeft : .leftToRight)
    }
}
/// The words in the language being shown.
struct Words: View {
    let t: Two
    var size: CGFloat, weight: Heft, gap: CGFloat
    @Environment(\.lang) private var lang
    init(_ t: Two, size: CGFloat = 15, weight: Heft = .regular, gap: CGFloat = 4) {
        self.t = t; self.size = size; self.weight = weight; self.gap = gap
    }
    var body: some View {
        let text = t[lang]
        Say1(text: text, arabic: lang == .ar && (text.isArabic || !text.contains(where: \.isLetter)), size: size, weight: weight, gap: gap)
    }
}
struct Rule: View { @Environment(\.palette) private var c; var body: some View { c.rule.frame(height: 1) } }

/// A plain button that answers the pointer.
struct Quiet: ButtonStyle {
    var rest: Color?, hover: Color?
    func makeBody(configuration: Configuration) -> some View { Inside(configuration: configuration, rest: rest, hover: hover) }
    private struct Inside: View {
        let configuration: Configuration, rest: Color?, hover: Color?
        @Environment(\.palette) private var c
        @Kept private var over = false
        var body: some View {
            configuration.label.foregroundStyle(over ? hover ?? c.ink : rest ?? c.soft).opacity(configuration.isPressed ? 0.6 : 1)
                .contentShape(Rectangle()).onHover { over = $0 }.hand().animation(.easeOut(duration: 0.12), value: over)
        }
    }
}
struct Row: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Inside(configuration: configuration) }
    private struct Inside: View {
        let configuration: Configuration
        @Environment(\.palette) private var c
        @Kept private var over = false
        var body: some View {
            configuration.label.contentShape(Rectangle()).background(
                c.field.opacity(over ? 1 : 0).clipShape(RoundedRectangle(cornerRadius: 10)).padding(.horizontal, -14)
            ).opacity(configuration.isPressed ? 0.7 : 1).onHover { over = $0 }.hand()
        }
    }
}
/// The popovers that are open now, so Esc closes the last one and not the page behind it.
@MainActor enum Pops {
    fileprivate static var open: [(id: UUID, close: () -> Void)] = []
    static func closeLast() -> Bool { guard let last = open.popLast() else { return false }; last.close(); return true }
}
private struct Pop<Outside: View, Inside: View>: View {
    let outside: Outside
    @Binding var open: Bool
    let edge: Edge, inside: () -> Inside
    @Kept private var id = UUID()
    var body: some View {
        outside.popover(isPresented: $open, arrowEdge: edge) {
            inside().onAppear {
                Pops.open.removeAll { $0.id == id }; Pops.open.append((id, { open = false }))
            }.onDisappear { Pops.open.removeAll { $0.id == id } }
        }
    }
}
extension View {
    func pop<Inside: View>(_ open: Binding<Bool>, _ edge: Edge, @ViewBuilder inside: @escaping () -> Inside) -> some View {
        Pop(outside: self, open: open, edge: edge, inside: inside)
    }
}
/// A small raised button: an icon, a word, or both.
struct Act: View {
    let icon: String
    var t: Two?
    var kind: Key.Kind?, help: Two?
    let action: () -> Void
    @Environment(\.palette) private var c
    @Environment(\.lang) private var lang
    init(_ icon: String, _ t: Two? = nil, kind: Key.Kind? = nil, help: Two? = nil, action: @escaping () -> Void) {
        self.icon = icon; self.t = t; self.kind = kind; self.help = help; self.action = action
    }
    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if !icon.isEmpty { Image(systemName: icon).font(.system(size: 12, weight: .semibold)).frame(width: 15) }
                if let t { Words(t, size: 14, weight: .medium).lineLimit(1).fixedSize() }
            }.padding(.horizontal, t == nil ? 0 : 12).frame(width: t == nil ? 34 : nil, height: 31)
        }.buttonStyle(Key(kind: kind ?? c.key, radius: 11)).help((help ?? t ?? Two("", ""))[lang]).accessibilityLabel(
            (help ?? t ?? Two("", ""))[lang])
    }
}
/// A button with a word on it.
struct LineButton: View {
    let t: Two
    let action: () -> Void
    @Environment(\.palette) private var c
    init(_ t: Two, action: @escaping () -> Void) { self.t = t; self.action = action }
    var body: some View {
        Button(action: action) {
            Words(t, weight: .medium).lineLimit(1).fixedSize().padding(.horizontal, 20).frame(minWidth: 92).frame(height: 40)
        }.buttonStyle(Key(kind: c.key))
    }
}
/// Choices side by side. The one that is on is raised, and slides.
struct Choices<Value: Hashable>: View {
    let items: [(Value, Two)]
    @Binding var value: Value
    @Environment(\.palette) private var c
    @Environment(\.accessibilityReduceMotion) private var still
    @Namespace private var space
    var body: some View {
        HStack(spacing: 2) {
            ForEach(items, id: \.0) { item in
                let on = value == item.0
                Button {
                    if !on { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now); value = item.0 }
                } label: {
                    Words(item.1, size: 14, weight: on ? .medium : .regular).lineLimit(1).fixedSize()
                        .padding(.horizontal, 15).frame(height: 32)
                        .background {
                            if on {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 11, style: .continuous).fill(c.edge).offset(y: 2)
                                    RoundedRectangle(cornerRadius: 11, style: .continuous).fill(c.fill)
                                }.matchedGeometryEffect(id: "on", in: space)
                            }
                        }
                }.buttonStyle(Quiet(rest: on ? c.on : nil, hover: on ? c.on : nil)).accessibilityAddTraits(on ? .isSelected : [])
            }
        }.padding(4).padding(.bottom, 2).background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(c.well)).animation(
            still ? nil : .spring(response: 0.28, dampingFraction: 0.78), value: value)
    }
}
/// English or Arabic, each in its own script.
struct LanguageSwitch: View {
    @Environment(Store.self) private var store
    var body: some View {
        @Bindable var store = store; Choices(items: [(Lang.en, Two("English", "English")), (.ar, Two("عربي", "عربي"))], value: $store.lang)
    }
}
/// A text box with a hint that leaves when you type.
struct Field: View {
    let hint: Two
    @Binding var text: String
    var size: CGFloat = 17, lines = 1, ready = false
    /// Space inside the box. It belongs to the text, so a click on it starts typing.
    var pad = CGSize.zero
    /// Takes copied files and pictures, or says no. Asked with true, it only says whether it would.
    var paste: ((Bool) -> Bool)?
    var send: () -> Void = {}
    @Environment(\.lang) private var lang
    var body: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Words(hint, size: size).lineLimit(1).frame(height: Typing.line(size)).foregroundStyle(Color.soft).padding(
                    .horizontal, pad.width
                ).padding(.vertical, pad.height).allowsHitTesting(false).accessibilityHidden(true)
            }
            Typing(
                text: $text, label: hint[lang], arabic: lang == .ar, size: size, lines: lines, pad: pad, ready: ready, paste: paste,
                send: send)
        }
    }
}
/// Gives every line the same height, with capitals in the middle.
private final class Level: NSObject, NSLayoutManagerDelegate {
    let line: CGFloat, capital: CGFloat
    init(line: CGFloat, capital: CGFloat) { self.line = line; self.capital = capital }
    func layoutManager(
        _ manager: NSLayoutManager, shouldSetLineFragmentRect rect: UnsafeMutablePointer<NSRect>,
        lineFragmentUsedRect used: UnsafeMutablePointer<NSRect>, baselineOffset: UnsafeMutablePointer<CGFloat>,
        in container: NSTextContainer, forGlyphRange range: NSRange
    ) -> Bool {
        rect.pointee.size.height = line; used.pointee.size.height = line; baselineOffset.pointee = (line + capital) / 2
        return true
    }
}
/// A text box where Paste also takes a copied file or picture.
private final class Lines: NSTextView {
    var take: ((Bool) -> Bool)?
    override func paste(_ sender: Any?) { if take?(false) != true { super.paste(sender) } }
    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        item.action == #selector(paste(_:)) && take?(true) == true || super.validateUserInterfaceItem(item)
    }
}
/// Text that starts from the right in Arabic and from the left in English, line by line, and grows as you type.
private struct Typing: NSViewRepresentable {
    @Binding var text: String
    let label: String, arabic: Bool, size: CGFloat, lines: Int, pad: CGSize, ready: Bool, paste: ((Bool) -> Bool)?, send: () -> Void
    fileprivate var font: NSFont {
        let arabic = NSFontDescriptor(name: "IBMPlexSansArabic", size: size)
        return NSFont(descriptor: NSFontDescriptor(name: "IBMPlexSans", size: size).addingAttributes([.cascadeList: [arabic]]), size: size)
            ?? .systemFont(ofSize: size)
    }
    /// Every line is the same height, and capitals sit in the middle of it. English and Arabic then stay level.
    static func line(_ size: CGFloat) -> CGFloat { (size * 1.6).rounded() }
    func makeCoordinator() -> Keeper { Keeper(self) }
    func makeNSView(context: Context) -> NSScrollView {
        let box = Lines(usingTextLayoutManager: false), scroll = NSScrollView()
        box.take = paste
        box.delegate = context.coordinator; box.layoutManager?.delegate = context.coordinator.level
        box.unregisterDraggedTypes(); box.isRichText = false; box.allowsUndo = true; box.drawsBackground = false
        box.importsGraphics = false
        box.isAutomaticQuoteSubstitutionEnabled = false; box.isAutomaticDashSubstitutionEnabled = false
        box.textContainerInset = pad; box.textContainer?.lineFragmentPadding = 0; box.textContainer?.widthTracksTextView = true
        box.isVerticallyResizable = true; box.isHorizontallyResizable = false; box.autoresizingMask = [.width]
        box.minSize = NSSize(width: 0, height: Self.line(size) + pad.height * 2)
        box.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        box.insertionPointColor = NSColor(Color.accent); box.setAccessibilityLabel(label)
        scroll.documentView = box; scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay; scroll.verticalScrollElasticity = .none
        if ready { Self.focus(box) }
        return scroll
    }
    /// The box gets the keyboard once it is in its window, which can take a moment.
    private static func focus(_ box: NSTextView, _ tries: Int = 20) {
        DispatchQueue.main.asyncAfter(deadline: .now() + (tries == 20 ? 0 : 0.03)) { [weak box] in
            guard let box, tries > 0 else { return }
            if let window = box.window { window.makeFirstResponder(box) } else { focus(box, tries - 1) }
        }
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let box = scroll.documentView as? NSTextView else { return }
        if box.string != text { box.string = text; box.undoManager?.removeAllActions() }
        dress(box)
    }
    fileprivate func dress(_ box: NSTextView) {
        guard !box.hasMarkedText() else { return }
        let words = box.string as NSString, all = NSRange(location: 0, length: words.length)
        func style(_ line: String) -> NSParagraphStyle {
            let one = NSMutableParagraphStyle(), first = line.unicodeScalars.first { $0.properties.isAlphabetic }
            let arabic = first.map { (0x590...0x8FF).contains($0.value) || (0xFB1D...0xFEFC).contains($0.value) } ?? self.arabic
            one.minimumLineHeight = Self.line(size); one.maximumLineHeight = Self.line(size)
            one.baseWritingDirection = arabic ? .rightToLeft : .leftToRight; one.alignment = arabic ? .right : .left
            return one
        }
        box.textStorage?.setAttributes([.font: font, .foregroundColor: NSColor(Color.ink)], range: all)
        words.enumerateSubstrings(in: all, options: [.byParagraphs]) { line, _, whole, _ in
            box.textStorage?.addAttribute(.paragraphStyle, value: style(line ?? ""), range: whole)
        }
        let here = style(
            words.substring(with: words.paragraphRange(for: NSRange(location: min(box.selectedRange().location, words.length), length: 0))))
        box.defaultParagraphStyle = here; box.typingAttributes = [.font: font, .foregroundColor: NSColor(Color.ink), .paragraphStyle: here]
    }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView scroll: NSScrollView, context: Context) -> CGSize? {
        let width = proposal.width ?? 400, line = Self.line(size)
        guard width.isFinite, width > 0, lines > 1, let box = scroll.documentView as? NSTextView, let layout = box.layoutManager,
            let page = box.textContainer
        else { return CGSize(width: width.isFinite ? width : 400, height: line + pad.height * 2) }
        if box.frame.width != width { box.setFrameSize(NSSize(width: width, height: box.frame.height)) }
        layout.ensureLayout(for: page)
        return CGSize(width: width, height: min(max(line, ceil(layout.usedRect(for: page).height)), line * CGFloat(lines)) + pad.height * 2)
    }
    @MainActor final class Keeper: NSObject, NSTextViewDelegate {
        var parent: Typing
        let level: Level
        /// Undo belongs to this box alone.
        private let undo = UndoManager()
        func undoManager(for view: NSTextView) -> UndoManager? { undo }
        init(_ parent: Typing) { self.parent = parent; level = Level(line: Typing.line(parent.size), capital: parent.font.capHeight) }
        func textDidChange(_ note: Notification) {
            guard let box = note.object as? NSTextView else { return }
            if parent.lines == 1, box.string.contains("\n") { box.string = box.string.replacingOccurrences(of: "\n", with: " ") }
            parent.text = box.string; parent.dress(box)
        }
        func textView(_ box: NSTextView, doCommandBy command: Selector) -> Bool {
            switch command {
            case #selector(NSResponder.insertNewline(_:)):
                if parent.lines > 1, NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                    box.insertText("\n", replacementRange: box.selectedRange())
                } else {
                    parent.send()
                }
                return true
            case #selector(NSResponder.insertTab(_:)): box.window?.selectNextKeyView(nil); return true
            case #selector(NSResponder.insertBacktab(_:)): box.window?.selectPreviousKeyView(nil); return true
            default: return false
            }
        }
    }
}
/// A page that scrolls, with its content in the centre.
struct Page<Inside: View>: View {
    let width: CGFloat
    @ViewBuilder let inside: Inside
    var body: some View {
        ScrollView { inside.frame(maxWidth: width).padding(.horizontal, 36).frame(maxWidth: .infinity) }.scrollBounceBehavior(.basedOnSize)
    }
}
