import SwiftUI
import LinkPresentation

/// What a link's page says about itself: its title and picture, read once and kept on this phone. As on the PC, links that could sign
/// someone in, confirm or use something up just by being visited are never opened by themselves (core.js decides: LinkRef.c).
@MainActor final class Links {
    static let shared = Links()
    struct Page: Codable { var t = "", pic = false, at = Date().timeIntervalSince1970, bad = false }
    struct Look { var title: String, picture: UIImage? }
    private var had: [String: Look] = [:], going: [String: Task<Look?, Never>] = [:], busy = 0, line: [CheckedContinuation<Void, Never>] = []
    func ready(_ u: String) -> Look? { had[u] }

    /// How many cards on screen are waiting for each.
    private var want: [String: Int] = [:]

    /// What's known already. nil: the page has to be read; empty: it couldn't be, lately.
    func kept(_ u: String) async -> Look? {
        if let l = had[u] { return l }
        let page = await Media.shared.beside("links/" + u, "page.json"), pic = await Media.shared.beside("links/" + u, "page.jpg")
        guard let d = try? Data(contentsOf: page), let p = try? JSONDecoder().decode(Page.self, from: d) else { return nil }
        if p.bad { return Date().timeIntervalSince1970 - p.at < 86400 ? Look(title: "", picture: nil) : nil }
        let i = p.pic ? await Self.small(pic) : nil, l = Look(title: p.t, picture: i); if had.count > 300 { had = [:] }; had[u] = l; return l
    }
    /// Reads the page, unless its card has gone off the screen before its turn.
    func look(_ u: String) async -> Look? {
        want[u, default: 0] += 1
        return await withTaskCancellationHandler {
            let t = going[u] ?? Task { await self.get(u) }; going[u] = t; let l = await t.value; going[u] = nil; want[u] = nil
            if let l { had[u] = l }
            return l
        } onCancel: { Task { @MainActor in if let n = self.want[u] { self.want[u] = n - 1 } } }
    }
    private func get(_ u: String) async -> Look? {
        guard let url = URL(string: u), Wire.now.free || Prefs.shared.mobile == "all" && !Wire.now.saving else { return nil }      // (a whole web page is a lot for mobile data)
        let page = await Media.shared.beside("links/" + u, "page.json"), pic = await Media.shared.beside("links/" + u, "page.jpg")
        // two at a time: each one opens the page
        if busy >= 2 { await withCheckedContinuation { line.append($0) } } else { busy += 1 }
        defer { if line.isEmpty { busy -= 1 } else { line.removeFirst().resume() } }
        guard want[u, default: 0] > 0 else { return nil }
        let from = LPMetadataProvider(); from.timeout = 15
        do {
            let m = try await from.startFetchingMetadata(for: url), t = Self.title(m.title ?? "")
            var i = await Self.image(m.imageProvider); if i == nil { i = await Self.image(m.iconProvider) }
            if let i, let d = i.jpegData(compressionQuality: 0.85) { try? d.write(to: pic) }
            if t.isEmpty && i == nil { throw NetError.out }
            try? JSONEncoder().encode(Page(t: t, pic: i != nil)).write(to: page); return Look(title: t, picture: i)
        } catch {
            if Store.shared.link == .ok { try? JSONEncoder().encode(Page(bad: true)).write(to: page) }
            return nil
        }
    }
    /// A title that's only a site's name, or a wall, says nothing about the link.
    private static func title(_ t: String) -> String {
        let t = t.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        return t.range(of: "^(instagram|reddit( - .*)?|x|twitter|facebook|threads|tiktok( - make your day)?|snapchat|bluesky|pinterest|youtube|error|blocked|access denied|(403 )?forbidden|(404 |page )?not found|just a moment.*|attention required.*|log ?in|sign ?(in|up)|log in(to| or sign up).*|robot check|are you a robot.*|security check)$", options: [.regularExpression, .caseInsensitive]) == nil ? t : ""
    }
    private static func image(_ p: NSItemProvider?) async -> UIImage? {
        guard let p, p.canLoadObject(ofClass: UIImage.self) else { return nil }
        let i: UIImage? = await withCheckedContinuation { c in _ = p.loadObject(ofClass: UIImage.self) { i, _ in c.resume(returning: i as? UIImage) } }
        guard let i, i.size.width > 8, i.size.height > 8 else { return nil }
        let k = min(1, 360 / min(i.size.width, i.size.height)); return await i.byPreparingThumbnail(ofSize: CGSize(width: i.size.width * k, height: i.size.height * k)) ?? i
    }
    nonisolated private static func small(_ u: URL) async -> UIImage? { await UIImage(contentsOfFile: u.path)?.byPreparingForDisplay() }
}

/// A link's card. Always the same height, so nothing moves when its title and picture come.
struct LinkCard: View {
    let l: LinkRef, size: CGFloat
    @State private var look: Links.Look? = nil
    @Environment(\.openURL) private var open
    private var side: CGFloat { (size * 3.9).rounded() }
    private func card(_ i: UIImage?, _ t: String) -> some View {
        HStack(spacing: 0) {
            ZStack { Theme.accent.opacity(0.13); if let i { Image(uiImage: i).resizable().scaledToFill() } else { Image(systemName: "link").font(.system(size: size * 1.2, weight: .medium)).foregroundStyle(Theme.accent) } }.frame(width: side, height: side).clipped()
            words(t).multilineTextAlignment(.leading).padding(.horizontal, size * 0.65)
            Spacer(minLength: 0)
        }.frame(maxWidth: 420).frame(height: side).background(Theme.card).clipShape(.rect(cornerRadius: size * 0.85, style: .continuous)).contentShape(.rect)
    }
    private func words(_ t: String) -> some View {
        let top: String = t.isEmpty ? l.h : t, under: String = t.isEmpty ? (l.p.isEmpty ? "Link" : l.p) : l.h
        return VStack(alignment: .leading, spacing: 2) {
            Text(top).font(.system(size: size * 0.86, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(t.isEmpty ? 1 : 2)
            Text(under).font(.system(size: size * 0.74)).foregroundStyle(Theme.dim).lineLimit(1).truncationMode(.middle)
        }
    }
    var body: some View {
        let x: Links.Look? = look ?? Links.shared.ready(l.u), t: String = x?.title ?? ""
        Button { if let u = URL(string: l.u) { open(u) } } label: { card(x?.picture, t) }.buttonStyle(.plain).accessibilityLabel("Link: \(t.isEmpty ? l.h + " " + l.p : t + ", " + l.h)").accessibilityIdentifier("link")
        .task(id: l.u + (Wire.shared.state.free ? "" : " ")) {
            guard l.c == 0, look == nil else { return }
            if let x = await Links.shared.kept(l.u) { look = x; return }
            try? await Task.sleep(for: .milliseconds(450)); if !Task.isCancelled { look = await Links.shared.look(l.u) }      // (not for one that's only scrolled past)
        }
    }
}
