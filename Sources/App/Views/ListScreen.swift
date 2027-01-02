import SwiftUI

struct ListScreen: View {
    @Bindable private var store = Store.shared
    @State private var q = ""
    @State private var found = Found()
    @State private var asked: [String] = []
    @State private var settings = false
    @State private var asking = false
    /// Ask Claude, from Control Center, the Action button or Siri (with the question, if there was one).
    private func fromOutside() {
        guard let q = AskClaude.wanted else { return }; AskClaude.wanted = nil
        let open = !store.path.isEmpty || details != nil || settings || browse != nil; store.path = []; details = nil; settings = false; browse = nil
        Task { if open { try? await Task.sleep(for: .milliseconds(650)) }; asking = true; if !q.blank { Asker.shared.ask(Asker.everyone, q) } }
    }
    @State private var hiddenOpen = false
    @State private var details: ConvRow? = nil
    @State private var remind: ConvRow? = nil
    /// The search field is open. With nothing in it yet, there's everything to look through.
    @State private var looking = false
    @State private var browse: Browsing? = nil
    @State private var news: News.Open? = nil
    /// Only yours or theirs, and only one kind of thing, as in the PC's search. With either, words aren't needed.
    @State private var who = ""
    @State private var kind = ""
    private var filtered: Bool { !who.isEmpty || !kind.isEmpty }
    private var searching: Bool { !q.blank || filtered }
    private var question: [String] { [q, who, kind] }

