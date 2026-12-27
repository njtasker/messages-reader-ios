import SwiftUI
import BackgroundTasks
import LocalAuthentication

@main struct MessagesApp: App {
    @Environment(\.scenePhase) private var scene
    @State private var lock = Lock.shared
    private let store = Store.shared, prefs = Prefs.shared
    init() { Testing.prepare() }
    var body: some Scene {
        WindowGroup {
            RootView().tint(Theme.accent)
                .preferredColorScheme(scheme)
                .task { await store.start() }
                .onOpenURL { u in if u.host() == "c", let f = u.path(percentEncoded: true).dropFirst().removingPercentEncoding, !f.isEmpty { store.open(f) } }
        }
        .onChange(of: scene) { _, s in
            switch s {
            case .active: store.follow(); store.hurry(); if store.phase == .ready { Outbox.shared.takeShared(); Outbox.shared.pump() }; lock.back()
            case .background: Outbox.shared.keepTyped(); store.pause(); lock.away(); Self.later()
            default: break
            }
        }
        .backgroundTask(.appRefresh("app.messagesreader.refresh")) { await Self.later(); await MainActor.run { }; await Store.shared.background() }
    }
    private var scheme: ColorScheme? { let t = prefs.theme.isEmpty ? store.look.theme : prefs.theme; return t == "dark" ? .dark : t == "light" ? .light : nil }
    /// Now and then iOS gives the app a moment to catch up, so it (and its widgets) are up to date when you look.
    @MainActor static func later() { let r = BGAppRefreshTaskRequest(identifier: "app.messagesreader.refresh"); r.earliestBeginDate = Date(timeIntervalSinceNow: 20 * 60); try? BGTaskScheduler.shared.submit(r) }
}

extension Store {
    func background() async { await start(); guard phase == .ready else { return }; pause(); _ = try? await once(0); await Handout.shared.write() }
}

/// Face ID, if you've asked for it.
@MainActor @Observable final class Lock {
    static let shared = Lock()
    private(set) var locked = Prefs.shared.lock
    private var left: Date? = nil
    private var asking = false
    func away() { left = Date() }
    func back() { if Prefs.shared.lock, let l = left, Date().timeIntervalSince(l) > 60 { locked = true }; left = nil; if locked { ask() } }
    func ask() {
        guard Prefs.shared.lock else { locked = false; return }
        guard !asking else { return }; asking = true
        Task { defer { asking = false }; if (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Open your messages")) == true { withAnimation { locked = false } } }
    }
    static func turnOn() async -> Bool { (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Lock Messages with Face ID")) == true }
}

struct RootView: View {
    private let store = Store.shared, lock = Lock.shared
    @Environment(\.scenePhase) private var scene
    var body: some View {
        ZStack {
            switch store.phase {
            case .starting: Color(.systemBackground).ignoresSafeArea()
            case .connect: ConnectView()
            case .ready: ListScreen()
            }
            if lock.locked || (Prefs.shared.lock && scene != .active) { LockScreen(locked: lock.locked) }
        }
        .overlay(alignment: .top) { if let t = store.toast { Text(t.text).font(.subheadline.weight(.medium)).multilineTextAlignment(.center).padding(.horizontal, 18).padding(.vertical, 11).glassEffect(.regular, in: .rect(cornerRadius: 22)).padding(.horizontal, 24).padding(.top, 6).transition(.move(edge: .top).combined(with: .opacity)).onTapGesture { withAnimation { store.toast = nil } }.task(id: t.id) { try? await Task.sleep(for: .seconds(max(2.2, Double(t.text.count) / 16))); if !Task.isCancelled { withAnimation { store.toast = nil } } }.accessibilityIdentifier("toast") } }
    }
}
struct LockScreen: View {
    let locked: Bool
    var body: some View {
        ZStack { Rectangle().fill(.background).ignoresSafeArea(); VStack(spacing: 18) { Image(systemName: "lock.fill").font(.system(size: 40)).foregroundStyle(Theme.accent); Text("Messages is locked").font(.title3.bold()); if locked { Button("Unlock") { Lock.shared.ask() }.buttonStyle(.glassProminent).tint(Theme.solid) } } }
    }
}

/// For the simulated iPhone's tests: starts clean, or already connected to the pretend computer.
@MainActor enum Testing {
    /// Nothing keeps moving by itself: the tests wait for the screen to settle.
    static let still: Bool = {
        #if DEBUG
        return ProcessInfo.processInfo.environment["TEST_LAYOUT"] != nil
        #else
        return false
        #endif
    }()
    static func prepare() {
        #if DEBUG
        let e = ProcessInfo.processInfo.environment
        guard e["TEST_RESET"] == "1" else { return }
        if let id = Bundle.main.bundleIdentifier { UserDefaults.standard.removePersistentDomain(forName: id) }
        for d in [FileManager.SearchPathDirectory.applicationSupportDirectory, .cachesDirectory] { if let u = FileManager.default.urls(for: d, in: .userDomainMask).first { try? FileManager.default.removeItem(at: u.appendingPathComponent(d == .cachesDirectory ? "media" : "messages")) } }
        Handout.shared.clear()
        Net.shared.set(e["TEST_SERVER"].flatMap { URL(string: $0) }.map { Server(url: $0, key: "test-key") })
        if let l = e["TEST_LAYOUT"] { UserDefaults.standard.set(l, forKey: "layout") }
        if let s = e["TEST_SIZE"].flatMap(Double.init) { UserDefaults.standard.set(s, forKey: "size") }
        #endif
    }
}
