import SwiftUI
import UIKit
import ImageIO

/// What the app, its widgets and the share sheet have in common: a small folder they can all read.
enum Shared {
    /// AltStore renames the group when it signs the app, and says what to in ALTAppGroups.
    static let group: String = {
        if let l = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String], let g = l.first { return g }
        return Bundle.main.object(forInfoDictionaryKey: "AppGroup") as? String ?? "group.app.messagesreader"
    }()
    static let folder: URL? = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)

    static func read<T: Decodable>(_ name: String, as: T.Type) -> T? {
        guard let u = folder?.appendingPathComponent(name), let d = try? Data(contentsOf: u) else { return nil }
        return try? JSONDecoder().decode(T.self, from: d)
    }
    @discardableResult static func write<T: Encodable>(_ name: String, _ v: T) -> Bool {
        guard let u = folder?.appendingPathComponent(name), let d = try? JSONEncoder().encode(v) else { return false }
        do { try d.write(to: u, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]); return true } catch { return false }
    }
    static func remove(_ name: String) { if let u = folder?.appendingPathComponent(name) { try? FileManager.default.removeItem(at: u) } }

    /// Small copies of profile pictures, for the widgets.
    static func picture(_ a: Avatar) -> UIImage? {
        guard !a.p.isEmpty, let u = folder?.appendingPathComponent(pictureName(a)) else { return nil }
        return UIImage(contentsOfFile: u.path)
    }
    static func pictureName(_ a: Avatar) -> String { "av-" + String(a.p.unicodeScalars.reduce(UInt64(5381)) { ($0 &* 33) ^ UInt64($1.value) }, radix: 36) + ".jpg" }

    static func link(_ file: String) -> URL { URL(string: "messagesreader://c/" + (file.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""))! }
}

struct Avatar: Codable, Hashable { var p = "", t = "", h = 0, g = 0 }

struct WidgetPerson: Codable, Hashable, Identifiable {
    var f = "", n = "", a = Avatar(), p = "", t = "", at = 0.0, u = 0, k = "", since = 0.0, limit = 24.0, z = 0.0
    var id: String { f }
    func ratio(_ d: Date) -> Double { k.isEmpty || k == "mine" || k == "none" ? 0 : max(0, (d.timeIntervalSince1970 * 1000 - since) / (limit * 3_600_000)) }
    func snoozed(_ d: Date) -> Bool { z > d.timeIntervalSince1970 * 1000 }
    /// "5 h left", "Reply now", "Say hi"
    func chip(_ d: Date) -> String {
        if k == "mine" || k == "none" || k.isEmpty { return "" }
        let left = limit * 3_600_000 * (1 - ratio(d))
        return left > 0 ? Ring.long(left) + " left" : k == "theirs" ? "Reply now" : "Say hi"
    }
}
struct WidgetData: Codable { var online: [WidgetPerson] = [], recent: [WidgetPerson] = [], round: Double? = nil }

/// Somebody to share something with, and what was shared: it waits in their message box.
struct SharePerson: Codable, Hashable, Identifiable { var f = "", n = "", a = Avatar(), w = 1, k = ""; var id: String { f } }
struct ShareItem: Codable { var file: String, text: String, at: Double, later: Bool? = nil, pics: [String]? = nil }
extension Shared {
    /// Pictures shared for somebody wait here until the app is opened.
    static func waiting(_ n: String) -> URL? { folder?.appendingPathComponent("to-send", isDirectory: true).appendingPathComponent(n) }
}

extension Color {
    init(hex: String) {
        var n: UInt64 = 0; Scanner(string: hex.replacingOccurrences(of: "#", with: "")).scanHexInt64(&n)
        self.init(.sRGB, red: Double((n >> 16) & 255) / 255, green: Double((n >> 8) & 255) / 255, blue: Double(n & 255) / 255)
    }
    /// raised: in the dark, on a sheet or the dark grey background (iOS makes those lighter, so what's on them has to be too).
    init(light: String, dark: String, raised: String? = nil) { self.init(uiColor: UIColor { UIColor(Color(hex: $0.userInterfaceStyle != .dark ? light : $0.userInterfaceLevel == .elevated ? raised ?? dark : dark)) }) }
    static let back = Color(uiColor: .systemBackground)
}

