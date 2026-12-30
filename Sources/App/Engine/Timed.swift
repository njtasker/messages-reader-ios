import SwiftUI

/// Messages to be sent at a set time, seen and changed from every device. A computer sends them, the one that's always on if there is one, so this phone
/// can be off by then. It never sends one twice or late, and (hold) not once they've written themselves: then it's here, with the reason.
@MainActor @Observable final class Timed {
    static let shared = Timed()
    /// t: its words as they're read, raw: as they were written. st: why it wasn't sent ("held", "missed", "failed", "unsure"; "" while it waits). th: the time there.
    struct One: Codable, Hashable, Identifiable {
        var id = "", f = "", app = "", l = "", t = "", raw = "", md = 0, at = 0.0, hold = 0, st = "", why = "", th = "", ref = "", reply: Point? = nil
        /// A draft: which version, how much of it has gone of how much, how many messages are left, and all of it as the computer has it.
        var draft = 0, gone = 0, of = 0, n = 1, steps: JSONValue? = nil
        /// Its pictures: on the computers ("Later/…"), or here, just set ("out/…").
        var pics: [String] = []
        /// What they're called, when there are files among them (1.13).
        var names: [String]? = nil
        var words: String { t.isEmpty && !pics.isEmpty ? Pics.said(pics) : n > 1 ? "\(n) messages: \(t)" : t }
        var late: Bool { st.isEmpty && Date() > date }
        var date: Date { Date(timeIntervalSince1970: at / 1000) }
        /// What's said about it.
        @MainActor var said: String {
            let some = gone > 0 && !st.isEmpty ? "\(gone) of \(of) went. " : ""
            switch st {
            case "held": return "Not sent: they wrote first"
            case "unsure": return some + (some.isEmpty ? "It" : "The next") + " may have gone: check first"
            case "": return Date() > date.addingTimeInterval(90) ? "Trying to send it…" : Date() > date ? "Being sent…" : Reminders.when(date).capitalizedFirst + (th.isEmpty ? "" : " (\(th) there)") + " by \(l)"
            default: return some + "Not sent. " + why
            }
        }
    }
    private var there: [One] = []
    /// Set or taken off here, until the computer's own list says the same.
    private var mine: [String: (x: One, at: Date)] = [:]
    private var gone: [String: Date] = [:]
    /// The same words again after an answer got lost: the same id, so it's there once.
    @ObservationIgnored private var tried: [String: String] = [:]
    var can: Bool { Net.shared.can.contains("later") }
    /// With pictures too (Messages Phone 2.18).
    var canPics: Bool { can && Net.shared.can.contains("laterpics") }
    func canTake(_ l: [String]) -> Bool { l.isEmpty || canPics && (l.allSatisfy(Pics.picture) || Net.shared.can.contains("files")) }

    func of(_ f: String) -> [One] { (there.filter { $0.f == f && gone[$0.id] == nil } + mine.values.map(\.x).filter { m in m.f == f && !there.contains { $0.id == m.id } }).sorted { $0.at < $1.at } }
    /// Whenever news has come from the computers.
    func follow() async {
        guard let l: [One] = await Core.shared.ask("timed") else { return }
        there = l; let ids = Set(l.map(\.id)); mine = mine.filter { !ids.contains($0.key) && Date().timeIntervalSince($0.value.at) < 90 }; gone = gone.filter { ids.contains($0.key) && Date().timeIntervalSince($0.value) < 90 }
    }
    func forget() { there = []; mine = [:]; gone = [:]; tried = [:] }

