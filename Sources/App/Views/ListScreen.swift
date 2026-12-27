import SwiftUI

struct ListScreen: View {
    @Bindable private var store = Store.shared
    @State private var q = "", found = Found(), asked = "", settings = false, hiddenOpen = false, details: ConvRow?
    private var searching: Bool { !q.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        NavigationStack(path: $store.path) {
            List { if searching { results } else { chats } }
                .listStyle(.plain)
                .overlay { empty }
                .navigationTitle("Messages")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) { Button { settings = true } label: { Image(systemName: "gearshape") }.accessibilityLabel("Settings").accessibilityIdentifier("settings") }
                    ToolbarItem(placement: .topBarLeading) { status }.sharedBackgroundVisibility(.hidden)
                    DefaultToolbarItem(kind: .search, placement: .bottomBar)
                }
                .searchable(text: $q, prompt: "People and messages")
                .task(id: q) { try? await Task.sleep(for: .milliseconds(140)); if Task.isCancelled || !searching { return }; let r: Found = await Core.shared.ask("search", .str(q)) ?? Found(); if !Task.isCancelled { found = r; asked = q } }
                .refreshable { let a = await Asking.sync(); if a.state != "sent" { store.say(a.why.isEmpty ? "Couldn’t check for new messages." : a.why) }; _ = try? await store.once(0) }
                .navigationDestination(for: Place.self) { ThreadView(place: $0).id($0.id) }
        }
        .sheet(isPresented: $settings) { SettingsView() }
        .sheet(item: $details) { r in DetailsView(file: r.f) { i in details = nil; store.open(r.f, at: i) } }
    }

    @ViewBuilder private var chats: some View {
        if let n = store.list.nudge { NudgeCard(n: n) { store.open(n.f) }.listRowSeparator(.hidden).listRowInsets(EdgeInsets(top: 4, leading: 14, bottom: 8, trailing: 14)) }
        if !store.list.online.isEmpty { Section { ForEach(store.list.online) { row($0) } } header: { head("Online only") } }
        if !store.list.rest.isEmpty { Section { ForEach(store.list.rest) { row($0) } } header: { if !store.list.online.isEmpty { head("Everyone else") } } }
        if !store.list.away.isEmpty { Section { Button { withAnimation(.snappy) { hiddenOpen.toggle() } } label: { HStack { Text("Hidden · \(store.list.away.count)"); Spacer(); Image(systemName: "chevron.right").rotationEffect(.degrees(hiddenOpen ? 90 : 0)) }.font(.subheadline.weight(.semibold)).foregroundStyle(Theme.dim) }.listRowSeparator(.hidden); if hiddenOpen { ForEach(store.list.away) { row($0) } } } }
    }
    private func head(_ t: String) -> some View { Text(t).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.dim).textCase(nil) }
    private func row(_ r: ConvRow) -> some View {
        Button { store.path = [Place(file: r.f, at: nil)] } label: { ConvLine(r: r, failed: Outbox.shared.failed(r.f), typed: Outbox.shared[r.f].t) }.buttonStyle(RowPress())
            .listRowInsets(EdgeInsets(top: 0, leading: 14, bottom: 0, trailing: 14)).alignmentGuide(.listRowSeparatorLeading) { _ in 72 }
            .accessibilityIdentifier("chat-" + r.f)
            .swipeActions(edge: .leading) { if r.un == 1 { Button("Read", systemImage: "checkmark") { Task { await store.seen(r.f) } }.tint(Theme.solid) } }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) { hide(r) }
            .contextMenu { RowMenu(r: r) { details = r } }
    }
    private func hide(_ r: ConvRow) -> some View { Button(r.h == 1 ? "Show" : "Hide", systemImage: r.h == 1 ? "eye" : "eye.slash") { Task { await store.set("hide", r.f, r.h == 1 ? .null : .str("active")) } }.tint(.gray) }

    @ViewBuilder private var results: some View {
        if !found.people.isEmpty { Section { ForEach(found.people) { row($0) } } header: { head("People and groups") } }
        if !found.hits.isEmpty { Section { ForEach(found.hits, id: \.self) { h in Button { store.path = [Place(file: h.f, at: h.i)] } label: { HStack(alignment: .top, spacing: 12) { AvatarView(a: h.a, size: 40); VStack(alignment: .leading, spacing: 2) { HStack { Text(h.n).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text).lineLimit(1); Spacer(); Text(h.t).font(.caption).foregroundStyle(Theme.dim) }; HitText(h: h) } } }.accessibilityIdentifier("hit") } } header: { head(found.more == 1 ? "Messages · the latest 100" : "Messages · \(found.hits.count)") } }
    }
    @ViewBuilder private var empty: some View {
        if searching { if asked == q, found.people.isEmpty, found.hits.isEmpty { ContentUnavailableView.search(text: q) } } else if store.list.total == 0 {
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

struct RowPress: ButtonStyle { func makeBody(configuration c: Configuration) -> some View { c.label.background { if c.isPressed { Theme.card.padding(.horizontal, -14) } } } }

struct RowMenu: View {
    let r: ConvRow, details: () -> Void
    @State private var items: [MenuItem] = []
    private let store = Store.shared
    var body: some View {
        if r.un == 1 { Button("Mark as read", systemImage: "checkmark") { Task { await store.seen(r.f) } } }
        if r.o != nil { ReplyItems(f: r.f) }
        Button("Details and notes", systemImage: "person.text.rectangle", action: details)
        if r.h == 1 { Button("Show in the list", systemImage: "eye") { Task { await store.set("hide", r.f, .null) } } } else {
            Menu("Hide", systemImage: "eye.slash") { Button("Until there’s a new message") { Task { await store.set("hide", r.f, .str("active")) } }; Button("Until I show it again") { Task { await store.set("hide", r.f, .str("manual")) } } }
        }
    }
}
/// Reminders for someone you only know online.
struct ReplyItems: View {
    let f: String
    @State private var items: [MenuItem] = []
    var body: some View { ForEach(items) { i in Button(i.t, systemImage: i.id == "done" ? "checkmark.circle" : i.id == "needs" ? "arrowshape.turn.up.left" : "bell") { Task { await Store.shared.set("mark", f, .str(i.id)) } } }.task { items = await Core.shared.ask("replyMenu", .str(f)) ?? [] } }
}

struct NudgeCard: View {
    let n: Nudge, go: () -> Void
    var body: some View {
        Button(action: go) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) { Text(n.title).font(.headline).foregroundStyle(Theme.text); if !n.text.isEmpty { Text(n.text).font(.subheadline).foregroundStyle(Theme.dim).lineLimit(3) }; if n.more > 0 { Text("and \(n.more) more").font(.footnote).foregroundStyle(Theme.dim) } }.multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Text(n.go).font(.subheadline.weight(.semibold)).foregroundStyle(.white).padding(.horizontal, 15).padding(.vertical, 9).background(Theme.solid, in: .capsule)
            }.padding(15).background((n.late == 1 ? Ring.color(1) : Color.accentColor).opacity(0.12), in: .rect(cornerRadius: 22, style: .continuous))
        }.buttonStyle(.plain).accessibilityIdentifier("nudge")
    }
}

