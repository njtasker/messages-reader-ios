import SwiftUI
import QuickLook
import Lottie

/// What rows can ask for.
struct RowActions {
    var jump: (Int) -> Void = { _ in }, photo: (Att, Row) -> Void = { _, _ in }, out: (String, String) -> Void = { _, _ in }, info: (Row) -> Void = { _ in }
}

/// Everything about how rows look that isn't in the row.
struct RowStyle: Hashable {
    var look = Look(), size: CGFloat = 17, width: CGFloat = 390, group = false, links = true, quiet = false
    var transcript: Bool { look.layout == "transcript" }
    var aligned: Bool { look.layout == "aligned" }
    var gap: CGFloat { transcript ? size * look.gap / 100 : look.gap <= 45 ? base * look.gap / 45 : base + size * (look.gap - 45) / 100 }
    private var base: CGFloat { look.lines ? 8 : 2 }      // (bubbles start closer together, less so with a line to fit in)
    /// The lines between messages, and the date's, which is stronger.
    var line: Color { Theme.hair(look.lineOpacity / 100) }
    var dateLine: Color { look.lines ? Theme.text.opacity(min(1, (look.lineOpacity + look.dateLine) / 100)) : Theme.line }
    func name(_ r: Row) -> Color {
        switch look.names {
        case "two": return r.mine ? (look.meName.isEmpty ? Color(light: "#4f46e5", dark: "#a5a0ff") : Color(hex: look.meName)) : (look.themName.isEmpty ? Color(light: "#0f766e", dark: "#5fd4c8") : Color(hex: look.themName))
        case "each": return r.mine ? (look.meName.isEmpty ? Color(light: "#4f46e5", dark: "#a5a0ff") : Color(hex: look.meName)) : Theme.names[(r.hue ?? 0) % 8]
        default: return Theme.text
        }
    }
}

struct RowView: View {
    let row: Row, style: RowStyle, act: RowActions
    var flash = false
    var body: some View {
        Group {
            switch row.k {
            case "m", "o": MessageView(row: row, style: style, act: act)
            case "d": DayHead(row: row, style: style)
            case "t" where style.transcript: Color.clear.frame(height: style.size * 0.7)      // (the time is beside the name)
            case "t": Text(row.t ?? "").font(.footnote).foregroundStyle(Theme.dim).padding(.top, 14).padding(.bottom, 6).frame(maxWidth: .infinity)
            case "p": HStack(spacing: 6) { Circle().fill(Color(hex: row.p?.c ?? "#888888")).frame(width: 7, height: 7); Text(row.p?.n ?? "") }.font(.caption.weight(.medium)).foregroundStyle(Theme.dim).padding(.top, row.ru == -1 ? 2 : style.transcript ? style.size * 1.1 : 16).padding(.bottom, 2).frame(maxWidth: .infinity, alignment: style.transcript ? .leading : .center)
            case "n": HStack(spacing: 10) { Rectangle().fill(Theme.accent.opacity(0.5)).frame(height: 1); Text("New").font(.caption.weight(.semibold)).foregroundStyle(Theme.accent); Rectangle().fill(Theme.accent.opacity(0.5)).frame(height: 1) }.padding(.top, 16).padding(.bottom, 2)
            case "s": VStack(spacing: 4) { Text((row.t ?? "") + (row.tm.map { $0.isEmpty ? "" : " · " + $0 } ?? "")).multilineTextAlignment(.center); Notes(l: row.cm ?? [], size: style.size) }.font(.footnote).foregroundStyle(Theme.dim).padding(.vertical, 10).padding(.horizontal, 24).frame(maxWidth: .infinity)
            case "c": CallView(row: row, style: style, act: act)
            case "i": Intro(row: row)
            default: EmptyView()
            }
        }
        .padding(.horizontal, 14)
        .background { if flash { Theme.accent.opacity(0.16).transition(.opacity) } }
        .fixedSize(horizontal: false, vertical: true)
        .allowsHitTesting(!style.quiet)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }
}

struct MessageView: View {
    let row: Row, style: RowStyle, act: RowActions
    @State private var shown = false
    private var size: CGFloat { style.size }
    private var pic: CGFloat { (size * 1.7).rounded() }
    private var right: Bool { row.mine && !style.transcript && !style.aligned }
    private var spoiler: Bool { (row.b ?? []).contains { b in (b.r ?? []).contains { $0.sp == 1 } || (b.b ?? []).contains { ($0.r ?? []).contains { $0.sp == 1 } } } }

