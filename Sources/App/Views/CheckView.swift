import SwiftUI
import UserNotifications

/// Is everything working? Each part is tried, and what isn't right says what to do about it. Nothing is changed.
struct CheckView: View {
    enum How: String { case ok = "OK", look = "LOOK", bad = "NOT WORKING", info = "–" }
    struct Line: Identifiable { var how: How, t: String, d = ""; let id = UUID() }
    struct Part: Identifiable { var t: String, l: [Line]; var id: String { t } }
    /// What one computer says about itself.
    private struct Says: Decodable {
        struct Sync: Decodable { var at: Double?, ui: String?, laptop: Bool?, other: Bool?, linked: Bool?, running: Bool?, send: [String: Bool]?, health: [Ill]? }
        /// What a computer says is wrong with itself (health.js, 2.65). other: it's about the other one.
        struct Ill: Decodable { var how: String?, t: String?, d: String?, other: Bool? }
        var rev = "", sync: Sync? = nil, version: String? = nil, claude: String? = nil
        enum CodingKeys: String, CodingKey { case rev, sync, version, claude }
    }
    /// What this app can do needs this much on the computers.
    private static let ui = "2.57.0", phone = "2.15.0"
    private static let ways = [("imessage", "iMessage"), ("sms", "texts"), ("discord", "Discord"), ("instagram", "Instagram")]