/// The ring round someone you only know online: green, then yellow half way to the time you aim to reply in, then red.
enum Ring {
    private static let light: [(Double, UInt32)] = [(0, 0x0fb850), (0.25, 0x84cc00), (0.5, 0xffb800), (0.75, 0xff7a00), (1, 0xf0281e)]
    private static let dark: [(Double, UInt32)] = [(0, 0x22e06a), (0.25, 0xa8f01e), (0.5, 0xffd60a), (0.75, 0xff9500), (1, 0xff4136)]
    static func color(_ r: Double) -> Color { Color(uiColor: UIColor { t in at(max(0, min(1, r)), t.userInterfaceStyle == .dark ? dark : light) }) }
    private static func at(_ x: Double, _ stops: [(Double, UInt32)]) -> UIColor {
        let i = max(1, stops.firstIndex { x <= $0.0 } ?? 4), a = stops[i - 1], b = stops[i], k = (x - a.0) / (b.0 - a.0)
        func c(_ s: UInt32) -> Double { let p = Double((a.1 >> s) & 255), q = Double((b.1 >> s) & 255); return (p + (q - p) * k) / 255 }
        return UIColor(red: c(16), green: c(8), blue: c(0), alpha: 1)
    }
    static func long(_ ms: Double) -> String {
        let h = ms / 3_600_000
        if h < 1 { return "\(max(1, Int((h * 60).rounded()))) min" }
        if h < 36 { return "\(Int(h.rounded())) h" }
        let d = Int((h / 24).rounded()); return "\(d) day" + (d == 1 ? "" : "s")
    }
}

/// The shape of a profile picture, as chosen on the computer: how round its corners are, in % of its side (50 is a circle, 0 a square).
struct Corners: InsettableShape {
    var round: Double, inset: CGFloat = 0
    var animatableData: Double { get { round } set { round = newValue } }
    func path(in r: CGRect) -> Path {
        let whole = min(r.width, r.height) * CGFloat(round / 100)
        return Path(roundedRect: r.insetBy(dx: inset, dy: inset), cornerRadius: max(0, whole - inset), style: .circular)
    }
    func inset(by d: CGFloat) -> Corners { var c = self; c.inset += d; return c }
    /// The outline's, d further out than the picture's: round the same centre (but a square's stay square). size: the outline's own side.
    func around(_ d: CGFloat, _ size: CGFloat) -> Corners {
        let own = Double(size - 2 * d) * round / 100, more = Double(d) * min(1, round / 10)
        return Corners(round: (own + more) / Double(size) * 100)
    }
}
/// A picture, or somebody's initials when there isn't one.
struct Initials: View {
    let a: Avatar, size: CGFloat
    var round = 50.0
    var body: some View {
        ZStack {
            Corners(round: round).fill(Color(hue: Double(a.h) / 360, saturation: 0.55, brightness: 0.64).gradient)
            if a.g == 1 { Image(systemName: "person.2.fill").font(.system(size: size * 0.36, weight: .medium)) } else { Text(a.t).font(.system(size: size * 0.38, weight: .semibold, design: .rounded)) }
        }.foregroundStyle(.white).frame(width: size, height: size)
    }
}

/// Screenshots of another app on their way to the computer, where Claude adds them to a conversation. The app and its share sheet both
/// leave them here, and the app takes them on.
enum Shots {
    struct Batch: Codable, Hashable, Identifiable { var id = "", file = "", at = "", n = 0 }
    static var dir: URL? { Shared.folder?.appendingPathComponent("shots", isDirectory: true) }
    static func place(_ b: Batch, _ k: Int) -> URL? { dir?.appendingPathComponent(b.id).appendingPathComponent(String(format: "%02d.jpg", k)) }
    /// file: the conversation they're from ("": somebody who isn't here yet).
    static func add(_ pics: [URL], file: String) -> Int {
        let d = DateFormatter(); d.locale = Locale(identifier: "en_US_POSIX"); d.dateFormat = "yyyy-MM-dd HHmm"
        var b = Batch(id: String((0..<24).map { _ in "abcdefghijkmnpqrstuvwxyz23456789".randomElement()! }), file: file, at: d.string(from: Date()), n: 0)
        guard let to = dir?.appendingPathComponent(b.id) else { return 0 }; try? FileManager.default.createDirectory(at: to, withIntermediateDirectories: true)
        for u in pics { autoreleasepool { if let j = jpeg(u), let p = place(b, b.n + 1), (try? j.write(to: p, options: .completeFileProtectionUntilFirstUserAuthentication)) != nil { b.n += 1 } } }
        // its list comes last: a folder without one isn't finished
        guard b.n > 0, let d = try? JSONEncoder().encode(b), (try? d.write(to: to.appendingPathComponent("batch.json"), options: .atomic)) != nil else { remove(b); return 0 }
        return b.n
    }
    static func all() -> [Batch] {
        guard let dir, let l = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return [] }
        return l.compactMap { (try? Data(contentsOf: $0.appendingPathComponent("batch.json"))).flatMap { try? JSONDecoder().decode(Batch.self, from: $0) } }.sorted { $0.at < $1.at }
    }
    static func remove(_ b: Batch) { if let u = dir?.appendingPathComponent(b.id) { try? FileManager.default.removeItem(at: u) } }
    static func clear() { if let dir { try? FileManager.default.removeItem(at: dir) } }
    /// Whole screens stay readable; bigger pictures come down to about that.
    private static func jpeg(_ u: URL) -> Data? {
        guard let s = CGImageSourceCreateWithURL(u as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let o: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 2900]
        return CGImageSourceCreateThumbnailAtIndex(s, 0, o as CFDictionary).flatMap { UIImage(cgImage: $0).jpegData(compressionQuality: 0.85) }
    }
}