    var body: some View {
        NavigationStack(path: $store.path) {
            List { if searching || looking { SearchChips(who: $who, kind: $kind).listRowSeparator(.hidden).listRowInsets(EdgeInsets(top: 4, leading: 14, bottom: 4, trailing: 0)) }; if searching { results } else if looking { BrowseRows { Self.keysAway(); browse = $0 } } else { chats } }
                .listStyle(.plain)
                .overlay { empty }
                .navigationTitle("Messages")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) { Button { asking = true } label: { Image(systemName: "sparkles") }.accessibilityLabel("Ask Claude").accessibilityIdentifier("ask") }
                    ToolbarItem(placement: .topBarTrailing) { Button { settings = true } label: { Image(systemName: "gearshape") }.accessibilityLabel("Settings").accessibilityIdentifier("settings") }
                    ToolbarItem(placement: .topBarLeading) { status }.sharedBackgroundVisibility(.hidden)
                    DefaultToolbarItem(kind: .search, placement: .bottomBar)
                }
                .searchable(text: $q, isPresented: $looking, prompt: "People and messages")
                .onChange(of: looking) { if !looking { who = ""; kind = "" } }
                .task(id: question) { try? await Task.sleep(for: .milliseconds(140)); if Task.isCancelled || !searching { return }; await Core.shared.all(); let r: Found = await Core.shared.ask("search", .str(q), .str(who), .str(kind)) ?? Found(); if !Task.isCancelled { found = r; asked = question } }
                .refreshable { let a = await Asking.sync(); if a.state != "sent" { store.say(a.why.isEmpty ? "Couldn’t check for new messages." : a.why) }; _ = try? await store.once(0) }
                .navigationDestination(for: Place.self) { ThreadView(place: $0).id($0.id) }
        }
        .sheet(isPresented: $settings) { SettingsView() }
        .sheet(isPresented: $asking) { AskView(file: Asker.everyone) }
        .onReceive(NotificationCenter.default.publisher(for: AskClaude.asked)) { _ in fromOutside() }.onAppear { fromOutside() }
        .sheet(item: $news, onDismiss: { withAnimation(.snappy) { Prefs.shared.news = News.now } }) { n in NewsView(only: n.l).bar(n.l.isEmpty ? "What it can do" : "What’s new").presentationDetents(n.l.isEmpty ? [.large] : [.medium, .large]) }
        .onChange(of: store.path) { if !store.path.isEmpty { Self.keysAway(); details = nil; settings = false; asking = false; browse = nil } }
        .sheet(item: $remind) { r in RemindView(file: r.f, name: r.n) }
        .sheet(item: $browse) { b in NavigationStack { b.view }.presentationDragIndicator(.visible) }
        .sheet(item: $details) { r in DetailsView(file: r.f) { i in details = nil; store.open(r.f, at: i) } }
    }

    /// The keyboard goes before another page comes: otherwise that page can keep a gap where it was.
    static func keysAway() { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }

    @ViewBuilder private var chats: some View {
        if Signed.soon { SignedCard().listRowSeparator(.hidden).listRowInsets(EdgeInsets(top: 4, leading: 14, bottom: 8, trailing: 14)) }
        if News.due, !store.list.rest.isEmpty || !store.list.online.isEmpty { NewsCard { news = News.Open(l: News.fresh) }.listRowSeparator(.hidden).listRowInsets(EdgeInsets(top: 4, leading: 14, bottom: 8, trailing: 14)) }
        if let n = store.list.nudge { NudgeCard(n: n, later: (store.list.online + store.list.rest).first { $0.f == n.f }?.m ?? []) { store.open(n.f) }.listRowSeparator(.hidden).listRowInsets(EdgeInsets(top: 4, leading: 14, bottom: 8, trailing: 14)) }
        if !store.list.online.isEmpty { head("Close"); ForEach(store.list.online) { row($0) } }
        if !store.list.rest.isEmpty { if !store.list.online.isEmpty { head("Everyone else") }; ForEach(store.list.rest) { row($0) } }
        if !store.list.away.isEmpty { Section { Button { withAnimation(.snappy) { hiddenOpen.toggle() } } label: { HStack { Text("Hidden · \(store.list.away.count)"); Spacer(); Image(systemName: "chevron.right").rotationEffect(.degrees(hiddenOpen ? 90 : 0)) }.font(.subheadline.weight(.semibold)).foregroundStyle(Theme.dim) }.listRowSeparator(.hidden); if hiddenOpen { ForEach(store.list.away) { row($0) } } } }
    }
    private func head(_ t: String) -> some View { Text(t).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.dim).padding(.top, 10).listRowSeparator(.hidden).listRowInsets(EdgeInsets(top: 6, leading: 14, bottom: 4, trailing: 14)).accessibilityAddTraits(.isHeader) }
    private func row(_ r: ConvRow) -> some View {
        Button { store.path = [Place(file: r.f, at: nil)] } label: { ConvLine(r: r, failed: Outbox.shared.failed(r.f), typed: Outbox.shared[r.f].t, remind: Reminders.shared.of(r.f), timed: Timed.shared.of(r.f)) }.buttonStyle(RowPress())
            .listRowInsets(EdgeInsets(top: 0, leading: 14, bottom: 0, trailing: 14)).alignmentGuide(.listRowSeparatorLeading) { _ in 72 }
            .accessibilityIdentifier("chat-" + r.f)
            .swipeActions(edge: .leading) { if r.u == 1 { Button("Read", systemImage: "checkmark") { Task { await store.seen(r.f) } }.tint(Theme.solid) } else if Net.shared.can.contains("reads"), !r.t.isEmpty { Button("Unread", systemImage: "message.badge") { Task { _ = await store.unseen(r.f) } }.tint(Theme.solid) } }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) { hide(r); if Net.shared.can.contains("mute") { Button(r.mu == 1 ? "Unmute" : "Mute", systemImage: r.mu == 1 ? "bell" : "bell.slash") { Task { await store.set("mute", r.f, .bool(r.mu == 0)) } }.tint(Theme.solid) } }
            .contextMenu { RowMenu(r: r, remind: { remind = r }) { details = r } } preview: { PeekView(r: r) }
    }
    private func hide(_ r: ConvRow) -> some View { Button(r.h == 1 ? "Show" : "Hide", systemImage: r.h == 1 ? "eye" : "eye.slash") { Task { await store.set("hide", r.f, r.h == 1 ? .null : .str("active")) } }.tint(.gray) }

    @ViewBuilder private var results: some View {
        if !found.people.isEmpty { head("People and groups"); ForEach(found.people) { row($0) } }
        if !found.notes.isEmpty {
            head("Your notes")
            ForEach(found.notes, id: \.self) { h in Button { details = ConvRow(f: h.f) } label: { HStack(alignment: .top, spacing: 12) { AvatarView(a: h.a, size: 40); VStack(alignment: .leading, spacing: 2) { HStack { Text(h.n).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text); Spacer(); Text(h.t).font(.caption).foregroundStyle(Theme.dim) }; HitText(h: h) } }.padding(.vertical, 5).contentShape(.rect) }.buttonStyle(RowPress()).accessibilityIdentifier("note-hit").listRowInsets(EdgeInsets(top: 0, leading: 14, bottom: 0, trailing: 14)) }
        }
        if !found.hits.isEmpty { head(found.more == 1 ? "Messages · the latest 100" : "Messages · \(found.hits.count)"); ForEach(found.hits, id: \.self) { h in Button { store.path = [Place(file: h.f, at: h.i, q: filtered || q.blank ? nil : q)] } label: { HStack(alignment: .top, spacing: 12) { AvatarView(a: h.a, size: 40); VStack(alignment: .leading, spacing: 2) { HStack { Text(h.n).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text).lineLimit(1); Spacer(); Text(h.t).font(.caption).foregroundStyle(Theme.dim) }; HitText(h: h) } } }.accessibilityIdentifier("hit") } }
    }
    @ViewBuilder private var empty: some View {
        if searching { if asked == question, found.people.isEmpty, found.hits.isEmpty, found.notes.isEmpty { if filtered { ContentUnavailableView("Nothing found", systemImage: "magnifyingglass") } else { ContentUnavailableView.search(text: q) } } } else if store.list.total == 0 {
            if store.link == .offline { ContentUnavailableView { Label("Can’t reach your computer", systemImage: "wifi.slash") } description: { Text("Check that Tailscale is on, here and on the computer.") } actions: { Button("Try again") { store.hurry() }.buttonStyle(.glassProminent).tint(Theme.solid) } } else { VStack(spacing: 14) { ProgressView(); Text("Getting your conversations…").foregroundStyle(Theme.dim) } }
        }
    }
    @ViewBuilder private var status: some View {
        switch store.link {
        case .offline: Button { store.hurry() } label: { Label("Offline", systemImage: "wifi.slash").labelStyle(.titleAndIcon).font(.footnote.weight(.medium)).foregroundStyle(Theme.dim) }.accessibilityIdentifier("offline")
        case .checking, .first: if store.list.total > 0 { ProgressView().controlSize(.small) }
        case .ok: EmptyView()
        }
    }
}

