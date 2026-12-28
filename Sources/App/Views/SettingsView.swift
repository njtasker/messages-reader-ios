import SwiftUI

struct SettingsView: View {
    @Bindable private var prefs = Prefs.shared
    @State private var ask = false
    @State private var syncing = false
    @State private var trouble = false
    @State private var report: URL? = nil
    @State private var computers = Net.shared.servers
    private let store = Store.shared, keeper = Keeper.shared
    var body: some View {
        List {
            Section {
                NavigationLink { YouView() } label: { Label { VStack(alignment: .leading, spacing: 1) { Text("You"); Text("What Claude knows about you").font(.footnote).foregroundStyle(Theme.dim) } } icon: { Image(systemName: "person.text.rectangle") } }.accessibilityIdentifier("you")
                NavigationLink { LookView() } label: { Label { VStack(alignment: .leading, spacing: 1) { Text("How conversations look"); Text(prefs.own ? "Some of it chosen here" : "As on the computer").font(.footnote).foregroundStyle(Theme.dim) } } icon: { Image(systemName: "textformat.size") } }.accessibilityIdentifier("look")
                NavigationLink { StorageView() } label: { Label { VStack(alignment: .leading, spacing: 1) { Text("Storage and mobile data"); Text(keeper.said).font(.footnote).foregroundStyle(Theme.dim).monospacedDigit() } } icon: { Image(systemName: "internaldrive") } }.accessibilityIdentifier("storage")
                if Net.shared.can.contains("claude") { NavigationLink { ClaudeSettings() } label: { Label { VStack(alignment: .leading, spacing: 1) { Text("Claude"); Text(prefs.how).font(.footnote).foregroundStyle(Theme.dim) } } icon: { Image(systemName: "sparkles") } }.accessibilityIdentifier("claude-settings") }
            }
            Section {
                Toggle("Lock with Face ID", isOn: Binding { prefs.lock } set: { v in if v { Task { if await Lock.turnOn() { prefs.lock = true } } } else { prefs.lock = false } })
                Toggle("Vibrate", isOn: $prefs.haptics).tint(Theme.toggle)
                Toggle("Show previews of links", isOn: $prefs.links).tint(Theme.toggle)
                Toggle("Even out voice messages", isOn: $prefs.even).tint(Theme.toggle)
                Toggle("Tone and sounds in transcripts", isOn: $prefs.tones).tint(Theme.toggle)
            } footer: { Text("When it’s locked, Messages asks again after a minute away, and widgets don’t show what was said. Evening out makes quiet recordings louder. Tone and sounds are the likes of “laughs” and “um”.") }
            Section { Picker("Mark messages as read", selection: $prefs.reads) { Text("After a moment on screen").tag("look"); Text("As soon as they’re on screen").tag("open"); Text("Only when I say so").tag("hand") }.accessibilityIdentifier("reads") } footer: { Text("Read here is read on your computers too, and in the app a message came from. No read receipt is ever sent.") }
            Section { NavigationLink { NewsView() } label: { Label("What it can do", systemImage: "sparkles") }.accessibilityIdentifier("what"); NavigationLink { CheckView() } label: { Label("Is everything working?", systemImage: "stethoscope") }.accessibilityIdentifier("check") }
            Section {
                ForEach(computers) { s in
                    LabeledContent(s.name) { if computers.count == 1 || s.id == Net.shared.server?.id { Text(store.link == .ok ? "Connected" : store.link == .offline ? "Not answering" : "Checking…").foregroundStyle(store.link == .ok ? Color(hex: "#2fb551") : Theme.dim) } else { Text("In reserve") } }
                        .swipeActions { if computers.count > 1 { Button("Remove", role: .destructive) { Net.shared.remove(s.id); computers = Net.shared.servers; store.pause(); store.follow() } } }
                }
                if let u = Signed.until { LabeledContent("Signed by AltStore until", value: u.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())) }
                LabeledContent("Up to date", value: store.link == .ok ? "Now" : store.last.map { $0.formatted(.relative(presentation: .named)) } ?? "Never")
                if computers.count == 1 { NavigationLink("Add your other computer") { ConnectView(adding: true) }.accessibilityIdentifier("add-computer") }
                if let a = store.sync.at { LabeledContent("Last checked for messages", value: a.formatted(.relative(presentation: .named))) }
                Button { syncing = true; Task { let a = await Asking.sync(); store.say(a.state == "sent" ? "Checked for new messages" : a.why); syncing = false } } label: { HStack { Text("Check for messages now"); if syncing { Spacer(); ProgressView() } } }.disabled(syncing)
            } header: { Text(computers.count == 1 ? "Your computer" : "Your computers") } footer: { if computers.count == 1 { Text("With two, the app uses whichever answers.") } else { Text("Whichever answers is used. Swipe one to take it off.") } }
            if trouble { Section { Button("Share what went wrong lately", systemImage: "ladybug") { report = Trouble.shared.file }; Button("Forget it", systemImage: "trash") { Trouble.shared.clear(); trouble = false } } footer: { Text("Crashes and faults of this app, for Claude to read. No messages are in it.") } }
            Section { Button("Disconnect this phone", role: .destructive) { ask = true } } footer: { Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""))") }
        }.sheet(item: $report) { ShareSheet(items: [$0]).presentationDetents([.medium, .large]) }
        .bar("Settings").onAppear { computers = Net.shared.servers }.onChange(of: store.link) { computers = Net.shared.servers }.task { trouble = Trouble.shared.any; await keeper.run() }
        .confirmationDialog("Disconnect this phone? The copy of your messages here is removed. Nothing changes on your computer.", isPresented: $ask, titleVisibility: .visible) { Button("Disconnect", role: .destructive) { Task { await store.disconnect() } } }
    }
}