    /// → whether the computer has it. instead: the one it takes the place of.
    func set(_ x: One, instead: String = "") async -> Bool {
        let key = ([x.f, x.app, x.raw, instead] + x.pics).joined(separator: "\n"), id = tried[key] ?? Outbox.newID(); tried[key] = id
        var body: [String: JSONValue] = ["what": .str("later"), "id": .str(id), "value": .obj(["file": .str(x.f), "app": .str(x.app), "text": .str(x.raw), "md": .bool(x.md == 1), "at": .num(x.at.rounded()), "hold": .bool(x.hold == 1), "ref": .str(x.ref), "reply": x.reply.map { .of($0) } ?? .null])]
        if let s = x.steps, case .obj(var v)? = body["value"] { v["steps"] = s; v["draft"] = .num(Double(x.draft)); v["gone"] = .num(Double(x.gone)); body["value"] = .obj(v) }
        if !instead.isEmpty { body["instead"] = .str(instead) }
        if !x.pics.isEmpty, case .obj(var v)? = body["value"] {
            if !instead.isEmpty { v["keep"] = .bool(true) } else {      // (another time: the computer has them)
                v["pics"] = .num(Double(x.pics.count)); if !x.pics.allSatisfy(Pics.picture) { v["names"] = .arr(x.pics.map { .str(Pics.called($0)) }) }
                do { for (n, p) in x.pics.enumerated() { try await Net.shared.picture(Pics.at(p), id, n + 1, to: Net.shared.server) } } catch NetError.said(let s) { Store.shared.say(s); return false } catch { Store.shared.say("Can’t reach your computer, and that’s what sends it. Try again when you’re connected."); return false }
            }
            body["value"] = .obj(v)
        }
        guard await tell(body) else { return false }
        tried[key] = nil; if !instead.isEmpty { mine[instead] = nil; gone[instead] = Date() }
        if there.contains(where: { $0.id == id }) { return true }
        // (one for right now can be sent before this hears that it was set: then it's never in the computer's list, so this copy goes by itself)
        var y = x; y.id = id; y.st = ""; y.why = ""; mine[id] = (y, Date()); let wait = x.at < Date().timeIntervalSince1970 * 1000 + 3000 ? 8.0 : 90.0
        Task { try? await Task.sleep(for: .seconds(wait)); mine[id] = nil }
        return true
    }
    /// → whether it's certain that it won't go.
    func off(_ x: One) async -> Bool {
        guard await tell(["what": .str("later"), "id": .str(x.id), "file": .str(x.f), "value": .null]) else { return false }
        mine[x.id] = nil; gone[x.id] = Date(); return true
    }
    private func tell(_ b: [String: JSONValue]) async -> Bool {
        for n in 0..<3 {
            do { try await Net.shared.post("/api/set", b, timeout: 12); return true } catch NetError.said(let s) { Store.shared.say(s); return false } catch { if n < 2 { try? await Task.sleep(for: .seconds(1.5)) } }
        }
        Store.shared.say("Can’t reach your computer, and that’s what sends it. Try again when you’re connected."); return false
    }
}
extension String { var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() } }

/// Good times to choose from, for a reminder or a message.
struct GoodTime: Identifiable {
    var t: String, i: String, d: Date, soon = 0.0, short = ""
    var id: String { t }; var when: Date { soon > 0 ? Date().addingTimeInterval(soon) : d }; var said: String { short + d.formatted(date: .omitted, time: .shortened) }
    /// morning: nine o'clock where they are, if that's somewhere else. around: when they usually write.
    static func all(morning: Date?, around: Date? = nil) -> [GoodTime] {
        let c = Calendar.current, now = Date(), hour = c.component(.hour, from: now), day = c.component(.weekday, from: now)
        func at(_ days: Int, _ h: Int) -> Date { c.date(bySettingHour: h, minute: 0, second: 0, of: c.date(byAdding: .day, value: days, to: now) ?? now) ?? now }
        var l = [GoodTime(t: "In an hour", i: "clock", d: now.addingTimeInterval(3600), soon: 3600)]
        if Testing.still { l.insert(GoodTime(t: "In a moment", i: "clock", d: now.addingTimeInterval(12), soon: 12), at: 0) }
        if hour < 18 { l.append(GoodTime(t: "This evening", i: "moon", d: at(0, 19))) }
        l.append(GoodTime(t: "Tomorrow morning", i: "sunrise", d: at(1, 9))); l.append(GoodTime(t: "Tomorrow evening", i: "moon.stars", d: at(1, 19)))
        if let morning { l.append(GoodTime(t: "In their morning", i: "globe", d: morning, short: c.isDateInToday(morning) ? "" : "Tomorrow, ")) }
        if let around { l.append(GoodTime(t: "When they usually write", i: "bubble.left", d: around, short: c.isDateInToday(around) ? "" : "Tomorrow, ")) }
        if day != 6, day != 7 { let s = at(7 - day, 10); l.append(GoodTime(t: "On Saturday", i: "calendar", d: s, short: s.formatted(.dateTime.day().month(.abbreviated)) + ", ")) }
        return l
    }
}