    var body: some View {
        Group { if style.transcript { transcript } else { bubbles } }
            .contentShape(.rect)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("message")
            .accessibilityAction(named: "Actions") { act.info(row) }
    }

    /* ------------------------------------------------------------ one column, with names */
    private var transcript: some View {
        VStack(alignment: .leading, spacing: size * 0.2) {
            if row.first { HStack(spacing: size * 0.5) { AvatarView(a: row.a ?? Avatar(), size: pic); Text(row.s ?? "").font(.system(size: size * 0.86, weight: .semibold)).foregroundStyle(style.name(row)); if let t = row.tm, !t.isEmpty { Text(t).font(.system(size: size * 0.74)).foregroundStyle(Theme.dim) } } }
            HStack(spacing: size * 0.5) {
                if row.aw == 1 { Capsule().fill(Color(hex: row.p?.c ?? "#888888")).frame(width: 3) }
                VStack(alignment: .leading, spacing: size * 0.25) {
                    if let q = row.re { QuoteView(q: q, size: size * 0.82, act: act) }
                    attachments
                    if let b = row.b { if !onlyCard { RichView(blocks: b, size: row.j == 1 ? size * 1.9 : size, color: Theme.text, spacing: 0.42, tail: time, shown: $shown) } } else if let n = row.none { Text(n).italic().font(.system(size: size)).foregroundStyle(Theme.dim) }
                    links
                    if row.rx != nil { reactions }
                }
            }.fixedSize(horizontal: false, vertical: true).opacity(faded)
            under
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, above)
        .overlay(alignment: .top) { if style.look.lines, let r = row.ru, r > 0 { Rectangle().fill(style.line).frame(height: 1).offset(y: max(0, (above + (row.first ? 0 : size * 0.31) - size * (r == 2 ? 0.94 : 0.24)) / 2 - 0.5)).accessibilityHidden(true) } }
        .onTapGesture { if spoiler { withAnimation { shown.toggle() } } }
    }
    /// The space above a message. A line in it goes halfway between the letters above and below (or the picture beside the name), not between
    /// their boxes: a line of text has more room above its letters than under them.
    private var above: CGFloat { row.ru == -1 ? size * 0.5 : row.first ? max(size * 1.1, style.gap + size * 0.35) : max(2, style.gap) }
    private var time: Text? { style.look.times && !row.first ? row.tm.map { Text($0).font(.system(size: size * 0.66)).foregroundStyle(Theme.dim) } : nil }
    private var faded: Double { row.gone == 1 ? 0.72 : row.sch == 1 || row.st == "waiting" || row.st == "sending" ? 0.6 : 1 }

