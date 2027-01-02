// Sanad for Mac: the window, its menus and its top bar.
import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular); NSApp.activate(); NSApp.servicesProvider = self
    }
    /// What to do with words from another app. The window says so when it is there.
    var take: ((String) -> Void)? { didSet { if let waiting { take?(waiting); self.waiting = nil } } }
    private var waiting: String?
    /// "Ask Sanad" in the Services menu of any app: the selected words land in the box.
    @objc func askSanad(_ board: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        guard let words = board.string(forType: .string), !words.isEmpty else { return }
        if let take { take(words) } else { waiting = words }
        NSApp.activate(ignoringOtherApps: true); NSApp.windows.first { $0.canBecomeMain }?.makeKeyAndOrderFront(nil)
    }
}

struct SanadApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Kept private var store = Store()
    /// Thin scroll bars that float, so both sides of every page stay equal.
    init() { UserDefaults.standard.set("WhenScrolling", forKey: "AppleShowScrollBars") }
    private func say(_ en: String, _ ar: String) -> String { Two(en, ar)[store.lang] }
    /// The answer on the screen.
    private var shown: Report? { if case .answer(let id) = store.screen { store.report(id) } else { nil } }
    var body: some Scene {
        Window("Sanad", id: "main") {
            Root().environment(store).frame(minWidth: 780, minHeight: 600).onAppear { delegate.take = { store.take($0) } }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in store.close() }
        }
        .windowStyle(.hiddenTitleBar).defaultSize(width: 1040, height: 740).windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .appInfo) { Button(say("About Sanad", "عن سند")) { store.go(.settings) } }
            CommandGroup(replacing: .appSettings) { Button(say("Settings…", "الإعدادات…")) { store.go(.settings) }.keyboardShortcut(",") }
            CommandGroup(replacing: .newItem) {
                Button(say("New Question", "سؤال جديد")) { store.fresh() }.keyboardShortcut("n")
                Button(say("Speak", "تحدث")) { store.speak() }.keyboardShortcut("d").disabled(store.running)
                Button(say("Open File…", "افتح ملفًا…")) { store.pick() }.keyboardShortcut("o")
                Button(say("History", "السجل")) { store.go(.history) }.keyboardShortcut("y")
                Divider()
                Button(say("Save as PDF…", "حفظ بصيغة PDF…")) { if let shown { Export.save(shown, .pdf, store.lang) } }.keyboardShortcut(
                    "s"
                ).disabled(shown == nil)
            }
            CommandGroup(after: .toolbar) {
                Button(
                    store.technical
                        ? say("Hide Technical Details", "أخفِ التفاصيل التقنية") : say("Show Technical Details", "أظهر التفاصيل التقنية")
                ) { store.technical.toggle() }.keyboardShortcut("t")
                Button(store.lang == .en ? "العربية" : "English") { store.lang = store.lang.other }.keyboardShortcut("l")
            }
            CommandGroup(replacing: .help) {}
        }
    }
}