/// When it should go. moving: one that's already set, for another time.
struct WhenView: View {
    let file: String, name: String, group: Bool
    var moving: Timed.One? = nil
    let done: (Date, Bool) -> Void
    @State private var d = Date().addingTimeInterval(3 * 3600)
    @State private var morning: Date? = nil
    @State private var around: Date? = nil
    @AppStorage("timedHold") private var hold = true
    var body: some View {
        List {
            if let moving { Section { Text(moving.words).lineLimit(3).foregroundStyle(Theme.dim) } }
            Section { ForEach(GoodTime.all(morning: morning, around: around)) { x in Button { done(x.when, hold && !group) } label: { HStack(spacing: 14) { Image(systemName: x.i).foregroundStyle(Theme.accent).frame(width: 26); Text(x.t).foregroundStyle(Theme.text); Spacer(); Text(x.said).font(.subheadline).foregroundStyle(Theme.dim) }.contentShape(.rect) } } }
            Section { DatePicker("Another time", selection: $d, in: Date()...); Button("Send it then") { done(d, hold && !group) }.accessibilityIdentifier("when-then") }
            if !group { Section { Toggle("Not if \(name) writes first", isOn: $hold).tint(Theme.toggle) } footer: { Text("Then it waits here, and you decide.") } }
        }.bar("Send it later").presentationDetents([.large]).task { let t: There? = await Core.shared.ask("thereIs", .str(file)); morning = t?.morning; if let a: Double = await Core.shared.ask("around", .str(file)), a > 0 { around = Date(timeIntervalSince1970: a / 1000) }; if let moving, moving.date > Date() { d = moving.date } }
    }
}

/// One that waits, above the message box.
struct TimedRow: View {
    let x: Timed.One
    /// (in the draft's own screen: which version it is, if it isn't the one shown)
    var title = "", inDraft = false
    let act: (String) -> Void
    var body: some View {
        Menu {
            if !x.late {
                Button(x.st == "unsure" ? "Send again" : "Send now", systemImage: "paperplane") { act("now") }
                Button("Another time", systemImage: "clock") { act("when") }
                if !inDraft { Button(x.steps == nil ? "Edit" : "Open the draft", systemImage: x.steps == nil ? "pencil" : "square.and.pencil") { act("edit") } }
            }
            Button(x.st.isEmpty ? "Call it off" : "Remove", systemImage: "xmark", role: .destructive) { act("off") }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: x.st.isEmpty ? "clock" : x.st == "held" ? "hand.raised" : "exclamationmark.circle.fill").foregroundStyle(x.st.isEmpty || x.st == "held" ? Theme.accent : Theme.red)
                if let p = x.pics.first { PicThumb(name: p, side: 38, called: x.names?.first) }
                VStack(alignment: .leading, spacing: 1) { Text(!title.isEmpty ? title : x.words).font(.subheadline).foregroundStyle(Theme.text).lineLimit(1); TimelineView(.periodic(from: .now, by: 20)) { _ in Text(x.said).font(.caption).foregroundStyle(x.st.isEmpty || x.st == "held" ? Theme.dim : Theme.red).lineLimit(2).multilineTextAlignment(.leading) } }
                Spacer(minLength: 0); Image(systemName: "ellipsis").foregroundStyle(Theme.dim)
            }.padding(.horizontal, 15).padding(.vertical, 9).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
        }.menuOrder(.fixed).buttonStyle(.plain).glassEffect(.regular.interactive(), in: .rect(cornerRadius: 20, style: .continuous)).accessibilityIdentifier("timed")
    }
}
