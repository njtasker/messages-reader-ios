import SwiftUI
import UserNotifications

/// A free Apple account signs an app for 7 days, and AltStore signs it again by itself while the phone and the laptop are on the same Wi-Fi.
/// When that hasn't happened, the app would just stop opening one day: this says so in time.
enum Signed {
    /// When it stops opening. (Not known on a simulated iPhone, or from the App Store.)
    static let until: Date? = {
        #if DEBUG
        if let h = ProcessInfo.processInfo.environment["TEST_SIGNED"].flatMap(Double.init) { return Date(timeIntervalSinceNow: h * 3600) }
        #endif
        guard let u = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"), let d = try? Data(contentsOf: u),
              let a = d.range(of: Data("<?xml".utf8)), let b = d.range(of: Data("</plist>".utf8), in: a.lowerBound..<d.endIndex) else { return nil }
        let p = try? PropertyListSerialization.propertyList(from: Data(d[a.lowerBound..<b.upperBound]), options: [], format: nil)
        return (p as? [String: Any])?["ExpirationDate"] as? Date
    }()
    static var soon: Bool { until.map { $0.timeIntervalSinceNow < 2 * 86400 } ?? false }
    static var words: String { guard let u = until else { return "" }; return u.timeIntervalSinceNow < 3600 ? "It stops opening within the hour" : "It stops opening " + u.formatted(.relative(presentation: .named)) }

    /// A notification a day before, if notifications are allowed anyway (for reminders). Set again at every start: signing again moves it.
    static func warn() async {
        let c = UNUserNotificationCenter.current(); c.removePendingNotificationRequests(withIdentifiers: ["signed"])
        guard let u = until, await c.notificationSettings().authorizationStatus == .authorized else { return }
        let at = u.addingTimeInterval(-26 * 3600); guard at > Date() else { return }
        let n = UNMutableNotificationContent(); n.title = "My Messages stops opening tomorrow"; n.body = "Unless AltStore has signed it again since. Open AltStore, then My Apps → Refresh All, on your home Wi-Fi."
        try? await c.add(UNNotificationRequest(identifier: "signed", content: n, trigger: UNCalendarNotificationTrigger(dateMatching: Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: at), repeats: false)))
    }
}

struct SignedCard: View {
    @Environment(\.openURL) private var open
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "signature").font(.title3).foregroundStyle(Theme.cake).frame(width: 30)
            VStack(alignment: .leading, spacing: 2) { Text(Signed.words).font(.subheadline.weight(.semibold)); Text("AltStore hasn’t signed it again yet. At home: My Apps → Refresh All.").font(.footnote).foregroundStyle(Theme.dim) }.frame(maxWidth: .infinity, alignment: .leading)
            Button("Open") { if let u = URL(string: "altstore://") { open(u) { if !$0 { Store.shared.say("AltStore isn’t on this iPhone") } } } }.font(.subheadline.weight(.semibold)).buttonStyle(.bordered).buttonBorderShape(.capsule)
        }.padding(14).background(Theme.card, in: .rect(cornerRadius: 18)).accessibilityElement(children: .contain).accessibilityIdentifier("signed")
    }
}