struct ConvLine: View {
    let r: ConvRow, failed: Bool, typed: String
    @ScaledMetric(relativeTo: .body) private var pic = 50.0
    var body: some View {
        HStack(spacing: 12) {
            RingAvatar(a: r.a, o: r.o, size: min(64, pic))
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) { Text(r.n).font(.headline).fontWeight(r.un == 1 ? .bold : .semibold).foregroundStyle(Theme.text).lineLimit(1); Spacer(minLength: 4); if let o = r.o, !o.chip.isEmpty { Text(o.chip).font(.caption.weight(.semibold)).padding(.horizontal, 8).padding(.vertical, 2.5).background(Ring.color(o.r).opacity(0.2), in: .capsule).foregroundStyle(Theme.text).lineLimit(1) }; Text(r.t).font(.subheadline).foregroundStyle(r.un == 1 ? Color.accentColor : Theme.dim).lineLimit(1).fixedSize() }
                HStack(alignment: .top, spacing: 6) {
                    preview.frame(maxWidth: .infinity, alignment: .leading)
                    if failed { Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Theme.red).accessibilityLabel("Something wasn’t sent") }
                    if r.un == 1 { Group { if r.u > 0 { Text(r.u > 99 ? "99+" : "\(r.u)").font(.caption.weight(.bold)).foregroundStyle(Color(light: "#ffffff", dark: "#111114")).padding(.horizontal, 6).frame(minWidth: 20, minHeight: 20) } else { Color.clear.frame(width: 11, height: 11) } }.background(Color.accentColor, in: .capsule).accessibilityLabel(r.u > 0 ? "\(r.u) new" : "New") }
                }
            }
        }.padding(.vertical, 9).contentShape(.rect).accessibilityElement(children: .combine).accessibilityAddTraits(.isButton).accessibilityHint(r.o?.tip ?? "")
    }
    @ViewBuilder private var preview: some View {
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { (Text("Not sent: ").fontWeight(.semibold).foregroundStyle(Color.accentColor) + Text(t)).font(.subheadline).foregroundStyle(Theme.dim).lineLimit(2) } else { Line(runs: r.p, size: 15, color: r.un == 1 ? Theme.text : Theme.dim, lead: r.d > 0 ? Text("Draft").fontWeight(.semibold).foregroundStyle(Color.accentColor) : nil).lineLimit(2) }
    }
}

