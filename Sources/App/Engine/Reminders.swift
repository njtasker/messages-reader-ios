import SwiftUI
import UserNotifications

/// Reminders to get back to someone, the same on every device: they're in the computers' shared settings (remind.js there). iOS keeps this
/// phone's own copy and shows it, so one that's here needs no computer and no connection when its time comes. Writing to them, on any
/// device, takes it away.
@MainActor @Observable final class Reminders: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Reminders()
    /// set: when it was made or moved (ms), so the newest wins. here: iOS has it. sent: the computer was told. seen: the computer has said it has it, so
    /// when it's gone from there, it was taken away or done.
    struct One: Codable, Hashable {
        var f = "", key = "", at = 0.0, ref: String? = nil, set: Double? = nil, here: Bool? = nil, sent: Bool? = nil, seen: Bool? = nil
        var date: Date { Date(timeIntervalSince1970: at) }; var due: Bool { at <= Date().timeIntervalSince1970 }
    }
    struct There: Codable, Hashable, Sendable { var f = "", at = 0.0, set = 0.0, ref = "", phone = 0, n = "" }
    /// One for each conversation at most: setting another moves it.
    private var all: [String: One] = [:]
    /// Taken away here, and when that one was set: until the computers know, they still say it's there.
    @ObservationIgnored private var gone: [String: Double] = [:]
    @ObservationIgnored private var busy = false
    @ObservationIgnored private var more = false
    @ObservationIgnored private var lost = false
    @ObservationIgnored private var tries = 0.0
    @ObservationIgnored private var later: Task<Void, Never>? = nil
    @ObservationIgnored private let centre = UNUserNotificationCenter.current()
    private override init() {
        super.init(); let d = UserDefaults.standard
        if let x = d.data(forKey: "reminders"), let l = try? JSONDecoder().decode([String: One].self, from: x) { all = l.filter { $0.value.at > Date().timeIntervalSince1970 - 30 * 86400 && ($0.value.set != nil || !$0.value.due) } }
        gone = d.dictionary(forKey: "remindersGone") as? [String: Double] ?? [:]
    }
    private func save() { UserDefaults.standard.set(try? JSONEncoder().encode(all), forKey: "reminders"); UserDefaults.standard.set(gone, forKey: "remindersGone") }
    private var shared: Bool { Net.shared.can.contains("remind") }
    /// Before the app has started: a tapped reminder may be why it's starting.
    func wake() { centre.delegate = self }
    /// Without a computer that knows about them, one is over when it has rung.
    func of(_ f: String) -> One? { guard let x = all[f], !x.due || x.seen == true else { return nil }; return x }

    /// key: the message it's about, if it's about one.
    func set(_ f: String, _ name: String, key: String, at: Date) async -> Bool {
        guard (try? await centre.requestAuthorization(options: [.alert, .sound])) == true else { Store.shared.say("Allow notifications for My Messages in the iPhone’s Settings first"); return false }
        let at = max(at, Date().addingTimeInterval(3))      // (a time that has just passed would never come)
        guard await ring(f, name, key: key, at: at) else { Store.shared.say("The reminder couldn’t be set"); return false }
        let ref: String = key.isEmpty ? "" : await Core.shared.ask("refOf", .str(f), .str(key)) ?? ""
        all[f] = One(f: f, key: key, at: at.timeIntervalSince1970, ref: ref, set: (Date().timeIntervalSince1970 * 1000).rounded(), here: true); gone[f] = nil; save()
        Store.shared.say("Reminder set for " + Self.when(at)); Task { await follow() }; return true
    }
    private func ring(_ f: String, _ name: String, key: String, at: Date) async -> Bool {
        let c = UNMutableNotificationContent(), hide = Prefs.shared.lock
        c.title = hide ? "Messages" : name; c.body = "You wanted to get back to \(hide ? "someone" : "this")"; c.sound = .default; c.userInfo = ["f": f, "key": key]; c.threadIdentifier = f
        let t = UNCalendarNotificationTrigger(dateMatching: Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: at), repeats: false)
        return (try? await centre.add(UNNotificationRequest(identifier: "remind " + f, content: c, trigger: t))) != nil
    }
    private func hush(_ f: String) { centre.removePendingNotificationRequests(withIdentifiers: ["remind " + f]) }
    func remove(_ f: String) { guard let x = all[f] else { return }; all[f] = nil; if x.sent == true || x.seen == true { gone[f] = x.set ?? 0 }; save(); hush(f); Task { await follow() } }
    /// It's open now, and its time had come: that's what it was for.
    func opened(_ f: String) { if let x = all[f], x.due { remove(f) } }
    func forget() { all = [:]; gone = [:]; save(); centre.removeAllPendingNotificationRequests(); centre.removeAllDeliveredNotifications() }

    /// This phone's and the computers' made the same: whenever news has come from them, and after a change here.
    func follow() async {
        guard shared else { return }; if busy { more = true; return }
        busy = true; lost = false; repeat { more = false; await compare() } while more; busy = false
        // (a moment without a connection, too short for the app to notice: it's told again until it has heard)
        if lost { tries += 1; later?.cancel(); later = Task { try? await Task.sleep(for: .seconds(min(120, 5 * tries))); if !Task.isCancelled { later = nil; await follow() } } } else { tries = 0 }
    }
    private func compare() async {
        guard let l: [There] = await Core.shared.ask("reminders") else { return }
        let there = Dictionary(l.map { ($0.f, $0) }, uniquingKeysWith: { a, _ in a }), may = await centre.notificationSettings().authorizationStatus == .authorized; var changed = false
        for (f, t) in gone { if let x = there[f], x.set <= t { await tell(f, nil) } else { gone[f] = nil; changed = true } }
        for x in l where x.set > (gone[x.f] ?? -1) {
            if let o = all[x.f], (o.set ?? 0) >= x.set { if (o.set ?? 0) == x.set, o.seen != true { all[x.f]?.seen = true; all[x.f]?.sent = true; changed = true }; if o.here == true || !may || o.due { continue } }
            // set or moved somewhere else (or notifications are only allowed since): it rings here too
            var n = One(f: x.f, at: x.at / 1000, ref: x.ref, set: x.set, sent: true, seen: true); hush(x.f)
            if !n.due, may, await ring(x.f, x.n, key: "", at: n.date) { n.here = true; if x.phone == 0 { await tell(x.f, n) } }
            all[x.f] = n; changed = true
        }
        for (f, o) in all where there[f] == nil {
            if o.seen == true { all[f] = nil; hush(f); changed = true } else if o.set != nil, o.sent != true, await tell(f, o) { all[f]?.sent = true; changed = true }
        }
        for (f, o) in all { if let x = there[f], let s = o.set, s > x.set, await tell(f, o) { all[f]?.sent = true; changed = true } }
        if changed { save() }
    }
    /// phone: the computers needn't notify this phone, as it rings by itself.
    @discardableResult private func tell(_ f: String, _ o: One?) async -> Bool {
        let v: JSONValue = o.map { .obj(["at": .num(($0.at * 1000).rounded()), "set": .num($0.set ?? 0), "ref": .str($0.ref ?? ""), "phone": .bool($0.here == true)]) } ?? .null
        do { try await Net.shared.post("/api/set", ["what": .str("remind"), "file": .str(f), "value": v]); return true } catch NetError.said { return false } catch { lost = true; return false }
    }

    static func when(_ d: Date) -> String {
        let c = Calendar.current, t = d.formatted(date: .omitted, time: .shortened)
        if c.isDateInToday(d) { return t }; if c.isDateInTomorrow(d) { return "tomorrow, " + t }
        return d.formatted(.dateTime.weekday(.wide).day().month(.wide)) + ", " + t
    }
    // With completion handlers, not `async`: iOS insists that it's told on the main thread, and Swift's async kind doesn't (the app closed itself when a
    // reminder was tapped).
    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification, withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) { done([.banner, .list, .sound]) }
    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse, withCompletionHandler done: @escaping () -> Void) {
        let u = r.notification.request.content.userInfo, f = u["f"] as? String, key = u["key"] as? String ?? ""
        DispatchQueue.main.async { MainActor.assumeIsolated { if let f { Self.shared.go(f, key) } }; done() }
    }
    private func go(_ f: String, _ key: String) {
        let ref = all[f]?.ref ?? ""; if key.isEmpty, ref.isEmpty { Store.shared.open(f); return }
        Task { await Store.shared.start(); await Core.shared.all(); let i: Int = (key.isEmpty ? await Core.shared.ask("atRef", .str(f), .str(ref)) : await Core.shared.ask("whereIs", .str(f), .str(key))) ?? -1; Store.shared.open(f, at: i >= 0 ? i : nil) }
    }
}

