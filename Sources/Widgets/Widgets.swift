import WidgetKit
import SwiftUI

struct Entry: TimelineEntry { var date: Date, data: WidgetData }
struct Provider: TimelineProvider {
    private var data: WidgetData { Shared.read("widget.json", as: WidgetData.self) ?? WidgetData() }
    func placeholder(in context: Context) -> Entry { Entry(date: Date(), data: Self.sample) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(Entry(date: Date(), data: context.isPreview && data.recent.isEmpty ? Self.sample : data)) }
    /// The rings go on changing between updates: the times are known, so they're drawn ahead.
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) { let d = data, now = Date(); completion(Timeline(entries: (0..<16).map { Entry(date: now.addingTimeInterval(Double($0) * 1800), data: d) }, policy: .atEnd)) }
    static let sample: WidgetData = { let n = Date().timeIntervalSince1970 * 1000; func p(_ f: String, _ t: String, _ h: Int, _ r: Double) -> WidgetPerson { WidgetPerson(f: f, n: f, a: Avatar(p: "", t: String(f.prefix(1)), h: h, g: 0), p: t, t: "9:41", at: n, u: 0, k: "theirs", since: n - r * 24 * 3_600_000, limit: 24, z: 0) }; let l = [p("Maya", "How did it go?", 250, 0.8), p("Theo", "Look at this!", 160, 0.4), p("Jonas", "Good night", 20, 0.1)]; return WidgetData(online: l, recent: l) }()
}

private struct RoundKey: EnvironmentKey { static let defaultValue = 50.0 }
extension EnvironmentValues { var pictureRound: Double { get { self[RoundKey.self] } set { self[RoundKey.self] = newValue } } }
struct Face: View {
    let p: WidgetPerson, size: CGFloat, now: Date
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.pictureRound) private var round
    var body: some View {
        let shape = Corners(round: round), line = max(2, size * 0.06), ring = !p.k.isEmpty
        ZStack { if let i = Shared.picture(p.a) { Image(uiImage: i).resizable().widgetAccentedRenderingMode(.fullColor).scaledToFill().frame(width: ring ? size - line * 4 : size, height: ring ? size - line * 4 : size).clipShape(shape) } else { Initials(a: p.a, size: ring ? size - line * 4 : size, round: round) } }
            .frame(width: size, height: size).overlay { if ring { shape.around(line * 2, size).strokeBorder(p.k == "none" ? Color.gray.opacity(0.5) : Ring.color(p.ratio(now)), lineWidth: line).widgetAccentable() } }
    }
}

struct WaitingView: View {
    let e: Entry
    @Environment(\.widgetFamily) private var family
    private var l: [WidgetPerson] { e.data.online }
    var body: some View {
        Group {
            switch family {
            case .accessoryCircular where l.isEmpty: ZStack { AccessoryWidgetBackground(); Image(systemName: "bubble.left.and.bubble.right") }
            case .accessoryInline where l.isEmpty, .accessoryRectangular where l.isEmpty: Text("Nobody waiting").font(.caption)
            case .accessoryCircular: if let p = l.first { Gauge(value: min(1, p.ratio(e.date))) { Text(p.n) } currentValueLabel: { Text(p.a.t) }.gaugeStyle(.accessoryCircularCapacity) }
            case .accessoryInline: if let p = l.first { Text([p.n, p.chip(e.date)].filter { !$0.isEmpty }.joined(separator: " · ")) }
            case .accessoryRectangular: VStack(alignment: .leading, spacing: 1) { ForEach(l.prefix(3)) { p in HStack { Text(p.n).fontWeight(.semibold).lineLimit(1); Spacer(minLength: 4); Text(p.chip(e.date)).opacity(0.8).lineLimit(1) }.font(.caption) } }
            case .systemSmall:
                if let p = l.first { VStack(alignment: .leading, spacing: 4) { HStack(alignment: .top) { Face(p: p, size: 56, now: e.date); Spacer(); if l.count > 1 { Face(p: l[1], size: 30, now: e.date) } }; Spacer(minLength: 0); Text(p.n).font(.headline).lineLimit(1); Text(p.chip(e.date).isEmpty ? p.p : p.chip(e.date)).font(.caption).foregroundStyle(.secondary).lineLimit(2) }.frame(maxWidth: .infinity, alignment: .leading) } else { none }
            default:
                if l.isEmpty { none } else { HStack(alignment: .top, spacing: 0) { ForEach(l.prefix(4)) { p in Link(destination: Shared.link(p.f)) { VStack(spacing: 5) { Face(p: p, size: 58, now: e.date); Text(p.n).font(.caption.weight(.semibold)).lineLimit(1); Text(p.chip(e.date)).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8) }.frame(maxWidth: .infinity) } } } }
            }
        }.widgetURL(l.first.map { Shared.link($0.f) }).containerBackground(.background, for: .widget)
    }
    private var none: some View { Text("Nobody to show. Open My Messages once to fill this in.").font(.caption).foregroundStyle(.secondary) }
}
struct RecentView: View {
    let e: Entry
    @Environment(\.widgetFamily) private var family
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if e.data.recent.isEmpty { Text("Open My Messages once to fill this in.").font(.caption).foregroundStyle(.secondary) }
            ForEach(e.data.recent.prefix(family == .systemLarge ? 6 : 3)) { p in Link(destination: Shared.link(p.f)) { HStack(spacing: 10) { Face(p: p, size: family == .systemLarge ? 40 : 34, now: e.date); VStack(alignment: .leading, spacing: 0) { HStack { Text(p.n).font(.subheadline.weight(.semibold)).lineLimit(1); Spacer(); Text(p.t).font(.caption2).foregroundStyle(.secondary) }; Text(p.p).font(.caption).foregroundStyle(p.u == 1 ? .primary : .secondary).lineLimit(1) }; if p.u == 1 { Circle().fill(.tint).frame(width: 8, height: 8) } }.frame(maxHeight: .infinity) } }
        }.privacySensitive().containerBackground(.background, for: .widget)
    }
}

@main struct AllWidgets: WidgetBundle { var body: some Widget { Waiting(); Recent(); AskControl() } }
/// For Control Center, the Lock Screen and the Action button.
struct AskControl: ControlWidget { var body: some ControlWidgetConfiguration { StaticControlConfiguration(kind: "app.messagesreader.ask") { ControlWidgetButton(action: AskClaude()) { Label("Ask Claude", systemImage: "sparkles") } }.displayName("Ask Claude").description("About anyone, on your own computer.") } }
struct Waiting: Widget { var body: some WidgetConfiguration { StaticConfiguration(kind: "waiting", provider: Provider()) { WaitingView(e: $0).environment(\.pictureRound, $0.data.round ?? 50) }.configurationDisplayName("Who’s waiting").description("People with a response time, and how long until you aim to reply.").supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline]) } }
struct Recent: Widget { var body: some WidgetConfiguration { StaticConfiguration(kind: "recent", provider: Provider()) { RecentView(e: $0).environment(\.pictureRound, $0.data.round ?? 50) }.configurationDisplayName("Recent messages").description("The latest conversations.").supportedFamilies([.systemMedium, .systemLarge]) } }
