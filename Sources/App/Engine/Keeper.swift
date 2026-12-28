import SwiftUI
import os

/// Keeps as much of the conversations on this phone as you've said it may use: what matters most first (recent, and people you only
/// know online), and what matters least goes first when there isn't room. The fetching is iOS's own background downloading: it goes on
/// when the app is closed, only over Wi-Fi, and picks a half-fetched video up where it was.
@MainActor @Observable final class Keeper {
    static let shared = Keeper()
    enum State: Equatable { case looking, off, waiting, going, done, away }
    struct Item: Codable, Hashable { var f = "", k = "", a = 0.0, s: Int64 = 0 }
    private struct Ref: Codable { var f = "", k = "", a = 0.0 }
    struct Part: Hashable { var t: String, n: Int64, c: String }

    private(set) var state = State.looking
    /// What's on this phone, and by kind.
    private(set) var used: Int64 = 0
    private(set) var parts: [Part] = []
    /// Still to come, and what there's no room for.
    private(set) var left = 0
    private(set) var leftBytes: Int64 = 0
    private(set) var out = 0
    private(set) var outBytes: Int64 = 0
    private(set) var total = 0
    /// Everything there is, and what this iPhone has free.
    private(set) var whole: Int64 = 0
    private(set) var room: Int64 = 0

    /// How big each file on the computer is, as it said last.
    nonisolated private static let sizes = OSAllocatedUnfairLock<[String: Int64]>(initialState: [:])
    nonisolated static func size(_ name: String) -> Int64? { sizes.withLock { $0[name] } }

    @ObservationIgnored private var soon: Task<Void, Never>?
    @ObservationIgnored private var busy = false
    @ObservationIgnored private var again = false
    @ObservationIgnored private var listed = ""
    @ObservationIgnored private var refused: Set<String> = []
    @ObservationIgnored private var anyway = false
    @ObservationIgnored private var queue: [Item] = []
    private let store = Store.shared, prefs = Prefs.shared
    private let list: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("messages/sizes")
    private init() { if let d = try? Data(contentsOf: list), let l = try? JSONDecoder().decode([String: Int64].self, from: d) { Self.sizes.withLock { $0 = l } } }

    /// Looks at what there is to do, a moment from now: things usually change several at a time.
    func look(after s: Double = 2.5) { soon?.cancel(); soon = Task { try? await Task.sleep(for: .seconds(s)); if !Task.isCancelled { await run() } } }
    /// The button: at once, and over mobile data too if that's what there is.
    func now() { anyway = Wire.now.mobile; refused = []; Task { await Fetcher.shared.stop(); await run() } }
    func changed() { Task { if !prefs.auto { await Fetcher.shared.stop() }; await run() } }

    private var limit: Int64 { prefs.limit > 0 ? Int64(prefs.limit * 1_000_000_000) : .max }
    /// Lower is sooner. A big video counts as older than it is.
    private static func rank(_ x: Item) -> Double {
        let mb = Double(x.s) / 1_000_000
        switch x.k { case "v": return x.a + 12 + mb * 0.5; case "f": return x.a + 12 + mb; case "s": return x.a + mb * 0.1; default: return x.a + mb * 0.3 }
    }

