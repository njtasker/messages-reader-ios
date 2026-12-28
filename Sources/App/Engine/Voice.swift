import SwiftUI
import AVFoundation
import MediaPlayer

/// One player for every recording.
@MainActor @Observable final class Voice: NSObject, AVAudioPlayerDelegate {
    static let shared = Voice()
    private(set) var file = ""
    private(set) var playing = false
    private(set) var busy = false
    private(set) var at = 0.0
    private(set) var length = 0.0
    private var player: AVAudioPlayer? = nil
    private var tick: Task<Void, Never>?
    private var wants: [String: Double] = [:]
    /// The recording to go on to when one ends: the next message, if that's one too.
    @ObservationIgnored var following: ((String) -> String?)? = nil
    static let rates = [1.0, 1.25, 1.5, 2.0]
    var rate: Double { Prefs.shared.rate > 0 ? Prefs.shared.rate : Store.shared.look.rate }

    func toggle(_ f: String) {
        if f == file, let p = player { if p.isPlaying { p.pause(); playing = false } else { play(p) }; return }
        stop(); file = f; busy = true; at = 0; length = 0
        Task {
            do {
                let u = try await Media.shared.file(f); guard file == f else { return }
                let even = Prefs.shared.even ? await Level.of(f, u) : nil, p = try await Task.detached { try Self.open(even ?? u) }.value; guard file == f else { return }
                p.delegate = self; p.enableRate = true; p.prepareToPlay(); player = p; length = p.duration
                if let x = wants[f] { p.currentTime = x * p.duration; wants[f] = nil }
                busy = false; play(p)
            } catch { if file == f { busy = false; file = "" }; Store.shared.say(error is NetError ? error.localizedDescription : "This recording can’t be played.") }
        }
    }
    /// iOS plays most recordings as they are; Discord's (Opus in Ogg) are repacked, without changing the sound.
    nonisolated static func open(_ u: URL) throws -> AVAudioPlayer {
        do { return try AVAudioPlayer(contentsOf: u) } catch { guard let d = try? Data(contentsOf: u), let c = OggOpus.toCaf(d) else { throw error }; return try AVAudioPlayer(data: c, fileTypeHint: AVFileType.caf.rawValue) }
    }
    private func play(_ p: AVAudioPlayer) {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio); try? AVAudioSession.sharedInstance().setActive(true)
        p.rate = Float(rate); p.play(); playing = true; controls(); nowPlaying()
        tick?.cancel(); tick = Task { while !Task.isCancelled, let p = player, p.isPlaying { at = p.currentTime; try? await Task.sleep(for: .milliseconds(50)) } }
    }
    /// Play, pause and skipping on the lock screen. It says only "Voice message": the lock screen can be seen by anyone.
    @ObservationIgnored private var wired = false
    private func controls() {
        guard !wired else { return }; wired = true
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in Task { @MainActor in if let self, let p = self.player, !p.isPlaying { self.play(p) } }; return .success }
        c.pauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.pause() }; return .success }
        c.skipForwardCommand.preferredIntervals = [10]; c.skipBackwardCommand.preferredIntervals = [10]
        c.skipForwardCommand.addTarget { [weak self] _ in Task { @MainActor in self?.skip(10) }; return .success }
        c.skipBackwardCommand.addTarget { [weak self] _ in Task { @MainActor in self?.skip(-10) }; return .success }
        // a call or an alarm stops it; so does unplugging the headphones, rather than carrying on through the speaker
        let n = NotificationCenter.default
        n.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] x in if x.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue { Task { @MainActor in self?.pause() } } }
        n.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] x in if x.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue { Task { @MainActor in self?.pause() } } }
    }
    private func pause() { guard let p = player, playing else { return }; p.pause(); playing = false; at = p.currentTime; nowPlaying() }
    private func skip(_ s: Double) { guard let p = player else { return }; p.currentTime = max(0, min(p.duration - 0.1, p.currentTime + s)); at = p.currentTime; nowPlaying() }
    private func nowPlaying() { MPNowPlayingInfoCenter.default().nowPlayingInfo = player.map { [MPMediaItemPropertyTitle: "Voice message", MPMediaItemPropertyPlaybackDuration: $0.duration, MPNowPlayingInfoPropertyElapsedPlaybackTime: $0.currentTime, MPNowPlayingInfoPropertyPlaybackRate: $0.isPlaying ? rate : 0] } }
    func stop() {
        // a long one carries on from there next time
        if let p = player, p.duration > 90, p.currentTime > 10, p.currentTime < p.duration - 10 { wants[file] = p.currentTime / p.duration }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil; tick?.cancel(); player?.stop(); player = nil; playing = false; file = ""; busy = false
    }
    func seek(_ f: String, _ x: Double) { if f == file, let p = player { p.currentTime = max(0, min(0.999, x)) * p.duration; at = p.currentTime } else { wants[f] = x } }
    func nextRate() { let i = Self.rates.firstIndex { $0 > rate + 0.01 }; Prefs.shared.rate = i.map { Self.rates[$0] } ?? 1; player?.rate = Float(rate) }
    nonisolated func audioPlayerDidFinishPlaying(_ p: AVAudioPlayer, successfully ok: Bool) {
        Task { @MainActor in
            guard p === player else { return }
            if ok, let n = following?(file) { toggle(n); return }
            playing = false; at = 0; p.currentTime = 0; try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}

/// Quiet recordings made louder and loud ones quieter, as on the PC: how loud the speech is gets measured (leaving out the
/// pauses), it's brought to the same level as the others, and the loudest moments are held back so nothing crackles.
enum Level {
    static let goal = -18.0
    /// A levelled copy to play. nil: it's fine as it is, long, or can't be measured.
    static func of(_ name: String, _ u: URL) async -> URL? {
        let to = await Media.shared.beside(name, "level.m4a")
        if FileManager.default.fileExists(atPath: to.path) { return to }
        let r = await Task.detached(priority: .userInitiated) { make(u, to) }.value
        if let r { await Testing.note("levelled \(name): \(r)") }
        return r == nil ? nil : to
    }
    private static func make(_ u: URL, _ to: URL) -> String? {
        let (src, temp) = OggOpus.readable(u); defer { if temp { try? FileManager.default.removeItem(at: src) } }
        guard let m = measure(src), m.loud > -69 else { return nil }
        let by = max(-12, min(30, goal - m.loud)); if abs(by) < 1.5 { return nil }
        let k = Float(pow(10, by / 20)), top: Float = 0.89
        // the gain for each 5 ms: what's wanted, less where a peak would go over, easing back afterwards
        var g = m.peaks.map { $0 * k > top ? top / $0 : k }, r = k
        for i in g.indices { r = min(g[i], r + (k - r) * 0.06); g[i] = r }
        let half = to.deletingLastPathComponent().appendingPathComponent(UUID().uuidString + ".m4a")
        do {
            let f = try AVAudioFile(forReading: src), fm = f.processingFormat, ch = Int(fm.channelCount)
            guard let b = AVAudioPCMBuffer(pcmFormat: fm, frameCapacity: 32768) else { return nil }
            do {
                let o = try AVAudioFile(forWriting: half, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: fm.sampleRate, AVNumberOfChannelsKey: ch, AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue], commonFormat: fm.commonFormat, interleaved: fm.isInterleaved)
                var at = 0
                while f.framePosition < f.length {
                    try f.read(into: b); let n = Int(b.frameLength); if n == 0 { break }
                    guard let d = b.floatChannelData else { return nil }
                    for i in 0..<n {
                        let j = min(g.count - 1, (at + i) / m.step), x = Float((at + i) % m.step) / Float(m.step)
                        let a = min(g[max(0, j - 1)], g[j]), z = min(g[j], g[min(g.count - 1, j + 1)]), v = a + (z - a) * x
                        for c in 0..<ch { d[c][i] *= v }
                    }
                    at += n; try o.write(from: b)
                }
            }
            try? FileManager.default.removeItem(at: to); try FileManager.default.moveItem(at: half, to: to)
        } catch { try? FileManager.default.removeItem(at: half); return nil }
        return Testing.still2 ? String(format: "%.1f dB, by %.1f, now %.1f", m.loud, by, measure(to)?.loud ?? 0) : ""
    }
    private static func measure(_ u: URL) -> (loud: Double, peaks: [Float], step: Int)? {
        guard let f = try? AVAudioFile(forReading: u), f.length > 0 else { return nil }
        let rate = f.processingFormat.sampleRate, ch = Int(f.processingFormat.channelCount), step = max(1, Int(rate * 0.005)), hop = max(1, Int(rate * 0.1))
        guard Double(f.length) < rate * 600, let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: 32768) else { return nil }
        let a: Double = exp(-200 * Double.pi / rate)
        var p = 0.0, px = 0.0, sum = 0.0, i = 0
        var hops: [Double] = [], peaks: [Float] = [], peak: Float = 0
        while f.framePosition < f.length, (try? f.read(into: b)) != nil, b.frameLength > 0, let d = b.floatChannelData {
            for k in 0..<Int(b.frameLength) {
                var x: Float = 0; for c in 0..<ch { x += d[c][k]; peak = max(peak, abs(d[c][k])) }; let v = Double(x) / Double(ch)
                p = a * (p + v - px); px = v; sum += p * p; i += 1
                if i % step == 0 { peaks.append(peak); peak = 0 }
                if i % hop == 0 { hops.append(sum / Double(hop)); sum = 0 }
            }
        }
        peaks.append(peak); if hops.isEmpty { hops = [sum / Double(max(1, i))] }
        func db(_ x: Double) -> Double { 10 * log10(x) }
        func mean(_ l: [Double]) -> Double { l.reduce(0, +) / Double(l.count) }
        var ms: [Double] = []
        if hops.count < 4 { ms.append(mean(hops) + 1e-12) } else { for k in 3..<hops.count { ms.append(mean(Array(hops[(k - 3)...k])) + 1e-12) } }
        let one = ms.filter { db($0) > -70 }; guard !one.isEmpty else { return (-70, peaks, step) }
        let low = db(mean(one)) - 10; return (db(mean(one.filter { db($0) > low })), peaks, step)
    }
}

