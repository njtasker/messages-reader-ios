import SwiftUI
import AVKit
import Photos
import VisionKit

struct ViewerView: View {
    /// The conversation they're from, unless each says so itself.
    let file: String, pics: [Pic], go: ((Pic) -> Void)?
    @State private var at: Int
    @State private var bars = true
    @State private var share: URL? = nil
    @State private var getting = false
    @State private var drag: CGFloat = 0
    @Environment(\.dismiss) private var dismiss
    @State private var whole = 0
    /// Correcting what it says a picture shows, and what was corrected since these were listed.
    private struct Fixing: Identifiable { let id = UUID(), file: String, i: Info, f: Fix }
    @State private var fixing: Fixing? = nil
    @State private var fixed: [String: String] = [:]
    private var says: String { fixed[p.id] ?? p.d }
    private func fix() { let p = p, c = p.c ?? file; Task { if let i: Info = await Core.shared.ask("info", .str(c), .num(Double(p.i))), let f = i.fix.first(where: { $0.w == "description" && $0.a?.f == p.f }) { fixing = Fixing(file: c, i: i, f: f) } else { Store.shared.say("That one can’t be changed from here") } } }
    init(file: String = "", pics: [Pic], at: Int, go: ((Pic) -> Void)?) { self.file = file; self.pics = pics; self.go = go; _at = State(initialValue: at) }
    private var p: Pic { pics[min(at, pics.count - 1)] }
    var body: some View {
        ZStack {
            Color.black.opacity(1 - min(0.6, drag / 500)).ignoresSafeArea()
            TabView(selection: $at) { ForEach(Array(pics.enumerated()), id: \.offset) { i, p in
                Group { if abs(i - at) > 1 { Color.clear } else if p.v == 1 { VideoPage(name: p.f, on: i == at) } else { ZoomPage(name: p.f, d: p.d, again: i == at ? whole + 1 : 0, tap: tapped, pull: pulled) } }.tag(i)
            } }.tabViewStyle(.page(indexDisplayMode: .never)).ignoresSafeArea().offset(y: drag).scaleEffect(1 - min(0.2, drag / 1500))
            if bars { over.transition(.opacity).opacity(drag > 0 ? 0 : 1) }
        }.preferredColorScheme(.dark).statusBarHidden(!bars).presentationBackground(.clear)
        .sheet(item: $fixing) { x in let id = p.id; FixOne(file: x.file, i: x.i, f: x.f) { fixed[id] = $0 } }
        .sheet(item: $share) { u in ShareSheet(items: [u]).presentationDetents([.medium, .large]) }
        .notices()
    }
    private var over: some View {
        VStack {
            HStack { round("xmark", "Close") { dismiss() }; Spacer(); VStack(spacing: 1) { Text(p.who).font(.subheadline.weight(.semibold)); Text(p.t).font(.caption).opacity(0.8) }.foregroundStyle(.white); Spacer(); menu }.padding(.horizontal, 14)
            Spacer()
            if p.v == 0, Wire.shared.state.mobile, whole >= 0, Media.shared.partly(p.f) { full }
            if !says.isEmpty, p.v == 0 { Text(says).font(.footnote).foregroundStyle(.white).lineLimit(4).padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.black.opacity(0.5), in: .rect(cornerRadius: 14)).padding(14) }
        }
    }
    private var menu: some View {
        Menu {
            if let go { Button("Go to the message", systemImage: "arrow.right") { go(p) } }
            Button("Save to Photos", systemImage: "square.and.arrow.down") { save() }
            if p.v == 0, p.i >= 0, !(p.c ?? file).isEmpty, Store.shared.sync.fixes { Button(says.isEmpty ? "Say what it shows" : "Correct what’s written", systemImage: "pencil.line") { fix() } }
            Button("Share", systemImage: "square.and.arrow.up") { get { share = try await Media.shared.named(p.f) } }
        } label: { Group { if getting { ProgressView().tint(.white) } else { Image(systemName: "ellipsis").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white) } }.frame(width: 44, height: 44) }.glassEffect(.regular.interactive(), in: .circle).accessibilityLabel("More")
    }
    /// On mobile data only a smaller copy came.
    private var full: some View {
        Button { get { _ = try await Media.shared.file(p.f); whole += 1 } } label: { Text("Full size" + (Keeper.size(p.f).map { " · " + $0.formatted(.byteCount(style: .file)) } ?? "")).font(.subheadline.weight(.semibold)).foregroundStyle(.white).padding(.horizontal, 16).padding(.vertical, 10) }
            .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .capsule).accessibilityIdentifier("full-size")
    }
    private func tapped() { withAnimation(.easeOut(duration: 0.18)) { bars.toggle() } }
    private func pulled(_ d: CGFloat, _ end: Bool) { if !end { drag = max(0, d) } else if d > 110 { dismiss() } else { withAnimation(.snappy) { drag = 0 } } }
    private func round(_ i: String, _ l: String, _ f: @escaping () -> Void) -> some View { Button(action: f) { Image(systemName: i).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white).frame(width: 44, height: 44) }.glassEffect(.regular.interactive(), in: .circle).accessibilityLabel(l) }
    /// A big video can take a moment to come from the computer.
    private func get(_ work: @escaping @MainActor () async throws -> Void) {
        guard !getting else { return }; getting = true
        Task { defer { getting = false }; do { try await work() } catch { Store.shared.say(error.localizedDescription) } }
    }
    /// (Not on the main thread: Photos calls back from its own.)
    nonisolated private static func add(_ u: URL, video: Bool) async throws {
        let may = await PHPhotoLibrary.requestAuthorization(for: .addOnly); guard may == .authorized || may == .limited else { throw NSError(domain: PHPhotosErrorDomain, code: 3311) }
        try await PHPhotoLibrary.shared().performChanges { PHAssetCreationRequest.forAsset().addResource(with: video ? .video : .photo, fileURL: u, options: nil) }
    }
    private func save() {
        let p = p
        get { do { let u = try await Media.shared.file(p.f); try await Self.add(u, video: p.v == 1); Buzz.good(); Store.shared.say("Saved to Photos") } catch { Store.shared.say("Not saved. " + ((error as NSError).domain == PHPhotosErrorDomain ? "Messages isn’t allowed to add photos: that’s in the iPhone’s Settings." : error.localizedDescription)) } }
    }
}
extension URL: @retroactive Identifiable { public var id: String { absoluteString } }
struct ShareSheet: UIViewControllerRepresentable { let items: [Any]; func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }; func updateUIViewController(_ v: UIActivityViewController, context: Context) {} }