/// Whose, and what kind: beside each other above what's found.
struct SearchChips: View {
    @Binding var who: String
    @Binding var kind: String
    @State private var apps: [(String, String)] = []      // 1.11: and by which app
    private static let whose = [("", "Anyone"), ("me", "From you"), ("them", "From others")]
    private static let kinds = [("", "Anything"), ("pictures", "Pictures"), ("videos", "Videos"), ("voice", "Voice messages"), ("links", "Links"), ("files", "Files"), ("calls", "Calls"), ("reacted", "With a reaction"), ("replies", "Replies"), ("comments", "With a comment"), ("starred", "Starred"), ("edited", "Edited"), ("deleted", "Deleted")]
    var body: some View {
        HStack(spacing: 8) { chip($who, Self.whose, "from"); chip($kind, Self.kinds, "kind", apps); if !who.isEmpty || !kind.isEmpty { Button("Clear") { who = ""; kind = "" }.font(.subheadline).foregroundStyle(Theme.accent).padding(.leading, 4) }; Spacer(minLength: 0) }.buttonStyle(.plain)
            .task { let l: [MenuItem] = await Core.shared.ask("apps") ?? []; apps = l.map { ($0.id, $0.t) } }
    }
    /// The apps are a menu of their own at the top: after twelve kinds they were out of sight.
    private func chip(_ v: Binding<String>, _ l: [(String, String)], _ id: String, _ apps: [(String, String)] = []) -> some View {
        let on = !v.wrappedValue.isEmpty
        return Menu { if !apps.isEmpty { Menu("By app") { Picker("", selection: v) { ForEach(apps, id: \.0) { Text($0.1).tag($0.0) } } } }; Picker("", selection: v) { ForEach(l, id: \.0) { Text($0.1).tag($0.0) } } } label: { HStack(spacing: 5) { Text((l + apps).first { $0.0 == v.wrappedValue }?.1 ?? ""); Image(systemName: "chevron.down").font(.caption2.weight(.bold)) }.font(.subheadline.weight(.medium)).foregroundStyle(on ? Color.white : Theme.text).padding(.horizontal, 13).padding(.vertical, 8).background(on ? AnyShapeStyle(Theme.solid) : AnyShapeStyle(Theme.card), in: .capsule) }.accessibilityIdentifier("chip-" + id)
    }
}