/// How conversations look: as on the computer, unless something else is chosen here. What it comes to is at the top.
struct LookView: View {
    @Bindable private var prefs = Prefs.shared
    @State private var sharing = false
    private let store = Store.shared
    private var there: Look { store.theirs }
    var body: some View {
        List {
            Section { Sample().listRowInsets(EdgeInsets()).listRowBackground(Color.back) }
            Section("Text size") { HStack(spacing: 14) { Text("A").font(.footnote); Slider(value: $prefs.size, in: 14...26, step: 1).accessibilityLabel("Text size"); Text("A").font(.title2); Text("\(Int(prefs.size))").monospacedDigit().foregroundStyle(Theme.dim).frame(width: 26, alignment: .trailing) } }
            Section {
                choice("Layout", $prefs.layout, there.theirs == "transcript" ? "transcript" : there.theirs == "aligned" ? "aligned" : "bubbles", [("bubbles", "Bubbles"), ("aligned", "Bubbles on the left"), ("transcript", "One column")])
                choice("Names", $prefs.names, ["two", "each"].contains(there.names) ? there.names : "plain", [("plain", "Plain"), ("two", "Two colours"), ("each", "A colour each")])
                choice("Appearance", $prefs.theme, ["light", "dark"].contains(there.theme) ? there.theme : "system", [("system", "As this phone"), ("light", "Light"), ("dark", "Dark")])
                Picker("In the dark", selection: $prefs.grey) { Text("Black").tag(false); Text("Dark grey").tag(true) }
            }
            Section {
                choice("Lines between messages", $prefs.lines, there.lines ? "on" : "off", [("on", "On"), ("off", "Off")])
                if store.look.lines { amount("How strong", store.look.lineOpacity, 1...40, 1, prefs.lineOpacity >= 0, { "\(Int($0))%" }) { prefs.lineOpacity = $0 } back: { prefs.lineOpacity = -1 } }
                amount("Space between messages", store.look.gap, 0...200, 5, prefs.gap >= 0, { "\(Int($0))%" }) { prefs.gap = $0 } back: { prefs.gap = -1 }
            } footer: { Text("What’s in grey is as on the computer, and changes with it.") }
            if prefs.own { Section { Button("Everything as on the computer") { withAnimation { prefs.asThere() } }; if Net.shared.can.contains("look") { Button("Use this on my computers too") { Task { sharing = true; await prefs.everywhere(); sharing = false } }.disabled(sharing).accessibilityIdentifier("everywhere") } } }
        }.contentMargins(.top, 6, for: .scrollContent).navigationTitle("How conversations look").navigationBarTitleDisplayMode(.inline)
    }
    /// What it comes to is what's shown: grey while it follows the computer.
    private func choice(_ t: String, _ v: Binding<String>, _ there: String, _ l: [(id: String, t: String)]) -> some View {
        let own = !v.wrappedValue.isEmpty, name = l.first { $0.id == (own ? v.wrappedValue : there) }?.t ?? "", pc = l.first { $0.id == there }?.t ?? ""
        return LabeledContent(t) {
            Menu { Picker(t, selection: v) { Text("As on the computer").tag(""); ForEach(l, id: \.id) { Text($0.t).tag($0.id) } }.pickerStyle(.inline) } label: { HStack(spacing: 5) { Text(name); Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.medium)) }.foregroundStyle(own ? Theme.accent : Theme.dim).contentShape(.rect) }
                .accessibilityLabel(t).accessibilityValue(own ? name : pc + ", as on the computer")
        }
    }
    private func amount(_ t: String, _ v: Double, _ r: ClosedRange<Double>, _ step: Double, _ own: Bool, _ say: (Double) -> String, _ set: @escaping (Double) -> Void, back: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack { Text(t); Spacer(); Text(say(v)).monospacedDigit().foregroundStyle(Theme.dim) }
            Slider(value: Binding { min(r.upperBound, max(r.lowerBound, v)) } set: { set($0) }, in: r, step: step).accessibilityLabel(t)
            if own { Button("As on the computer", action: back).font(.footnote.weight(.semibold)).buttonStyle(.borderless) }
        }.padding(.vertical, 2)
    }
}

