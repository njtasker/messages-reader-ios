import SwiftUI
import ImageIO
import AVFoundation
import CryptoKit

/// Photos, recordings and videos: fetched from the computer when they're first needed, then kept on this phone.
actor Media {
    static let shared = Media()
    private let dir: URL = {
        let u = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("media", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]); return u
    }()
    private var going: [String: Task<URL, Error>] = [:]
    nonisolated(unsafe) private let seen: NSCache<NSString, UIImage> = { let c = NSCache<NSString, UIImage>(); c.totalCostLimit = 160 << 20; return c }()

    /// Your own picture keeps its file's name when it changes, so its version comes after it ("?v=").
    private static func real(_ name: String) -> String { name.components(separatedBy: "?v=")[0] }
    private func place(_ name: String) -> URL {
        let h = SHA256.hash(data: Data(name.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined(), e = (Self.real(name) as NSString).pathExtension.lowercased()
        return dir.appendingPathComponent(h + (e.isEmpty ? "" : "." + e))
    }
    /// The file itself, on this phone.
    func file(_ name: String, wifi: Bool = false) async throws -> URL {
        let to = place(name)
        if FileManager.default.fileExists(atPath: to.path) { return to }
        if let t = going[name] { return try await t.value }
        let t = Task { let u = try await Net.shared.download(Self.real(name), wifi: wifi); try? FileManager.default.removeItem(at: to); try FileManager.default.moveItem(at: u, to: to); return to }
        going[name] = t; defer { going[name] = nil }
        return try await t.value
    }
    nonisolated func ready(_ name: String, _ side: CGFloat) -> UIImage? { seen.object(forKey: "\(name)|\(Int(side))" as NSString) }
    /// A picture no bigger than side pixels each way.
    func image(_ name: String, _ side: CGFloat) async -> UIImage? {
        if let i = ready(name, side) { return i }
        guard let u = try? await file(name) else { return nil }
        let i = await Task.detached(priority: .userInitiated) { Self.small(u, side) }.value
        if let i { seen.setObject(i, forKey: "\(name)|\(Int(side))" as NSString, cost: Int(i.size.width * i.size.height * i.scale * i.scale * 4)) }
        return i
    }
    private static func small(_ u: URL, _ side: CGFloat) -> UIImage? {
        guard let s = CGImageSourceCreateWithURL(u as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let o: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: side]
        return CGImageSourceCreateThumbnailAtIndex(s, 0, o as CFDictionary).map { UIImage(cgImage: $0) }
    }
    /// The file with its own name, for giving to another app.
    func named(_ name: String) async throws -> URL {
        let u = try await file(name), to = FileManager.default.temporaryDirectory.appendingPathComponent("share", isDirectory: true).appendingPathComponent((name as NSString).lastPathComponent)
        try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true); try? FileManager.default.removeItem(at: to); try FileManager.default.copyItem(at: u, to: to); return to
    }
    /// Where something made from a file is kept: next to it.
    func beside(_ name: String, _ what: String) -> URL { place(name + "/" + what) }
    /// Already on this phone?
    func kept(_ name: String) -> URL? { let u = place(name); return FileManager.default.fileExists(atPath: u.path) ? u : nil }
    /// A video that plays while it comes: some are far too big to fetch first.
    nonisolated func stream(_ name: String) throws -> AVURLAsset {
        guard let s = Net.shared.server, let u = Net.shared.url(Net.path("data/" + name)), let h = u.host() else { throw NetError.out }
        var p: [HTTPCookiePropertyKey: Any] = [.name: "mp_key", .value: s.key, .domain: h, .path: "/"]; if u.scheme == "https" { p[.secure] = "TRUE" }
        return AVURLAsset(url: u, options: HTTPCookie(properties: p).map { [AVURLAssetHTTPCookiesKey: [$0]] })
    }
    /// A video that's been watched is kept too, if it isn't big and there's Wi-Fi.
    func keepLater(_ name: String) {
        guard kept(name) == nil, going[name] == nil else { return }
        Task { try? await Task.sleep(for: .seconds(6)); if let n = await Net.shared.size(name), n < 40_000_000 { _ = try? await file(name, wifi: true) } }
    }
    /// A video's first picture: only the start of the video is fetched for it.
    func still(_ name: String) async -> UIImage? {
        if let i = ready(name, 1) { return i }
        let to = place(name + "/still.jpg")
        var i = UIImage(contentsOfFile: to.path)
        if i == nil {
            guard let v = kept(name).map({ AVURLAsset(url: $0) }) ?? (try? stream(name)) else { return nil }
            let g = AVAssetImageGenerator(asset: v); g.appliesPreferredTrackTransform = true; g.maximumSize = CGSize(width: 900, height: 900)
            guard let c = try? await g.image(at: CMTime(seconds: 0.05, preferredTimescale: 600)).image else { return nil }
            i = UIImage(cgImage: c); try? i?.jpegData(compressionQuality: 0.82)?.write(to: to)
        }
        if let i { seen.setObject(i, forKey: "\(name)|1" as NSString, cost: Int(i.size.width * i.size.height * 4)) }
        return i
    }
    func size() -> Int64 { (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey]))?.reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) } ?? 0 }
    func empty() { seen.removeAllObjects(); try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil).forEach { try? FileManager.default.removeItem(at: $0) } }
}