/// How loud a recording is along its length, for drawing it.
actor Waves {
    static let shared = Waves()
    private var all: [String: [Float]] = [:]
    func of(_ f: String, bars: Int = 34) async -> [Float] {
        if let x = all[f] { return x }
        if Media.shared.kept(f) == nil, await !Media.may(f) { return [] }      // (not only to draw it, on mobile data)
        guard let u = try? await Media.shared.file(f) else { return [] }
        let r = Self.read(u, bars); all[f] = r; return r
    }
    private static func read(_ u: URL, _ bars: Int) -> [Float] {
        let (url, temp) = OggOpus.readable(u)
        defer { if temp { try? FileManager.default.removeItem(at: url) } }
        guard let f = try? AVAudioFile(forReading: url), f.length > 0, f.length < 48_000 * 60 * 20 else { return [] }
        let per = AVAudioFrameCount(max(1, f.length / Int64(bars)))
        guard let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: per) else { return [] }
        var out: [Float] = []
        while out.count < bars, (try? f.read(into: b, frameCount: per)) != nil, b.frameLength > 0, let c = b.floatChannelData?[0] {
            var s: Float = 0, n: Float = 0; for i in stride(from: 0, to: Int(b.frameLength), by: 8) { s += c[i] * c[i]; n += 1 }
            out.append((s / max(1, n)).squareRoot())
        }
        let top = max(out.max() ?? 0, 0.01); return out.map { ($0 / top).squareRoot() }
    }
}