    /* ------------------------------------------------------------ bubbles */
    private var bubbles: some View {
        HStack(alignment: .bottom, spacing: 7) {
            if right { Spacer(minLength: 0) }
            if !row.mine && style.group { if row.last { AvatarView(a: row.a ?? Avatar(), size: 30) } else { Color.clear.frame(width: 30, height: 1) } }
            VStack(alignment: right ? .trailing : .leading, spacing: 2) {
                if row.first && !row.mine && style.group { Text(row.s ?? "").font(.caption).foregroundStyle(Theme.dim).padding(.leading, 12) }
                if let q = row.re { QuoteView(q: q, size: size * 0.8, act: act).padding(.horizontal, 6) }
                VStack(alignment: right ? .trailing : .leading, spacing: 3) {
                    attachments
                    if let b = row.b {
                        if onlyCard { EmptyView() } else if row.j == 1 { RichView(blocks: b, size: size * 2.6, color: Theme.text, shown: $shown) } else {
                            let c = row.mine ? Color(hex: row.p?.t ?? "#ffffff") : Theme.text
                            RichView(blocks: b, size: size, color: c, link: row.mine ? c : Theme.accent, shown: $shown)
                                .padding(.horizontal, size * 0.75).padding(.vertical, size * 0.46).frame(minWidth: size * 2.2)
                                .background(fill, in: shape)
                                .overlay { if row.sch == 1 { shape.stroke(Theme.dim, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])) } }
                        }
                    } else if let n = row.none { Text(n).italic().font(.system(size: size)).foregroundStyle(Theme.dim).padding(.horizontal, size * 0.75).padding(.vertical, size * 0.46).background(Theme.them, in: shape) }
                    links
                }.opacity(faded)
                if row.rx != nil { reactions.padding(.top, -9).padding(.horizontal, 6).zIndex(1) }
                under.padding(.horizontal, 6)
            }.frame(maxWidth: min(560, style.width * 0.8), alignment: right ? .trailing : .leading)
            if !right { Spacer(minLength: 0) }
        }
        .padding(.top, apart)
        .overlay(alignment: .top) { if style.look.lines, row.ru == 1 { Rectangle().fill(style.line).frame(height: 1).offset(y: apart / 2 - 0.5).accessibilityHidden(true) } }
        .onTapGesture { if spoiler { withAnimation { shown.toggle() } } }
    }
    private var apart: CGFloat { row.first ? max(9, style.gap + 7) : style.gap }
    private var fill: AnyShapeStyle { row.mine ? AnyShapeStyle(LinearGradient(colors: [Color(hex: row.p?.c2 ?? "#0A7CFF"), Color(hex: row.p?.c ?? "#0A7CFF")], startPoint: .top, endPoint: .bottom)) : AnyShapeStyle(Theme.them) }
    private var shape: UnevenRoundedRectangle {
        let r = size * 1.12, s = size * 0.4
        return right ? .init(topLeadingRadius: r, bottomLeadingRadius: r, bottomTrailingRadius: row.last ? r : s, topTrailingRadius: row.first ? r : s, style: .continuous) : .init(topLeadingRadius: row.first ? r : s, bottomLeadingRadius: row.last ? r : s, bottomTrailingRadius: r, topTrailingRadius: r, style: .continuous)
    }

    /* ------------------------------------------------------------ the same in both */
    /// Three pictures or more go together in a grid, rather than one below the other.
    @ViewBuilder private var attachments: some View {
        if let l = row.at, !l.isEmpty {
            let pics = l.filter { $0.k == "image" || $0.k == "video" }, grid = pics.count > 2, rest = grid ? l.filter { $0.k != "image" && $0.k != "video" } : l
            VStack(alignment: right ? .trailing : .leading, spacing: 5) {
                if grid { PicGrid(l: pics, width: min(320, style.width * 0.76)) { act.photo($0, row) } }
                ForEach(Array(rest.enumerated()), id: \.offset) { _, a in AttView(a: a, row: row, style: style, act: act) }
            }
        }
    }
    /// Only a link: its card says it all.
    private var onlyCard: Bool { row.lo == 1 && style.links && (time == nil || !style.transcript) && !(row.b ?? []).contains { ($0.r ?? []).contains { $0.hl == 1 } } }
    @ViewBuilder private var links: some View { if style.links, let l = row.ln { ForEach(l, id: \.u) { LinkCard(l: $0, size: size) } } }
    private var reactions: some View {
        HStack(spacing: 4) {
            ForEach(row.rx ?? []) { r in
                HStack(spacing: 3) { EmojiView(e: r.e, img: r.img, size: size * 0.82); if r.n > 1 { Text("\(r.n)").font(.system(size: size * 0.7, weight: .medium)).foregroundStyle(Theme.dim) } }
                    .padding(.horizontal, 7).padding(.vertical, 2.5)
                    .background(r.me == 1 ? AnyShapeStyle(Theme.accent.opacity(0.18)) : AnyShapeStyle(Theme.card), in: .capsule)
                    .background { if !style.transcript { Capsule().fill(Color(.systemBackground)).padding(-2) } }
                    .opacity(r.pend == 1 ? 0.5 : 1).accessibilityLabel("\(r.e) \(r.w.joined(separator: ", "))")
            }
        }
    }
    @ViewBuilder private var under: some View {
        if row.bad == 1 { Label("Not delivered", systemImage: "exclamationmark.circle.fill").font(.caption.weight(.semibold)).foregroundStyle(Theme.red) }
        if row.str == 1 || row.sub != nil {
            HStack(spacing: 5) {
                if row.str == 1 { Image(systemName: "star.fill").font(.system(size: max(11, size * 0.6))).foregroundStyle(Color(light: "#e09b00", dark: "#ffc53d")).accessibilityLabel("Starred") }
                if let s = row.sub { Text(s).font(.system(size: max(12, size * 0.72))).foregroundStyle(Theme.dim) }
            }
        }
        if row.k == "o", let id = row.out { OutState(id: id, state: row.st ?? "", why: row.t ?? "", right: right, act: act) }
        Notes(l: row.cm ?? [], size: size)
    }
}

