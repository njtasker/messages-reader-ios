import SwiftUI
import ImageIO
import UniformTypeIdentifiers

/// Pictures that go with a message by Discord: kept here until it has gone (named "out/…", which Media knows). Each is made again from what it
/// shows, so what a camera hides in it (where it was taken) doesn't go along; and smaller on mobile data.
enum Pics {
    static let most = 10, big = 24 << 20
    static let dir: URL = {
        var u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("going", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        var v = URLResourceValues(); v.isExcludedFromBackup = true; try? u.setResourceValues(v); return u
    }()
    static func at(_ n: String) -> URL { dir.appendingPathComponent((n as NSString).lastPathComponent) }
    static func still(_ u: URL) -> Bool { UTType(filenameExtension: u.pathExtension)?.conforms(to: .image) == true }
    /// The computer's own copies, back here to be sent another way or changed. nil: one of them couldn't be had.
    static func back(_ l: [String]) async -> [String]? {
        var r: [String] = []
        for p in l { guard let u = try? await Media.shared.file(p) else { drop(r); return nil }; let n = "out/" + UUID().uuidString.lowercased() + "." + u.pathExtension; do { try FileManager.default.copyItem(at: u, to: at(n)); r.append(n) } catch { drop(r); return nil } }
        return r
    }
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
                    Button { Buzz.tick(); drop(n) } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white).frame(width: 22, height: 22).background(.black.opacity(0.62), in: .circle).padding(4).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel("Take this picture out")
                }
            } }.padding(.horizontal, 12)
        }.frame(height: 74).padding(.top, 11).padding(.bottom, 1).accessibilityIdentifier("pics")
    }
}
struct PicThumb: View {
    let name: String, side: CGFloat
    @State private var i: UIImage?
    var body: some View {
        ZStack { Theme.dim.opacity(0.18); if let i { Image(uiImage: i).resizable().scaledToFill() } }.frame(width: side, height: side).clipShape(.rect(cornerRadius: 13, style: .continuous)).accessibilityLabel("A picture to send")
            .task(id: name) { i = await Media.shared.image(name, side * 3) }
    }
}
