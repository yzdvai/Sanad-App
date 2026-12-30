import SwiftUI
import UniformTypeIdentifiers

/// The logo and one box. Home never scrolls: long text scrolls inside the box.
struct Home: View {
    /// A file is being held over the window.
    let over: Bool
    @Environment(Store.self) private var store
    @Kept private var picking = false
    var body: some View {
        @Bindable var store = store
        GeometryReader { space in
            // A short window gets a smaller logo. What is left under the box is for one thing at a time.
            let height = space.size.height, logo = min(200, max(104, height - 330)),
                top = max(8, min(height / 2 - 216, height - 300 - logo))
            VStack(spacing: 0) {
                LogoView(width: logo * 749 / 503).padding(.top, top).padding(.bottom, 34)
                box
                if store.technical { choices.padding(.top, 14) }
                VStack(spacing: 0) { below }.padding(.top, 18)
                Spacer(minLength: 0)
            }.frame(maxWidth: 680).padding(.horizontal, 36).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }
    private var ready: Bool {
        store.reading == nil && (store.file != nil || !store.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
    private var hint: Two {
        switch store.mic.mode {
        case .on: Two("Listening. Say your question", "أسمعك. قل سؤالك")
        case .wait: Two("One moment", "لحظة")
        case .off:
            store.file == nil && store.reading == nil
                ? Two("Ask, or check a claim", "اسأل، أو تحقق من خبر")
                : Two("Ask about it, or press return for a summary", "اسأل عنه، أو اضغط إدخال للملخص")
        }
    }
    private var box: some View {
        @Bindable var store = store
        return VStack(alignment: .leading, spacing: 0) {
            if let name = store.reading ?? store.file?.name {
                Button {
                    store.drop()
                } label: {
                    HStack(spacing: 8) {
                        if store.reading != nil {
                            ProgressView().controlSize(.small).scaleEffect(0.8).frame(width: 16)
                            Words(Two("Reading", "يقرأ"), size: 13, weight: .bold)
                        } else {
                            Image(systemName: Paper.picture(name) ? "photo.fill" : "doc.fill").font(.system(size: 12))
                        }
                        Say1(text: name, arabic: name.isArabic, size: 13, weight: .medium).lineLimit(1).truncationMode(.middle)
                        Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Color.soft)
                    }.padding(.horizontal, 12).frame(maxWidth: 380).fixedSize(horizontal: true, vertical: false).frame(height: 28)
                }.buttonStyle(Key(kind: .plain, radius: 10)).help(Two("Remove the file", "أزل الملف")[store.lang]).padding(.horizontal, 18)
                    .padding(.top, 14)
            }
            HStack(alignment: .bottom, spacing: 0) {
                Button {
                    store.pick()
                } label: {
                    Image(systemName: "paperclip").font(.system(size: 16, weight: .medium)).frame(width: 38, height: 42)
                }
                .buttonStyle(Key(kind: .plain, radius: 13)).padding([.bottom, .leading], 10.5).help(
                    Two("Add a file. It is read on this Mac.", "أضف ملفًا. يُقرأ على هذا الجهاز.")[store.lang]
                ).accessibilityLabel(Two("Add a file", "أضف ملفًا")[store.lang])
                Field(
                    hint: hint, text: $store.text, size: 19, lines: 5, ready: true, pad: CGSize(width: 14, height: 9),
                    paste: { store.paste($0) }, send: { store.send() }
                ).padding(.vertical, 9)
                Speak().padding(.bottom, 10.5).padding(.trailing, 9)
                Button {
                    store.send()
                } label: {
                    Image(systemName: "arrow.up").font(.system(size: 18, weight: .semibold)).frame(width: 44, height: 42)
                }
                .buttonStyle(Key(kind: .gold, radius: 13)).disabled(!ready || store.mic.mode != .off).padding([.bottom, .trailing], 10.5)
                .animation(.easeOut(duration: 0.15), value: ready).accessibilityLabel(Two("Ask", "اسأل")[store.lang]).help(
                    Two("Ask", "اسأل")[store.lang])
            }
        }.on(.sheet).background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.sheet))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color.gold, lineWidth: 3).opacity(over ? 1 : 0))
            .animation(.easeOut(duration: 0.15), value: over)
    }
    /// Technical: which way, and which model.
    private var choices: some View {
        @Bindable var store = store
        return HStack {
            Choices(
                items: [
                    (Way?.none, Two("Auto", "تلقائي")), (.fact, Two("Fact finding", "بحث عن حقيقة")), (.report, Two("Report", "تقرير"))
                ], value: $store.way)
            Spacer()
            Button {
                picking.toggle()
            } label: {
                HStack(spacing: 8) {
                    Text(verbatim: store.model).font(.plex(14, .medium)).lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).opacity(0.7)
                }.padding(.horizontal, 15).frame(maxWidth: 240).fixedSize(horizontal: true, vertical: false).frame(height: 37)
            }
            .buttonStyle(Key(kind: .window)).disabled(store.models.isEmpty).accessibilityLabel(
                "\(Two("Model", "النموذج")[store.lang]): \(store.model)"
            )
            .pop($picking, .bottom) {
                VStack(spacing: 0) {
                    ForEach(store.models, id: \.self) { name in
                        Pick(on: name == store.model, title: name) {
                            store.model = name; picking = false
                        }
                    }
                }.padding(.horizontal, 24).padding(.vertical, 10).frame(width: 270).on(.sheet)
            }
        }
    }
    /// One thing at a time: what is still missing, a file that can't be read, or the same question from before.
    @ViewBuilder private var below: some View {
        if let bad = store.bad {
            Words(bad, size: 14).foregroundStyle(Palette.window.soft)
        } else if let why = store.mic.bad {
            MicTrouble(why: why)
        } else if store.checked && !store.ready4 {
            ModelButton()
        } else if let part = store.hearing {
            VStack(spacing: 2) {
                Loading(part: part); Words(Two("Getting the mic ready", "يجهّز الميكروفون"), size: 14).foregroundStyle(Palette.window.soft)
            }
        } else if store.checked && !Keys.saved && store.file == nil && store.text.isEmpty {
            LineButton(Two("Add a search key", "أضف مفتاح البحث")) { store.go(.settings) }
        } else {
            let known =
                store.file == nil && store.text.trimmingCharacters(in: .whitespaces).count > 3 ? store.find(store.text, most: 2) : []
            if !known.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(known.enumerated()), id: \.element.id) { i, report in
                        if i > 0 { Rule() }; HistoryRow(report: report, day: true) { store.go(.answer(report.id)) }
                    }
                }.padding(.horizontal, 22).padding(.vertical, 4).on(.sheet).background(
                    RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.sheet))
            }
        }
    }
}
/// A choice in a list.
struct Pick: View {
    let on: Bool, title: String, action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.accent).opacity(on ? 1 : 0)
                Text(verbatim: title).font(.plex(15, on ? .medium : .regular)).lineLimit(1); Spacer(minLength: 0)
            }.frame(height: 36)
        }.buttonStyle(Row()).accessibilityAddTraits(on ? .isSelected : [])
    }
}
/// Press, speak, and the words are in the box.
private struct Speak: View {
    @Environment(Store.self) private var store
    @Environment(\.lang) private var lang
    var body: some View {
        @Bindable var store = store
        let mode = store.mic.mode, name = mode == .on ? Two("Done speaking", "انتهيت") : Two("Speak", "تحدث")
        Button {
            store.speak()
        } label: {
            Group {
                switch mode {
                case .off: Image(systemName: "mic.fill").font(.system(size: 16, weight: .medium))
                case .wait: Image(systemName: "ellipsis").font(.system(size: 16, weight: .medium))
                case .on: Bars(mic: store.mic)
                }
            }.frame(width: 38, height: 42)
        }.buttonStyle(Key(kind: mode == .on ? .gold : .plain, radius: 13)).disabled(store.hearing != nil || !store.ollama)
            .help((mode == .off ? Two("Speak your question. It stops when you do.", "قل سؤالك. يتوقف حين تتوقف.") : name)[lang])
            .accessibilityLabel(name[lang])
            .pop($store.offering, .bottom) {
                VStack(spacing: 6) {
                    Words(Two("Speak instead of typing", "تحدث بدل الكتابة"), size: 16, weight: .bold)
                    Words(Two("Your voice stays on this Mac.", "صوتك يبقى على هذا الجهاز."), size: 14).foregroundStyle(Color.soft)
                    LineButton(Two("Download once, \(Ear.size)", "نزّله مرة واحدة، \(Ear.size)")) { store.getMic() }.padding(.top, 10)
                }.padding(24).on(.sheet).speaking(lang)
            }
    }
}
/// What went wrong with the microphone, and the button that solves it.
struct MicTrouble: View {
    let why: Ear.Bad
    @Environment(\.palette) private var c
    var body: some View {
        VStack(spacing: 14) {
            Words(says, size: 14).foregroundStyle(c.soft)
            if why == .closed {
                LineButton(Two("Open System Settings", "افتح إعدادات النظام")) {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
                }
            }
            if why == .old {
                LineButton(Two("Update Ollama", "حدّث Ollama")) { NSWorkspace.shared.open(URL(string: "https://ollama.com/download/mac")!) }
            }
        }
    }
    private var says: Two {
        switch why {
        case .closed: Two("Allow Sanad to use the microphone, then try again", "اسمح لسند باستخدام الميكروفون، ثم حاول مرة أخرى")
        case .missing: Two("No microphone found", "لا يوجد ميكروفون")
        case .quiet: Two("Sanad heard nothing. Press the mic and speak", "لم يسمع سند شيئًا. اضغط الميكروفون وتحدث")
        case .server: Two("Open Ollama, then try again", "افتح Ollama، ثم حاول مرة أخرى")
        case .old: Two("The mic needs a newer Ollama", "يحتاج الميكروفون إصدارًا أحدث من Ollama")
        case .download: Two("The download stopped. Try again", "توقف التنزيل. حاول مرة أخرى")
        case .broken: Two("The mic did not work. Try again", "لم يعمل الميكروفون. حاول مرة أخرى")
        }
    }
}
/// How far a download is.
struct Loading: View {
    let part: Double
    var body: some View {
        HStack(spacing: 12) {
            ProgressView(value: part).frame(width: 220).tint(.gold); Words(Say.percent(part), size: 14, weight: .medium).monospacedDigit()
        }.frame(height: 40)
    }
}
/// Gets the one thing that is missing: Ollama, or the model.
struct ModelButton: View {
    @Environment(Store.self) private var store
    @Environment(\.palette) private var c
    var body: some View {
        let best = Brain.list[0]
        if let part = store.loading {
            Loading(part: part)
        } else if !store.ollama {
            LineButton(Two("Get Ollama, it runs the AI", "احصل على Ollama لتشغيل الذكاء")) {
                NSWorkspace.shared.open(URL(string: "https://ollama.com/download/mac")!)
            }
        } else {
            LineButton(
                store.loadTrouble
                    ? Two("Download stopped. Try again", "توقف التنزيل. حاول مرة أخرى")
                    : Two("Download the AI model, \(best.size)", "نزّل نموذج الذكاء، \(best.size)")
            ) { store.download(best.name) }
        }
    }
}
