// One line for each setting: its name, then the control.
import AppKit
import SwiftUI

struct SettingsView: View {
    @Environment(Store.self) private var store
    @Kept private var left: Int?
    @Kept private var saved = Keys.saved
    var body: some View {
        Page(width: 720) {
            VStack(spacing: 0) {
                row(Two("Language", "اللغة")) { LanguageSwitch() }
                title(Two("AI model", "نموذج الذكاء"), Two("Runs on this Mac", "يعمل على هذا الجهاز"))
                if !store.ready4 {
                    HStack {
                        ModelButton(); Spacer()
                    }.padding(.vertical, 10); Rule()
                }
                ForEach(names, id: \.self, content: model)
                mic
                title(
                    Two("Web search", "البحث في الويب"),
                    left.map {
                        let n = Say.number($0); return Two("\(n.en) searches left this month", "بقي \(n.ar) عملية بحث هذا الشهر")
                    })
                row(Two("Tavily key", "مفتاح Tavily")) { KeyBox(saved: $saved) }
                Words(
                    Two(
                        "Sanad \(Self.version). Made by Yazeed, Yahya, Abdulrahman and Salman.",
                        "سند \(Self.version). صنعه يزيد ويحيى وعبدالرحمن وسلمان."), size: 13
                ).foregroundStyle(Color.soft).padding(.top, 34)
            }.padding(.vertical, 26)
        }
        .task { while !Task.isCancelled { await store.look(); try? await Task.sleep(for: .seconds(5)) } }
        .task(id: saved) {
            left = nil; if saved, let key = Keys.read() { left = await Web.left(key) }
        }
    }
    private static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    private func row<Middle: View>(_ t: Two, @ViewBuilder _ middle: () -> Middle) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                Words(t); Spacer(minLength: 0); middle()
            }.frame(minHeight: 56); Rule()
        }
    }
    private func title(_ t: Two, _ note: Two?) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Words(t, size: 16, weight: .bold); Spacer(); if let note { Words(note, size: 13).foregroundStyle(Color.soft) }
        }.padding(.top, 32).padding(.bottom, 6)
    }
    /// The model that listens.
    @ViewBuilder private var mic: some View {
        row(Two("Mic: \(Ear.name)", "الميكروفون: \(Ear.name)")) {
            if let part = store.hearing {
                Words(Say.percent(part), size: 14, weight: .medium).monospacedDigit()
            } else if store.hears {
                used(Two("Ready", "جاهز"))
            } else {
                Act("arrow.down", Two("Download, \(Ear.size)", "تنزيل، \(Ear.size)")) { store.getMic() }.disabled(!store.ollama)
            }
        }
        if let why = store.mic.bad { MicTrouble(why: why).padding(.vertical, 16) }
    }
    private func used(_ t: Two) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)); Words(t, size: 14, weight: .medium)
        }.foregroundStyle(Color(0x1c6e4a, 0x6fd0a3))
    }
    /// Models that are here, then the ones that can be downloaded.
    private var names: [String] { let here = store.models; return here + Brain.offers.filter { !here.contains($0) } }
    @ViewBuilder private func model(_ name: String) -> some View {
        let here = Brain.tag(name, in: store.installed), one = Brain.list.first { $0.name == name },
            fits = Brain.fits(here.flatMap { store.installed[$0] } ?? 0)
        row(Two(name)) {
            if here == nil {
                if store.loading == nil, let one {
                    Act("arrow.down", Two("Download, \(one.size)", "تنزيل، \(one.size)")) { store.download(name) }.disabled(!store.ollama)
                }
            } else if !fits {
                Words(Two("Too large for this Mac", "أكبر من ذاكرة هذا الجهاز"), size: 14).foregroundStyle(Color.soft)
            } else if store.model == name {
                used(Two("In use", "مستخدم"))
            } else {
                Act("", Two("Use", "استخدم")) { store.model = name }
            }
        }
    }
}
/// The key is kept in the Mac's own password store, and goes only to Tavily.
private struct KeyBox: View {
    @Binding var saved: Bool
    @Kept private var key = ""
    @Kept private var asking = false
    @Environment(\.lang) private var lang
    @FocusState private var typing: Bool
    var body: some View {
        if saved {
            Act("trash", Two("Remove", "إزالة")) { asking = true }
                .alert(Two("Remove the key?", "إزالة المفتاح؟")[lang], isPresented: $asking) {
                    Button(Two("Remove", "إزالة")[lang], role: .destructive) {
                        Keys.save(""); saved = false
                    }; Button(Two("Cancel", "إلغاء")[lang], role: .cancel) {}
                }
        } else {
            HStack(spacing: 8) {
                Act("arrow.up.right", Two("Get a free key", "احصل على مفتاح مجاني")) {
                    NSWorkspace.shared.open(URL(string: "https://app.tavily.com")!)
                }
                SecureField("", text: $key, prompt: Text(verbatim: "tvly-…")).textFieldStyle(.plain).focused($typing).font(.plex(15))
                    .multilineTextAlignment(.center).padding(.horizontal, 14).frame(width: 170, height: 34).background(
                        RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.field)
                    ).contentShape(Rectangle()).onTapGesture { typing = true }.accessibilityLabel("Tavily key").onSubmit(save)
                Act("checkmark", help: Two("Save", "حفظ"), action: save).disabled(key.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }
    private func save() {
        let clean = key.trimmingCharacters(in: .whitespacesAndNewlines); if !clean.isEmpty { Keys.save(clean); key = ""; saved = true }
    }
}
