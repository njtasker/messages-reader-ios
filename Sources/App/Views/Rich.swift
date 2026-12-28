import SwiftUI

enum Theme {
    static let card = Color(light: "#f3f3f6", dark: "#1c1c20", raised: "#2b2b30"), them = Color(light: "#ececf0", dark: "#26262b", raised: "#36363c"), dim = Color(light: "#66666f", dark: "#a0a0aa", raised: "#a9a9b3"), line = Color(light: "#e2e2e8", dark: "#2c2c32", raised: "#3b3b42")
    static let text = Color(light: "#111114", dark: "#f2f2f5"), red = Color(light: "#c8261c", dark: "#ff7b72"), note = Color(light: "#fdf3d3", dark: "#332c12", raised: "#40371a"), solid = Color(hex: "#4f46e5")
    static let accent = Color(light: "#4f46e5", dark: "#a5a0ff"), cake = Color(light: "#c2410c", dark: "#ffb38a"), toggle = Color(light: "#4f46e5", dark: "#6f66f5")
    static let names: [Color] = [("#b42318", "#ff9a8f"), ("#0f766e", "#5fd4c8"), ("#9a4a00", "#ffb170"), ("#1d5fbf", "#8dbcff"), ("#8a2f9e", "#e29cf2"), ("#3f6b12", "#a8d86a"), ("#a3195b", "#ff9bc6"), ("#5b4bc4", "#b9b0ff")].map { Color(light: $0.0, dark: $0.1) }
}

/// Words to tap: they take up no more room than the words, but there's enough around them for a finger.
struct Easy: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View { c.label.foregroundStyle(Theme.accent).opacity(c.isPressed ? 0.5 : 1).padding(.vertical, 13).padding(.horizontal, 9).contentShape(.rect).padding(.vertical, -13).padding(.horizontal, -9) }
}

extension Theme {
    /// The lines between messages, p from 0 to 1. The same amount of white is much harder to see on black than on the computer's dark grey, so there it's stronger.
    static func hair(_ p: Double) -> Color {
        Color(UIColor { t in let dark = t.userInterfaceStyle == .dark, black = dark && t.userInterfaceLevel != .elevated; return UIColor(dark ? Color(hex: "#f2f2f5") : Color(hex: "#111114")).withAlphaComponent(min(1, p * (black ? 1.6 : 1))) })
    }
}

/// The words of a message, with their formatting.
struct RichView: View {
    let blocks: [Block], size: CGFloat, color: Color
    var link: Color = Theme.accent, spacing: CGFloat = 0.32, tail: Text? = nil
    @Binding var shown: Bool        // spoilers
    var body: some View {
        VStack(alignment: .leading, spacing: size * 0.22) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { i, b in block(b, tail: i == blocks.count - 1 ? tail : nil) }
        }
    }
    private func words(_ b: Block, _ s: CGFloat, weight: Font.Weight = .regular, tail: Text? = nil) -> some View {
        Words(runs: b.r ?? [], size: s, weight: weight, color: color, link: link, shown: shown, tail: tail).lineSpacing(s * (spacing - 0.2)).fixedSize(horizontal: false, vertical: true)
    }
    private func block(_ b: Block, tail: Text?) -> AnyView {
        switch b.k {
        case "h1": AnyView(words(b, size * 1.35, weight: .bold, tail: tail))
        case "h2", "h3": AnyView(words(b, size * 1.12, weight: .bold, tail: tail))
        case "sub": AnyView(words(b, size * 0.82, tail: tail).opacity(0.75))
        case "li": AnyView(HStack(alignment: .firstTextBaseline, spacing: size * 0.4) { Text(b.n ?? "•").font(.system(size: size)).monospacedDigit().foregroundStyle(color.opacity(0.7)); words(b, size, tail: tail) }.padding(.leading, CGFloat(b.d ?? 0) * size))
        case "q": AnyView(HStack(spacing: size * 0.55) { Capsule().fill(color.opacity(0.4)).frame(width: 3); RichView(blocks: b.b ?? [], size: size, color: color, link: link, spacing: spacing, shown: $shown) }.fixedSize(horizontal: false, vertical: true))
        case "code": AnyView(ScrollView(.horizontal, showsIndicators: false) { Text((b.r ?? []).map(\.t).joined()).font(.system(size: size * 0.84, design: .monospaced)).foregroundStyle(color).padding(.horizontal, size * 0.65).padding(.vertical, size * 0.5) }.background(color.opacity(0.1), in: .rect(cornerRadius: 8)))
        default: AnyView(words(b, size, tail: tail))
        }
    }
}