/// The shape of pictures seen before, so a conversation doesn't jump as they load.
@MainActor final class Shapes {
    static let shared = Shapes()
    private var all: [String: [Int]] = (UserDefaults.standard.dictionary(forKey: "sizes") as? [String: [Int]]) ?? [:]
    private var task: Task<Void, Never>?
    subscript(_ f: String) -> CGSize? { all[f].flatMap { $0.count == 2 && $0[1] > 0 ? CGSize(width: $0[0], height: $0[1]) : nil } }
    func set(_ f: String, _ s: CGSize) {
        let v = [Int(s.width), Int(s.height)]; if all[f] == v { return }; all[f] = v
        task?.cancel(); task = Task { try? await Task.sleep(for: .seconds(1.5)); if !Task.isCancelled { UserDefaults.standard.set(all, forKey: "sizes") } }
    }
}

struct AvatarView: View {
    let a: Avatar, size: CGFloat
    @Environment(\.displayScale) private var scale
    @State private var image: UIImage? = nil
    var body: some View {
        ZStack {
            if let i = image ?? (a.p.isEmpty ? nil : Media.shared.ready(a.p, size * scale)) { Image(uiImage: i).resizable().scaledToFill().frame(width: size, height: size).clipShape(.circle) } else { Initials(a: a, size: size) }
        }.frame(width: size, height: size).accessibilityHidden(true)
        .onChange(of: Store.shared.link) { _, l in if l == .ok, image == nil, !a.p.isEmpty { Task { image = await Media.shared.image(a.p, size * scale) } } }
        .task(id: a.p) { image = nil; if !a.p.isEmpty { image = await Media.shared.image(a.p, size * scale) } }
    }
}

/// Their picture, with the ring for someone you only know online.
struct RingAvatar: View {
    let a: Avatar, o: RingState?, size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduce
    private var still: Bool { reduce || Testing.still }
    @State private var glow = false
    var body: some View {
        if let o {
            let line = max(2, size * 0.05), c = o.k == "none" ? Color(.systemGray4) : Ring.color(o.r), due = o.r >= 1 && o.k != "mine" && o.z == 0
            AvatarView(a: a, size: size - line * 4)
                .frame(width: size, height: size)
                .overlay { Circle().strokeBorder(c, lineWidth: line) }
                .background { if due { Circle().fill(c.opacity(0.28)).padding(-line * 1.6).opacity(still ? 0.6 : glow ? 1 : 0).animation(still ? nil : .easeInOut(duration: 1.3).repeatForever(), value: glow).onAppear { glow = true } } }
        } else { AvatarView(a: a, size: size) }
    }
}

/// A picture that moves.
struct MovingImage: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> UIImageView { let v = UIImageView(); v.contentMode = .scaleAspectFit; v.setContentCompressionResistancePriority(.defaultLow, for: .horizontal); v.setContentCompressionResistancePriority(.defaultLow, for: .vertical); return v }
    func updateUIView(_ v: UIImageView, context: Context) {
        guard context.coordinator.url != url else { return }
        context.coordinator.url = url; let c = context.coordinator
        CGAnimateImageAtURLWithBlock(url as CFURL, nil) { [weak v] _, img, stop in if v == nil || c.over || c.url != url { stop.pointee = true } else { v?.image = UIImage(cgImage: img) } }
    }
    static func dismantleUIView(_ v: UIImageView, coordinator: Coordinator) { coordinator.over = true }
    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var url: URL?, over = false }
}