struct VideoPage: View {
    let name: String, on: Bool
    @State private var player: AVPlayer? = nil
    @State private var why = ""
    var body: some View {
        ZStack { if let player { VideoPlayer(player: player) } else if !why.isEmpty { Text(why).foregroundStyle(.white).multilineTextAlignment(.center).padding(40) } else { ProgressView().tint(.white) } }
            .task { await play() }
            .onChange(of: on) { if on { player?.play() } else { player?.pause() } }.onDisappear { player?.pause(); count() }
    }
}

extension VideoPage {
    /// What it used, roughly: how much of it was fetched to play it. (iOS doesn't say.)
    fileprivate func count() {
        guard Media.shared.kept(name) == nil, let i = player?.currentItem, let n = Keeper.size(name), i.duration.seconds > 0 else { return }
        Meter.shared.add(Int64(Double(n) * min(1, i.loadedTimeRanges.reduce(0) { $0 + $1.timeRangeValue.duration.seconds } / i.duration.seconds)), mobile: Wire.now.mobile)
    }
    fileprivate func play() async {
        guard player == nil else { return }
        do {
            let had = Media.shared.kept(name), a = try had.map { AVURLAsset(url: $0) } ?? Media.shared.stream(name)
            try? AVAudioSession.sharedInstance().setCategory(.playback)
            let p = AVPlayer(playerItem: AVPlayerItem(asset: a)); player = p; if on { p.play() }
            guard try await a.load(.isPlayable) else { player = nil; why = "iPhones can’t play this kind of video. You can still share or save it."; return }
            if had == nil { await Media.shared.keepLater(name) }
        } catch is CancellationError { } catch { player = nil; why = Store.shared.link == .ok ? "This video can’t be played." : "Can’t reach your computer. Is Tailscale on?" }
    }
}

