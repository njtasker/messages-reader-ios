import SwiftUI
import AVFoundation
import BackgroundTasks
import LocalAuthentication

@main struct MessagesApp: App {
    private let first: Void = Testing.prepare()      // (before anything reads its settings)
    @UIApplicationDelegateAdaptor private var icon: IconMenu
    @Environment(\.scenePhase) private var scene
    @State private var lock = Lock.shared
    private let store = Store.shared, prefs = Prefs.shared, wire = Wire.shared
    var body: some Scene {
        WindowGroup {
            Group { if Testing.outlines { OutlinesView() } else { RootView() } }.tint(Theme.accent)
                .background { Raised(on: prefs.grey, style: scheme) }
                .task { Trouble.shared.begin(); await store.start(); await Signed.warn() }
                .onOpenURL { u in if u.host() == "ask" { AskClaude.go("") }; if u.host() == "c", let f = u.path(percentEncoded: true).dropFirst().removingPercentEncoding, !f.isEmpty { store.open(f) } }
        }
        .onChange(of: scene) { _, s in
            switch s {
            case .active: store.follow(); store.hurry(); if store.phase == .ready { Outbox.shared.takeShared(); Carrier.shared.pump(); Laters.shared.pump(); Asker.shared.resume(); Outbox.shared.pump() }; lock.back()
            case .background: Outbox.shared.keepTyped(); store.pause(); lock.away(); Self.later()
            default: break
            }
        }
        .backgroundTask(.appRefresh("app.messagesreader.refresh")) { await Self.later(); await MainActor.run { }; await Store.shared.background() }
    }
    private var scheme: UIUserInterfaceStyle { let t = prefs.theme.isEmpty ? store.look.theme : prefs.theme; return t == "dark" ? .dark : t == "light" ? .light : .unspecified }
    /// Now and then iOS gives the app a moment to catch up, so it (and its widgets) are up to date when you look.
    @MainActor static func later() { let r = BGAppRefreshTaskRequest(identifier: "app.messagesreader.refresh"); r.earliestBeginDate = Date(timeIntervalSinceNow: 20 * 60); try? BGTaskScheduler.shared.submit(r) }
}

/// Dark grey instead of black: iOS's own lighter dark, for the whole window.
struct Raised: UIViewRepresentable {
    let on: Bool, style: UIUserInterfaceStyle
    final class V: UIView {
        var on = false, style = UIUserInterfaceStyle.unspecified
        override func didMoveToWindow() { super.didMoveToWindow(); put() }
        func put() {
            guard let w = window else { return }
            if on { w.traitOverrides.userInterfaceLevel = .elevated } else if w.traitOverrides.contains(UITraitUserInterfaceLevel.self) { w.traitOverrides.remove(UITraitUserInterfaceLevel.self) }
            // on the window, so that sheets that are open change with it (SwiftUI's own way leaves those as they were)
            if w.overrideUserInterfaceStyle != style { w.overrideUserInterfaceStyle = style }
        }
    }
    func makeUIView(context: Context) -> V { let v = V(); v.isHidden = true; v.on = on; v.style = style; return v }
    func updateUIView(_ v: V, context: Context) { if v.on != on || v.style != style { v.on = on; v.style = style; v.put() } }
}

