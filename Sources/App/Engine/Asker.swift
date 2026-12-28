import SwiftUI

/// Asking Claude, on your own computer: it runs there (Messages Phone starts it, on your own plan), and can only read. The question goes to the
/// computer, the answer comes back bit by bit, and what was said is a file there, so it's in Messages on every device.
@MainActor @Observable final class Asker {
    static let shared = Asker()
    static let everyone = "Everyone.md"
    struct One: Codable, Equatable { var id: String, file: String, q: String, about = "", state = "going", text = "", doing = "", why = "", ver = -1, turn = -1, srv = "" }
    private struct How: Decodable { var state: String, why: String?, doing: String?, ver: Int?, turn: Int?, from: Int?, add: String? }
    /// What's being asked, by conversation; it stays until its answer has come with the file, or another is asked.
    private(set) var now: [String: One] = [:]
    /// What's being written, and which message it's about.
    var typed: [String: String] = [:]
    var about: [String: String] = [:]
    /// The one that's open.
    @ObservationIgnored var open: String? = nil
    @ObservationIgnored private var following: Set<String> = []
    private init() { if let d = UserDefaults.standard.data(forKey: "asker"), let l = try? JSONDecoder().decode([One].self, from: d) { for x in l { now[x.file] = x } } }
    private func save() { UserDefaults.standard.set(try? JSONEncoder().encode(Array(now.values)), forKey: "asker") }
    func going(_ f: String) -> Bool { now[f]?.state == "going" }
    func clear() { now = [:]; typed = [:]; about = [:]; save() }

    func ask(_ f: String, _ q: String) {
        let q = q.trimmingCharacters(in: .whitespacesAndNewlines); guard !q.isEmpty, !going(f) else { return }
        now[f] = One(id: Outbox.newID(), file: f, q: q, about: about[f] ?? "", srv: Net.shared.server?.id ?? ""); about[f] = nil; save(); follow(f)
    }
    func again(_ f: String) { guard var x = now[f], x.state != "going" else { return }; x = One(id: Outbox.newID(), file: f, q: x.q, about: x.about, srv: Net.shared.server?.id ?? ""); now[f] = x; save(); follow(f) }
    func forget(_ f: String) { now[f] = nil; save() }
    func stop(_ f: String) {
        guard let x = now[f], x.state == "going" else { return }
        now[f]?.state = "stopped"; now[f]?.doing = ""; save(); Task { _ = try? await Net.shared.post("/api/claude", ["stop": .str(x.id)], to: Net.shared.of(x.srv)) }
    }
    /// A new start: what was said is put away on the computer.
    func fresh(_ f: String) async { do { try await Net.shared.post("/api/claude", ["clear": .str(f)]); now[f] = nil; save() } catch NetError.said(let s) { Store.shared.say(s) } catch { Store.shared.say(error.localizedDescription) } }
    /// Those that were still being answered when the app was last used.
    func resume() { for (f, x) in now where x.state == "going" { follow(f) } }

    private func change(_ f: String, _ id: String, _ act: (inout One) -> Void) -> Bool { guard var x = now[f], x.id == id, x.state == "going" else { return false }; act(&x); now[f] = x; return true }
    private func follow(_ f: String) {
        guard let x = now[f], !following.contains(x.id) else { return }
        following.insert(x.id)
        Task {
            defer { following.remove(x.id) }
            var sent = x.ver >= 0, tries = 0; let srv = Net.shared.of(x.srv)
            while let y = now[f], y.id == x.id, y.state == "going" {
                do {
                    let h: How
                    if !sent {
                        // (the same id again if its answer got lost: it's asked once)
                        let more: String = f == Self.everyone ? await Core.shared.ask("latest") ?? "" : ""
                        let o = try await Net.shared.post("/api/claude", ["id": .str(y.id), "file": .str(f), "text": .str(y.q), "about": .str(y.about), "model": .str(Prefs.shared.model), "effort": .str(Prefs.shared.effort), "more": .str(more), "me": .bool(Store.shared.sync.me)], to: srv)
                        h = try JSONDecoder().decode(How.self, from: JSONEncoder().encode(o)); sent = true
                    } else {
                        h = try JSONDecoder().decode(How.self, from: await Net.shared.get("/api/claude?id=\(y.id)&ver=\(y.ver)&turn=\(y.turn)&have=\(y.text.utf16.count)&wait=25", timeout: 45, to: srv))
                    }
                    tries = 0
                    guard change(f, y.id, { z in
                        if let add = h.add { let had = Array(z.text.utf16.prefix(h.from ?? 0)); z.text = String(decoding: had, as: UTF16.self) + add }
                        z.ver = h.ver ?? z.ver; z.turn = h.turn ?? z.turn; z.doing = h.doing ?? ""; z.why = h.why ?? ""
                        if h.state == "gone" { z.state = "failed" } else { z.state = h.state }
                    }) else { return }
                    if h.state != "going" { save(); over(f); return }
                } catch NetError.said(let s) { _ = change(f, y.id) { $0.state = "failed"; $0.why = s }; save(); return }
                catch {
                    // no signal, or the app was put away for a moment: it goes on answering there meanwhile
                    tries += 1; if tries > (sent ? 40 : 3) { _ = change(f, y.id) { $0.state = "failed"; $0.why = sent ? "Your computer can’t be reached. If Claude has answered, it comes when it can." : "Can’t reach your computer. Is Tailscale on?" }; save(); return }
                    try? await Task.sleep(for: .seconds(min(8, Double(tries) * 1.5)))
                }
            }
        }
    }
    private func over(_ f: String) {
        guard let x = now[f], x.state == "done" else { return }
        if open == f { Buzz.good() } else { let n = Names.stem(f); Store.shared.say(f == Self.everyone ? "Claude has answered" : "Claude has answered about \(n)") }
    }
}
