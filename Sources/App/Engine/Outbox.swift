import SwiftUI

/// Something you've sent from here that hasn't shown up in the conversation yet.
struct Out: Codable, Identifiable, Equatable {
    var id = Outbox.newID(), batch = "", file = "", app = "", text = "", md = false
    var reply: Point? = nil, replyWho = "", replyWords = "", ref: String? = nil
    var at = Date().timeIntervalSince1970 * 1000, since = Date().timeIntervalSince1970 * 1000, ended = 0.0, n0 = 0
    var state = "waiting", why = "", known = false, asked = false, lost = false
    /// The computer that was asked: only that one knows whether it has gone, so it isn't asked of another.
    var srv: String? = nil
    /// Pictures that go with it (Pics), and whether that computer has them.
    var pics: [String]? = nil, up: Bool? = nil
}

/// The message box's words for one conversation.
struct Typed: Codable, Equatable { var t = "", re: ReplyTo? = nil, way: String? = nil, pics: [String]? = nil }
struct ReplyTo: Codable, Equatable { var to: Point, who: String, words: String, way: String, i: Int }

/// Writing. The phone never sends anything itself: it asks Messages on the computer, with an id for each message. The computer
/// only ever acts on an id once, so when an answer gets lost (no signal, the phone locked), asking again with the same id is
/// safe: nothing goes twice. Sending twice is worse than not sending.
@MainActor @Observable final class Outbox {
    static let shared = Outbox()
    private(set) var out: [Out] = []
    private(set) var typed: [String: Typed] = [:]
    private var pumping = false
    private var saving: Task<Void, Never>?
    private let tryFor = 10 * 60_000.0

    nonisolated static func newID() -> String { UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased() }
    private var now: Double { Date().timeIntervalSince1970 * 1000 }

    /// Before anything can be typed: what was in the message boxes, and on its way.
    func load() {
        let d = UserDefaults.standard
        if let x = d.data(forKey: "out"), let l = try? JSONDecoder().decode([Out].self, from: x) { out = l }
        if let x = d.data(forKey: "typed"), let l = try? JSONDecoder().decode([String: Typed].self, from: x) { typed = l }
        Pics.tidy(Set(out.flatMap { $0.pics ?? [] } + typed.values.flatMap { $0.pics ?? [] }))
    }
    func start() { takeShared(); pump() }
    func clear() { out = []; typed = [:]; Pics.tidy([]) }
    private func save() { UserDefaults.standard.set(try? JSONEncoder().encode(out), forKey: "out") }
    subscript(_ f: String) -> Typed {
        get { typed[f] ?? Typed() }
        set { typed[f] = newValue; saving?.cancel(); saving = Task { try? await Task.sleep(for: .milliseconds(300)); if !Task.isCancelled { keepTyped() } } }
    }
    func keepTyped() { UserDefaults.standard.set(try? JSONEncoder().encode(typed.filter { $0.value != Typed() }), forKey: "typed") }
    func put(_ f: String, _ text: String) { var x = self[f]; let had = x.t.trimmingCharacters(in: .whitespacesAndNewlines); x.t = had.isEmpty ? text : x.t + "\n" + text; self[f] = x }
    /// Things shared from other apps wait in the message box: they're never sent by themselves.
    func takeShared() {
        guard let l = Shared.read("inbox.json", as: [ShareItem].self), !l.isEmpty else { return }
        Shared.remove("inbox.json"); for x in l where x.later != true && !x.text.isEmpty { put(x.file, x.text) }; keepTyped()
        for x in l { if let p = x.pics { let u = Outgoing.take(p.compactMap { Shared.waiting($0) }); if !u.isEmpty { given[x.file] = (given[x.file] ?? []) + u } } }
        for x in l where x.later == true { Laters.shared.add(x.file, x.text) }
        if let f = l.last(where: { $0.later != true })?.file { Store.shared.open(f) } else { Store.shared.say("Kept for later") }
    }

    /// Photos shared from another app, for the message box of whoever was chosen (Composer takes them).
    var given: [String: [URL]] = [:]

