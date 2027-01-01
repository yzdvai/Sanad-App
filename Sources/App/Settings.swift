// One line for each setting: its name, then the control.
import AppKit
import SwiftUI

struct SettingsView: View {
    @Environment(Store.self) private var store
    @Kept private var left: Int?
    @Kept private var saved = Keys.saved
    /// The model that a person is about to delete.
    @Kept private var leaving: String?
    var body: some View {
        Page(width: 720) {
            VStack(spacing: 0) {
                row(Two("Language", "اللغة")) { LanguageSwitch() }
                title(Two("AI model", "نموذج الذكاء"), Two("Runs on this Mac", "يعمل على هذا الجهاز"))
                ForEach(Brain.list, id: \.name, content: model)
                mic
                title(
                    Two("Web search", "البحث في الويب"),
                    !saved ? Two("Free: Parallel, Sabq, Ajel and Wikipedia", "مجاني: Parallel وسبق وعاجل وويكيبيديا") : left.map {
                        let n = Say.number($0); return Two("\(n.en) searches left this month", "بقي \(n.ar) عملية بحث هذا الشهر")
                    })
                row(Two("Add Tavily, for more sources", "أضف Tavily لمصادر أكثر")) { KeyBox(saved: $saved) }
                Words(
                    Two(
                        "Sanad \(Self.version). Made by Yazeed, Yahya, Abdulrahman and Salman.",
                        "سند \(Self.version). صنعه يزيد ويحيى وعبدالرحمن وسلمان."), size: 13
                ).foregroundStyle(Color.soft).padding(.top, 34)
            }.padding(.vertical, 26)
        }
        .onAppear { store.look() }
        .alert(
            Two("Delete \(leaving ?? "")? You can download it again.", "حذف \(leaving ?? "")؟ يمكنك تنزيله مرة أخرى.")[store.lang],
            isPresented: Binding(get: { leaving != nil }, set: { if !$0 { leaving = nil } })
        ) {
            Button(Two("Delete", "حذف")[store.lang], role: .destructive) { if let leaving { store.remove(leaving) } }
            Button(Two("Cancel", "إلغاء")[store.lang], role: .cancel) {}
        }
        .task(id: saved) {
            left = nil; if saved, let key = Keys.read() { left = await Web.left(key) }
        }
    }
    private static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    private func row<Middle: View>(_ t: Two, _ note: Two? = nil, @ViewBuilder _ middle: () -> Middle) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Words(t); if let note { Words(note, size: 13).foregroundStyle(Color.soft) }
                }
                Spacer(minLength: 0); middle()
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
                Act("arrow.down", Two("Download, \(Ear.size)", "تنزيل، \(Ear.size)")) { store.getMic() }
            }
        }
        if let why = store.mic.bad { MicTrouble(why: why).padding(.vertical, 16) }
    }
    private func used(_ t: Two) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)); Words(t, size: 14, weight: .medium)
        }.foregroundStyle(Color(0x1c6e4a, 0x6fd0a3))
    }
    /// Each model: use it, get it, or take it off this Mac.
    private func model(_ one: Mind) -> some View {
        row(Two(one.name), one.note) {
            if let now = store.loading, now.name == one.name {
                HStack(spacing: 10) {
                    Words(Say.percent(now.part), size: 14, weight: .medium).monospacedDigit()
                    Act("pause.fill", help: Two("Pause", "إيقاف مؤقت")) { store.pause() }
                }
            } else if !one.fits {
                Words(Two("Needs \(one.needs) GB of memory", "يحتاج ذاكرة \(one.needs) GB"), size: 14).foregroundStyle(Color.soft)
            } else if !store.here.contains(one.name) {
                Act("arrow.down", Two("Download, \(one.size)", "تنزيل، \(one.size)")) { store.download(one.name) }.disabled(store.loading != nil)
            } else {
                HStack(spacing: 10) {
                    if store.model == one.name { used(Two("In use", "مستخدم")) } else { Act("", Two("Use", "استخدم")) { store.model = one.name } }
                    Act("trash", help: Two("Take it off this Mac", "احذفه من هذا الجهاز")) { leaving = one.name }.disabled(store.running)
                }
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
