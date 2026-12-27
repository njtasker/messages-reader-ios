import Foundation
import MetricKit

/// What went wrong lately, to be shared from Settings if you like: crashes and freezes (iOS tells the app at its next start), and
/// answers it couldn't read. Only the app's own workings are in it, no messages, and it never leaves the phone by itself.
final class Trouble: NSObject, MXMetricManagerSubscriber, @unchecked Sendable {
    static let shared = Trouble()
    private let queue = DispatchQueue(label: "trouble")
    let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("trouble.txt")
    var any: Bool { FileManager.default.fileExists(atPath: file.path) }

    func begin() {
        MXMetricManager.shared.add(self)
        NSSetUncaughtExceptionHandler { e in Trouble.shared.write("Stopped: \(e.name.rawValue). \(Trouble.quiet(String((e.reason ?? "").prefix(600))))\n" + e.callStackSymbols.prefix(25).joined(separator: "\n")) }
    }
    func note(_ t: String) { let q = Self.quiet(t); queue.async { self.write(q) } }
    /// An error can quote what it tripped over, so anything quoted is left out.
    static func quiet(_ t: String) -> String { t.replacing(/[“"'‘][^”"'’\n]{1,2000}[”"'’]/, with: "“…”") }
    /// iOS's own report is JSON, all of it in quotes: only the quotes inside its values go.
    private static func json(_ d: Data) -> String { (String(data: d, encoding: .utf8) ?? "").replacing(/\\"(?:[^"\\]|\\[^"])*\\"/, with: "…") }
    private func report(_ t: String, _ j: Substring) { queue.async { self.write(t + "\n" + j) } }
    func clear() { queue.async { try? FileManager.default.removeItem(at: self.file) } }
    private func write(_ t: String) {
        let b = Bundle.main.infoDictionary, v = "\(b?["CFBundleShortVersionString"] ?? "") (\(b?["CFBundleVersion"] ?? "")), iOS \(ProcessInfo.processInfo.operatingSystemVersionString)"
        var s = (try? String(contentsOf: file, encoding: .utf8)) ?? "What went wrong in My Messages. There are no messages in this.\n"
        if s.count > 400_000 { s = String(s.suffix(200_000)) }
        s += "\n--- \(Date().formatted(.iso8601)) · \(v)\n\(t)\n"
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data(s.utf8).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    func didReceive(_ l: [MXDiagnosticPayload]) {
        for p in l {
            for c in p.crashDiagnostics ?? [] { report("Crash: \(c.terminationReason ?? "") signal \(c.signal ?? 0) exception \(c.exceptionType ?? 0)", Self.json(c.jsonRepresentation()).prefix(60_000)) }
            for h in p.hangDiagnostics ?? [] { report("Froze for \(h.hangDuration.description)", Self.json(h.jsonRepresentation()).prefix(20_000)) }
        }
    }
}