struct SettingsView: View {
    @Bindable private var prefs = Prefs.shared
    @State private var kept: Int64 = 0, ask = false, syncing = false
    private let store = Store.shared
    var body: some View {
        List {
            Section("Text") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("This is how big messages are.").font(.system(size: prefs.size))
                    HStack { Text("A").font(.footnote); Slider(value: $prefs.size, in: 14...26, step: 1).accessibilityLabel("Text size"); Text("A").font(.title2) }
                }
                Picker("Layout", selection: $prefs.layout) { Text("Same as the computer").tag(""); Text("Bubbles").tag("bubbles"); Text("One column with names").tag("transcript") }
                Picker("Appearance", selection: $prefs.theme) { Text("Same as the computer").tag(""); Text("Same as this phone").tag("system"); Text("Light").tag("light"); Text("Dark").tag("dark") }
            }
            Section {
                Toggle("Lock with Face ID", isOn: Binding { prefs.lock } set: { v in if v { Task { if await Lock.turnOn() { prefs.lock = true } } } else { prefs.lock = false } })
                Toggle("Vibrate", isOn: $prefs.haptics)
            } footer: { Text("When it’s locked, Messages asks again after a minute away.") }
            Section("Your computer") {
                LabeledContent("Address", value: Net.shared.server?.url.host() ?? "")
                LabeledContent("Up to date", value: store.link == .ok ? "Now" : store.last.map { $0.formatted(.relative(presentation: .named)) } ?? "Never")
                if let a = store.sync.at { LabeledContent("Last checked for messages", value: a.formatted(.relative(presentation: .named))) }
                Button { syncing = true; Task { let a = await Asking.sync(); store.say(a.state == "sent" ? "Checked for new messages" : a.why); syncing = false } } label: { HStack { Text("Check for messages now"); if syncing { Spacer(); ProgressView() } } }.disabled(syncing)
            }
            Section { LabeledContent("Photos and recordings kept here", value: kept.formatted(.byteCount(style: .file))); Button("Remove them from this phone") { Task { await Media.shared.empty(); kept = await Media.shared.size() } } } footer: { Text("They come back from your computer when you look at them.") }
            Section { Button("Disconnect this phone", role: .destructive) { ask = true } } footer: { Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""))") }
        }.bar("Settings").task { kept = await Media.shared.size() }
        .confirmationDialog("Disconnect this phone? The copy of your messages here is removed. Nothing changes on your computer.", isPresented: $ask, titleVisibility: .visible) { Button("Disconnect", role: .destructive) { Task { await store.disconnect() } } }
    }
}