/// The date. In one column it's on the left with a line under it, as on the computer; among bubbles it's in the middle.
struct DayHead: View {
    let row: Row, style: RowStyle
    var body: some View {
        if style.transcript {
            Text(row.t ?? "").font(.system(size: max(13, style.size * 0.82), weight: .semibold)).foregroundStyle(Theme.text)
                .padding(.top, style.size * 1.5).padding(.bottom, style.size * 0.45).frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .bottom) { Rectangle().fill(style.dateLine).frame(height: 1).accessibilityHidden(true) }
                .padding(.bottom, style.size * 0.2).accessibilityAddTraits(.isHeader)
        } else {
            HStack(spacing: 12) {
                side; Text("\(Text(row.t ?? "").fontWeight(.semibold))\(row.tm.map { $0.isEmpty ? "" : "  " + $0 } ?? "")").font(.footnote).foregroundStyle(Theme.dim).multilineTextAlignment(.center).layoutPriority(1); side
            }.padding(.top, 22).padding(.bottom, 8).frame(maxWidth: .infinity).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
        }
    }
    @ViewBuilder private var side: some View { if style.look.lines { Rectangle().fill(style.dateLine).frame(height: 1).frame(maxWidth: .infinity) } }
}

struct OutState: View {
    let id: String, state: String, why: String, right: Bool, act: RowActions
    var body: some View {
        VStack(alignment: right ? .trailing : .leading, spacing: 6) {
            switch state {
            case "failed": Text("\(Text("Not sent.").bold().foregroundStyle(Theme.red)) \(why)"); HStack(spacing: 8) { b("Try again", "retry"); b("Edit", "edit"); b("Delete", "drop") }
            case "unsure": Text("\(Text("This may have gone.").bold().foregroundStyle(Theme.red)) \(why) Check before sending it again."); HStack(spacing: 8) { b("Send again", "again"); b("Delete", "drop") }
            default: Text(why)
            }
        }.font(.caption).foregroundStyle(Theme.dim).multilineTextAlignment(right ? .trailing : .leading)
    }
    private func b(_ t: String, _ a: String) -> some View { Button(t) { act.out(id, a) }.font(.subheadline.weight(.semibold)).buttonStyle(.bordered).buttonBorderShape(.capsule) }
}

/// Something in a message that does something when it's tapped, and leaves holding it to the message's menu. (A Button keeps the finger to itself:
/// holding the quoted part of a reply went to that message instead of opening the menu.)
struct Press<L: View>: View {
    private let go: () -> Void, label: L
    init(_ go: @escaping () -> Void, @ViewBuilder label: () -> L) { self.go = go; self.label = label() }
    var body: some View { label.contentShape(.rect).onTapGesture(perform: go).accessibilityElement(children: .combine).accessibilityAddTraits(.isButton).accessibilityAction { go() } }
}

struct QuoteView: View {
    let q: Quote, size: CGFloat, act: RowActions
    var body: some View {
        Press { if q.i >= 0 { act.jump(q.i) } } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrowshape.turn.up.left.fill").font(.system(size: size * 0.75))
                if !q.f.isEmpty { Thumb(name: q.f, side: size * 1.6) }
                Line(runs: q.t, size: size, lead: q.s.isEmpty ? nil : Text(q.s).fontWeight(.semibold).foregroundStyle(Theme.text)).lineLimit(1)
            }.foregroundStyle(Theme.dim).contentShape(.rect)
        }.buttonStyle(.plain).disabled(q.i < 0).accessibilityHint("Goes to the message")
    }
}
struct Thumb: View {
    let name: String, side: CGFloat
    @Environment(\.displayScale) private var scale
    @State private var i: UIImage? = nil
    var body: some View { ZStack { Theme.card; if let i = i ?? Media.shared.ready(name, 320) { Image(uiImage: i).resizable().scaledToFill() } }.frame(width: side, height: side).clipShape(.rect(cornerRadius: side * 0.2)).task { i = await Media.shared.image(name, 320) } }
}

