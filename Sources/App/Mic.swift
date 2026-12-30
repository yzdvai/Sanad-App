// The microphone: listens until a person has finished, and hands the voice to Ear.
import AVFoundation
import Observation
import SwiftUI

@MainActor @Observable final class Mic {
    /// `wait` is getting ready, or writing the words down.
    enum Mode { case off, wait, on }
    private(set) var mode = Mode.off
    /// How loud the voice is now, from 0 to 1.
    private(set) var level = 0.0
    private(set) var bad: Ear.Bad?
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var enough = false

    /// Listens, and gives back the words.
    func start(_ done: @escaping @MainActor (String) -> Void) {
        guard mode == .off else { return }
        bad = nil; enough = false; mode = .wait
        work = Task {
            do {
                let voice = try await listen()
                try Task.checkCancellation()
                mode = .wait
                let words = try await Ear.write(voice)
                try Task.checkCancellation()
                mode = .off; done(words)
            } catch { if !Task.isCancelled { mode = .off; bad = error as? Ear.Bad ?? .broken } }
        }
    }
    /// The person has finished: write it down.
    func finish() { enough = true }
    /// Forgets what was said.
    func cancel() { guard mode != .off else { return }; work?.cancel(); work = nil; mode = .off; level = 0 }
    func forget() { if bad != nil { bad = nil } }
    func fail(_ why: Ear.Bad) { bad = why }

    private func listen() async throws -> [Int16] {
        guard await AVCaptureDevice.requestAccess(for: .audio) else { throw Ear.Bad.closed }
        guard AVCaptureDevice.default(for: .audio) != nil else { throw Ear.Bad.missing }
        try Task.checkCancellation()
        guard await Brain.wake() != nil else { throw Ear.Bad.server }
        try Task.checkCancellation()
        // The model loads while the person speaks.
        Task.detached(priority: .utility) { try? await Ear.load() }
        // The voice is in a file only until it is written down.
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("sanad-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: file); level = 0 }
        guard
            let tape = try? AVAudioRecorder(
                url: file,
                settings: [
                    AVFormatIDKey: Int(kAudioFormatLinearPCM), AVSampleRateKey: Double(Ear.rate), AVNumberOfChannelsKey: 1,
                    AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false
                ])
        else { throw Ear.Bad.missing }
        tape.isMeteringEnabled = true
        guard tape.record() else { throw Ear.Bad.missing }
        defer { tape.stop() }
        mode = .on
        var turn = Ear.Turn(), last = Date()
        while !enough, !turn.over, !turn.empty {
            try await Task.sleep(for: .milliseconds(50))
            tape.updateMeters()
            let now = tape.averagePower(forChannel: 0), time = Date()
            turn.hear(now, time.timeIntervalSince(last)); last = time
            level = turn.height(now)
        }
        tape.stop()
        guard let data = try? Data(contentsOf: file), let voice = Ear.voice(Ear.samples(data)) else { throw Ear.Bad.quiet }
        return voice
    }
}
/// Four bars that move with the voice.
struct Bars: View {
    let mic: Mic
    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array([0.55, 1, 0.8, 0.45].enumerated()), id: \.offset) { _, part in
                RoundedRectangle(cornerRadius: 1.5).frame(width: 3, height: 4 + 16 * part * mic.level)
            }
        }.frame(height: 20).animation(.easeOut(duration: 0.1), value: mic.level)
    }
}
