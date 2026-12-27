import SwiftUI
import AVKit
import Photos

struct ViewerView: View {
    let pics: [Pic], go: ((Int) -> Void)?
    @State private var at: Int
    @State private var bars = true
    @State private var share: URL? = nil
    @State private var getting = false
    @State private var drag: CGFloat = 0
    @Environment(\.dismiss) private var dismiss
    init(pics: [Pic], at: Int, go: ((Int) -> Void)?) { self.pics = pics; self.go = go; _at = State(initialValue: at) }
    private var p: Pic { pics[min(at, pics.count - 1)] }
    var body: some View {
        ZStack {
            Color.black.opacity(1 - min(0.6, drag / 500)).ignoresSafeArea()
            TabView(selection: $at) { ForEach(Array(pics.enumerated()), id: \.offset) { i, p in
                Group { if abs(i - at) > 1 { Color.clear } else if p.v == 1 { VideoPage(name: p.f, on: i == at) } else { ZoomPage(name: p.f, d: p.d, tap: tapped, pull: pulled) } }.tag(i)
            } }.tabViewStyle(.page(indexDisplayMode: .never)).ignoresSafeArea().offset(y: drag).scaleEffect(1 - min(0.2, drag / 1500))
            if bars {
                VStack {
                    HStack { round("xmark", "Close") { dismiss() }; Spacer(); VStack(spacing: 1) { Text(p.who).font(.subheadline.weight(.semibold)); Text(p.t).font(.caption).opacity(0.8) }.foregroundStyle(.white); Spacer(); Menu { if let go { Button("Go to the message", systemImage: "arrow.right") { go(p.i) } }; Button("Save to Photos", systemImage: "square.and.arrow.down") { save() }; Button("Share", systemImage: "square.and.arrow.up") { get { share = try await Media.shared.named(p.f) } } } label: { Group { if getting { ProgressView().tint(.white) } else { Image(systemName: "ellipsis").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white) } }.frame(width: 44, height: 44) }.glassEffect(.regular.interactive(), in: .circle).accessibilityLabel("More") }.padding(.horizontal, 14)
                    Spacer()
                    if !p.d.isEmpty, p.v == 0 { Text(p.d).font(.footnote).foregroundStyle(.white).lineLimit(4).padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.black.opacity(0.5), in: .rect(cornerRadius: 14)).padding(14) }
                }.transition(.opacity).opacity(drag > 0 ? 0 : 1)
            }
        }.preferredColorScheme(.dark).statusBarHidden(!bars).presentationBackground(.clear)
        .sheet(item: $share) { u in ShareSheet(items: [u]).presentationDetents([.medium, .large]) }
        .overlay(alignment: .top) { if let t = Store.shared.toast { Text(t.text).font(.subheadline).padding(12).glassEffect().padding(.top, 60) } }
    }
    private func tapped() { withAnimation(.easeOut(duration: 0.18)) { bars.toggle() } }
    private func pulled(_ d: CGFloat, _ end: Bool) { if !end { drag = max(0, d) } else if d > 110 { dismiss() } else { withAnimation(.snappy) { drag = 0 } } }
    private func round(_ i: String, _ l: String, _ f: @escaping () -> Void) -> some View { Button(action: f) { Image(systemName: i).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white).frame(width: 44, height: 44) }.glassEffect(.regular.interactive(), in: .circle).accessibilityLabel(l) }
    /// A big video can take a moment to come from the computer.
    private func get(_ work: @escaping @MainActor () async throws -> Void) {
        guard !getting else { return }; getting = true
        Task { defer { getting = false }; do { try await work() } catch { Store.shared.say(error.localizedDescription) } }
    }
    private func save() {
        let p = p
        get { do { let u = try await Media.shared.file(p.f); try await PHPhotoLibrary.shared().performChanges { let r = PHAssetCreationRequest.forAsset(); r.addResource(with: p.v == 1 ? .video : .photo, fileURL: u, options: nil) }; Buzz.good(); Store.shared.say("Saved to Photos") } catch { Store.shared.say("Not saved. " + ((error as NSError).domain == PHPhotosErrorDomain ? "Messages isn’t allowed to add photos: that’s in the iPhone’s Settings." : error.localizedDescription)) } }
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
            .onChange(of: on) { if on { player?.play() } else { player?.pause() } }.onDisappear { player?.pause() }
    }
}