    @State private var parts: [Part] = []
    @State private var going = true
    @State private var round = 0
    private var wrong: Int { parts.flatMap(\.l).filter { $0.how == .bad || $0.how == .look }.count }

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    if going { ProgressView().frame(width: 34, height: 34) } else { Image(systemName: wrong == 0 ? "checkmark.circle.fill" : "exclamationmark.circle.fill").font(.system(size: 32)).foregroundStyle(wrong == 0 ? Self.green : Theme.cake) }
                    Text(going ? "Trying everything…" : wrong == 0 ? "Everything’s working" : wrong == 1 ? "One thing to look at" : "\(wrong) things to look at").font(.title3.weight(.semibold))
                }.padding(.vertical, 6).accessibilityElement(children: .combine).accessibilityIdentifier("check-all")
            }
            ForEach(parts) { p in Section(p.t) { ForEach(p.l) { row($0) } } }
            if !going { Section { Button("Check again") { round += 1 }; Button("Copy it for Claude") { UIPasteboard.general.string = words; Store.shared.say("Copied") } } footer: { Text("What’s copied has no names, addresses or messages in it.") } }
        }.contentMargins(.top, 6, for: .scrollContent).navigationTitle("Is everything working?").navigationBarTitleDisplayMode(.inline).task(id: round) { await run() }
    }
    private static let green = Color(hex: "#2fb551")
    private func row(_ x: Line) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: x.how == .ok ? "checkmark" : x.how == .bad ? "xmark" : x.how == .look ? "exclamationmark" : "minus").font(.subheadline.weight(.bold)).foregroundStyle(x.how == .ok ? Self.green : x.how == .bad ? Theme.red : x.how == .look ? Theme.cake : Theme.dim).frame(width: 20)
            VStack(alignment: .leading, spacing: 3) { Text(x.t); if !x.d.isEmpty { Text(x.d).font(.footnote).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true) } }
        }.accessibilityElement(children: .combine)
    }
    private var words: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""; var l = ["My Messages \(v), iOS \(UIDevice.current.systemVersion)"]
        for p in parts { l.append(""); l.append(p.t); for x in p.l { l.append("- [\(x.how.rawValue)] \(x.t)\(x.d.isEmpty ? "" : ": " + x.d)") } }
        return l.joined(separator: "\n")
    }

    private func run() async {
        going = true; let servers = Net.shared.servers
        let got = await withTaskGroup(of: (Int, Part).self) { g in
            for (i, s) in servers.enumerated() { g.addTask { (i, await Self.computer(s, alone: servers.count == 1)) } }
            var l: [(Int, Part)] = []; for await x in g { l.append(x) }; return l.sorted { $0.0 < $1.0 }
        }
        let phone = await here(servers.count)
        guard !Task.isCancelled else { return }
        // two that are called the same (neither answered) still need telling apart
        var l = got.map { $0.1 }; if Set(l.map { $0.t }).count < l.count { for i in l.indices { l[i].t += " \(i + 1)" } }
        withAnimation(.snappy) { parts = l + [phone]; going = false }
    }
    private static func older(_ a: String, _ b: String) -> Bool { a.compare(b, options: .numeric) == .orderedAscending }
    private static func computer(_ s: Server, alone: Bool) async -> Part {
        let t0 = Date(); var l: [Line] = []
        do {
            let d = try await Net.shared.get("/api/list", timeout: 12, to: s), took = Date().timeIntervalSince(t0)
            guard let x = try? JSONDecoder().decode(Says.self, from: d) else { return Part(t: "Computer", l: [Line(how: .bad, t: "It answers, but not as expected", d: "Is Messages up to date there?")]) }
            let y = x.sync ?? Says.Sync(), name = y.linked != true ? "Your computer" : y.laptop == true ? "Laptop" : "PC", v = x.version ?? ""
            l.append(Line(how: took > 3 ? .look : .ok, t: took > 3 ? "Answers slowly" : "Answers", d: "In \(took.formatted(.number.precision(.fractionLength(1)))) seconds." + (took > 3 ? " The connection may be poor, here or there." : "")))
            if y.running != true { l.append(Line(how: y.other == true ? .look : .bad, t: "Messages isn’t open there", d: y.other == true ? "Your other computer does the work meanwhile." : "Nothing can be sent or checked until it’s opened.")) }
            else {
                let old = Self.older(y.ui ?? "0", Self.ui) || (v.first?.isNumber == true && Self.older(v, Self.phone))
                l.append(Line(how: old ? .look : .ok, t: old ? "An older Messages is running" : "Messages is up to date", d: old ? "It’s \(y.ui ?? "unknown"), and this app can do more with \(Self.ui). Right-click Messages by the clock, choose Quit, and open it again." + (y.laptop == true ? " The laptop gets new versions from the PC." : "") : ""))
                let can = Self.ways.filter { y.send?[$0.0] == true }.map(\.1), no = Self.ways.filter { y.send?[$0.0] != true }.map(\.1)
                l.append(Line(how: can.isEmpty ? .look : .ok, t: can.isEmpty ? "It can’t send anything yet" : "Can send by " + can.formatted(.list(type: .and)), d: no.isEmpty ? "" : "Not by \(no.formatted(.list(type: .or))): that’s set up in Settings there."))
            }
            if let a = y.at, a > 0 { let at = Date(timeIntervalSince1970: a / 1000), late = at.timeIntervalSinceNow < -3 * 3600; l.append(Line(how: late ? .look : .ok, t: "Checked for new messages " + at.formatted(.relative(presentation: .named)), d: late ? "It usually does by itself. Is it asleep, or signed out of something?" : "")) }
            if y.linked == true { l.append(y.other == true ? Line(how: .ok, t: "In touch with your other computer") : Line(how: .look, t: "It can’t reach your other computer", d: "What changes on one reaches the other when both are on.")) }
            // (with both connected, each says it about itself)
            for h in y.health ?? [] where alone || h.other != true { if let t = h.t, !t.isEmpty { l.append(Line(how: h.how == "bad" ? .bad : .look, t: t + (h.other == true ? " on the other computer" : ""), d: h.d ?? "")) } }
            let c = x.claude ?? ""
            l.append(c == "ok" ? Line(how: .ok, t: "Claude is signed in", d: "With your own plan.")
                : c == "key" ? Line(how: .look, t: "Claude is signed in, but not with your plan", d: "It isn’t used like that, as it would cost extra. Sign in again there with your Claude account.")
                : c == "out" || c == "none" ? Line(how: .look, t: c == "out" ? "Claude isn’t signed in there" : "Claude isn’t on that computer yet", d: "Right-click Messages by the clock → iPhone and computers…, then the button under Claude.")
                : Line(how: .info, t: "It’s still looking for Claude", d: "Check again in a moment."))
            return Part(t: name, l: l)
        } catch NetError.out { return Part(t: "Computer", l: [Line(how: .bad, t: "It doesn’t know this iPhone any more", d: "Take it off in Settings, and connect it again with a new code from that computer.")]) }
        catch { return Part(t: "Computer", l: [Line(how: .bad, t: "Doesn’t answer", d: "Is it on and awake, and is Tailscale on, both there and on this iPhone?")]) }
    }
    /// This iPhone's own side.
    private func here(_ all: Int) async -> Part {
        var l: [Line] = []
        if all == 0 { l.append(Line(how: .bad, t: "No computer is connected", d: "Connect one in Settings.")) }
        if all == 1 { l.append(Line(how: .info, t: "Only one computer is connected", d: "With both, the app goes on working while one is off: Settings → Add your other computer.")) }
        if let u = Signed.until { l.append(Line(how: Signed.soon ? .look : .ok, t: "Signed until " + u.formatted(.dateTime.weekday(.wide).day().month(.wide)), d: Signed.soon ? "AltStore should do it again before then. At home: My Apps → Refresh All." : "AltStore signs it again by itself on your home Wi-Fi.")) }
        let stuck = Outbox.shared.out.filter { $0.state == "failed" || $0.state == "unsure" }.count
        if stuck > 0 { l.append(Line(how: .look, t: stuck == 1 ? "A message hasn’t gone" : "\(stuck) messages haven’t gone", d: "They’re at the end of their conversations, with why.")) }
        let n = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        l.append(n == .denied ? Line(how: .look, t: "Reminders can’t show", d: "Notifications are off for My Messages in the iPhone’s Settings.") : n == .notDetermined ? Line(how: .info, t: "Reminders", d: "The iPhone asks the first time you set one.") : Line(how: .ok, t: "Reminders can show"))
        l.append(Line(how: .info, t: "Downloads", d: Keeper.shared.said))
        l.append(Line(how: .info, t: "New messages", d: "Their notifications come from the Messages page on your Home Screen, not from this app."))
        if Trouble.shared.any { l.append(Line(how: .look, t: "Something went wrong in this app lately", d: "Settings → Share what went wrong lately, and give it to Claude.")) }
        return Part(t: "This iPhone", l: l)
    }
}