/// Holding the app's icon: the people you'd most likely want next.
final class IconMenu: NSObject, UIApplicationDelegate {
    func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool { Fetcher.shared.wake(); Reminders.shared.wake(); return true }
    /// Pictures that came while the app was closed.
    func application(_ a: UIApplication, handleEventsForBackgroundURLSession id: String, completionHandler done: @escaping () -> Void) { Fetcher.over = done; Fetcher.shared.wake(); Task { await Store.shared.start(); await Keeper.shared.run() } }
    func application(_ a: UIApplication, configurationForConnecting s: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if let i = options.shortcutItem { Self.go(i) }
        let c = UISceneConfiguration(name: nil, sessionRole: s.role); c.delegateClass = Taps.self; return c
    }
    final class Taps: NSObject, UIWindowSceneDelegate { func windowScene(_ w: UIWindowScene, performActionFor i: UIApplicationShortcutItem, completionHandler done: @escaping (Bool) -> Void) { IconMenu.go(i); done(true) } }
    static func go(_ i: UIApplicationShortcutItem) { if let f = i.userInfo?["f"] as? String { Task { @MainActor in Store.shared.open(f) } } }
    @MainActor static func write(_ w: WidgetData) {
        var had: Set<String> = [], l: [UIApplicationShortcutItem] = []
        for p in w.online.filter({ $0.k == "theirs" }).prefix(3) + w.recent where l.count < 4 && had.insert(p.f).inserted { let c = p.chip(Date()); l.append(UIApplicationShortcutItem(type: "chat", localizedTitle: p.n, localizedSubtitle: c.isEmpty ? nil : c, icon: UIApplicationShortcutIcon(systemImageName: "bubble.left"), userInfo: ["f": p.f as NSString])) }
        UIApplication.shared.shortcutItems = l
    }
}

extension Store {
    func background() async {
        await start(); guard phase == .ready, UIApplication.shared.applicationState == .background else { return }
        pause(); _ = try? await once(0); await Handout.shared.write(); await Signed.warn(); await Keeper.shared.run()
        if UIApplication.shared.applicationState != .background { follow() }      // (you opened it meanwhile)
    }
}

/// Face ID, if you've asked for it.
@MainActor @Observable final class Lock {
    static let shared = Lock()
    private(set) var locked = Prefs.shared.lock
    private var left: Date? = nil
    private var asking = false
    private var begun = false
    func away() { left = Date() }
    func back() {
        let came = left != nil || !begun; begun = true      // (Face ID going away also counts as coming back: it isn't asked for again)
        if Prefs.shared.lock, let l = left, Date().timeIntervalSince(l) > (Testing.still ? 1 : 60) { locked = true }
        left = nil; if locked && came { ask() }
    }
    func ask() {
        guard Prefs.shared.lock else { locked = false; return }
        guard !asking else { return }; asking = true
        Task {
            defer { asking = false }
            do { if try await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Open your messages") { withAnimation { locked = false } } }
            catch LAError.passcodeNotSet { withAnimation { locked = false } }      // the iPhone's passcode was turned off since: nothing could ever unlock it again
            catch {}
        }
    }
    static func turnOn() async -> Bool {
        do { return try await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Lock Messages with Face ID") } catch {
            Testing.note("lock: \((error as NSError).domain) \((error as NSError).code) \(error.localizedDescription)")
            switch (error as? LAError)?.code {
            case .userCancel, .appCancel, .systemCancel: break
            case .passcodeNotSet: Store.shared.say("Set a passcode on this iPhone first")
            case .authenticationFailed, .biometryLockout: Store.shared.say("Face ID didn’t recognise you, so it isn’t locked")
            default: Store.shared.say("Face ID didn’t start, so it isn’t locked. Try again")
            }
            return false
        }
    }
}

struct RootView: View {
    private let store = Store.shared, lock = Lock.shared
    @Environment(\.scenePhase) private var scene
    private var covered: Bool { lock.locked || (Prefs.shared.lock && scene != .active) }
    var body: some View {
        ZStack {
            switch store.phase {
            case .starting: Color(.systemBackground).ignoresSafeArea()
            case .connect: ConnectView()
            case .ready: ListScreen()
            }
            if covered { LockScreen(locked: lock.locked).accessibilityHidden(true) }      // (the window's own is the one that's read and tapped)
        }
        .background { LockWindow(on: covered, locked: lock.locked) }
        .notices()
    }
}
/// Short notices ("Copied", or why something wasn't saved). On every sheet too: behind one, nobody would see them.
struct Notices: ViewModifier {
    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            if let t = Store.shared.toast { Text(t.text).font(.subheadline.weight(.medium)).multilineTextAlignment(.center).padding(.horizontal, 18).padding(.vertical, 11).glassEffect(.regular, in: .rect(cornerRadius: 22)).padding(.horizontal, 24).padding(.top, 6).transition(.move(edge: .top).combined(with: .opacity)).onTapGesture { withAnimation { Store.shared.toast = nil } }.task(id: t.id) { try? await Task.sleep(for: .seconds(max(2.2, 1.2 + Double(t.text.count) / 14))); if !Task.isCancelled { withAnimation { Store.shared.toast = nil } } }.accessibilityIdentifier("toast") }
        }
    }
}
extension View { func notices() -> some View { modifier(Notices()) } }

