import SwiftUI
import AVFoundation

/// A voice message of your own (1.13), as on the computer (recvoice.js): when it's done it's beside the words like any file ("out/<id>~Voice message.m4a"),
/// to listen to first. Leaving the app, a call or ten minutes end it, and what there is is kept.
@MainActor @Observable final class Recorder: NSObject, AVAudioRecorderDelegate {
    static let shared = Recorder()
    static let most = 600.0
    /// Whose conversation it's for ("" when there's none).
    private(set) var file = ""
    private(set) var secs = 0.0
    private(set) var levels: [CGFloat] = []
    @ObservationIgnored private var r: AVAudioRecorder?
    @ObservationIgnored private var name = ""
    @ObservationIgnored private var tick: Task<Void, Never>?
    @ObservationIgnored private var starting = false
    @ObservationIgnored private var wired = false

    func start(_ f: String) async {
        guard file.isEmpty, !starting else { return }; starting = true; defer { starting = false }
        guard (Outbox.shared[f].pics ?? []).count < Pics.most else { Store.shared.say("\(Pics.most) in a message at most"); return }
        Voice.shared.stop(); let n = "out/" + UUID().uuidString.lowercased() + "~Voice message.m4a"
        if !Testing.still {
            guard await AVAudioApplication.requestRecordPermission() else { Buzz.bad(); Store.shared.say("My Messages isn’t allowed to use the microphone. It’s in the Settings app, under Apps → My Messages."); return }
            do {
                let s = AVAudioSession.sharedInstance(); try s.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP]); try s.setActive(true)
                let x = try AVAudioRecorder(url: Pics.at(n), settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 96000])
                x.delegate = self; x.isMeteringEnabled = true; guard x.record(forDuration: Self.most) else { throw CocoaError(.fileWriteUnknown) }; r = x
            } catch { rest(); Pics.drop([n]); Buzz.bad(); Store.shared.say("The microphone couldn’t be used."); return }
            wire()
        }
        name = n; secs = 0; levels = []; withAnimation(.snappy(duration: 0.2)) { file = f }; Buzz.tap()
        let from = Date()
        tick = Task { while !Task.isCancelled {
            if let r { r.updateMeters(); secs = r.currentTime; levels.append(CGFloat(max(0.04, min(1, (Double(r.averagePower(forChannel: 0)) + 50) / 45)))) } else { secs = Date().timeIntervalSince(from); levels.append(0.5 + 0.4 * sin(secs * 6)) }
            if levels.count > 60 { levels.removeFirst() }
            try? await Task.sleep(for: .milliseconds(80))
        } }
    }
    /// What's been said so far, beside the words. → whether there's something.
    @discardableResult func done() async -> Bool {
        let f = file, n = name, t = r?.currentTime ?? secs; guard !f.isEmpty else { return false }
        end(); if Testing.still { await Testing.sound(Pics.at(n), t) }
        guard max(t, secs) >= 0.5, (try? AVAudioPlayer(contentsOf: Pics.at(n)))?.duration ?? 0 > 0.3 else { Pics.drop([n]); Store.shared.say("That was too short"); return false }
        withAnimation(.snappy(duration: 0.25)) { Outbox.shared[f].pics = (Outbox.shared[f].pics ?? []) + [n] }; Buzz.good(); return true
    }
    func cancel() { let n = name; guard !file.isEmpty else { return }; end(); Pics.drop([n]); Buzz.tap() }
    private func end() { tick?.cancel(); let x = r; r = nil; x?.delegate = nil; x?.stop(); rest(); withAnimation(.snappy(duration: 0.2)) { file = "" }; name = "" }
    private func rest() { if !Testing.still { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) } }
    private func wire() {
        guard !wired else { return }; wired = true; let c = NotificationCenter.default
        c.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] x in if x.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue { Task { @MainActor in await self?.done() } } }
        c.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in Task { @MainActor in await self?.done() } }
    }
    nonisolated func audioRecorderDidFinishRecording(_ x: AVAudioRecorder, successfully ok: Bool) { Task { @MainActor in if !self.file.isEmpty { Store.shared.say("That’s ten minutes, the most in one"); await self.done() } } }
}

/// Where the words go, while it's recording.
struct RecordBar: View {
    @State private var dim = false
    private let r = Recorder.shared
    private var time: String { String(format: "%d:%02d", Int(r.secs) / 60, Int(r.secs) % 60) }
    var body: some View {
        HStack(spacing: 10) {
            Button { r.cancel() } label: { Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.dim).frame(width: 40, height: 44).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel("Throw it away").accessibilityIdentifier("rec-cancel")
            Circle().fill(Theme.red).frame(width: 9, height: 9).opacity(dim ? 0.25 : 1).onAppear { if !Testing.still { withAnimation(.easeInOut(duration: 0.7).repeatForever()) { dim = true } } }.accessibilityHidden(true)
            Text(time).monospacedDigit().accessibilityIdentifier("rec-time")
            GeometryReader { g in
                let n = max(1, Int(g.size.width / 5))
                HStack(spacing: 2) { ForEach(Array(r.levels.suffix(n).enumerated()), id: \.offset) { _, l in Capsule().fill(Theme.accent).frame(width: 3, height: max(3, 26 * l)) } }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
            }.frame(height: 30).clipped().accessibilityHidden(true)
            Button { Task { await r.done() } } label: { Image(systemName: "stop.fill").font(.system(size: 15)).foregroundStyle(Theme.red).frame(width: 36, height: 44).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel("Done: listen to it first").accessibilityIdentifier("rec-done")
        }.padding(.leading, 4).frame(minHeight: 44)
    }
}