struct RowPress: ButtonStyle { func makeBody(configuration c: Configuration) -> some View { c.label.background { if c.isPressed { Theme.card.padding(.horizontal, -14) } } } }

struct RowMenu: View {
    let r: ConvRow, remind: () -> Void, details: () -> Void
    private let store = Store.shared
    var body: some View {
        if r.u == 1 { Button("Mark as read", systemImage: "checkmark") { Task { await store.seen(r.f) } } } else if Net.shared.can.contains("reads"), !r.t.isEmpty { Button("Mark as unread", systemImage: "message.badge") { Task { _ = await store.unseen(r.f) } } }
        ForEach(r.m ?? []) { i in Button(i.t, systemImage: i.id == "done" ? "checkmark.circle" : i.id == "needs" ? "arrowshape.turn.up.left" : "bell") { Task { await store.set("mark", r.f, .str(i.id)) } } }
        Button("Remind me…", systemImage: "alarm", action: remind)
        if Net.shared.can.contains("mute") { Button(r.mu == 1 ? "Unmute" : "Mute", systemImage: r.mu == 1 ? "bell" : "bell.slash") { Task { await store.set("mute", r.f, .bool(r.mu == 0)) } } }
        Button("Details and notes", systemImage: "person.text.rectangle", action: details)
        if r.h == 1 { Button("Show in the list", systemImage: "eye") { Task { await store.set("hide", r.f, .null) } } } else {
            Menu("Hide", systemImage: "eye.slash") { Button("Until there’s a new message") { Task { await store.set("hide", r.f, .str("active")) } }; Button("Until I show it again") { Task { await store.set("hide", r.f, .str("manual")) } } }
        }
    }
}

/// The latest messages, while a conversation is held in the list. Looking this way doesn't count as having read it.
struct PeekView: View {
    let r: ConvRow
    @State private var rows: [Row] = []
    private var style: RowStyle { RowStyle(look: Store.shared.look, size: min(16, Prefs.shared.size), width: 360, group: r.g == 1, links: false, quiet: true) }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) { RingAvatar(a: r.a, o: r.o, size: 32); VStack(alignment: .leading, spacing: 0) { Text(r.n).font(.headline).lineLimit(1); if let t = r.o?.tip, !t.isEmpty { Text(t).font(.caption).foregroundStyle(Theme.dim).lineLimit(1) } }; Spacer(minLength: 0) }.padding(.horizontal, 14).padding(.vertical, 10)
            Theme.line.frame(height: 1)
            Color.clear.overlay(alignment: .bottom) { VStack(spacing: 0) { ForEach(rows) { RowView(row: $0, style: style, act: RowActions()) } }.fixedSize(horizontal: false, vertical: true).padding(.bottom, 14) }.clipped()
        }.frame(width: 360, height: 470).background(Color(.systemBackground))
        .task {
            await Store.shared.ready()
            guard let o: OpenInfo = await Core.shared.ask("open", .str(r.f), .null) else { return }
            rows = await Core.shared.ask("rows", .str(r.f), .num(Double(max(0, o.count - 18))), .num(Double(o.count)), .num(-1), .null) ?? []
        }
    }
}

struct NudgeCard: View {
    let n: Nudge
    /// Putting it off, or saying it's fine as it is.
    var later: [MenuItem] = []
    let go: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            Button(action: go) { words.frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("nudge")
            VStack(spacing: 2) {
                Button(action: go) { Text(n.go).font(.subheadline.weight(.semibold)).foregroundStyle(.white).padding(.horizontal, 15).padding(.vertical, 9).background(Theme.solid, in: .capsule) }.buttonStyle(.plain)
                if !later.isEmpty { Menu { ForEach(later) { i in Button(i.t) { Task { await Store.shared.set("mark", n.f, .str(i.id)) } } } } label: { Text("Later…").font(.footnote.weight(.semibold)).foregroundStyle(Theme.dim).padding(.horizontal, 10).frame(minHeight: 30).contentShape(.rect) }.accessibilityIdentifier("nudge-later") }
            }
        }.padding(.horizontal, 15).padding(.vertical, 12).background((n.late == 1 ? Ring.color(1) : Theme.accent).opacity(0.13), in: .rect(cornerRadius: 22, style: .continuous))
    }
    private var words: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(n.title).font(.headline).foregroundStyle(Theme.text)
            if !n.text.isEmpty { Text(n.text).font(.subheadline).foregroundStyle(Theme.dim).lineLimit(3) }
            if n.more > 0 { Text("and \(n.more) more").font(.footnote).foregroundStyle(Theme.dim) }
        }.multilineTextAlignment(.leading)
    }
}

