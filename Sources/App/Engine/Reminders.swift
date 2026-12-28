import SwiftUI
import UserNotifications

/// Reminders to get back to someone, set on this phone. iOS keeps them and shows them, so they need no computer and no connection.
/// Writing to them from here first takes the reminder away.
@MainActor @Observable final class Reminders: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Reminders()
    struct One: Codable, Hashable { var f = "", key = "", at = 0.0; var date: Date { Date(timeIntervalSince1970: at) } }
    /// One for each conversation at most: setting another moves it.
    private var all: [String: One] = [:]
    @ObservationIgnored private let centre = UNUserNotificationCenter.current()
    private override init() {
        super.init()
        if let d = UserDefaults.standard.data(forKey: "reminders"), let l = try? JSONDecoder().decode([String: One].self, from: d) { all = l.filter { $0.value.at > Date().timeIntervalSince1970 } }
    }
    private func save() { UserDefaults.standard.set(try? JSONEncoder().encode(all), forKey: "reminders") }
    /// Before the app has started: a tapped reminder may be why it's starting.
    func wake() { centre.delegate = self }
    func of(_ f: String) -> One? { guard let x = all[f], x.at > Date().timeIntervalSince1970 else { return nil }; return x }

    /// key: the message it's about, if it's about one.
    func set(_ f: String, _ name: String, key: String, at: Date) async -> Bool {
        guard (try? await centre.requestAuthorization(options: [.alert, .sound])) == true else { Store.shared.say("Allow notifications for My Messages in the iPhone’s Settings first"); return false }
        let at = max(at, Date().addingTimeInterval(3)), c = UNMutableNotificationContent()      // (a time that has just passed would never come)
        c.title = Prefs.shared.lock ? "Messages" : name; c.body = "You wanted to get back to \(Prefs.shared.lock ? "someone" : "this")"; c.sound = .default; c.userInfo = ["f": f, "key": key]; c.threadIdentifier = f
        let t = UNCalendarNotificationTrigger(dateMatching: Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: at), repeats: false)
        do { try await centre.add(UNNotificationRequest(identifier: "remind " + f, content: c, trigger: t)) } catch { Store.shared.say("The reminder couldn’t be set"); return false }
        all[f] = One(f: f, key: key, at: at.timeIntervalSince1970); save(); Store.shared.say("Reminder set for " + Self.when(at)); return true
    }
    func remove(_ f: String) { guard all[f] != nil else { return }; all[f] = nil; save(); centre.removePendingNotificationRequests(withIdentifiers: ["remind " + f]) }
    func forget() { all = [:]; save(); centre.removeAllPendingNotificationRequests(); centre.removeAllDeliveredNotifications() }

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
        if key.isEmpty { Store.shared.open(f); return }
        Task { await Store.shared.start(); await Core.shared.all(); let i: Int = await Core.shared.ask("whereIs", .str(f), .str(key)) ?? -1; Store.shared.open(f, at: i >= 0 ? i : nil) }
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
            if let there { Section { Button("Remove the reminder for \(Reminders.when(there.date))", role: .destructive) { Reminders.shared.remove(file); dismiss() } } }
        }.bar("Remind me about \(name)").presentationDetents([.large]).task { let t: There? = await Core.shared.ask("thereIs", .str(file)); morning = t?.morning }
    }
    private func put(_ d: Date) { Task { if await Reminders.shared.set(file, name, key: key, at: d) { Buzz.good(); dismiss() } } }
}