/// The words (or messages) a comment is about, above it.
struct AboutWords: View {
    let t: String
    var body: some View { Text(t).font(.footnote).foregroundStyle(Theme.dim).lineLimit(2).padding(.leading, 8).overlay(alignment: .leading) { Capsule().fill(Color(red: 0.88, green: 0.65, blue: 0)).frame(width: 2) } }
}

/// Notes and comments: never sent.
struct Notes: View {
    let l: [SideNote], size: CGFloat
    var body: some View {
        ForEach(Array(l.enumerated()), id: \.offset) { _, n in
            VStack(alignment: .leading, spacing: 2) { Text(n.by == "Note" ? "Note" : n.by + " · not sent").font(.caption.weight(.semibold)).opacity(0.72); if let a = n.ab, !a.isEmpty { AboutWords(t: a) }; Text(n.t).font(.system(size: size * 0.86)) }
                .foregroundStyle(Theme.text).multilineTextAlignment(.leading).padding(.horizontal, 11).padding(.vertical, 7).background(Theme.note, in: .rect(cornerRadius: 11)).padding(.top, 4)
        }
    }
}

struct Intro: View {
    let row: Row
    var body: some View {
        VStack(spacing: 8) {
            AvatarView(a: row.a ?? Avatar(), size: 84, large: true); Text(row.n ?? "").font(.title2.bold()); Text(row.t ?? "").font(.subheadline).foregroundStyle(Theme.dim)
            if let p = row.ps, !p.isEmpty { HStack(spacing: 12) { ForEach(p, id: \.self) { x in HStack(spacing: 5) { Circle().fill(Color(hex: x.p.c)).frame(width: 7, height: 7); Text("\(x.p.n) \(x.n)") } } }.font(.caption).foregroundStyle(Theme.dim) }
        }.multilineTextAlignment(.center).padding(.top, 36).padding(.bottom, 18).frame(maxWidth: .infinity)
    }
}

struct CallView: View {
    let row: Row, style: RowStyle, act: RowActions
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                Image(systemName: row.miss == 1 ? "phone.down.fill" : row.vid == 1 ? "video.fill" : "phone.fill").foregroundStyle(row.miss == 1 ? Theme.red : Color(hex: "#2e9e4f"))
                Text(row.t ?? "").fontWeight(.semibold).foregroundStyle(row.miss == 1 ? Theme.red : Theme.text); Spacer(); Text(row.tm ?? "").font(.footnote).foregroundStyle(Theme.dim)
            }.font(.subheadline)
            if let s = row.sum, !s.isEmpty { Text(s).font(.system(size: style.size * 0.9)) }
            ForEach(Array((row.at ?? []).enumerated()), id: \.offset) { _, a in AttView(a: a, row: row, style: style, act: act) }
            Notes(l: row.cm ?? [], size: style.size)
        }.padding(.horizontal, 14).padding(.vertical, 11).background(Theme.card, in: .rect(cornerRadius: 16)).frame(maxWidth: 460).padding(.vertical, 12).frame(maxWidth: .infinity)
    }
}

/* ------------------------------------------------------------ attachments */
struct AttView: View {
    let a: Att, row: Row, style: RowStyle, act: RowActions
    @Environment(\.openURL) private var open
    var body: some View {
        switch a.k {
        case "image": PhotoView(a: a, video: false, most: most).onTapGesture { act.photo(a, row) }.accessibilityAddTraits(.isButton)
        case "video": VStack(alignment: .leading, spacing: 4) { PhotoView(a: a, video: true, most: most).onTapGesture { act.photo(a, row) }.accessibilityAddTraits(.isButton); if let t = a.tr { Spoken(t: t, size: style.size, found: a.mk ?? []) } }
        case "sticker": Sticker(a: a)
        case "audio": VStack(alignment: .leading, spacing: 4) { VoiceView(a: a); if let t = a.tr { Spoken(t: t, size: style.size, found: a.mk ?? []) } }
        case "link": Press { if let u = a.url.flatMap({ URL(string: $0) }) { open(u) } } label: { chip("link", a.d, "") }.buttonStyle(.plain)
        case "lottie": Moved(a: a)
        case "file": FileView(a: a, chip: chip("doc", a.d, (a.f as NSString).pathExtension.uppercased()))
        default: if let t = a.tr { Spoken(t: t, size: style.size, found: a.mk ?? []) } else { chip("doc", a.d, "Not saved").opacity(0.7) }
        }
    }
    private var most: CGSize { let w = min(300, style.width * 0.72); return CGSize(width: w, height: w * 1.25) }
    private func chip(_ icon: String, _ t: String, _ s: String) -> some View {
        HStack(spacing: 10) { Image(systemName: icon).font(.title3).foregroundStyle(Theme.accent); VStack(alignment: .leading, spacing: 1) { Text(t).font(.subheadline).lineLimit(3); if !s.isEmpty { Text(s).font(.caption).foregroundStyle(Theme.dim) } } }
            .multilineTextAlignment(.leading).padding(.horizontal, 13).padding(.vertical, 10).background(Theme.card, in: .rect(cornerRadius: 14))
    }
}