/// The empty part of the top bar moves the window. A double click does what the Mac is set to do.
private struct TopBar: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Bar() }
    func updateNSView(_ view: NSView, context: Context) {}
    private final class Bar: NSView {
        override func mouseDown(with event: NSEvent) {
            guard event.clickCount == 2 else { window?.performDrag(with: event); return }
            switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
            case "None": break
            case "Minimize": window?.performMiniaturize(nil)
            default: window?.performZoom(nil)
            }
        }
    }
}
struct Root: View {
    @Environment(Store.self) private var store
    /// A file is being held over the window.
    @Kept private var over = false
    var body: some View {
        VStack(spacing: 0) {
            top.padding(.horizontal, 20).frame(height: 44).padding(.bottom, 8).background(TopBar())
            Group {
                switch store.screen {
                case .home: Home(over: over)
                case .working: Working().id(ObjectIdentifier(store.live))
                case .answer(let id): if let report = store.report(id) { Sheet { AnswerView(report: report).id(id) } } else { Color.clear }
                case .history: Sheet { HistoryView() }
                case .settings: Sheet { SettingsView() }
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .on(.window).background(Color.ground.ignoresSafeArea()).speaking(store.lang)
        // A file can be dropped anywhere in the window.
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }; store.add(url); return true
        } isTargeted: {
            over = $0
        }
        .onAppear { store.look() }
        .onAppear { DispatchQueue.main.async(execute: fit) }
        .background {
            Button("") {
                if Pops.closeLast() {
                } else if store.screen == .history, !store.search.isEmpty {
                    store.search = ""
                } else if store.mic.mode != .off {
                    store.mic.cancel()
                } else {
                    store.back()
                }
            }.keyboardShortcut(.cancelAction).opacity(0).disabled(store.screen == .home && store.mic.mode == .off).accessibilityHidden(true)
        }
    }
    private var top: some View {
        @Bindable var store = store
        return ZStack {
            HStack(spacing: 10) {
                if store.arrived != nil || store.lost, store.screen != .working {
                    Button {
                        store.see()
                    } label: {
                        Words(
                            store.arrived != nil ? Two("The answer is ready", "الجواب جاهز") : Two("The search stopped", "توقف البحث"),
                            size: 14, weight: .medium
                        ).padding(.horizontal, 15).frame(height: 37)
                    }.buttonStyle(Key(kind: .gold))
                } else if store.screen != .home, store.screen != .working {
                    let home = store.home, name = home ? Two("Home", "الرئيسية") : Two("Back", "رجوع")
                    Button {
                        if Date().timeIntervalSince(store.seen) >= 0.5 { store.leave() }
                    } label: {
                        if home {
                            Image(systemName: "house.fill").font(.system(size: 14, weight: .semibold)).frame(width: 43, height: 37)
                        } else {
                            HStack(spacing: 8) {
                                Image(systemName: "chevron.backward").font(.system(size: 12, weight: .bold))
                                Words(name, size: 14, weight: .medium)
                            }.padding(.horizontal, 15).frame(height: 37)
                        }
                    }.buttonStyle(Key(kind: .window)).help(name[store.lang]).accessibilityLabel(name[store.lang])
                }
                Spacer()
                Toggle(isOn: $store.technical) { Words(Two("Technical", "تقني"), size: 14, weight: .medium) }.toggleStyle(Switch())
                    .fixedSize().padding(.trailing, 6).help(
                        Two("See every step and its time", "شاهد كل خطوة ووقتها")[store.lang]
                    )
                tab("clock.arrow.circlepath", Two("History", "السجل"), .history)
                tab("gearshape.fill", Two("Settings", "الإعدادات"), .settings)
            }
            if let title {
                Words(title, size: 18, weight: .bold).lineLimit(1).fixedSize().accessibilityAddTraits(.isHeader).allowsHitTesting(false)
            }
        }
    }
    private var title: Two? {
        switch store.screen {
        case .history: Two("History", "السجل")
        case .settings: Two("Settings", "الإعدادات")
        default: nil
        }
    }
    /// A page as an icon. The page you are on is gold.
    private func tab(_ icon: String, _ t: Two, _ to: Store.Screen) -> some View {
        let on = store.screen == to
        return Button {
            if on { store.back() } else { store.go(to) }
        } label: {
            Image(systemName: icon).font(.system(size: 14, weight: .semibold)).frame(width: 43, height: 37)
        }.buttonStyle(Key(kind: on ? .gold : .window)).help(t[store.lang]).accessibilityLabel(t[store.lang]).accessibilityAddTraits(
            on ? .isSelected : [])
    }
    /// The window never opens larger than the screen it is on.
    private func fit() {
        guard let window = NSApp.windows.first(where: { $0.isVisible }), let screen = (window.screen ?? .main)?.visibleFrame,
            !screen.contains(window.frame)
        else { return }
        var frame = window.frame
        frame.size = CGSize(width: min(frame.width, screen.width), height: min(frame.height, screen.height))
        frame.origin = CGPoint(
            x: min(max(frame.minX, screen.minX), screen.maxX - frame.width),
            y: min(max(frame.minY, screen.minY), screen.maxY - frame.height))
        window.setFrame(frame, display: true)
    }
}
/// White paper on the navy window.
struct Sheet<Inside: View>: View {
    @ViewBuilder let inside: Inside
    var body: some View {
        inside.on(.sheet).background(Color.sheet).clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous)).padding(
            [.horizontal, .bottom], 14)
    }
}