/// A few made-up messages, drawn as real ones are.
struct Sample: View {
    @State private var width: CGFloat = 340
    private static func said(_ id: Int, _ me: Bool, _ t: String, _ first: Bool, _ last: Bool, _ ru: Int, _ tm: String) -> Row {
        var r = Row(); r.id = "sample\(id)"; r.me = me ? 1 : 0; r.s = me ? "You" : "Alex"; r.fst = first ? 1 : 0; r.lst = last ? 1 : 0; r.ru = ru; r.tm = tm; r.hue = 1
        r.a = Avatar(t: me ? "Y" : "A", h: me ? 250 : 30); r.p = Plat(); r.b = [Block(r: [Run(t: t)])]; return r
    }
    private static let rows: [Row] = {
        var d = Row(); d.k = "d"; d.id = "sampled"; d.t = "Today"; d.tm = "9:12 am"
        return [d, said(1, false, "Are we still on for lunch?", true, false, -1, "9:12 am"), said(2, false, "I found a place with a garden", false, true, 1, "9:12 am"), said(3, true, "Yes! See you at 12:30", true, true, 1, "9:15 am")]
    }()
    var body: some View {
        let s = RowStyle(look: Store.shared.look, size: Prefs.shared.size, width: width, quiet: true)
        VStack(spacing: 0) { ForEach(Self.rows) { RowView(row: $0, style: s, act: RowActions()) } }.padding(.bottom, 18).frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }.accessibilityElement(children: .ignore).accessibilityLabel("An example of how messages look")
    }
}