struct PicGrid: View {
    let l: [Att], width: CGFloat, open: (Att) -> Void
    private var across: Int { l.count < 5 ? 2 : 3 }
    private var side: CGFloat { ((width - CGFloat(across - 1) * 3) / CGFloat(across)).rounded(.down) }
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(stride(from: 0, to: l.count, by: across)), id: \.self) { k in
                HStack(spacing: 3) { ForEach(k..<min(k + across, l.count), id: \.self) { i in GridPicture(a: l[i], side: side).onTapGesture { open(l[i]) } } }
            }
        }.clipShape(.rect(cornerRadius: 16, style: .continuous))
    }
}
struct GridPicture: View {
    let a: Att, side: CGFloat
    @Environment(\.displayScale) private var scale
    @State private var i: UIImage? = nil
    @State private var held = false
    private var video: Bool { a.k == "video" }
    private var most: CGFloat { video ? 1 : (side * scale * 1.5).rounded() }      // (filled, so the longer side is bigger)
    var body: some View {
        ZStack {
            Theme.card
            if let i = i ?? Media.shared.ready(a.f, most) { Image(uiImage: i).resizable().scaledToFill() }
            if video { Image(systemName: "play.fill").font(.footnote).foregroundStyle(.white).padding(9).background(.black.opacity(0.45), in: .circle) } else if held { Image(systemName: "arrow.down.circle").font(.title2).foregroundStyle(Theme.dim).onChange(of: Store.shared.got) { _, f in if f == a.f { Task { await load() } } } }
        }.frame(width: side, height: side).clipped().contentShape(.rect).accessibilityElement(children: .ignore).accessibilityLabel(a.ds ?? a.d).accessibilityAddTraits(.isButton)
        .onChange(of: Store.shared.link) { _, s in if s == .ok, i == nil { Task { await load() } } }
        .task { await load() }
    }
    private func load() async { i = video ? await Media.shared.still(a.f) : await Media.shared.image(a.f, most); if i == nil, !video { held = await Media.shared.held(a.f) } else { held = false } }
}

struct FileView<C: View>: View {
    let a: Att, chip: C
    @State private var url: URL? = nil
    @State private var busy = false
    var body: some View {
        Press { guard !busy else { return }; busy = true; Task { do { url = try await Media.shared.named(a.f) } catch { Store.shared.say(error.localizedDescription) }; busy = false } } label: { chip.overlay(alignment: .trailing) { if busy { ProgressView().padding(.trailing, 10) } } }
            .buttonStyle(.plain).quickLookPreview($url)
    }
}

