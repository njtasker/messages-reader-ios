import SwiftUI
import ImageIO
import AVFoundation
import CryptoKit

/// Photos, recordings and videos: kept on this phone once they've been fetched (Keeper decides which are fetched ahead, and which make
/// room for others). On mobile data nothing big comes by itself: pictures come smaller, and the rest when it's tapped.
actor Media {
    static let shared = Media()
    /// Not where iOS clears up by itself (that's Caches): what's been fetched stays, and isn't in the iPhone's backups.
    nonisolated private let dir: URL = {
        let f = FileManager.default, was = f.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("media", isDirectory: true)
        var u = f.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("media", isDirectory: true)
        if !f.fileExists(atPath: u.path), f.fileExists(atPath: was.path) { try? f.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try? f.moveItem(at: was, to: u) }
        try? f.createDirectory(at: u, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        var v = URLResourceValues(); v.isExcludedFromBackup = true; try? u.setResourceValues(v); return u
    }()
    private var going: [String: Task<URL, Error>] = [:]
    nonisolated(unsafe) private let seen: NSCache<NSString, UIImage> = { let c = NSCache<NSString, UIImage>(); c.totalCostLimit = 160 << 20; return c }()

    /// Your own picture keeps its file's name when it changes, so its version comes after it ("?v=").
    nonisolated static func real(_ name: String) -> String { name.components(separatedBy: "?v=")[0] }
    /// What a file is called in the folder here.
    nonisolated func name(_ name: String) -> String {
        let h = SHA256.hash(data: Data(name.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined(), e = (Self.real(name) as NSString).pathExtension.lowercased()
        return h + (e.isEmpty ? "" : "." + e)
    }
    nonisolated private func place(_ name: String) -> URL { name.hasPrefix("out/") && name.dropFirst(4).firstIndex(of: "/") == nil ? Pics.at(name) : dir.appendingPathComponent(self.name(name)) }

    /* ------------------------------------------------------------ what's here */
    struct Here { var size: Int64, used: Date? }
    /// Fetched ahead and never looked at: dated long ago. Looked at: the day that was.
    private static let never = Date(timeIntervalSinceReferenceDate: 0)
    func here() -> [String: Here] {
        let l = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey])) ?? []
        return Dictionary(l.map { u in let v = try? u.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]), d = v?.contentModificationDate; return (u.lastPathComponent, Here(size: Int64(v?.fileSize ?? 0), used: d.flatMap { $0.timeIntervalSinceReferenceDate < 86400 ? nil : $0 })) }) { a, _ in a }
    }
    func remove(_ names: [String]) { seen.removeAllObjects(); for n in names { try? FileManager.default.removeItem(at: dir.appendingPathComponent(n)) } }
    /// One that was fetched ahead.
    nonisolated func put(_ u: URL, _ name: String) -> Int64 {
        let to = place(name), f = FileManager.default; try? f.removeItem(at: to); do { try f.moveItem(at: u, to: to) } catch { return 0 }
        try? f.setAttributes([.modificationDate: Self.never, .protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: to.path)
        try? f.removeItem(at: place(name + "/s1200.jpg"))      // (a smaller copy isn't needed any more)
        return Int64((try? to.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
    }
    private func touch(_ u: URL) {
        guard let d = (try? FileManager.default.attributesOfItem(atPath: u.path))?[.modificationDate] as? Date, Date().timeIntervalSince(d) > 43200 else { return }
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: u.path)
    }
    func size() -> Int64 { here().values.reduce(0) { $0 + $1.size } }
    func empty() { seen.removeAllObjects(); try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil).forEach { try? FileManager.default.removeItem(at: $0) } }
    /// Where something made from a file is kept: next to it.
    func beside(_ name: String, _ what: String) -> URL { place(name + "/" + what) }
    /// Already on this phone?
    nonisolated func kept(_ name: String) -> URL? { let u = place(name); return FileManager.default.fileExists(atPath: u.path) ? u : nil }

    /* ------------------------------------------------------------ fetching */
    /// The file itself, on this phone. For something you asked for: whatever it costs.
    func file(_ name: String) async throws -> URL {
        let to = place(name)
        if FileManager.default.fileExists(atPath: to.path) { touch(to); return to }
        return try await fetch(name, to) { try await Net.shared.download(Self.real(name)) }
    }
    private func fetch(_ key: String, _ to: URL, _ get: @escaping @Sendable () async throws -> URL) async throws -> URL {
        if let t = going[key] { return try await t.value }
        let t = Task { let u = try await get(); try? FileManager.default.removeItem(at: to); try FileManager.default.moveItem(at: u, to: to); return to }
        going[key] = t; defer { going[key] = nil }
        return try await t.value
    }
    /// May this come by itself now? On Wi-Fi anything may; otherwise what you've chosen, and what's too small to matter.
    nonisolated static func may(_ name: String) async -> Bool {
        if name.hasPrefix("emoji/") { return true }      // (a few hundred bytes)
        if await Wire.known().free { return true }
        let how = UserDefaults.standard.string(forKey: "mobile") ?? "small"; if how == "all" { return true }
        return (Keeper.size(real(name)) ?? .max) <= (how == "tap" ? 60_000 : 200_000)
    }
    /// Only for looking at: the smaller copy the computer makes, unless the picture itself is here or may come.
    private func look(_ name: String, _ side: CGFloat, _ asked: Bool) async -> URL? {
        if let u = kept(name) { touch(u); return u }
        let ext = (Self.real(name) as NSString).pathExtension.lowercased(), can = Net.shared.can.contains("small") && ["png", "jpg", "jpeg", "bmp"].contains(ext), n = side <= 400 ? 400 : 1200
        for k in [n, 1200] { let s = place(name + "/s\(k).jpg"); if FileManager.default.fileExists(atPath: s.path), await !Wire.known().free { return s } }
        if await Self.may(name) { return try? await file(name) }
        let tap = UserDefaults.standard.string(forKey: "mobile") == "tap"
        if can, asked || !tap || n == 400 { return try? await fetch(name + "/s\(n)", place(name + "/s\(n).jpg")) { try await Net.shared.download(Self.real(name), small: n) } }
        if asked { return try? await file(name) }; return nil
    }
    /// Only a smaller copy of it is here.
    nonisolated func partly(_ name: String) -> Bool { kept(name) == nil && FileManager.default.fileExists(atPath: place(name + "/s1200.jpg").path) }
    nonisolated func ready(_ name: String, _ side: CGFloat) -> UIImage? { seen.object(forKey: "\(name)|\(Int(side))" as NSString) }
    /// A picture no bigger than side pixels each way. nil: it can't be had, or it's waiting for a tap (held). asked: you tapped it.
    func image(_ name: String, _ side: CGFloat, asked: Bool = false) async -> UIImage? {
        if let i = ready(name, side) { return i }
        guard let u = await look(name, side, asked) else { return nil }
        let i = await Task.detached(priority: .userInitiated) { Self.small(u, side) }.value
        if let i, u == place(name) || side <= 1200 { seen.setObject(i, forKey: "\(name)|\(Int(side))" as NSString, cost: Int(i.size.width * i.size.height * i.scale * i.scale * 4)) }
        return i
    }
    /// Not here, and it doesn't come by itself now: tapping it fetches it. (Its size, if it's known.)
    nonisolated func held(_ name: String) async -> Bool { if kept(name) != nil { return false }; return await !Self.may(name) }
    private static func small(_ u: URL, _ side: CGFloat) -> UIImage? {
        if u.pathExtension == "svg" { return (try? Data(contentsOf: u)).flatMap { EmojiSVG.image($0, min(side, 256)) } }
        guard let s = CGImageSourceCreateWithURL(u as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let o: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: side]
        return CGImageSourceCreateThumbnailAtIndex(s, 0, o as CFDictionary).map { UIImage(cgImage: $0) }
    }
    /// The file with its own name, for giving to another app.
    func named(_ name: String) async throws -> URL {
        let u = try await file(name), to = FileManager.default.temporaryDirectory.appendingPathComponent("share", isDirectory: true).appendingPathComponent((name as NSString).lastPathComponent)
        try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true); try? FileManager.default.removeItem(at: to); try FileManager.default.copyItem(at: u, to: to); return to
    }
    /// A video that plays while it comes: some are far too big to fetch first.
    nonisolated func stream(_ name: String) throws -> AVURLAsset {
        guard let s = Net.shared.server, let u = Net.shared.url(Net.path("data/" + name)), let h = u.host() else { throw NetError.out }
        var p: [HTTPCookiePropertyKey: Any] = [.name: "mp_key", .value: s.key, .domain: h, .path: "/"]; if u.scheme == "https" { p[.secure] = "TRUE" }
        return AVURLAsset(url: u, options: HTTPCookie(properties: p).map { [AVURLAssetHTTPCookiesKey: [$0]] })
    }
    /// A video that's been watched is kept too, if it isn't big and there's Wi-Fi.
    func keepLater(_ name: String) {
        guard kept(name) == nil, going[name] == nil, Wire.now.free, (Keeper.size(name) ?? .max) < 60_000_000 else { return }
        Task { try? await Task.sleep(for: .seconds(6)); if Wire.now.free { _ = try? await file(name) } }
    }
    /// A video's first picture: the computer makes one (1.12), small enough for mobile data too. An older one can't: then only the start of the video is
    /// fetched for it, and not on mobile data, where even that's a lot.
    func still(_ name: String) async -> UIImage? {
        if let i = ready(name, 1) { return i }
        let to = place(name + "/still.jpg")
        var i = UIImage(contentsOfFile: to.path)
        if i == nil {
            let had = kept(name)
            let free = await Wire.known().free, tap = UserDefaults.standard.string(forKey: "mobile") == "tap"
            if had == nil, Net.shared.can.contains("still"), free || !tap {
                if let u = try? await fetch(name + "/still.jpg", to, { try await Net.shared.download(Self.real(name), small: 900) }), let j = UIImage(contentsOfFile: u.path) { seen.setObject(j, forKey: "\(name)|1" as NSString, cost: Int(j.size.width * j.size.height * 4)); return j }
            }
            if had == nil, await !Self.may(name) { return nil }
            guard let v = had.map({ AVURLAsset(url: $0) }) ?? (try? stream(name)) else { return nil }
            let g = AVAssetImageGenerator(asset: v); g.appliesPreferredTrackTransform = true; g.maximumSize = CGSize(width: 900, height: 900)
            guard let c = try? await g.image(at: CMTime(seconds: 0.05, preferredTimescale: 600)).image else { return nil }
            i = UIImage(cgImage: c); try? i?.jpegData(compressionQuality: 0.82)?.write(to: to)
        }
        if let i { seen.setObject(i, forKey: "\(name)|1" as NSString, cost: Int(i.size.width * i.size.height * 4)) }
        return i
    }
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
    var large = false      // on its own, in the shape of the computer's large picture
    private var round: Double { large ? Store.shared.theirs.large : Store.shared.theirs.small }
    @Environment(\.displayScale) private var scale
    @State private var image: UIImage? = nil
    var body: some View {
        ZStack {
            if let i = image ?? (a.p.isEmpty ? nil : Media.shared.ready(a.p, size * scale)) { Image(uiImage: i).resizable().scaledToFill().frame(width: size, height: size).clipShape(Corners(round: round)) } else { Initials(a: a, size: size, round: round) }
        }.frame(width: size, height: size).accessibilityHidden(true)
        .onChange(of: Store.shared.link) { _, l in if l == .ok, image == nil, !a.p.isEmpty { Task { image = await Media.shared.image(a.p, size * scale) } } }
        .task(id: a.p) { image = nil; if !a.p.isEmpty { image = await Media.shared.image(a.p, size * scale) } }
    }
}

/// Their picture, with the outline for someone with a response time.
struct RingAvatar: View {
    let a: Avatar, o: RingState?, size: CGFloat
    var large = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    private var still: Bool { reduce || Testing.still }
    @State private var glow = false
    var body: some View {
        if let o {
            let line = max(2, size * 0.05), c = o.k == "none" ? Color(.systemGray4) : Ring.color(o.r), due = o.r >= 1 && o.k != "mine" && o.z == 0, edge = Corners(round: large ? Store.shared.theirs.large : Store.shared.theirs.small).around(line * 2, size)
            AvatarView(a: a, size: size - line * 4, large: large)
                .frame(width: size, height: size)
                .overlay { edge.strokeBorder(c, lineWidth: line) }
                .background { if due { edge.around(line * 1.6, size + line * 3.2).fill(c.opacity(0.28)).padding(-line * 1.6).opacity(still ? 0.6 : glow ? 1 : 0).animation(still ? nil : .easeInOut(duration: 1.3).repeatForever(), value: glow).onAppear { glow = true } } }
        } else { AvatarView(a: a, size: size, large: large) }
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