/// Opus from an Ogg file into a CAF file: the same sound in a wrapper iOS can always open.
enum OggOpus {
    /// The file itself if iOS can read it, or a repacked copy (temp: to be deleted afterwards).
    static func readable(_ u: URL) -> (URL, temp: Bool) {
        if (try? AVAudioFile(forReading: u)) != nil { return (u, false) }
        guard let d = try? Data(contentsOf: u), let c = toCaf(d) else { return (u, false) }
        let t = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".caf"); try? c.write(to: t); return (t, true)
    }
    static func toCaf(_ d: Data) -> Data? {
        let b = [UInt8](d); var i = 0, packets: [ArraySlice<UInt8>] = [], part: [UInt8] = []
        while i + 27 <= b.count {
            guard b[i] == 0x4f, b[i + 1] == 0x67, b[i + 2] == 0x67, b[i + 3] == 0x53 else { return nil }
            let n = Int(b[i + 26]); guard i + 27 + n <= b.count else { break }
            var at = i + 27 + n
            for k in 0..<n { let l = Int(b[i + 27 + k]); guard at + l <= b.count else { return nil }; part += b[at..<at + l]; at += l; if l < 255 { packets.append(part[...]); part = [] } }
            i = at
        }
        guard packets.count > 2, let h = packets.first, h.count >= 19, Array(h.prefix(8)) == Array("OpusHead".utf8) else { return nil }
        let ch = UInt32(h[h.startIndex + 9]), skip = Int(h[h.startIndex + 10]) | Int(h[h.startIndex + 11]) << 8, sound = Array(packets.dropFirst(2)).filter { !$0.isEmpty }
        guard let one = sound.first else { return nil }
        let per = frames(one); guard per > 0, sound.allSatisfy({ frames($0) == per }) else { return nil }
        var o = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.bigEndian) { o.append(contentsOf: $0) } }
        func i64(_ v: Int64) { withUnsafeBytes(of: v.bigEndian) { o.append(contentsOf: $0) } }
        func tag(_ s: String) { o.append(contentsOf: s.utf8) }
        tag("caff"); o.append(contentsOf: [0, 1, 0, 0])
        tag("desc"); i64(32); withUnsafeBytes(of: Double(48000).bitPattern.bigEndian) { o.append(contentsOf: $0) }; tag("opus"); u32(0); u32(0); u32(UInt32(per)); u32(ch); u32(0)
        var sizes: [UInt8] = []
        for p in sound { var v = p.count, l = [UInt8(v & 127)]; v >>= 7; while v > 0 { l.insert(UInt8(v & 127) | 128, at: 0); v >>= 7 }; sizes += l }
        tag("pakt"); i64(Int64(24 + sizes.count)); i64(Int64(sound.count)); i64(Int64(max(0, sound.count * per - skip))); u32(UInt32(skip)); u32(0); o.append(contentsOf: sizes)
        tag("data"); i64(Int64(4 + sound.reduce(0) { $0 + $1.count })); u32(0); for p in sound { o.append(contentsOf: p) }
        return o
    }
    /// Samples (at 48 kHz) in one packet, from its first bytes.
    private static func frames(_ p: ArraySlice<UInt8>) -> Int {
        let c = p[p.startIndex], g = Int(c >> 3)
        let one = g < 12 ? [480, 960, 1920, 2880][g & 3] : g < 16 ? [480, 960][g & 1] : [120, 240, 480, 960][g & 3]
        switch c & 3 { case 0: return one; case 1, 2: return one * 2; default: return p.count > 1 ? one * Int(p[p.startIndex + 1] & 63) : 0 }
    }
}