    func run() async {
        if busy { again = true; return }
        busy = true; defer { busy = false }
        repeat { again = false; await once() } while again
    }
    private func once() async {
        guard store.phase == .ready else { return }
        await store.ready(); await Core.shared.all()
        let net = await Wire.known(), free = net.free || anyway
        if Self.sizes.withLock({ $0.isEmpty }) ? net.on : free && store.listing != listed { await ask() }      // (the first time also on mobile data: it's small, and nothing can be said without it)
        let have = await Media.shared.here(), known = Self.sizes.withLock { $0 }
        let refs: [Ref] = await Core.shared.ask("media") ?? []
        var all = refs.compactMap { r -> Item? in let n = Media.real(r.f); return known[n].map { Item(f: r.f, k: r.k, a: r.a, s: $0) } }
        all.sort { Self.rank($0) < Self.rank($1) }

        // how much there's room for: what you've said, and never the iPhone's last few GB
        let here = have.values.reduce(Int64(0)) { $0 + $1.size }, room = (try? URL.homeDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage) ?? 0
        let most = min(limit, max(0, here + room - 3_000_000_000))
        var sum: Int64 = 0, want: [Item] = [], no: [Item] = [], wanted: Set<String> = []
        for x in all { if (x.k == "v" && !prefs.videos) || sum + x.s > most { no.append(x) } else { sum += x.s; want.append(x) } }
        for x in want { wanted.insert(Media.shared.name(x.f)); if x.k == "v" { wanted.insert(Media.shared.name(x.f + "/still.jpg")) } }

        // over the limit: what matters least goes, what you've looked at lately stays longest
        if here > most {
            let score = Dictionary(all.map { (Media.shared.name($0.f), Self.rank($0)) }) { min($0, $1) }, now = Date(); var over = here - most
            func matters(_ n: String, _ v: Media.Here) -> Double { let seen = v.used.map { 2 + now.timeIntervalSince($0) / 86400 } ?? 9999; return min(score[n] ?? 300, seen) }
            let l: [(n: String, s: Int64, r: Double)] = have.map { (n: $0.key, s: $0.value.size, r: matters($0.key, $0.value)) }
            var gone: [String] = []; for x in l.sorted(by: { $0.r > $1.r }) where over > 0 { gone.append(x.n); over -= x.s }
            await Media.shared.remove(gone); Testing.note("made room: \(gone.count) files")
        }
        let still = await Media.shared.here(), miss = want.filter { x in let v = still[Media.shared.name(x.f)]; return (v == nil || v!.size != x.s) && !refused.contains(x.f) }
        count(still, all); self.room = room; whole = all.reduce(0) { $0 + $1.s }; total = all.count; left = miss.count; leftBytes = miss.reduce(0) { $0 + $1.s }; out = no.count; outBytes = no.reduce(0) { $0 + $1.s }
        queue = miss
        guard prefs.auto || anyway else { state = .off; await Fetcher.shared.stop(); return }
        if known.isEmpty { state = net.on ? .looking : .away; return }
        if miss.isEmpty { state = .done; anyway = false; await Fetcher.shared.stop(); Testing.note("keeper: everything is here, \(want.count) files"); return }
        state = !net.on ? .away : free ? .going : .waiting
        if Testing.still, !free { return }      // (a simulated iPhone only pretends to be on mobile data: iOS would fetch it all the same)
        // handed to iOS even on mobile data: it starts by itself on the next Wi-Fi, whether the app is open or not
        await Fetcher.shared.want(miss, anyway: anyway)
    }
    private struct Entry: Decodable { var p: String, s: Int64 }
    private struct Listing: Decodable { var rev: String, files: [Entry]? }
    private func ask() async {
        guard let d = try? await Net.shared.get("/api/list?all=1", timeout: 40), let j = try? JSONDecoder().decode(Listing.self, from: d), let l = j.files else { return }
        let m = Dictionary(l.lazy.filter { $0.p.hasPrefix("data/Attachments/") || $0.p.hasPrefix("data/Avatars/") || $0.p.hasPrefix("data/Emoji/") }.map { (String($0.p.dropFirst(5)), $0.s) }) { a, _ in a }
        listed = store.listing; Self.sizes.withLock { $0 = m }; if let d = try? JSONEncoder().encode(m) { try? d.write(to: list, options: .atomic) }
    }
    private func count(_ have: [String: Media.Here], _ all: [Item]) {
        var by: [String: Int64] = [:], rest = have
        for x in all { if let v = rest.removeValue(forKey: Media.shared.name(x.f)) { by[x.k == "p" || x.k == "e" ? "p" : x.k == "v" ? "v" : x.k == "s" ? "s" : "o", default: 0] += v.size } }
        by["o", default: 0] += rest.values.reduce(0) { $0 + $1.size }
        used = by.values.reduce(0, +)
        parts = [Part(t: "Photos", n: by["p"] ?? 0, c: "#8b84ff"), Part(t: "Videos", n: by["v"] ?? 0, c: "#fb923c"), Part(t: "Recordings", n: by["s"] ?? 0, c: "#2fb8aa"), Part(t: "Other", n: by["o"] ?? 0, c: "#8d8d94")].filter { $0.n > 0 }
    }
    /// One has come.
    func came(_ f: String, _ n: Int64) {
        guard let i = queue.firstIndex(where: { $0.f == f }) else { return }
        let x = queue.remove(at: i); left = max(0, left - 1); leftBytes = max(0, leftBytes - x.s); used += n
        if queue.isEmpty { look(after: 0.5) } else if state != .going { state = .going }
        store.arrived(f)
    }
    /// The computer said no to one: not asked for again until the app starts anew.
    func no(_ f: String) { refused.insert(f); queue.removeAll { $0.f == f }; left = queue.count; if queue.isEmpty { look(after: 0.5) } }
    func removeAll() async { prefs.auto = false; await Fetcher.shared.stop(); await Media.shared.empty(); await run() }
    func forget() async { soon?.cancel(); await Fetcher.shared.stop(); listed = ""; refused = []; queue = []; used = 0; parts = []; left = 0; state = .looking; Self.sizes.withLock { $0 = [:] } }