struct PhotoView: View {
    let a: Att, video: Bool, most: CGSize
    @Environment(\.displayScale) private var scale
    @State private var image: UIImage? = nil
    @State private var gone = false
    /// Not here, and it doesn't come by itself on mobile data: a tap fetches it.
    @State private var held = false
    @State private var asked = false
    @State private var play = false
    @State private var tries = 0
    private var gif: Bool { !video && a.f.lowercased().hasSuffix(".gif") }
    private var side: CGFloat { min(1200, max(most.width, most.height) * scale) }
    private var ready: UIImage? { image ?? Media.shared.ready(a.f, video ? 1 : side) }
    private var box: CGSize {
        guard let s = Shapes.shared[a.f] ?? ready?.size else { return CGSize(width: most.width, height: most.width * 0.75) }
        let k = min(most.width / s.width, most.height / s.height, max(1, 120 / s.width)); return CGSize(width: max(70, s.width * k), height: max(50, s.height * k))
    }
    private var weight: String { Keeper.size(a.f).map { " · " + $0.formatted(.byteCount(style: .file)) } ?? "" }
    var body: some View {
        ZStack {
            Theme.card
            if gif, play { Moving(name: a.f) } else if let i = ready { Image(uiImage: i).resizable().scaledToFill() } else if held, !video { Press { asked = true; tries += 1 } label: { hint("arrow.down.circle", "Tap to load" + weight) }.buttonStyle(.plain).accessibilityIdentifier("load") } else if gone, !video || Store.shared.link != .ok { Press { tries += 1 } label: { hint("arrow.clockwise", Store.shared.link == .ok ? "Not available yet" : "Needs a connection") }.buttonStyle(.plain) } else if !gone { ProgressView() }
            if video, !(gone && Store.shared.link != .ok && !held) { VStack(spacing: 8) { Image(systemName: "play.fill").font(.title2).foregroundStyle(.white).padding(16).background(.black.opacity(0.45), in: .circle); if held { Text("Video" + weight).font(.footnote).foregroundStyle(Theme.dim) } } }
        }
        .frame(width: box.width, height: box.height).clipShape(.rect(cornerRadius: 16, style: .continuous)).contentShape(.rect)
        .accessibilityLabel(a.ds ?? a.d)
        .onChange(of: Store.shared.link) { _, l in if l == .ok, gone { tries += 1 } }
        .background { if held || gone { Color.clear.onChange(of: Store.shared.got) { _, f in if f == a.f { tries += 1 } }.onChange(of: Wire.shared.state.free) { _, f in if f { tries += 1 } } } }
        .task(id: tries) { await load() }
    }
    private func hint(_ i: String, _ t: String) -> some View { VStack(spacing: 6) { Image(systemName: i).font(.title2); Text(t).font(.footnote).multilineTextAlignment(.center) }.foregroundStyle(Theme.dim).padding(10).frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(.rect) }
    private func load() async {
        gone = false; held = false
        if gif {
            let may = await Media.may(a.f); if asked || may || Media.shared.kept(a.f) != nil { if (try? await Media.shared.file(a.f)) != nil { play = true; if let i = await Media.shared.image(a.f, side) { Shapes.shared.set(a.f, i.size) }; return } } else { held = true; return }
            if !Task.isCancelled { gone = true }; return
        }
        let i = video ? await Media.shared.still(a.f) : await Media.shared.image(a.f, side, asked: asked)
        if let i { Shapes.shared.set(a.f, i.size); image = i } else if !Task.isCancelled { let h = asked ? false : await Media.shared.held(a.f); held = h; gone = !h || video }
    }
}
struct Moving: View { let name: String; @State private var url: URL?; var body: some View { ZStack { if let url { MovingImage(url: url) } else { ProgressView() } }.task { url = try? await Media.shared.file(name) } } }
/// Discord's animated stickers: drawings that move, rather than pictures.
struct Moved: View {
    let a: Att
    @State private var url: URL?
    @State private var bad = false
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        Group { if bad { Text(a.d).font(.subheadline).foregroundStyle(Theme.dim) } else if let url { LottieView(animation: .filepath(url.path)).playbackMode(still || Testing.still ? .paused(at: .progress(0.3)) : .playing(.fromProgress(0, toProgress: 1, loopMode: .loop))).resizable().scaledToFit() } else { Color.clear } }
            .frame(width: 150, height: 150).accessibilityLabel(a.d).task { url = try? await Media.shared.file(a.f); bad = url == nil }
    }
}
struct Sticker: View {
    let a: Att; @State private var i: UIImage? = nil
    var body: some View { Group { if a.f.lowercased().hasSuffix(".gif") { Moving(name: a.f) } else if let i = i ?? Media.shared.ready(a.f, 480) { Image(uiImage: i).resizable().scaledToFit() } else { Color.clear } }.frame(width: 150, height: 150).accessibilityLabel(a.d).task { i = await Media.shared.image(a.f, 480) } }
}

