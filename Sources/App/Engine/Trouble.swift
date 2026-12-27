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
        NSSetUncaughtExceptionHandler { e in Trouble.shared.write("Stopped: \(e.name.rawValue). \((e.reason ?? "").prefix(600))\n" + e.callStackSymbols.prefix(25).joined(separator: "\n")) }
    }
    func note(_ t: String) { queue.async { self.write(t) } }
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
            for c in p.crashDiagnostics ?? [] { note("Crash: \(c.terminationReason ?? "") signal \(c.signal ?? 0) exception \(c.exceptionType ?? 0)\n" + (String(data: c.jsonRepresentation(), encoding: .utf8) ?? "").prefix(60_000)) }
            for h in p.hangDiagnostics ?? [] { note("Froze for \(h.hangDuration.description)\n" + (String(data: h.jsonRepresentation(), encoding: .utf8) ?? "").prefix(20_000)) }
        }
    }
}