    /// In a few words.
    var said: String {
        let b = leftBytes.formatted(.byteCount(style: .file))
        switch state {
        case .looking: return "Looking…"
        case .off: return left == 0 && total > 0 ? "Everything’s here" : "Only what you’ve looked at"
        case .waiting: return "\(left.formatted()) more on Wi-Fi (\(b))"
        case .away where left == 0: return "Not connected"
        case .away: return "\(left.formatted()) more when connected (\(b))"
        case .going: return "Downloading, \(left.formatted()) to go (\(b))"
        case .done: return out == 0 ? "Everything’s here" : "Everything there’s room for"
        }
    }
}

/// iOS's background downloads.
final class Fetcher: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    static let shared = Fetcher()
    /// What to tell iOS once it has handed over everything it fetched while the app was closed.
    @MainActor static var over: (() -> Void)?
    private let most = 150
    private struct Mine { var names: Set<String> = [], rest: [Keeper.Item] = [], anyway = false }
    private let mine = OSAllocatedUnfairLock(initialState: Mine())
    private lazy var session: URLSession = {
        let c = URLSessionConfiguration.background(withIdentifier: "app.messagesreader.media")
        c.sessionSendsLaunchEvents = true; c.isDiscretionary = false; c.httpShouldSetCookies = false; c.httpCookieAcceptPolicy = .never; c.urlCache = nil; c.httpMaximumConnectionsPerHost = 4; c.timeoutIntervalForRequest = 120; c.timeoutIntervalForResource = 3 * 86400
        return URLSession(configuration: c, delegate: self, delegateQueue: nil)
    }()
    func wake() { _ = session }

    /// These, in this order; nothing else.
    func want(_ l: [Keeper.Item], anyway: Bool) async {
        let names = Set(l.map(\.f)), from = Net.shared.server?.url; var going: Set<String> = []
        for t in await session.allTasks {
            let n = t.taskDescription ?? ""
            let u = t.originalRequest?.url, there = u?.host() == from?.host() && u?.port == from?.port      // (with two computers, the one that's asked may be another one now)
            if !names.contains(n) || !there || t.originalRequest?.allowsExpensiveNetworkAccess != anyway || going.contains(n) || t.state == .canceling { t.cancel() } else { going.insert(n) }
        }
        let had = going; mine.withLock { $0 = Mine(names: had, rest: l.filter { !had.contains($0.f) }, anyway: anyway) }
        more()
    }
    private func more() {
        let (l, anyway) = mine.withLock { m -> ([Keeper.Item], Bool) in
            let n = max(0, most - m.names.count), l = Array(m.rest.prefix(n)); m.rest.removeFirst(l.count); for x in l { m.names.insert(x.f) }; return (l, m.anyway)
        }
        for x in l {
            guard var r = try? Net.shared.request(Net.path("data/" + Media.real(x.f)), 120) else { return }
            r.allowsExpensiveNetworkAccess = anyway; r.allowsConstrainedNetworkAccess = anyway
            let t = session.downloadTask(with: r); t.taskDescription = x.f; t.countOfBytesClientExpectsToReceive = x.s; t.countOfBytesClientExpectsToSend = 500; t.resume()
        }
    }
    func stop() async { mine.withLock { $0 = Mine() }; for t in await session.allTasks { t.cancel() } }

    func urlSession(_ s: URLSession, downloadTask t: URLSessionDownloadTask, didFinishDownloadingTo u: URL) {
        guard let f = t.taskDescription, let h = t.response as? HTTPURLResponse else { return }
        guard h.statusCode == 200 else { if h.statusCode != 401 { Task { await Keeper.shared.no(f) } }; return }      // (being forgotten is noticed, and said, when the app next asks for news)
        let n = Media.shared.put(u, f); Task { await Keeper.shared.came(f, n) }
    }
    func urlSession(_ s: URLSession, task t: URLSessionTask, didCompleteWithError e: Error?) {
        guard let f = t.taskDescription else { return }
        let some = mine.withLock { m -> Bool in _ = m.names.remove(f); return !m.rest.isEmpty }
        if some { more() }
        if let e = e as? URLError, e.code != .cancelled { Task { await Keeper.shared.look(after: 60) } }
    }
    func urlSession(_ s: URLSession, task: URLSessionTask, didFinishCollecting m: URLSessionTaskMetrics) { Meter.shared.take(m) }
    func urlSessionDidFinishEvents(forBackgroundURLSession s: URLSession) { Task { @MainActor in Self.over?(); Self.over = nil } }
}