    func mine(_ f: String) -> [Out] { out.filter { $0.file == f } }
    func failed(_ f: String) -> Bool { out.contains { $0.file == f && ($0.state == "failed" || $0.state == "unsure") } }

    /* ------------------------------------------------------------ sending */
    /// Drafts sent from here, by conversation: out of sight while the computer puts them away, so one can't go twice.
    /// Conversations whose draft has a version saved on the computer that isn't here yet.
    var draftDue: Set<String> = []
    var draftGone: [String: (n: Int, at: Date, w: String)] = [:]
    /// w: its messages. The same ones in a later version have gone too: one can arrive while it's being sent.
    func draftWent(_ f: String, _ n: Int, _ w: String) -> Bool { guard let g = draftGone[f], g.n == n || (n > g.n && !w.isEmpty && w == g.w) else { return false }; return out.contains { $0.file == f } || Date().timeIntervalSince(g.at) < 120 }
    func add(_ f: String, _ texts: [String], way: String, md: Bool, reply: ReplyTo?, refs: [String?], count: Int, pics: [String] = []) {
        let batch = Self.newID()
        for (i, t) in texts.enumerated() {
            var x = Out(); x.batch = batch; x.file = f; x.app = way; x.text = t; x.md = md; x.n0 = count
            if i == 0, !pics.isEmpty { x.pics = pics }
            if i == 0, let r = reply { x.reply = r.to; x.replyWho = r.who; x.replyWords = r.words }
            x.ref = i < refs.count ? refs[i] : nil
            out.append(x)
        }
        save(); pump()
    }
    private func change(_ id: String, _ f: (inout Out) -> Void) { if let i = out.firstIndex(where: { $0.id == id }) { f(&out[i]); save() } }
    private func end(_ id: String, _ state: String, _ why: String) {
        if state == "sent", let f = out.first(where: { $0.id == id })?.file { Reminders.shared.remove(f) }
        change(id) { $0.state = state; $0.why = why; $0.ended = now }
        if state == "sent" { Buzz.good() } else { Buzz.bad() }
    }
    func pump() {
        guard !pumping, Store.shared.phase == .ready else { return }
        pumping = true
        Task {
            defer { pumping = false }
            // a little longer to finish, if you leave the app while it's sending
            var bg = UIBackgroundTaskIdentifier.invalid
            let over = { if bg != .invalid { UIApplication.shared.endBackgroundTask(bg); bg = .invalid } }
            bg = UIApplication.shared.beginBackgroundTask(withName: "sending") { over() }
            defer { over() }
            while let k = out.firstIndex(where: { $0.state == "waiting" || $0.state == "sending" }) {
                let x = out[k]
                // several in a row (a draft) stop at the first that doesn't go
                if out[..<k].contains(where: { $0.batch == x.batch && ($0.state == "failed" || $0.state == "unsure") }) { end(x.id, "failed", "The one before it didn’t go."); continue }
                let mine = x.asked || x.known || x.lost      // it may have arrived: only the computer that was asked knows
                if !mine {
                    // with two computers, see which of them answers right now: once one has been asked, only that one can be asked again
                    if !(await Net.shared.pick()) { if now - x.since > tryFor { end(x.id, "failed", "Can’t reach either computer. Is Tailscale on?") } else { try? await Task.sleep(for: .seconds(1)) }; continue }
                    if x.srv != Net.shared.server?.id { change(x.id) { $0.srv = Net.shared.server?.id; $0.up = nil }; Store.shared.other() }
                }
                guard let to = mine ? (x.srv.map { Net.shared.of($0) } ?? Net.shared.server) : Net.shared.server else { end(x.id, "unsure", "The computer that was asked isn’t connected any more."); continue }
                do {
                    // its pictures first: until they're all there, nothing has been asked
                    if let l = x.pics, !x.known, out.first(where: { $0.id == x.id })?.up != true { for (n, p) in l.enumerated() { try await Net.shared.picture(Pics.at(p), x.id, n + 1, to: to) }; change(x.id) { $0.up = true } }
                    // before a draft's first message goes, the computer checks that every reply after it can be made (Messages 2.68.2)
                    let then: [JSONValue] = out[..<k].contains { $0.batch == x.batch } ? [] : out[(k + 1)...].filter { $0.batch == x.batch }.compactMap { $0.ref.map { .str($0) } }
                    let r = try await Asking.once(to: to, x.known ? ["id": .str(x.id), "known": .bool(true)] : ["id": .str(x.id), "kind": .str("send"), "file": .str(x.file), "app": .str(x.app), "text": .str(x.text), "md": .bool(x.md), "reply": x.reply.map { .of($0) } ?? .null, "ref": x.ref.map { .str($0) } ?? .null, "then": .arr(then), "pics": .num(Double(x.pics?.count ?? 0)), "names": .arr((x.pics ?? []).map { .str(Pics.called($0)) })])
                    change(x.id) { $0.since = now }
                    if r.state == "going" { change(x.id) { $0.known = true; $0.state = "sending" }; continue }
                    if r.state == "sent", !r.why.isEmpty { Store.shared.say("Sent, but " + r.why) }
                    end(x.id, r.state, r.why)
                } catch {
                    // no answer: it may or may not have reached the computer. The same id again finds out, or sends it now
                    if case NetError.out = error { return }
                    if case NetError.said(let why) = error { end(x.id, "failed", why); continue }
                    let there = x.pics == nil || out.first { $0.id == x.id }?.up == true
                    if now - x.since > tryFor { change(x.id) { $0.lost = true }; end(x.id, x.known ? "unsure" : "failed", x.known ? "Your computer stopped answering." : "Can’t reach your computer. Is Tailscale on?"); continue }
                    if case NetError.never = error, !x.asked, !x.known, Net.shared.servers.count > 1 {} else if there { change(x.id) { $0.asked = true } }
                    try? await Task.sleep(for: .seconds(2.5))
                }
            }
        }
    }
    func retry(_ id: String) {
        guard let k = out.firstIndex(where: { $0.id == id }) else { return }
        let b = out[k].batch
        for i in k..<out.count where out[i].batch == b && out[i].state == "failed" {
            if !out[i].lost { out[i].id = Self.newID(); out[i].up = nil; out[i].known = false; out[i].asked = false }      // (one that got lost keeps its id: it may have arrived)
            out[i].lost = false; out[i].state = "waiting"; out[i].since = now; out[i].why = ""
        }
        save(); pump()
    }
    func sendAgain(_ id: String, count: Int) {
        change(id) { let n = $0; var x = Out(); x.batch = n.batch; x.file = n.file; x.app = n.app; x.text = n.text; x.md = n.md; x.reply = n.reply; x.replyWho = n.replyWho; x.replyWords = n.replyWords; x.ref = n.ref; x.pics = n.pics; x.n0 = count; $0 = x }
        pump()
    }
    /// keep: its pictures go back in the message box.
    func drop(_ id: String, keep: Bool = false) { if !keep { Pics.drop(out.first { $0.id == id }?.pics ?? []) }; out.removeAll { $0.id == id }; save() }