struct ConvLine: View {
    let r: ConvRow, failed: Bool, typed: String
    var remind: Reminders.One? = nil, timed: [Timed.One] = []
    @ScaledMetric(relativeTo: .body) private var pic = 50.0
    @ScaledMetric(relativeTo: .subheadline) private var words = 15.0
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        HStack(spacing: 12) {
            RingAvatar(a: r.a, o: r.o, size: min(64, pic))
            VStack(alignment: .leading, spacing: 2) {
                // with very big text the name gets a line of its own
                if type.isAccessibilitySize { name.lineLimit(2); HStack(spacing: 6) { when } } else { HStack(alignment: .firstTextBaseline, spacing: 6) { name.lineLimit(1); Spacer(minLength: 4); when } }
                HStack(alignment: .top, spacing: 6) {
                    preview.frame(maxWidth: .infinity, alignment: .leading)
                    if let remind { Image(systemName: remind.due ? "bell.fill" : "alarm.fill").font(.footnote).foregroundStyle(remind.due ? Theme.accent : Theme.dim).accessibilityLabel(remind.due ? "You wanted to get back to this" : "Reminder " + Reminders.when(remind.date)) }
                    if let x = timed.first { let bad = timed.contains { !$0.st.isEmpty }; Image(systemName: bad ? "clock.badge.exclamationmark" : "clock").font(.footnote).foregroundStyle(bad ? Theme.red : Theme.dim).accessibilityLabel(bad ? "A message for later wasn’t sent" : "A message goes " + Reminders.when(x.date)) }
                    if failed { Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Theme.red).accessibilityLabel("Something wasn’t sent") }
                    if r.u == 1 { Group { if r.un > 0 { Text(r.un > 99 ? "99+" : "\(r.un)").font(.caption.weight(.bold)).foregroundStyle(Color(light: "#ffffff", dark: "#111114")).padding(.horizontal, 6).frame(minWidth: 20, minHeight: 20) } else { Color.clear.frame(width: 11, height: 11) } }.background(r.fresh ? Theme.accent : Theme.dim, in: .capsule).accessibilityLabel(r.un > 0 ? "\(r.un) new" : "New") }
                }
            }
        }.padding(.vertical, 9).opacity(r.mu == 1 && !r.fresh ? 0.5 : 1).contentShape(.rect).accessibilityElement(children: .combine).accessibilityAddTraits(.isButton).accessibilityHint(r.o?.tip ?? "")
    }
    private var name: Text { Text(r.n).font(.headline).fontWeight(r.fresh ? .bold : .semibold).foregroundStyle(Theme.text) }
    @ViewBuilder private var when: some View { if r.mu == 1 { Image(systemName: "bell.slash.fill").font(.caption).foregroundStyle(Theme.dim).accessibilityLabel("Muted") }; if r.b > 0 { HStack(spacing: 3) { Image(systemName: "birthday.cake.fill"); if r.b == 2 { Text("tomorrow") } }.font(.caption.weight(.semibold)).foregroundStyle(Theme.cake).fixedSize().accessibilityElement(children: .ignore).accessibilityLabel(r.b == 1 ? "Birthday today" : "Birthday tomorrow") }; if let o = r.o, !o.chip.isEmpty { Text(o.chip).font(.caption.weight(.semibold)).padding(.horizontal, 8).padding(.vertical, 2.5).background(Ring.color(o.r).opacity(0.2), in: .capsule).foregroundStyle(Theme.text).lineLimit(1) }; Text(r.t).font(.subheadline).foregroundStyle(r.fresh ? Theme.accent : Theme.dim).lineLimit(1).fixedSize() }
    @ViewBuilder private var preview: some View {
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { Text("\(Text("Not sent: ").fontWeight(.semibold).foregroundStyle(Theme.accent))\(t)").font(.subheadline).foregroundStyle(Theme.dim).lineLimit(2) } else { Line(runs: r.p, size: words, color: r.fresh ? Theme.text : Theme.dim, lead: r.d > 0 ? Text("Draft").fontWeight(.semibold).foregroundStyle(Theme.accent) : nil).lineLimit(2) }
    }
}