/// One paragraph: styled words, links, mentions and Discord's own emoji.
struct Words: View {
    let runs: [Run], size: CGFloat
    var weight: Font.Weight = .regular, color: Color = Theme.text, link: Color = Theme.accent, shown = false, tail: Text? = nil
    @State private var pictures: [String: UIImage] = [:]
    var body: some View {
        text.task(id: runs.compactMap(\.e)) { for e in Set(runs.compactMap(\.e)) where pictures[e] == nil { if let i = await Media.shared.image(e, 128) { pictures[e] = i } } }
    }
    private var text: Text {
        var out = Text(""), joined = AttributedString()      // (words next to each other are one piece: less to lay out)
        for r in runs {
            if let e = r.e {
                if !joined.characters.isEmpty { out = Text("\(out)\(Text(joined))"); joined = AttributedString() }
                if let i = pictures[e] ?? Media.shared.ready(e, 128) { out = Text("\(out)\(Text(Image(uiImage: Self.fit(i, size * (e.hasPrefix("emoji/") ? 1.2 : 1.32)))).baselineOffset(-size * (e.hasPrefix("emoji/") ? 0.22 : 0.28)))") } else { out = Text("\(out)\(Text(r.t).font(.system(size: size)).foregroundStyle(color.opacity(e.hasPrefix("emoji/") ? 1 : 0.6)))") }
            } else { joined += styled(r) }
        }
        if !joined.characters.isEmpty { out = Text("\(out)\(Text(joined))") }
        if let tail { out = Text("\(out)  \(tail)") }
        return out
    }
    private func styled(_ r: Run) -> AttributedString {
        var a = AttributedString(r.t), f = Font.system(size: r.c == 1 ? size * 0.9 : size, weight: r.b == 1 ? .bold : weight, design: r.c == 1 ? .monospaced : .default)
        if r.i == 1 { f = f.italic() }
        a.font = f; a.foregroundColor = color
        if r.u == 1 { a.underlineStyle = .single }
        if r.s == 1 { a.strikethroughStyle = .single }
        if r.c == 1 { a.backgroundColor = color.opacity(0.12) }
        if r.m == 1 { a.foregroundColor = link; a.font = f.weight(.semibold) }
        if r.hl == 1 { a.backgroundColor = Color(hex: "#ffe066"); a.foregroundColor = .black }
        if let u = r.a.flatMap({ URL(string: $0) }) { a.link = u; a.foregroundColor = link; a.underlineStyle = .single }
        if r.sp == 1 { a.backgroundColor = shown ? color.opacity(0.14) : color.opacity(0.75); if !shown { a.foregroundColor = .clear; a.link = nil; a.underlineStyle = nil } }
        return a
    }
    static func fit(_ i: UIImage, _ h: CGFloat) -> UIImage {
        let w = max(1, i.size.width * h / max(1, i.size.height))
        return UIGraphicsImageRenderer(size: CGSize(width: w, height: h)).image { _ in i.draw(in: CGRect(x: 0, y: 0, width: w, height: h)) }
    }
}

/// A line of plain words with emoji pictures: previews and quotes.
struct Line: View {
    let runs: [Run], size: CGFloat
    var color: Color = Theme.dim, lead: Text? = nil
    var body: some View { if let lead { Text("\(lead) \(Text(plain))").font(.system(size: size)).foregroundStyle(color) } else if runs.contains(where: { $0.e != nil }) { Words(runs: runs, size: size, color: color) } else { Text(plain).font(.system(size: size)).foregroundStyle(color) } }
    private var plain: String { runs.map(\.t).joined() }
}

/// A reaction's emoji: the phone's own, or Discord's picture.
struct EmojiView: View {
    let e: String, img: String, size: CGFloat
    @State private var ui: UIImage? = nil
    var body: some View {
        if img.isEmpty { Text(e).font(.system(size: size)) } else {
            Group { if let i = ui ?? Media.shared.ready(img, 128) { Image(uiImage: i).resizable().scaledToFit() } else if img.hasPrefix("emoji/") { Text(e).font(.system(size: size)).fixedSize() } else { Color.clear } }.frame(width: size * 1.15, height: size * 1.15).task { ui = await Media.shared.image(img, 128) }.accessibilityLabel(e)
        }
    }
}