/// How much is kept on this phone, and what comes by itself.
struct StorageView: View {
    @Bindable private var prefs = Prefs.shared
    @State private var ask = false
    @State private var anyway = false
    private let keeper = Keeper.shared, wire = Wire.shared
    private static let limits: [Double] = [0.5, 1, 2, 5, 10, 20, 50]
    private func size(_ n: Int64) -> String { n.formatted(.byteCount(style: .file, spellsOutZero: false)) }
    private var limit: Int64 { Int64(prefs.limit * 1_000_000_000) }
    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) { Text(size(keeper.used)).font(.title2.bold()).contentTransition(.numericText()); Text(prefs.limit > 0 ? "of up to \(size(limit))" : "used").foregroundStyle(Theme.dim) }
                    Bars(parts: keeper.parts, of: prefs.limit > 0 ? max(limit, keeper.used) : keeper.used + keeper.leftBytes)
                    HStack(spacing: 8) { if keeper.state == .going { ProgressView().controlSize(.small) } else { Image(systemName: icon).foregroundStyle(keeper.state == .done ? Color(hex: "#2fb551") : Theme.dim) }; Text(keeper.said).monospacedDigit() }.font(.subheadline)
                    if keeper.out > 0, prefs.auto { Text("\(keeper.out.formatted()) \(keeper.out == 1 ? "file doesn’t" : "files don’t") fit (\(size(keeper.outBytes))). The oldest and biggest wait on the computer.").font(.footnote).foregroundStyle(Theme.dim) }
                }.padding(.vertical, 6).accessibilityElement(children: .combine).accessibilityIdentifier("storage-state")
            } footer: { Text("Every message is always here, whatever the limit. This is for photos, videos and recordings.") }
            Section {
                Toggle("Download on Wi-Fi", isOn: $prefs.auto).tint(Theme.toggle)
                Picker("Use up to", selection: $prefs.limit) { ForEach(Self.limits, id: \.self) { Text(size(Int64($0 * 1_000_000_000))).tag($0) }; Text("As much as it needs").tag(0.0) }
                Toggle("Videos too", isOn: $prefs.videos).tint(Theme.toggle)
                if keeper.left > 0, keeper.state != .going { Button("Download now") { if wire.state.mobile { anyway = true } else { keeper.now() } } }
            } footer: { Text((keeper.whole > 0 ? "Everything together is \(size(keeper.whole)), and this iPhone has \(size(keeper.room)) free. " : "") + "The latest messages and people you only know online come first. It goes on when the app’s closed, and always leaves 3 GB free.") }
            Section {
                Picker("Photos on mobile data", selection: $prefs.mobile) { Text("Smaller copies").tag("small"); Text("Full size").tag("all"); Text("Only when I tap").tag("tap") }
                let a = Meter.shared.month(0), b = Meter.shared.month(1)
                LabeledContent("Mobile data this month", value: size(a.mobile)); if b.mobile > 0 { LabeledContent("Last month", value: size(b.mobile)) }
                LabeledContent("Wi-Fi this month", value: size(a.wifi))
            } header: { Text("Mobile data") } footer: { Text("Off Wi-Fi, videos and link previews wait for a tap too. " + (wire.state.saving ? "Low Data Mode is on, so nothing is downloaded ahead." : wire.state.mobile ? "You’re on mobile data now." : "")) }
            Section { Button("Remove downloads", role: .destructive) { ask = true }.disabled(keeper.used == 0) }
        }.contentMargins(.top, 6, for: .scrollContent).navigationTitle("Storage and mobile data").navigationBarTitleDisplayMode(.inline)
        .onChange(of: prefs.auto) { keeper.changed() }.onChange(of: prefs.limit) { keeper.changed() }.onChange(of: prefs.videos) { keeper.changed() }
        .confirmationDialog("Remove photos, videos and recordings from this phone? They stay on your computer, and downloading is turned off.", isPresented: $ask, titleVisibility: .visible) { Button("Remove", role: .destructive) { Task { await keeper.removeAll() } } }
        .confirmationDialog("You’re not on Wi-Fi. Download \(size(keeper.leftBytes)) with mobile data?", isPresented: $anyway, titleVisibility: .visible) { Button("Use mobile data") { keeper.now() } }
        .task { await keeper.run() }
    }
    private var icon: String { switch keeper.state { case .done: "checkmark.circle.fill"; case .waiting: "wifi"; case .away: "wifi.slash"; default: "arrow.down.circle" } }
}
private struct Bars: View {
    let parts: [Keeper.Part], of: Int64
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            GeometryReader { g in HStack(spacing: 1.5) { ForEach(parts, id: \.t) { p in Rectangle().fill(Color(hex: p.c)).frame(width: max(2, g.size.width * CGFloat(p.n) / CGFloat(max(1, of)))) } }.frame(maxWidth: .infinity, alignment: .leading) }
                .frame(height: 12).background(Theme.text.opacity(0.1)).clipShape(.capsule)
            HStack(spacing: 14) { ForEach(parts, id: \.t) { p in HStack(spacing: 5) { Circle().fill(Color(hex: p.c)).frame(width: 8, height: 8); Text(p.t) } } }.font(.caption).foregroundStyle(Theme.dim).lineLimit(1).minimumScaleFactor(0.7)
        }
    }
}
