import SwiftUI
import ImageIO
import AVFoundation
import UniformTypeIdentifiers

/// Pictures that go with a message by Discord: kept here until it has gone (named "out/…", which Media knows). Each is made again from what it
/// shows, so what a camera hides in it (where it was taken) doesn't go along; and smaller on mobile data. Files and videos too (1.13): "out/<id>~<its name>".
enum Pics {
    static let most = 10, big = 24 << 20, file = 100 << 20
    static let dir: URL = {
        var u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("going", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        var v = URLResourceValues(); v.isExcludedFromBackup = true; try? u.setResourceValues(v); return u
    }()
    static func at(_ n: String) -> URL { dir.appendingPathComponent((n as NSString).lastPathComponent) }
    static func still(_ u: URL) -> Bool { u.pathExtension.lowercased() != "svg" && UTType(filenameExtension: u.pathExtension)?.conforms(to: .image) == true }
    /// Of one that's ready: a picture, or a file? And what a file is called.
    nonisolated static func picture(_ n: String) -> Bool { ["jpg", "png", "gif"].contains((n as NSString).pathExtension.lowercased()) }
    nonisolated static func film(_ n: String) -> Bool { ["mp4", "mov", "m4v"].contains((n as NSString).pathExtension.lowercased()) }
    nonisolated static func sound(_ n: String) -> Bool { ["m4a", "mp3", "wav", "aac"].contains((n as NSString).pathExtension.lowercased()) }
    nonisolated static func called(_ n: String) -> String { let l = (n as NSString).lastPathComponent; return l.firstIndex(of: "~").map { String(l[l.index(after: $0)...]) } ?? l }
    nonisolated static func said(_ l: [String]) -> String { let p = l.filter(picture).count, f = l.count - p; return [p > 0 ? p == 1 ? "1 picture" : "\(p) pictures" : "", f > 0 ? f == 1 ? "1 file" : "\(f) files" : ""].filter { !$0.isEmpty }.joined(separator: " and ") }
    private static func named(_ s: String) -> String { let e = (s as NSString).pathExtension; return "out/" + UUID().uuidString.lowercased() + "~" + String((s as NSString).deletingPathExtension.prefix(50)) + (e.isEmpty ? "" : "." + e) }
    private static func size(_ u: URL) -> Int { (try? FileManager.default.attributesOfItem(atPath: u.path))?[.size] as? Int ?? 0 }
    /// A file as it is, or a video without where it was taken: the same picture and sound, unless it's too big (or this is mobile data), then smaller.
    static func take(file u: URL, small: Bool) async -> String? {
        let n = named(u.lastPathComponent), to = at(n), z = size(u); guard z > 0 else { return nil }
        guard film(n) else { guard z <= file else { return nil }; do { try FileManager.default.copyItem(at: u, to: to); return n } catch { return nil } }
        for p in small || z > file ? [AVAssetExportPreset1280x720, AVAssetExportPresetMediumQuality] : [AVAssetExportPresetPassthrough, AVAssetExportPreset1280x720] {
            guard let x = AVAssetExportSession(asset: AVURLAsset(url: u), presetName: p) else { continue }
            x.metadataItemFilter = .forSharing(); do { try await x.export(to: to, as: u.pathExtension.lowercased() == "mov" ? .mov : .mp4) } catch { try? FileManager.default.removeItem(at: to); continue }
            let k = size(to); if k > 0, k <= file { return n }; try? FileManager.default.removeItem(at: to)
        }
        return nil
    }
    /// The computer's own copies, back here to be sent another way or changed. nil: one of them couldn't be had.
    static func back(_ l: [String], _ names: [String]?) async -> [String]? {
        var r: [String] = []
        for (k, p) in l.enumerated() { guard let u = try? await Media.shared.file(p) else { drop(r); return nil }; let n = picture(p) ? "out/" + UUID().uuidString.lowercased() + "." + u.pathExtension : named(names.flatMap { $0.count > k ? $0[k] : nil } ?? called(p)); do { try FileManager.default.copyItem(at: u, to: at(n)); r.append(n) } catch { drop(r); return nil } }
        return r
    }
    /// Made ready to go from here: what a camera hides in them left out. The ones that couldn't be are left out too.
    static func ready(_ u: [URL]) async -> [String] {
        let small = await !Wire.known().free
        return await Task.detached(priority: .userInitiated) { var l: [String] = []; for x in u { if let n = still(x) ? take(x, small: small) : await take(file: x, small: small) { l.append(n) } }; return l }.value
    }
    /// For a draft (1.13): to the computer now, where a draft's pictures are kept. They're still here too: the draft may not be saved. → where they are there, or nil (it has said why)
    static func toDraft(_ l: [String]) async -> [DraftFile]? {
        await Net.shared.pick()
        let id = Outbox.newID(), to = Net.shared.server
        let there: [String] = l.enumerated().map { (k: Int, n: String) -> String in let e = (n as NSString).pathExtension.lowercased(); return String(id.prefix(14)) + (k < 9 ? "0" : "") + "\(k + 1)." + (e.range(of: "^[a-z0-9]{1,8}$", options: .regularExpression) == nil || ["jpeg", "part"].contains(e) ? "bin" : e) }
        do {
            for (k, n) in l.enumerated() { try await Net.shared.picture(at(n), id, k + 1, to: to) }
            try await Net.shared.post("/api/set", ["what": .str("draftfiles"), "id": .str(id), "names": .arr(there.map { .str($0) })], timeout: 60)
        } catch NetError.said(let s) { await Store.shared.say(s); return nil } catch { await Store.shared.say("Can’t reach your computer, and that’s where drafts are kept. Try again soon."); return nil }
        return zip(l, there).enumerated().map { k, x in let f = "Drafts/Files/" + x.1; let c = FileManager.default.temporaryDirectory.appendingPathComponent(x.1); if (try? FileManager.default.copyItem(at: at(x.0), to: c)) != nil { _ = Media.shared.put(c, f) }; return DraftFile(f: f, n: picture(x.0) ? "photo \(k + 1)." + (x.1 as NSString).pathExtension : called(x.0)) }
    }
    /// Their lines at the start of a draft's message, as Messages writes them.
    nonisolated static func lines(_ l: [DraftFile]) -> String { l.map { "[file: " + $0.f + " · " + $0.n.replacingOccurrences(of: "[\\]\\n\\r]", with: " ", options: .regularExpression).replacingOccurrences(of: "·", with: "-").trimmingCharacters(in: .whitespaces) + "]" }.joined(separator: "\n") }
    static func drop(_ l: [String]) { for n in l { try? FileManager.default.removeItem(at: at(n)) } }
    /// Whatever no message has any more.
    static func tidy(_ keep: Set<String>) { for u in (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] where !keep.contains("out/" + u.lastPathComponent) { try? FileManager.default.removeItem(at: u) } }

    static func take(_ u: URL, small: Bool) -> String? {
        guard let s = CGImageSourceCreateWithURL(u as CFURL, nil) else { return nil }
        let id = UUID().uuidString.lowercased()
        if CGImageSourceGetCount(s) > 1, (CGImageSourceGetType(s) as String?) == UTType.gif.identifier {      // (one that moves goes as it is)
            guard ((try? u.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? .max) <= big else { return nil }
            let n = "out/" + id + ".gif"; do { try FileManager.default.copyItem(at: u, to: at(n)); return n } catch { return nil }
        }
        let o: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: small ? 2048 : 4096]
        guard let i = CGImageSourceCreateThumbnailAtIndex(s, 0, o as CFDictionary) else { return nil }
        let see = through(i), n = "out/" + id + (see ? ".png" : ".jpg")
        guard let d = CGImageDestinationCreateWithURL(at(n) as CFURL, (see ? UTType.png : UTType.jpeg).identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(d, i, [kCGImageDestinationLossyCompressionQuality: small ? 0.8 : 0.9] as CFDictionary)
        return CGImageDestinationFinalize(d) ? n : nil
    }
    /// Is any of it see-through, as a cut-out is? (Most pictures that could be, aren't.)
    private static func through(_ i: CGImage) -> Bool {
        if [.none, .noneSkipFirst, .noneSkipLast].contains(i.alphaInfo) { return false }
        let n = 48; var px = [UInt8](repeating: 0, count: n * n * 4)
        return px.withUnsafeMutableBytes { b in
            guard let c = CGContext(data: b.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return true }
            c.draw(i, in: CGRect(x: 0, y: 0, width: n, height: n)); return stride(from: 3, to: n * n * 4, by: 4).contains { b[$0] < 245 }
        }
    }
}

/// The ones chosen, above the words.
struct PicRow: View {
    let l: [String], drop: (String) -> Void
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) { ForEach(l, id: \.self) { n in
                PicThumb(name: n, side: 74).overlay(alignment: .topTrailing) {
                    Button { Buzz.tick(); if Voice.shared.file == n { Voice.shared.stop() }; drop(n) } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white).frame(width: 22, height: 22).background(.black.opacity(0.62), in: .circle).padding(4).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel(Pics.picture(n) ? "Take this picture out" : "Take this file out")
                }
            } }.padding(.horizontal, 12)
        }.frame(height: 74).padding(.top, 11).padding(.bottom, 1).accessibilityIdentifier("pics")
    }
}
/// A tap plays one that's a sound, wherever it's shown before it goes.
struct Listen: ViewModifier {
    let name: String
    func body(content: Content) -> some View { if Pics.sound(name) { content.contentShape(.rect).onTapGesture { Buzz.tick(); Voice.shared.toggle(name) }.accessibilityAddTraits(.isButton).accessibilityHint("Plays it") } else { content } }
}
struct PicThumb: View {
    let name: String, side: CGFloat; var called: String? = nil
    @State private var i: UIImage?
    var body: some View {
        let pic = Pics.picture(name), n = called ?? Pics.called(name)
        ZStack {
            Theme.dim.opacity(0.18)
            if let i { Image(uiImage: i).resizable().scaledToFill(); if !pic { Image(systemName: "play.circle.fill").font(.system(size: side * 0.34)).foregroundStyle(.white, .black.opacity(0.45)) } } else if !pic {
                VStack(spacing: 4) { Image(systemName: Pics.sound(name) ? Voice.shared.file == name && Voice.shared.playing ? "pause.fill" : "play.fill" : Pics.film(name) ? "film" : "doc.fill").font(.system(size: side > 50 ? 22 : 17)).foregroundStyle(Theme.accent); if side > 50 { Text(Pics.sound(name) ? (n as NSString).deletingPathExtension : n).font(.system(size: 10.5, weight: .medium)).foregroundStyle(Theme.text).lineLimit(2).multilineTextAlignment(.center).truncationMode(.middle) } }.padding(5)
            }
        }.frame(width: side, height: side).clipShape(.rect(cornerRadius: 13, style: .continuous)).accessibilityLabel(pic ? "A picture to send" : n)
            .modifier(Listen(name: name))
            .task(id: name) {
                if pic { i = await Media.shared.image(name, side * 3) } else if Pics.film(name), name.hasPrefix("out/") {
                    let g = AVAssetImageGenerator(asset: AVURLAsset(url: Pics.at(name))); g.appliesPreferredTrackTransform = true; g.maximumSize = CGSize(width: side * 3, height: side * 3)
                    if let c = try? await g.image(at: .zero).image { i = UIImage(cgImage: c) }
                }
            }
    }
}