/// The lock in a window of its own, so it covers everything: sheets and pictures too.
struct LockWindow: UIViewRepresentable {
    let on: Bool, locked: Bool
    func makeUIView(context: Context) -> UIView { UIView() }
    func updateUIView(_ v: UIView, context: Context) {
        let c = context.coordinator
        guard on else { c.window?.isHidden = true; c.window = nil; c.host = nil; return }
        if let h = c.host { h.rootView = LockScreen(locked: locked) } else if let s = v.window?.windowScene ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
            let w = UIWindow(windowScene: s), h = UIHostingController(rootView: LockScreen(locked: locked))
            w.windowLevel = .alert + 1; w.overrideUserInterfaceStyle = v.window?.overrideUserInterfaceStyle ?? .unspecified; w.tintColor = v.tintColor; w.rootViewController = h; w.isHidden = false; c.window = w; c.host = h
        }
        if locked, !c.was { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }      // (the keyboard goes too)
        c.was = locked
    }
    static func dismantleUIView(_ v: UIView, coordinator: Coordinator) { coordinator.window?.isHidden = true; coordinator.window = nil }
    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var window: UIWindow?, host: UIHostingController<LockScreen>?, was = false }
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
    static let outlines = still && ProcessInfo.processInfo.environment["TEST_OUTLINES"] != nil
    static let hold = still && ProcessInfo.processInfo.environment["TEST_HOLD"] != nil      // (what shows for a moment stays long enough to be tapped by a slow test)
    nonisolated static var still2: Bool { ProcessInfo.processInfo.environment["TEST_LAYOUT"] != nil }
    /// Something for the test's own log.
    static func note(_ t: String) { if still { Task { _ = try? await Net.shared.post("/test/note", ["t": .str(t)]) } } }
    /// A made-up voice message (a simulated iPhone has no microphone to rely on): a steady note.
    static func sound(_ to: URL, _ secs: Double) async {
        #if DEBUG && targetEnvironment(simulator)
        guard let f = try? AVAudioFile(forWriting: to, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 96000]) else { return }
        let n = AVAudioFrameCount(max(1, secs) * 48000); guard let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: n), let c = b.floatChannelData else { return }
        b.frameLength = n; for i in 0..<Int(n) { c[0][i] = 0.3 * sinf(Float(i) * 2 * .pi * 440 / 48000) }; try? f.write(from: b)
        #endif
    }
    /// Two to send, as if chosen in Files: a PDF, and a video that says where it was taken.
    static func files() async -> [URL] {
        #if DEBUG && targetEnvironment(simulator)
        let t0 = Date(), d = FileManager.default.temporaryDirectory.appendingPathComponent("made-up", isDirectory: true); try? FileManager.default.removeItem(at: d); try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        let a = d.appendingPathComponent("Trip notes, März.pdf"), b = d.appendingPathComponent("clip.mov"); try? Data("%PDF-1.7 made up".utf8).write(to: a)
        guard let w = try? AVAssetWriter(outputURL: b, fileType: .mov) else { return [a] }
        let i = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 240]), p = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: i, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        let m = AVMutableMetadataItem(); m.identifier = .quickTimeMetadataLocationISO6709; m.value = "-36.8485+174.7633+012.000/" as NSString; m.dataType = kCMMetadataBaseDataType_UTF8 as String; w.metadata = [m]; w.add(i); w.startWriting(); w.startSession(atSourceTime: .zero)
        for k in 0..<20 {
            var x: CVPixelBuffer?; CVPixelBufferCreate(nil, 320, 240, kCVPixelFormatType_32BGRA, nil, &x); guard let x else { continue }
            CVPixelBufferLockBaseAddress(x, []); memset(CVPixelBufferGetBaseAddress(x), Int32(60 + k * 8), CVPixelBufferGetDataSize(x)); CVPixelBufferUnlockBaseAddress(x, [])
            while !i.isReadyForMoreMediaData { try? await Task.sleep(for: .milliseconds(10)) }; p.append(x, withPresentationTime: CMTime(value: CMTimeValue(k), timescale: 10))
        }
        i.markAsFinished(); await w.finishWriting(); note("made up in \(Int(Date().timeIntervalSince(t0) * 1000)) ms"); note("place before: \(((try? Data(contentsOf: b)) ?? Data()).range(of: Data("-36.8485".utf8)) != nil)"); return [a, b]
        #else
        return []
        #endif
    }
    /// A file the app made, put with the test's pictures.
    static func keep(_ u: URL) {
        #if DEBUG && targetEnvironment(simulator)
        if let d = ProcessInfo.processInfo.environment["TEST_OUT"] { try? FileManager.default.copyItem(at: u, to: URL(fileURLWithPath: d).appendingPathComponent("made-" + u.lastPathComponent)) }
        #endif
    }
    static func prepare() {
        #if DEBUG
        // (a phone that's busy: held up for most of every second, once a test has written something)
        if ProcessInfo.processInfo.environment["TEST_BUSY"] != nil { Thread.detachNewThread { var on = false; while !on { Thread.sleep(forTimeInterval: 1); on = DispatchQueue.main.sync { Outbox.shared.typed.values.contains { !$0.t.isEmpty } } }; Thread.sleep(forTimeInterval: 4); while true { DispatchQueue.main.async { Thread.sleep(forTimeInterval: 0.9) }; Thread.sleep(forTimeInterval: 1.2) } } }
        let e = ProcessInfo.processInfo.environment
        if let t = e["TEST_TROUBLE"] { Trouble.shared.note(t); Task { try? await Task.sleep(for: .seconds(5)); note("trouble " + ((try? String(contentsOf: Trouble.shared.file, encoding: .utf8)) ?? "none").replacingOccurrences(of: "\n", with: " / ")) } } else { Trouble.shared.clear() }
        guard e["TEST_RESET"] == "1" else { return }
        if let id = Bundle.main.bundleIdentifier { UserDefaults.standard.removePersistentDomain(forName: id) }
        for (d, n) in [(FileManager.SearchPathDirectory.applicationSupportDirectory, "messages"), (.applicationSupportDirectory, "media")] { if let u = FileManager.default.urls(for: d, in: .userDomainMask).first?.appendingPathComponent(n), let l = try? FileManager.default.contentsOfDirectory(at: u, includingPropertiesForKeys: nil) { l.forEach { try? FileManager.default.removeItem(at: $0) } } }
        Handout.shared.clear()
        Net.shared.set(e["TEST_SERVER"].flatMap { URL(string: $0) }.map { Server(url: $0, key: "test-key") })
        if let t = e["TEST_THEME"] { UserDefaults.standard.set(t, forKey: "theme") }
        if let l = e["TEST_LAYOUT"] { UserDefaults.standard.set(l, forKey: "layout") }
        UserDefaults.standard.set(e["TEST_KEEP"] == "1", forKey: "auto")      // (nothing is fetched ahead, but where that's what's tested)
        if let s = e["TEST_SIZE"].flatMap(Double.init) { UserDefaults.standard.set(s, forKey: "size") }
        #endif
    }
}