/// What's said in a recording: a few lines, and the rest when it's tapped.
struct Spoken: View {
    let t: String, size: CGFloat
    var found: [String] = []
    @State private var opened: Bool? = nil
    private var open: Bool { opened ?? !found.isEmpty }
    private var long: Bool { t.count > 260 }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(tones).font(.system(size: size * 0.92)).lineSpacing(2).lineLimit(long && !open ? 4 : nil).fixedSize(horizontal: false, vertical: true)
            if long { Button(open ? "Show less" : "Show all") { let o = !open; withAnimation { opened = o } }.font(.footnote.weight(.semibold)) }
        }.padding(.horizontal, 4).padding(.vertical, 3).frame(maxWidth: 440, alignment: .leading)
    }
    /// [laughs] and {um} are quieter than the words.
    private var tones: AttributedString {
        var out = AttributedString(), rest = Substring(t)
        if !Prefs.shared.tones { rest = Substring(t.replacing(/\s?(\[[^\]\n]{1,300}\]|\{[^}\n]{1,60}\})/, with: "").trimmingCharacters(in: .whitespaces)) }
        while let m = rest.firstMatch(of: /\[[^\]\n]{1,300}\]|\{[^}\n]{1,60}\}/) {
            out += AttributedString(String(rest[rest.startIndex..<m.range.lowerBound])); var x = AttributedString(String(m.output.dropFirst().dropLast())); x.foregroundColor = Theme.dim; x.font = .system(size: size * 0.88).italic(); out += x; rest = rest[m.range.upperBound...]
        }
        out += AttributedString(String(rest))
        for w in found { var from = out.startIndex; while from < out.endIndex, let m = out[from...].range(of: w) { out[m].backgroundColor = Color(hex: "#ffe066"); out[m].foregroundColor = .black; from = m.upperBound } }
        return out
    }
}

struct VoiceView: View {
    let a: Att
    @State private var bars: [Float] = []
    private let v = Voice.shared
    private var on: Bool { v.file == a.f }
    private var part: Double { on && v.length > 0 ? v.at / v.length : 0 }
    var body: some View {
        HStack(spacing: 8) {
            Press { Buzz.tap(); v.toggle(a.f) } label: { ZStack { Circle().fill(Theme.accent); if on && v.busy { ProgressView().tint(.white) } else { Image(systemName: on && v.playing ? "pause.fill" : "play.fill").font(.system(size: 15, weight: .bold)).foregroundStyle(Color(light: "#ffffff", dark: "#111114")).contentTransition(.symbolEffect(.replace)) } }.frame(width: 36, height: 36) }
                .buttonStyle(.plain).accessibilityLabel(on && v.playing ? "Pause" : "Play the recording")
            GeometryReader { g in
                HStack(alignment: .center, spacing: 2) { ForEach(0..<34, id: \.self) { i in Capsule().fill(Double(i) / 34 < part ? Theme.accent : Theme.dim.opacity(0.4)).frame(height: max(3, 26 * CGFloat(i < bars.count ? bars[i] : 0.12))) } }
                    .frame(height: g.size.height).contentShape(.rect).gesture(SpatialTapGesture().onEnded { v.seek(a.f, $0.location.x / g.size.width) })      // (a drag here would stop the page from scrolling)
            }.frame(height: 32).accessibilityElement().accessibilityLabel("Position").accessibilityValue("\(Int(part * 100)) percent").accessibilityAdjustableAction { v.seek(a.f, max(0, min(1, part + ($0 == .increment ? 0.1 : -0.1)))) }
            Text(time).font(.caption).monospacedDigit().foregroundStyle(Theme.dim).frame(minWidth: 30, alignment: .trailing)
            if on { Button { Buzz.tick(); v.nextRate() } label: { Text("\(v.rate.formatted())×").font(.caption.weight(.semibold)).padding(.horizontal, 7).padding(.vertical, 5).background(Theme.them, in: .capsule) }.buttonStyle(.plain).foregroundStyle(Theme.accent).accessibilityLabel("Speed") }
        }.padding(.leading, 5).padding(.trailing, 12).padding(.vertical, 5).frame(width: 285).background(Theme.card, in: .capsule)
        .task(id: on && v.length > 0) { if bars.isEmpty, short { bars = await Waves.shared.of(a.f) } }
    }
    /// A call's recording can be an hour long: it's fetched when it's played, not to draw it.
    private var short: Bool { (a.len ?? "").split(separator: ":").compactMap { Int($0) }.reduce(0) { $0 * 60 + $1 } < 600 }
    private var time: String { let s = on && v.length > 0 ? max(0, v.length - v.at) : -1; return s < 0 ? a.len ?? "" : String(format: "%d:%02d", Int(s) / 60, Int(s) % 60) }
}