    private struct Settle: Encodable { var id, app, text, state: String, md, reply, lost: Bool, n0: Int, at, ended: Double, pics: Int }
    private struct Came: Decodable { var id: String, f: [String] }
    /// The real ones have arrived: ours go.
    func settle(_ f: String) async {
        let l = mine(f); if l.isEmpty { return }
        let came: [Came] = await Core.shared.ask("settle", .str(f), .of(l.map { Settle(id: $0.id, app: $0.app, text: $0.text, state: $0.state, md: $0.md, reply: $0.reply != nil, lost: $0.lost, n0: $0.n0, at: $0.at, ended: $0.ended, pics: $0.pics?.count ?? 0) })) ?? []
        // the pictures are here already, just as they were sent: they needn't come back from the computer
        for c in came { if let p = l.first(where: { $0.id == c.id })?.pics { if c.f.count == p.count { for (a, b) in zip(p, c.f) where Media.shared.kept(b) == nil && (a as NSString).pathExtension == (b as NSString).pathExtension.lowercased() { _ = Media.shared.put(Pics.at(a), b) } }; Pics.drop(p) } }
        let gone = came.map(\.id)
        if !gone.isEmpty { out.removeAll { gone.contains($0.id) }; save() }
    }
}

/// Requests to Messages on the computer.
enum Asking {
    struct Answer { var state = "", why = "" }
    static func once(to: Server? = nil, _ b: [String: JSONValue], timeout: TimeInterval = 35) async throws -> Answer {
        do {
            let r = try await Net.shared.post("/api/ask", b, timeout: timeout, to: to)
            var a = Answer(); if case .str(let s)? = r["state"] { a.state = s }; if case .str(let s)? = r["why"] { a.why = s }
            if a.state.isEmpty { throw NetError.lost }
            return a
        } catch NetError.said(let why) { return Answer(state: "failed", why: why) }
    }
    /// Notes and comments whose answer never came: they may have arrived, so saving the same words again uses the same id, and can't save them twice.
    @MainActor private static var lost: [String: (id: String, srv: Server?)] = [:]
    @MainActor private static func again(_ what: String) -> (id: String, srv: Server?)? { lost.removeValue(forKey: what) }
    @MainActor private static func keep(_ what: String, _ id: String, _ srv: Server?) { if !what.isEmpty { lost[what] = (id, srv) } }
    /// Asks until there's an answer (the same id each time, so it's done once): notes, comments, reactions, drafts.
    static func sure(_ kind: String, _ file: String, _ more: [String: JSONValue], giveUp: Double = 45) async -> Answer {
        guard kind == "draft", more["messages"] != nil || more["react"] != nil else { return await asked(kind, file, more, giveUp: giveUp) }
        // a new version: until it has come back here, the one shown isn't the newest, and can't be sent
        let was = await version(file), a = await asked(kind, file, more, giveUp: giveUp)
        if a.state == "sent", await version(file) == was {
            _ = await MainActor.run { Outbox.shared.draftDue.insert(file) }
            Task { @MainActor in
                let t = Date(); var seen = -1
                while Date().timeIntervalSince(t) < 20 { let k = Store.shared.tick(file); if k != seen { seen = k; if await version(file) != was { break } }; try? await Task.sleep(for: .milliseconds(250)) }
                Outbox.shared.draftDue.remove(file)
            }
        }
        return a
    }
    /// The number of the newest version of a draft that's here.
    static func version(_ file: String) async -> Int { let d: Draft? = await Core.shared.ask("draft", .str(file), .null); return d?.n ?? 0 }
    private static func asked(_ kind: String, _ file: String, _ more: [String: JSONValue], giveUp: Double) async -> Answer {
        let e = JSONEncoder(); e.outputFormatting = .sortedKeys
        let what = kind == "note" || kind == "comment" ? kind + "|" + file + "|" + ((try? e.encode(more)).flatMap { String(data: $0, encoding: .utf8) } ?? "") : ""
        let was = await again(what); if was == nil { await Net.shared.pick() }
        let id = was?.id ?? Outbox.newID(), srv = was?.srv ?? Net.shared.server, t0 = Date(); var known = false      // (always the same computer, as only that one knows whether it's done)
        while true {
            do {
                let r = try await once(to: srv, known ? ["id": .str(id), "known": .bool(true)] : more.merging(["id": .str(id), "kind": .str(kind), "file": .str(file)]) { $1 })
                if r.state != "going" { return r }
                known = true
            } catch {
                if case NetError.out = error { return Answer(state: "failed", why: error.localizedDescription) }
                if Date().timeIntervalSince(t0) > giveUp || Task.isCancelled { await keep(what, id, srv); return Answer(state: known ? "unsure" : "failed", why: "Can’t reach your computer.") }
                try? await Task.sleep(for: .seconds(2.5))
            }
        }
    }
    static func sync() async -> Answer { (try? await once(["id": .str(Outbox.newID()), "kind": .str("sync")], timeout: 40)) ?? Answer(state: "failed", why: "Can’t reach your computer.") }
}