extension VideoPage {
    fileprivate func play() async {
        guard player == nil else { return }
        do {
            let had = await Media.shared.kept(name), a = try had.map { AVURLAsset(url: $0) } ?? Media.shared.stream(name)
            try? AVAudioSession.sharedInstance().setCategory(.playback)
            let p = AVPlayer(playerItem: AVPlayerItem(asset: a)); player = p; if on { p.play() }
            guard try await a.load(.isPlayable) else { player = nil; why = "iPhones can’t play this kind of video. You can still share or save it."; return }
            if had == nil { await Media.shared.keepLater(name) }
        } catch is CancellationError { } catch { player = nil; why = Store.shared.link == .ok ? "This video can’t be played." : "Can’t reach your computer. Is Tailscale on?" }
    }
}

/// A photo you can pinch, double-tap, and pull down to close.
struct ZoomPage: UIViewRepresentable {
    let name: String, d: String, tap: () -> Void, pull: (CGFloat, Bool) -> Void
    func makeUIView(context: Context) -> ZoomView { ZoomView(tap: tap, pull: pull) }
    func updateUIView(_ v: ZoomView, context: Context) { v.accessibilityLabel = d; v.load(name) }
}
final class ZoomView: UIScrollView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    private let image = UIImageView(), spin = UIActivityIndicatorView(style: .large), tap: () -> Void, pull: (CGFloat, Bool) -> Void
    private var name = ""
    init(tap: @escaping () -> Void, pull: @escaping (CGFloat, Bool) -> Void) {
        self.tap = tap; self.pull = pull; super.init(frame: .zero)
        delegate = self; maximumZoomScale = 5; showsVerticalScrollIndicator = false; showsHorizontalScrollIndicator = false; contentInsetAdjustmentBehavior = .never; image.contentMode = .scaleAspectFit; addSubview(image); spin.color = .white; spin.hidesWhenStopped = true; addSubview(spin); isAccessibilityElement = true; accessibilityTraits = .image
        let two = UITapGestureRecognizer(target: self, action: #selector(double)); two.numberOfTapsRequired = 2; addGestureRecognizer(two)
        let one = UITapGestureRecognizer(target: self, action: #selector(single)); one.require(toFail: two); addGestureRecognizer(one)
        let p = UIPanGestureRecognizer(target: self, action: #selector(pulled)); p.delegate = self; addGestureRecognizer(p)
    }
    required init?(coder: NSCoder) { fatalError() }
    func load(_ n: String) {
        guard n != name else { return }; name = n; spin.startAnimating()
        Task { let gif = n.lowercased().hasSuffix(".gif"); if gif, let u = try? await Media.shared.file(n) { CGAnimateImageAtURLWithBlock(u as CFURL, nil) { [weak self] _, i, stop in if self == nil || self?.name != n { stop.pointee = true } else { self?.image.image = UIImage(cgImage: i) } } } else { image.image = await Media.shared.image(n, 3200) }; spin.stopAnimating(); setNeedsLayout() }
    }
    override func layoutSubviews() { super.layoutSubviews(); if zoomScale == 1 { image.frame = bounds; contentSize = bounds.size }; spin.center = CGPoint(x: bounds.midX, y: bounds.midY) }
    func viewForZooming(in s: UIScrollView) -> UIView? { image }
    @objc private func double(_ g: UITapGestureRecognizer) { if zoomScale > 1 { setZoomScale(1, animated: true) } else { let p = g.location(in: image), w = bounds.width / 2.6, h = bounds.height / 2.6; zoom(to: CGRect(x: p.x - w / 2, y: p.y - h / 2, width: w, height: h), animated: true) } }
    @objc private func single() { tap() }
    override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool { if let p = g as? UIPanGestureRecognizer, p !== panGestureRecognizer { let v = p.velocity(in: self); return zoomScale == 1 && v.y > abs(v.x) }; return g === panGestureRecognizer ? zoomScale > 1 : true }
    @objc private func pulled(_ g: UIPanGestureRecognizer) { pull(g.translation(in: window).y, g.state != .began && g.state != .changed) }
}
