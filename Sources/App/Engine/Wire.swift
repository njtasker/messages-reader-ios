import SwiftUI
import Network
import os

/// Whether fetching costs anything: on Wi-Fi it's free; on mobile data, a hotspot or in Low Data Mode it isn't.
@MainActor @Observable final class Wire {
    static let shared = Wire()
    struct State: Equatable, Sendable { var on = true, free = false, saving = false, known = false; var mobile: Bool { on && !free } }
    private(set) var state = State()
    nonisolated private static let box = OSAllocatedUnfairLock(initialState: State())
    /// From anywhere.
    nonisolated static var now: State { box.withLock { $0 } }
    /// iOS says what the phone is connected by a moment after the app starts.
    nonisolated static func known() async -> State { for _ in 0..<40 where !now.known { try? await Task.sleep(for: .milliseconds(25)) }; return now }

    private let all = NWPathMonitor(), wifi = NWPathMonitor(requiredInterfaceType: .wifi)
    private init() {
        #if DEBUG
        if Testing.still2 { set(State(on: true, free: ProcessInfo.processInfo.environment["TEST_NET"] != "mobile", known: true)); return }
        #endif
        for m in [all, wifi] { m.pathUpdateHandler = { [weak self] _ in Task { @MainActor in self?.look() } }; m.start(queue: .main) }
    }
    private func look() {
        // with Tailscale on, everything goes through its tunnel, which says nothing of what's under it: so Wi-Fi is asked about by itself
        let p = all.currentPath, w = wifi.currentPath, on = p.status == .satisfied, saving = p.isConstrained || (w.status == .satisfied && w.isConstrained)
        let cable = !p.usesInterfaceType(.cellular) && p.usesInterfaceType(.wiredEthernet)
        set(State(on: on, free: on && !saving && !p.isExpensive && (w.status == .satisfied ? !w.isExpensive : cable), saving: saving, known: true))
    }
    private func set(_ s: State) {
        guard s != state else { return }
        let was = state; state = s; Self.box.withLock { $0 = s }
        if s.free, !was.free { Keeper.shared.look() }
    }
}

/// Counts what the app fetches and sends each month: on mobile data, and on Wi-Fi.
final class Meter: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    static let shared = Meter()
    private let box = OSAllocatedUnfairLock(initialState: (UserDefaults.standard.dictionary(forKey: "used") as? [String: [Int]]) ?? [:])
    private static func key(_ back: Int) -> String { let d = Calendar.current.date(byAdding: .month, value: -back, to: Date()) ?? Date(), c = Calendar.current.dateComponents([.year, .month], from: d); return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0) }
    func urlSession(_ s: URLSession, task: URLSessionTask, didFinishCollecting m: URLSessionTaskMetrics) { take(m) }
    func take(_ m: URLSessionTaskMetrics) {
        let l = m.transactionMetrics, n = l.reduce(Int64(0)) { $0 + $1.countOfResponseBodyBytesReceived + $1.countOfResponseHeaderBytesReceived + $1.countOfRequestBodyBytesSent + $1.countOfRequestHeaderBytesSent }
        add(n, mobile: l.contains { $0.isCellular || $0.isExpensive } || Wire.now.mobile)
    }
    func add(_ n: Int64, mobile: Bool) {
        guard n > 0 else { return }
        let k = Self.key(0), all = box.withLock { a in var v = a[k] ?? [0, 0]; v[mobile ? 0 : 1] += Int(n); a[k] = v; if a.count > 13, let o = a.keys.min() { a[o] = nil }; return a }
        UserDefaults.standard.set(all, forKey: "used")
    }
    /// back: how many months ago
    func month(_ back: Int) -> (mobile: Int64, wifi: Int64) { let v = box.withLock { $0[Self.key(back)] } ?? [0, 0]; return (Int64(v[0]), Int64(v[1])) }
    func forget() { box.withLock { $0 = [:] }; UserDefaults.standard.removeObject(forKey: "used") }
}
