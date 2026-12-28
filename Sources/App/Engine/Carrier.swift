import SwiftUI

/// Takes screenshots on to the computer, one at a time. One whose answer got lost goes again: there it's the same file.
@MainActor final class Carrier {
    static let shared = Carrier()
    private var going = false, tried = Date.distantPast
    /// This computer can take them.
    static var can: Bool { Net.shared.can.contains("shots") }

    func add(_ pics: [URL], _ f: String) async {
        let n = await Task.detached { Shots.add(pics, file: f) }.value
        if n == 0 { Store.shared.say("Those couldn’t be read"); return }
        if Store.shared.link != .ok { Store.shared.say("They’ll go to your computer when it can be reached") }
        pump()
    }
    func pump() {
        guard !going, Self.can, Store.shared.phase == .ready else { return }
        let l = Shots.all(); guard !l.isEmpty else { return }
        going = true
        Task {
            defer { going = false }
            var n = 0
            for b in l {
                var to = b.file
                for k in 1...max(1, b.n) {
                    guard let u = Shots.place(b, k), FileManager.default.fileExists(atPath: u.path) else { continue }      // (gone already)
                    do { try await Net.shared.shot(u, to, b.id, k, b.at) } catch NetError.said where !to.isEmpty {
                        // that conversation has another name by now, say: they're kept all the same
                        to = ""; do { try await Net.shared.shot(u, to, b.id, k, b.at) } catch { return }
                    } catch { return }
                    try? FileManager.default.removeItem(at: u); n += 1
                }
                Shots.remove(b)
            }
            if n > 0 { Buzz.good(); Store.shared.say(n == 1 ? "The screenshot is on your computer. Ask Claude to add it." : "\(n) screenshots are on your computer. Ask Claude to add them.") }
        }
    }
}