/// When to be reminded.
struct RemindView: View {
    let file: String, name: String
    var key = "", words = ""
    @Environment(\.dismiss) private var dismiss
    @State private var d = Date().addingTimeInterval(3 * 3600)
    /// Nine in the morning where they are, if that's somewhere else.
    @State private var morning: Date? = nil
    private var there: Reminders.One? { Reminders.shared.of(file) }
    private struct Time: Identifiable { var t: String, i: String, d: Date, soon = 0.0, short = ""; var id: String { t }; var when: Date { soon > 0 ? Date().addingTimeInterval(soon) : d } }
    private var times: [Time] {
        let c = Calendar.current, now = Date(), hour = c.component(.hour, from: now), day = c.component(.weekday, from: now)
        func at(_ days: Int, _ h: Int) -> Date { c.date(bySettingHour: h, minute: 0, second: 0, of: c.date(byAdding: .day, value: days, to: now) ?? now) ?? now }
        var l = [Time(t: "In an hour", i: "clock", d: now.addingTimeInterval(3600), soon: 3600)]
        if Testing.still { l.insert(Time(t: "In a moment", i: "clock", d: now.addingTimeInterval(12), soon: 12), at: 0) }
        if hour < 18 { l.append(Time(t: "This evening", i: "moon", d: at(0, 19))) }
        l.append(Time(t: "Tomorrow morning", i: "sunrise", d: at(1, 9))); l.append(Time(t: "Tomorrow evening", i: "moon.stars", d: at(1, 19)))
        if let morning { l.append(Time(t: "In their morning", i: "globe", d: morning, short: c.isDateInToday(morning) ? "" : "Tomorrow, ")) }
        if day != 6, day != 7 { let s = at(7 - day, 10); l.append(Time(t: "On Saturday", i: "calendar", d: s, short: s.formatted(.dateTime.day().month(.abbreviated)) + ", ")) }
        return l
    }
    var body: some View {
        List {
            if !words.isEmpty { Section { Text(words).lineLimit(3).foregroundStyle(Theme.dim) } }
            Section { ForEach(times) { x in Button { put(x.when) } label: { HStack(spacing: 14) { Image(systemName: x.i).foregroundStyle(Theme.accent).frame(width: 26); Text(x.t).foregroundStyle(Theme.text); Spacer(); Text(x.short + x.d.formatted(date: .omitted, time: .shortened)).font(.subheadline).foregroundStyle(Theme.dim) }.contentShape(.rect) } } }
            Section { DatePicker("Another time", selection: $d, in: Date()...); Button("Remind me then") { put(d) } }
            if let there { Section { Button(there.due ? "Remove the reminder" : "Remove the reminder for \(Reminders.when(there.date))", role: .destructive) { Reminders.shared.remove(file); dismiss() } } }
        }.bar("Remind me about \(name)").presentationDetents([.large]).task { let t: There? = await Core.shared.ask("thereIs", .str(file)); morning = t?.morning }
    }
    private func put(_ d: Date) { Task { if await Reminders.shared.set(file, name, key: key, at: d) { Buzz.good(); dismiss() } } }
}