/// A photo you can pinch, double-tap, and pull down to close.
struct ZoomPage: UIViewRepresentable {
    let name: String, d: String, again: Int, tap: () -> Void, pull: (CGFloat, Bool) -> Void
    func makeUIView(context: Context) -> ZoomView { ZoomView(tap: tap, pull: pull) }
    func updateUIView(_ v: ZoomView, context: Context) { v.accessibilityLabel = d; v.load(name, again) }
}
final class ZoomView: UIScrollView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    /// Apple's Live Text: words in a picture can be selected and copied, and links, numbers and codes in it opened. It's all done on the iPhone.
    private static let reader = ImageAnalyzer()
    private let words = ImageAnalysisInteraction()
    private func read(_ i: UIImage, _ n: String) async {
        guard ImageAnalyzer.isSupported, let a = try? await Self.reader.analyze(i, configuration: ImageAnalyzer.Configuration([.text, .machineReadableCode])), name == n, a.hasResults(for: [.text, .machineReadableCode]) else { return }
        words.analysis = a; words.preferredInteractionTypes = [.textSelection, .dataDetectors]
    }
    private let image = UIImageView(), spin = UIActivityIndicatorView(style: .large), tap: () -> Void, pull: (CGFloat, Bool) -> Void
    private var name = "", again = 0
    init(tap: @escaping () -> Void, pull: @escaping (CGFloat, Bool) -> Void) {
        self.tap = tap; self.pull = pull; super.init(frame: .zero)
        delegate = self; maximumZoomScale = 5; showsVerticalScrollIndicator = false; showsHorizontalScrollIndicator = false; contentInsetAdjustmentBehavior = .never; image.contentMode = .scaleAspectFit; addSubview(image); image.isUserInteractionEnabled = true; words.preferredInteractionTypes = []; words.supplementaryInterfaceContentInsets = UIEdgeInsets(top: 0, left: 0, bottom: 120, right: 6); image.addInteraction(words); spin.color = .white; spin.hidesWhenStopped = true; addSubview(spin); isAccessibilityElement = true; accessibilityTraits = .image
        let two = UITapGestureRecognizer(target: self, action: #selector(double)); two.numberOfTapsRequired = 2; addGestureRecognizer(two)
        let one = UITapGestureRecognizer(target: self, action: #selector(single)); one.require(toFail: two); addGestureRecognizer(one)
        let p = UIPanGestureRecognizer(target: self, action: #selector(pulled)); p.delegate = self; addGestureRecognizer(p)
    }
    required init?(coder: NSCoder) { fatalError() }
    func load(_ n: String, _ k: Int) {
        guard n != name || k != again else { return }; let other = n != name; name = n; again = k; if other { image.image = nil; words.analysis = nil; words.preferredInteractionTypes = [] }; spin.startAnimating()
        Task {
            if n.lowercased().hasSuffix(".gif") {
                if let u = try? await Media.shared.file(n) { CGAnimateImageAtURLWithBlock(u as CFURL, nil) { [weak self] _, i, stop in if self == nil || self?.name != n { stop.pointee = true } else { self?.image.image = UIImage(cgImage: i) } } }
            } else {
                // what's here at once, however small, then as good as it gets
                if image.image == nil, let i = Media.shared.ready(n, 1125) ?? Media.shared.ready(n, 320) { image.image = i; setNeedsLayout() }
                let i = await Media.shared.image(n, 3200, asked: k > 0)      // (the ones beside it only if that costs nothing)
                if let i, name == n { image.image = i; if k > 0, words.analysis == nil { Task { try? await Task.sleep(for: .milliseconds(400)); if name == n { await read(i, n) } } } }
            }
            if name == n { spin.stopAnimating() }; setNeedsLayout()
        }
    }
    override func layoutSubviews() { super.layoutSubviews(); if zoomScale == 1 { image.frame = bounds; contentSize = bounds.size }; spin.center = CGPoint(x: bounds.midX, y: bounds.midY) }
    func viewForZooming(in s: UIScrollView) -> UIView? { image }
    @objc private func double(_ g: UITapGestureRecognizer) { if zoomScale > 1 { setZoomScale(1, animated: true) } else { let p = g.location(in: image), w = bounds.width / 2.6, h = bounds.height / 2.6; zoom(to: CGRect(x: p.x - w / 2, y: p.y - h / 2, width: w, height: h), animated: true) } }
    @objc private func single() { tap() }
    override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool { if let p = g as? UIPanGestureRecognizer, p !== panGestureRecognizer { let v = p.velocity(in: self); return zoomScale == 1 && v.y > abs(v.x) }; return g === panGestureRecognizer ? zoomScale > 1 : true }
    @objc private func pulled(_ g: UIPanGestureRecognizer) { pull(g.translation(in: window).y, g.state != .began && g.state != .changed) }
}
