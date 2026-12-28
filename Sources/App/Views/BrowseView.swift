import SwiftUI

/// What there is to look through over every conversation.
enum Browsing: String, Identifiable {
    case pics, past, said
    var id: String { rawValue }
    @MainActor @ViewBuilder var view: some View {
        switch self {
        case .pics: GalleryView(file: "", jump: { _ in }, open: { p in if let c = p.c { Store.shared.open(c, at: p.i) } })
        case .past: PastView()
        case .said: SaidView()
        }
    }
}

struct BrowseRows: View {
    let go: (Browsing) -> Void
    @State private var b: Browse? = nil
    var body: some View {
        Group {
            row("Photos and videos", "photo.on.rectangle.angled", b?.pics, .pics)
            row("On this day", "calendar", b?.past, .past)
            row("Comments", "text.bubble", b?.said, .said)
        }.task { await Core.shared.all(); b = await Core.shared.ask("browse") }
    }
    private func row(_ t: String, _ icon: String, _ n: Int?, _ to: Browsing) -> some View {
        Button { go(to) } label: {
            HStack(spacing: 14) { Image(systemName: icon).font(.system(size: 18)).foregroundStyle(Theme.accent).frame(width: 30); Text(t).foregroundStyle(Theme.text); Spacer(); if let n { Text("\(n)").monospacedDigit().foregroundStyle(Theme.dim) }; Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.dim.opacity(0.6)) }.padding(.vertical, 7).contentShape(.rect)
        }.buttonStyle(RowPress()).disabled(n == 0).listRowInsets(EdgeInsets(top: 4, leading: 14, bottom: 4, trailing: 14)).alignmentGuide(.listRowSeparatorLeading) { _ in 44 }.accessibilityIdentifier("browse-" + to.rawValue)
    }
}

/// This day in earlier years, as you'd look back in Photos.
struct PastView: View {
    @State private var l: [Past]? = nil
    @State private var view: ThreadModel.Viewing? = nil
    var body: some View {
        List {
            ForEach(l ?? [], id: \.y) { y in
                Section {
                    if !y.p.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 6) { ForEach(Array(y.p.enumerated()), id: \.offset) { k, p in Color.clear.frame(width: 132, height: 132).overlay { Tile(p: p) }.clipShape(.rect(cornerRadius: 14)).contentShape(.rect).onTapGesture { view = .init(pics: y.p, at: k) }.accessibilityLabel("Photo from \(p.who)").accessibilityAddTraits(.isButton) } }.padding(.horizontal, 16) }
                            .listRowInsets(EdgeInsets(top: 10, leading: 0, bottom: 10, trailing: 0))
                    }
                    ForEach(y.l, id: \.self) { h in Found1(h: h) }
                } header: { VStack(alignment: .leading, spacing: 1) { Text(y.y).font(.headline).foregroundStyle(Theme.text); Text(y.d).font(.subheadline).foregroundStyle(Theme.dim) }.textCase(nil).padding(.vertical, 4) }
            }
        }
        .overlay { if let l, l.isEmpty { ContentUnavailableView("Nothing on this day", systemImage: "calendar") } else if l == nil { ProgressView() } }
        .navigationTitle("On this day").navigationBarTitleDisplayMode(.inline)
        .task { await Core.shared.all(); l = await Core.shared.ask("past") ?? [] }
        .fullScreenCover(item: $view) { v in ViewerView(pics: v.pics, at: v.at) { p in view = nil; if let c = p.c { Store.shared.open(c, at: p.i) } } }
    }
}

/// Every comment on a message, yours and Claude's.
struct SaidView: View {
    @State private var l: [Hit]? = nil
    @State private var q = ""
    private var shown: [Hit] { q.blank ? l ?? [] : (l ?? []).filter { ($0.b + " " + $0.z + " " + $0.n).localizedStandardContains(q) } }
    var body: some View {
        List {
            ForEach(Array(shown.enumerated()), id: \.offset) { _, h in
                Button { Store.shared.open(h.f, at: h.i) } label: {
                    HStack(alignment: .top, spacing: 12) {
                        AvatarView(a: h.a, size: 40)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack { Text(h.n).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text); Spacer(); Text(h.t).font(.caption).foregroundStyle(Theme.dim) }
                            Text(h.z).font(.footnote).foregroundStyle(Theme.dim).lineLimit(1)
                            Text("\(Text(h.who + ": ").fontWeight(.semibold))\(h.b)").font(.subheadline).foregroundStyle(Theme.text).lineLimit(5)
                        }.multilineTextAlignment(.leading)
                    }.padding(.vertical, 4).contentShape(.rect)
                }.buttonStyle(.plain)
            }
        }
        .overlay { if let l, l.isEmpty { ContentUnavailableView("No comments yet", systemImage: "text.bubble", description: Text("Hold a message to comment on it. Comments are never sent.")) } else if !q.blank, shown.isEmpty { ContentUnavailableView.search(text: q) } }
        .searchable(text: $q, prompt: "Search the comments")
        .navigationTitle("Comments").navigationBarTitleDisplayMode(.inline).task { await Core.shared.all(); l = await Core.shared.ask("comments") ?? [] }
    }
}

/// A message somewhere: who with, a few of its words, and a tap goes there.
struct Found1: View {
    let h: Hit
    var body: some View {
        Button { Store.shared.open(h.f, at: h.i) } label: {
            HStack(alignment: .top, spacing: 12) { AvatarView(a: h.a, size: 40); VStack(alignment: .leading, spacing: 2) { HStack { Text(h.n).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text); Spacer(); Text(h.t).font(.caption).foregroundStyle(Theme.dim) }; HitText(h: h) }.multilineTextAlignment(.leading) }.padding(.vertical, 4).contentShape(.rect)
        }.buttonStyle(.plain)
    }
}
