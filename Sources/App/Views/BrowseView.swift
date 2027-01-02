import SwiftUI
import Charts

/// What there is to look through over every conversation.
enum Browsing: String, Identifiable {
    case drafts, pics, past, stars, said, everyone
    var id: String { rawValue }
    @MainActor @ViewBuilder var view: some View {
        switch self {
        case .pics: GalleryView(file: "", jump: { _ in }, open: { p in if let c = p.c { Store.shared.open(c, at: p.i) } })
        case .past: PastView()
        case .drafts: SaidView(what: .drafts)
        case .stars: SaidView(what: .stars)
        case .said: SaidView()
        case .everyone: EveryoneView()
        }
    }
}

struct BrowseRows: View {
    let go: (Browsing) -> Void
    @State private var b: Browse? = nil
    var body: some View {
        Group {
            row("Photos and videos", "photo.on.rectangle.angled", b?.pics, .pics).task { await Core.shared.all(); b = await Core.shared.ask("browse") }      // (on one row: on all of them it would run once for each)
            if (b?.drafts ?? 0) > 0 { row("Drafts", "square.and.pencil", b?.drafts, .drafts) }
            row("On this day", "calendar", b?.past, .past)
            row("Starred", "star", b?.stars, .stars)
            row("Comments", "text.bubble", b?.said, .said)
            row("Activity with everyone", "chart.bar.xaxis", nil, .everyone)
        }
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

/// Every comment on a message, yours and Claude's. Or every starred message, or everyone there's a draft for.
struct SaidView: View {
    enum What { case comments, drafts, stars }
    var what = What.comments
    private var drafts: Bool { what == .drafts }
    private var ask: String { what == .drafts ? "draftList" : what == .stars ? "stars" : "comments" }
    private var title: String { what == .drafts ? "Drafts" : what == .stars ? "Starred" : "Comments" }
    @State private var l: [Hit]? = nil
    @State private var q = ""
    private var shown: [Hit] { q.blank ? l ?? [] : (l ?? []).filter { ($0.b + " " + $0.z + " " + $0.n).localizedStandardContains(q) } }
    var body: some View {
        List {
            ForEach(Array(shown.enumerated()), id: \.offset) { _, h in
                Button { Store.shared.open(h.f, at: h.i < 0 ? nil : h.i) } label: {
                    HStack(alignment: .top, spacing: 12) {
                        AvatarView(a: h.a, size: 40)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack { Text(h.n).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text); Spacer(); Text(h.t).font(.caption).foregroundStyle(Theme.dim) }
                            if !h.z.isEmpty { Text(h.z).font(.footnote).foregroundStyle(Theme.dim).lineLimit(1) }
                            Text("\(Text(h.who.isEmpty ? "" : h.who + ": ").fontWeight(.semibold))\(h.b)").font(.subheadline).foregroundStyle(Theme.text).lineLimit(5)
                        }.multilineTextAlignment(.leading)
                    }.padding(.vertical, 4).contentShape(.rect)
                }.buttonStyle(.plain)
            }
        }
        .overlay { if let l, l.isEmpty { if drafts { ContentUnavailableView("No drafts", systemImage: "square.and.pencil") } else if what == .stars { ContentUnavailableView("Nothing starred yet", systemImage: "star", description: Text("Hold a message and choose Star to find it again here. Only you see stars.")) } else { ContentUnavailableView("No comments yet", systemImage: "text.bubble", description: Text("Hold a message to comment on it. Comments are never sent.")) } } else if !q.blank, shown.isEmpty { ContentUnavailableView.search(text: q) } }
        .searchable(text: $q, prompt: drafts ? "Search the drafts" : what == .stars ? "Search what’s starred" : "Search the comments")
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline).task { await Core.shared.all(); l = await Core.shared.ask(ask) ?? [] }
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

/// Who you've talked with most, and how much there was.
struct EveryoneView: View {
    @State private var days = 365
    @State private var by = "most"
    @State private var e: Everyone? = nil
    private struct Bar: Identifiable { var d: Date, who: String, n: Int; var id: String { who + d.description } }
    private let mine = Theme.solid, theirs = Color(light: "#0f9488", dark: "#2fb8aa")
    private var unit: Calendar.Component { days == 30 ? .day : .month }
    private var bars: [Bar] { (e?.months ?? []).flatMap { m -> [Bar] in let p = m.m.split(separator: "-").compactMap { Int($0) }; guard p.count > 1, let d = Calendar.current.date(from: DateComponents(year: p[0], month: p[1], day: p.count > 2 ? p[2] : 1)) else { return [] }; return [Bar(d: d, who: "You", n: m.me), Bar(d: d, who: "Them", n: m.them)] } }
    var body: some View {
        List {
            Section { Picker("Over", selection: $days) { Text("30 days").tag(30); Text("A year").tag(365); Text("Ever").tag(0) }.pickerStyle(.segmented).listRowInsets(EdgeInsets()).listRowBackground(Color.clear) }
            if let e {
                Section { HStack { big(e.me, "You", mine); Divider(); big(e.them, "Them", theirs) }.padding(.vertical, 6); ForEach(e.facts, id: \.self) { LabeledContent($0.k, value: $0.v) } }
                if !bars.isEmpty { Section(days == 30 ? "Messages each day" : "Messages each month") { chart } }
                if !e.people.isEmpty {
                    let l = by == "quiet" ? e.quiet ?? [] : by == "slow" ? e.slow ?? [] : e.people, most = l.map { $0.me + $0.them }.max() ?? 1
                    Section {
                        Picker("Show", selection: $by) { Text("Most").tag("most"); if days > 0 { Text("Quieter lately").tag("quiet") }; Text("Slowest replies").tag("slow") }.pickerStyle(.segmented).listRowSeparator(.hidden)
                        ForEach(l, id: \.f) { p in person(p, most) }
                        if l.isEmpty { Text(by == "quiet" ? "Nobody’s much quieter than before." : "Not enough replies to say.").foregroundStyle(Theme.dim) }
                    } header: { Text(by == "quiet" ? "Quieter than before" : by == "slow" ? "Who waits longest for your reply" : "Who you’ve talked with most") }
                }
            }
        }.contentMargins(.top, 6, for: .scrollContent).overlay { if e == nil { ProgressView().accessibilityLabel("Counting") } }.navigationTitle("Activity with everyone").navigationBarTitleDisplayMode(.inline)
        .task(id: days) { if days == 0, by == "quiet" { by = "most" }; await Core.shared.all(); if let x: Everyone = await Core.shared.ask("everyone", .num(Double(days))) { withAnimation(e == nil ? nil : .snappy) { e = x } } }
    }
    private var chart: some View {
        Chart(bars) { b in BarMark(x: .value("When", b.d, unit: unit), y: .value("Messages", b.n)).foregroundStyle(by: .value("Who", b.who)) }
            .chartForegroundStyleScale(domain: ["You", "Them"], range: [mine, theirs]).frame(height: 200).padding(.vertical, 8)
    }
    private func person(_ p: Talked, _ most: Int) -> some View {
        Button { Store.shared.open(p.f) } label: {
            HStack(spacing: 12) {
                AvatarView(a: p.a, size: 38)
                VStack(alignment: .leading, spacing: 5) {
                    HStack { Text(p.n).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text).lineLimit(1); Spacer(); Text((p.me + p.them).formatted()).font(.subheadline).monospacedDigit().foregroundStyle(Theme.dim) }
                    GeometryReader { g in let w = g.size.width / CGFloat(max(1, most)); HStack(spacing: 1.5) { Rectangle().fill(mine).frame(width: max(1, w * CGFloat(p.me))); Rectangle().fill(theirs).frame(width: max(1, w * CGFloat(p.them))) }.clipShape(.capsule) }.frame(height: 6)
                    if let s = p.s, !s.isEmpty { Text(s).font(.caption).foregroundStyle(Theme.dim).multilineTextAlignment(.leading) }
                }
            }.contentShape(.rect)
        }.buttonStyle(.plain).accessibilityElement(children: .ignore).accessibilityLabel("\(p.n), \(p.me) from you, \(p.them) from them. \(p.s ?? "")").accessibilityAddTraits(.isButton)
    }
    private func big(_ n: Int, _ t: String, _ c: Color) -> some View { VStack(spacing: 2) { Text(n.formatted()).font(.title.bold()).monospacedDigit().contentTransition(.numericText()); HStack(spacing: 5) { Circle().fill(c).frame(width: 8, height: 8); Text(t) }.font(.subheadline).foregroundStyle(Theme.dim) }.frame(maxWidth: .infinity) }
}
