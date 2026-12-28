import SwiftUI

/// Things to say later, on their way to the computer. They're kept here until it has them, so one can be written down (or shared from another app)
/// with no signal, too.
@MainActor @Observable final class Laters {
    static let shared = Laters()
    struct One: Codable, Hashable, Identifiable { var id: String, file: String, text: String }
    private(set) var all: [One] = []
    @ObservationIgnored private var going = false
    private init() { if let d = UserDefaults.standard.data(forKey: "laters"), let l = try? JSONDecoder().decode([One].self, from: d) { all = l } }
    private func save() { UserDefaults.standard.set(try? JSONEncoder().encode(all), forKey: "laters") }
    func of(_ f: String) -> [One] { all.filter { $0.file == f } }
    func add(_ f: String, _ t: String) { all.append(One(id: Outbox.newID(), file: f, text: t)); save(); pump() }
    func remove(_ id: String) { all.removeAll { $0.id == id }; save() }
    func clear() { all = []; save() }
    /// One after another, whenever the computer can be reached. (One whose answer got lost goes again: there it's the same idea.)
    func pump() {
        guard !going, !all.isEmpty, Store.shared.phase == .ready, Store.shared.link == .ok, Store.shared.sync.fixes else { return }
        going = true
        Task {
            defer { going = false }
            while let x = all.first {
                var known = false, r = Asking.Answer(), out = false
                for _ in 0..<20 {
                    do { r = try await Asking.once(known ? ["id": .str(x.id), "known": .bool(true)] : ["id": .str(x.id), "kind": .str("draft"), "file": .str(x.file), "idea": .obj(["text": .str(x.text)]), "text": .str(x.text)]) } catch { out = true; break }
                    if r.state != "going" { break }; known = true; try? await Task.sleep(for: .seconds(2))
                }
                // not reached: again in a moment, unless the app knows by now that there's no computer (then it starts again when there is one)
                if out || r.state == "going" { try? await Task.sleep(for: .seconds(4)); if Store.shared.link == .ok, Store.shared.phase == .ready { continue }; return }
                remove(x.id)
                if r.state != "sent" { Outbox.shared.put(x.file, x.text); Store.shared.say("\(r.why) It’s in the message box instead.") }      // (nothing written is lost)
            }
        }
    }
}
