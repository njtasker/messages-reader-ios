import SwiftUI
import WidgetKit

/// What this phone keeps, and staying up to date. The words of every conversation are kept here, so they open straight away
/// with no connection; then the computer is asked what's changed, and tells the app about new messages while it's open.
@MainActor @Observable final class Store {
    static let shared = Store()
    enum Phase { case starting, connect, ready }
    enum Link { case checking, first, ok, offline }

    var phase = Phase.starting
    var link = Link.checking
    var list = ListData()
    /// How conversations look on the computer, and here: the same, but for what you've chosen on this phone.
    private(set) var theirs = Look()
    var look: Look { Prefs.shared.over(theirs) }
    var last: Date? = nil                         // when the computer last answered
    var sync = SyncInfo()
    var changed: [String: Int] = [:]        // conversation file → goes up when it changes (or its draft, or the settings)
    var again = false                       // disconnected by the computer
    var toast: Toast? = nil
    var path: [Place] = []                  // what's open
    var ways: [String: Bool]? = nil
    /// Can the computer send pictures that way? (By iMessage since 2.18, through the add-on in OpenBubbles.)
    func pictures(by way: String?) -> Bool { ways?[way == "discord" ? "pictures" : way == "instagram" ? "igpictures" : way == "imessage" ? "obpictures" : ""] == true }
    /// Files and videos too (Messages 2.38, Messages Phone 2.20). Instagram only takes photos.
    func files(by way: String?) -> Bool { way != "instagram" && pictures(by: way) && ways?["files"] == true && Net.shared.can.contains("files") }
    /// Claude on the computer: "ok", "none" (it isn’t there), "out" (not signed in) or "" (not known).
    var claude = ""

    struct SyncInfo: Equatable { var at: Date?, running = true, laptop = false, ui = ""
        /// Messages there can change a note, or who they are (2.45).
        var edits: Bool { has(45) }
        /// And put right a transcript, a picture's description or a call's summary (2.46).
        var fixes: Bool { has(46) }
        /// And comment on one message of a draft, say a comment is dealt with, or discard a draft (2.49).
        var drafts: Bool { has(49) }
        /// And mark somebody close, or with a response time, by itself (2.61).
        var close: Bool { has(61) }
        /// And star a message (2.81). Before that, it would take it for a comment.
        var stars: Bool { has(81) }
        /// Can it take a comment about several messages?
        var several: Bool { has(87) }
        /// And change what you've written about yourself (2.50).
        var me: Bool { has(50) && Net.shared.can.contains("me") }
        private func has(_ n: Int) -> Bool { let p = ui.split(separator: ".").compactMap { Int($0) }; return p.count > 1 && (p[0] > 2 || (p[0] == 2 && p[1] >= n)) } }
    struct Toast: Equatable { var text: String, id = UUID() }

    private var tags: [String: String] = [:]
    private var rev = ""
    /// Changes when anything in the archive does.
    var listing: String { rev }
    /// The last picture or recording that was fetched ahead.
    var got = ""
    func arrived(_ f: String) { got = f }
    private var loop: Task<Void, Never>?
    private var turn = 0
    /// The conversations are there to be asked for.
    @ObservationIgnored private var handed = false
    func ready() async { while !handed, phase != .connect { try? await Task.sleep(for: .milliseconds(15)) } }
    private var minute: Task<Void, Never>?
    private let dir: URL = {
        var u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("messages", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        var v = URLResourceValues(); v.isExcludedFromBackup = true; try? u.setResourceValues(v)
        return u
    }()
    private func file(_ n: String) -> URL { dir.appendingPathComponent(n.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "x") }
    /// A copy of a conversation's file to share: its details, notes and the messages of the last days (0: all of them).
    func copy(of f: String, days: Int) async -> URL? {
        guard let t = try? String(contentsOf: file("data/Conversations/" + f), encoding: .utf8), let x: String = await Core.shared.ask("excerpt", .str(t), .num(Double(days))) else { return nil }
        let to = FileManager.default.temporaryDirectory.appendingPathComponent("share", isDirectory: true).appendingPathComponent(f)
        do { try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true); try Data(x.utf8).write(to: to, options: [.atomic, .completeFileProtection]); return to } catch { return nil }
    }
    private func keep(_ d: Data, _ u: URL) { try? d.write(to: u, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }

    /* ------------------------------------------------------------ starting */
    func start() async {
        guard phase == .starting else { return }
        guard Net.shared.server != nil else { phase = .connect; return }
        // the list as it was last time, at once; then the conversations themselves
        if let d = try? Data(contentsOf: dir.appendingPathComponent("list")), let l = try? JSONDecoder().decode(ListData.self, from: d) { list = l }
        if let d = try? Data(contentsOf: dir.appendingPathComponent("look")), let l = try? JSONDecoder().decode(Look.self, from: d) { theirs = l }
        if let d = try? Data(contentsOf: dir.appendingPathComponent("tags")), let t = try? JSONDecoder().decode([String: String].self, from: d) { tags = t }
        let t = UserDefaults.standard.double(forKey: "last"); if t > 0 { last = Date(timeIntervalSince1970: t) }
        Outbox.shared.load(); phase = .ready
        let dir = dir, names = Array(tags.keys)
        let files: [(name: String, text: String)] = await Task.detached(priority: .userInitiated) {
            names.compactMap { n in (try? String(contentsOf: dir.appendingPathComponent(n.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "x"), encoding: .utf8)).map { (n, $0) } }
        }.value
        let had = Set(files.map(\.name)); for n in names where !had.contains(n) { tags[n] = nil }      // to be fetched again
        await Core.shared.tell("setLayout", .str(Prefs.shared.layout))
        if let m = try? String(contentsOf: emojiFile, encoding: .utf8) { await Core.shared.tell("setEmoji", .str(m)) }
        await Core.shared.setRead(UserDefaults.standard.string(forKey: "read") ?? "{}")
        if !files.isEmpty {
            // what's about to be looked at first: the conversation being opened, then the list from the top
            let l = list.online + list.rest + list.away
            let t0 = Date()
            await Core.shared.begin(files, order: path.map(\.file) + l.map(\.f)); handed = true
            await Core.shared.all(); Testing.note("read \(files.count) files in \(Int(Date().timeIntervalSince(t0) * 1000)) ms"); await redraw(all: true)
            if !path.isEmpty { bumpAll() }      // (names in a group come from other people's files)
        }
        handed = true
        Outbox.shared.start()
        follow()
    }

    /* ------------------------------------------------------------ staying up to date */
    func follow() {
        guard phase == .ready, loop == nil else { return }
        if Net.shared.servers.count > 1, link == .ok { link = .checking }      // (which of them answers now?)
        turn += 1; let mine = turn
        loop = Task { await run(); if turn == mine { loop = nil } }
        Keeper.shared.look()
        minute?.cancel(); minute = Task { while !Task.isCancelled { try? await Task.sleep(for: .seconds(60)); if !Task.isCancelled { await redraw() } } }
    }
    func pause() { turn += 1; loop?.cancel(); loop = nil; minute?.cancel(); minute = nil }
    /// Something was given to the computer that answers, and that isn't the one news is being waited for from.
    func other() { guard phase == .ready, Net.shared.servers.count > 1, following != Net.shared.server?.id else { return }; pause(); link = .checking; follow() }
    @ObservationIgnored private var following: String?
    /// Tries again now, rather than when it next would.
    func hurry() { guard phase == .ready, link == .offline else { return }; pause(); follow() }

    private struct Entry: Decodable { var p: String, s: Int64, t: Int64; var tag: String { "\(s)-\(t)" } }
    private struct Sync: Decodable { var at: Double?, ui: String?, laptop: Bool?, running: Bool?, send: [String: Bool]? }
    private struct Listing: Decodable { var rev: String, files: [Entry]?, sync: Sync?, can: [String]?, claude: String? }

    private func run() async {
        var hold = 0, tries = 0, refused = 0, quick = 0, missed = 0
        await ready()      // (what was kept is read in first)
        while !Task.isCancelled {
            do {
                if link != .ok { link = tags.isEmpty ? .first : .checking; await Net.shared.pick() }
                following = Net.shared.server?.id
                let asked = Date(), ok = try await once(hold)
                if Task.isCancelled { return }
                hold = ok ? 40 : 0; tries = 0; refused = 0
                // a file it couldn't have: asked for again, less and less often if it stays away
                missed = ok ? 0 : missed + 1; if !ok { try await Task.sleep(for: .seconds(min(60, 4 * missed))) }
                // whatever happens, never question after question without a pause
                quick = Date().timeIntervalSince(asked) < 1 ? quick + 1 : 0
                if quick > 3 { try await Task.sleep(for: .seconds(min(20, quick))) }
            } catch is CancellationError { return } catch NetError.out {
                // said once, it could be a computer that's just starting: being forgotten takes everything here with it
                refused += 1; hold = 0
                if refused >= 4 {
                    guard Net.shared.servers.count > 1, let s = Net.shared.server else { await forget(again: true); return }
                    Net.shared.remove(s.id); link = .checking; refused = 0; say("\(s.name) doesn’t let this phone in any more, so it’s been taken off"); continue      // (the other one has everything too)
                }
                try? await Task.sleep(for: .seconds(4))
            } catch {
                if Task.isCancelled { return }
                link = .offline; hold = 0; tries += 1
                if Net.shared.servers.count > 1, tries == 1 { continue }      // (the other computer, straight away)
                try? await Task.sleep(for: .seconds(min(30, 3 * tries)))
            }
        }
    }
    /// Asks once. hold: how long the computer may wait for something new before it answers.
    @discardableResult func once(_ hold: Int) async throws -> Bool {
        let d = try await Net.shared.get("/api/list?have=\(Net.value(rev))&wait=\(hold)", timeout: TimeInterval(hold + 20))
        guard let j = try? JSONDecoder().decode(Listing.self, from: d) else { throw NetError.lost }
        if let s = j.sync {
            sync = SyncInfo(at: (s.at ?? 0) > 0 ? Date(timeIntervalSince1970: s.at! / 1000) : nil, running: s.running ?? true, laptop: s.laptop ?? false, ui: s.ui ?? "")
            if s.send != ways { ways = s.send; await Core.shared.setSend((try? JSONEncoder().encode(s.send)).flatMap { String(data: $0, encoding: .utf8) } ?? "null"); bumpAll() }
        }
        if Set(j.can ?? []) != Net.shared.can { Net.shared.can = Set(j.can ?? []); UserDefaults.standard.set(j.can ?? [], forKey: "can") }
        if claude != j.claude ?? "" { claude = j.claude ?? "" }
        var ok = true
        if let l = j.files { ok = try await update(l); Keeper.shared.look() }
        if Task.isCancelled { throw CancellationError() }
        rev = ok ? j.rev : ""
        last = Date(); UserDefaults.standard.set(last!.timeIntervalSince1970, forKey: "last")
        if link != .ok { link = .ok; Net.shared.works(); Task { await emojiMap() }; Outbox.shared.pump(); Carrier.shared.pump(); Laters.shared.pump(); Keeper.shared.look(); Task { await Reminders.shared.follow() }; Task { await tell() } }
        return ok
    }
    private func update(_ l: [Entry]) async throws -> Bool {
        let want = Dictionary(l.map { ($0.p, $0.tag) }) { a, _ in a }
        // (Messages Phone before 2.23.2 lists the pictures in drafts too: they're not text, and reading them as text failed the whole sync)
        let todo = l.filter { tags[$0.p] != $0.tag && !$0.p.hasPrefix("data/Drafts/Files/") }.sorted { ($0.p == "data/prefs.json" ? Int64.max : $0.t) > ($1.p == "data/prefs.json" ? Int64.max : $1.t) }
        var missed = false
        for part in stride(from: 0, to: todo.count, by: 8).map({ Array(todo[$0..<min($0 + 8, todo.count)]) }) {
            let got: [(Entry, Data?)] = try await withThrowingTaskGroup(of: (Entry, Data?).self) { g in
                for e in part { let had = file(e.p); g.addTask { do { return (e, try await Net.shared.newer(Net.path(e.p), than: try? Data(contentsOf: had))) } catch NetError.said { return (e, nil) } } }
                return try await g.reduce(into: []) { $0.append($1) }
            }
            try Task.checkCancellation()
            var files: [(name: String, text: String)] = []
            for (e, d) in got { guard let d, let s = String(data: d, encoding: .utf8) else { missed = true; continue }; keep(d, file(e.p)); tags[e.p] = e.tag; files.append((e.p, s)) }
            await take(files, []); saveTags()
        }
        let lost = tags.keys.filter { want[$0] == nil }
        if !lost.isEmpty, !missed, l.contains(where: { $0.p.hasPrefix("data/Conversations/") }) {
            for n in lost { try? FileManager.default.removeItem(at: file(n)); tags[n] = nil }
            await take([], Array(lost))
        }
        if !lost.isEmpty { saveTags() }
        return !missed
    }
    /// Which picture draws which emoji, so they look as they do where they were sent (Discord's own, say). Once a month is plenty.
    private var emojiFile: URL { dir.appendingPathComponent("emoji-map") }
    @ObservationIgnored private var emojiAsked = false
    private func emojiMap() async {
        let d = (try? FileManager.default.attributesOfItem(atPath: emojiFile.path))?[.modificationDate] as? Date
        guard !emojiAsked, Wire.now.free || d == nil, d.map({ Date().timeIntervalSince($0) > 30 * 86400 }) ?? true else { return }
        emojiAsked = true; guard let m = try? await Net.shared.get("/emoji/map.json"), let t = String(data: m, encoding: .utf8) else { return }
        keep(m, emojiFile); await Core.shared.tell("setEmoji", .str(t)); await redraw(); bumpAll()
    }
    private func saveTags() { if let d = try? JSONEncoder().encode(tags) { keep(d, dir.appendingPathComponent("tags")) } }
    private func take(_ files: [(name: String, text: String)], _ lost: [String]) async {
        guard !files.isEmpty || !lost.isEmpty else { return }
        await Core.shared.load(files, gone: lost)
        let prefs = files.contains { $0.name == "data/prefs.json" }
        if prefs, let r: ReadState = await Core.shared.ask("tidyRead") { save(r) }
        for n in files.map(\.name) + lost { if let c = Names.conv(n) { bump(c) } else if let d = Names.draft(n) { bump(d + ".md") } else if let k = Names.talk(n) { bump("claude/" + k) } else if n == Names.me { bump("Me.md") } }
        if prefs { bumpAll() }
        await redraw(all: prefs)
        if prefs { Task { await Reminders.shared.follow() }; Task { await Timed.shared.follow() } }
    }
    func bump(_ f: String) { changed[f, default: 0] += 1 }
    private func bumpAll() { bump("*") }
    func tick(_ f: String) -> Int { changed[f, default: 0] + changed["*", default: 0] }

    /* ------------------------------------------------------------ the list */
    private struct ReadState: Codable { var read: [String: String] }
    private func save(_ r: ReadState) { if let d = try? JSONEncoder().encode(r.read) { UserDefaults.standard.set(String(data: d, encoding: .utf8), forKey: "read") } }
    func redraw(all: Bool = false) async {
        await Core.shared.all()
        if all, let l: Look = await Core.shared.ask("look") { if l != theirs { theirs = l; if let d = try? JSONEncoder().encode(l) { keep(d, dir.appendingPathComponent("look")) } } }
        if let l: ListData = await Core.shared.ask("list"), l != list { withAnimation(.snappy(duration: 0.25)) { list = l }; if let d = try? JSONEncoder().encode(l) { keep(d, dir.appendingPathComponent("list")) }; Task { await Handout.shared.write() } }
    }
    func seen(_ f: String) async {
        guard let r: ReadState = await Core.shared.ask("seen", .str(f)) else { return }
        save(r); await redraw(); Task { await tell() }
    }
    /// Unread again, from message i on (nil: their last): here, and on every device and in the app it came from.
    func unseen(_ f: String, from i: Int? = nil) async -> Bool {
        guard let r: Unseen = await Core.shared.ask("unseen", .str(f), i.map { .num(Double($0)) } ?? .null) else { say("There’s nothing of theirs to mark as unread"); return false }
        save(ReadState(read: r.read)); await redraw(); bump(f); Task { await tell() }; return true
    }
    private struct Unseen: Codable { var read: [String: String] }
    private struct Untold: Codable, Hashable { var f: String, u: JSONValue? }
    @ObservationIgnored private var telling = false
    /// Tells the computer what was read or marked unread here, and keeps trying until it has heard: also after the app was closed (core.js keeps what's untold).
    private func tell() async {
        guard !telling else { return }; telling = true; defer { telling = false }
        var said = Set<Untold>(), tries = 0
        while !Task.isCancelled, phase == .ready, let all: [Untold] = await Core.shared.ask("untold") {
            let l = all.filter { !said.contains($0) }; if l.isEmpty { return }
            var lost = false
            for x in l {
                do {
                    if let u = x.u { try await Net.shared.post("/api/set", ["what": .str("unread"), "file": .str(x.f), "value": u], timeout: 12) } else { try await Net.shared.post("/api/seen", ["file": .str(x.f)], timeout: 12) }
                    said.insert(x); if x.u != nil, let r: ReadState = await Core.shared.ask("told", .str(x.f)) { save(r) }
                } catch NetError.said { said.insert(x) } catch { lost = true; break }
            }
            if lost { tries += 1; try? await Task.sleep(for: .seconds(min(60, 3 * tries))) } else { tries = 0 }
        }
    }
    /// Tells the computer about something you've said about a conversation: whether it needs a reply, or hiding it.
    func set(_ what: String, _ f: String, _ arg: JSONValue) async {
        guard let b: [String: JSONValue] = await Core.shared.ask(what, .str(f), arg) else { return }
        await redraw(); bump(f)
        do { try await Net.shared.post("/api/set", b) } catch { say("That wasn’t saved: " + error.localizedDescription) }
    }
    func say(_ t: String) { withAnimation(.snappy) { toast = Toast(text: t) }; UIAccessibility.post(notification: .announcement, argument: t) }
    /// Which conversation is on screen (nil: none; the app closed: off), so the web app doesn't notify you about it.
    func front(_ f: String?, on: Bool = true) { Task { _ = try? await Net.shared.post("/api/front", ["on": .bool(on), "file": .str(f ?? "")]) } }

    func open(_ f: String, at i: Int? = nil) { let p = Place(file: f, at: i); if path.last?.file == f, i == nil { return }; path = [p] }

    /* ------------------------------------------------------------ leaving */
    func connected() async { again = false; phase = .starting; await start() }
    func forget(again: Bool) async {
        pause()
        let names = Array(tags.keys); await Core.shared.load([], gone: names)
        try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil).forEach { try? FileManager.default.removeItem(at: $0) }
        tags = [:]; rev = ""; handed = false; list = ListData(); path = []; changed = [:]; last = nil; ways = nil; link = .checking
        for k in ["read", "last", "typed", "out", "sizes", "spots", "can"] { UserDefaults.standard.removeObject(forKey: k) }
        Outbox.shared.clear(); Laters.shared.clear(); Timed.shared.forget(); Asker.shared.clear(); claude = ""; await Keeper.shared.forget(); await Media.shared.empty(); Meter.shared.forget(); Reminders.shared.forget(); Handout.shared.clear(); Shots.clear(); Net.shared.set(nil)
        self.again = again; phase = .connect
    }
    func disconnect() async { _ = try? await Net.shared.post("/api/unpair", [:], timeout: 8); await forget(again: false) }
}

struct Place: Hashable { var file: String, at: Int? = nil, q: String? = nil; var id = UUID() }

/// This phone's own choices. For how conversations look, nothing chosen means as on the computer.
@MainActor @Observable final class Prefs {
    static let shared = Prefs()
    private let d = UserDefaults.standard
    var size: Double { didSet { d.set(size, forKey: "size") } }
    var layout: String { didSet { d.set(layout, forKey: "layout"); Task { await Core.shared.tell("setLayout", .str(layout)); await Store.shared.redraw(all: true); Store.shared.bump("*") } } }
    var theme: String { didSet { d.set(theme, forKey: "theme") } }
    /// "on", "off", or as on the computer; and how strong they are, in % (-1: as there).
    var lines: String { didSet { d.set(lines, forKey: "lines") } }
    var lineOpacity: Double { didSet { d.set(lineOpacity, forKey: "lineOpacity") } }
    /// The space between messages, in % of the text's size (-1: as on the computer).
    var gap: Double { didSet { d.set(gap, forKey: "gap") } }
    var names: String { didSet { d.set(names, forKey: "names") } }
    /// Dark grey rather than black, in the dark.
    var grey: Bool { didSet { d.set(grey, forKey: "grey") } }
    func over(_ l: Look) -> Look { var l = l; if !lines.isEmpty { l.lines = lines == "on" }; if lineOpacity >= 0 { l.lineOpacity = lineOpacity }; if gap >= 0 { l.gap = gap }; if !names.isEmpty { l.names = names }; return l }
    var own: Bool { !layout.isEmpty || !theme.isEmpty || !lines.isEmpty || lineOpacity >= 0 || gap >= 0 || !names.isEmpty }
    /// The other way round: the computers look as this phone does. It follows them again once they do, so nothing jumps.
    func everywhere() async {
        var v: [String: JSONValue] = [:]; let s = Store.shared
        if !layout.isEmpty { v["layout"] = .str(layout == "bubbles" ? "classic" : layout) }; if !theme.isEmpty { v["theme"] = .str(theme) }; if !names.isEmpty { v["nameColors"] = .str(names) }
        if !lines.isEmpty { v["msgLines"] = .bool(lines == "on") }; if lineOpacity >= 0 { v["msgLineOpacity"] = .num(lineOpacity) }; if gap >= 0 { v["messageGap"] = .num(gap) }
        if let reads1, Net.shared.can.contains("reads") { v["markRead"] = .str(reads1) }; if let links1 { v["linkPreviews"] = .bool(links1) }; if let even1 { v["voiceLevel"] = .bool(even1) }; if let tones1 { v["trDetail"] = .bool(tones1) }; if let model1, model1 != "haiku" || Net.shared.can.contains("effort") { v["claudeModel"] = .str(model1) }; if let effort1, Net.shared.can.contains("effort") { v["claudeEffort"] = .str(effort1) }
        guard !v.isEmpty else { return }
        do { try await Net.shared.post("/api/set", ["what": .str("look"), "value": .obj(v)]) } catch { s.say("That didn’t reach your computer: " + error.localizedDescription); return }
        let want = over(s.theirs), l = layout.isEmpty ? s.theirs.theirs : layout == "bubbles" ? "classic" : layout, th = theme.isEmpty ? s.theirs.theme : theme
        for _ in 0..<40 { let t = s.theirs; if t.theirs == l, t.theme == th, t.lines == want.lines, t.lineOpacity == want.lineOpacity, t.gap == want.gap, t.names == want.names { asThere(); reads1 = nil; links1 = nil; even1 = nil; tones1 = nil; model1 = nil; effort1 = nil; s.say("Your computers look the same now"); return }; try? await Task.sleep(for: .milliseconds(500)) }
        s.say("Your computer has it. It shows there once Messages is open.")
    }
    func asThere() { layout = ""; theme = ""; lines = ""; lineOpacity = -1; gap = -1; names = "" }

    var lock: Bool { didSet { d.set(lock, forKey: "lock"); Task { await Handout.shared.write() } } }
    var haptics: Bool { didSet { d.set(haptics, forKey: "haptics") } }
    /// The version whose news has been read.
    var news: String { didSet { d.set(news, forKey: "news") } }
    /// These follow the computer until they're set differently here (nil: as there), and again once they're set the same.
    private var reads1: String? = UserDefaults.standard.string(forKey: "reads") { didSet { d.set(reads1, forKey: "reads") } }
    private var links1: Bool? { didSet { d.set(links1, forKey: "links") } }
    private var even1: Bool? { didSet { d.set(even1, forKey: "even") } }
    private var tones1: Bool? { didSet { d.set(tones1, forKey: "tones") } }
    private var model1: String? = UserDefaults.standard.string(forKey: "model") { didSet { d.set(model1, forKey: "model") } }
    private var effort1: String? = UserDefaults.standard.string(forKey: "effort") { didSet { d.set(effort1, forKey: "effort") } }
    /// How hard Claude thinks ("": as it sees fit), and which one answers.
    var effort: String { get { effort1 ?? Store.shared.theirs.effort } set { effort1 = newValue == Store.shared.theirs.effort ? nil : newValue } }
    static let models = [("opus", "Opus", "The best answers"), ("sonnet", "Sonnet", "Quicker"), ("haiku", "Haiku", "Quickest, uses the least")]
    static let efforts = [("", "Automatic"), ("low", "Low"), ("medium", "Medium"), ("high", "High"), ("xhigh", "Extra high"), ("max", "Max")]
    var how: String { (Self.models.first { $0.0 == model } ?? Self.models[0]).1 + (effort.isEmpty ? "" : " · " + ((Self.efforts.first { $0.0 == effort })?.1 ?? "") + " effort") }
    var model: String { get { model1 ?? Store.shared.theirs.model } set { model1 = newValue == Store.shared.theirs.model ? nil : newValue } }
    /// Links show their page's title and picture.
    /// When what's new counts as read: "look" (after a moment on screen), "open" (at once), "hand" (only when you say so).
    var reads: String { get { reads1 ?? Store.shared.theirs.reads } set { reads1 = newValue == Store.shared.theirs.reads ? nil : newValue } }
    var links: Bool { get { links1 ?? Store.shared.theirs.links } set { links1 = newValue == Store.shared.theirs.links ? nil : newValue; Store.shared.bump("*") } }
    /// Quiet voice messages louder, loud ones quieter.
    var even: Bool { get { even1 ?? Store.shared.theirs.even } set { even1 = newValue == Store.shared.theirs.even ? nil : newValue } }
    /// [laughs] and {um} in what's said in recordings.
    var tones: Bool { get { tones1 ?? Store.shared.theirs.tones } set { tones1 = newValue == Store.shared.theirs.tones ? nil : newValue } }
    var rate: Double { didSet { d.set(rate, forKey: "rate") } }

    /// Fetches everything there's room for, on Wi-Fi; how much that may be, in GB (0: all of it); videos too.
    var auto: Bool { didSet { d.set(auto, forKey: "auto") } }
    var limit: Double { didSet { d.set(limit, forKey: "limit") } }
    var videos: Bool { didSet { d.set(videos, forKey: "videos") } }
    /// Pictures on mobile data: "small", "all" of them as they are, or only with a "tap".
    var mobile: String { didSet { d.set(mobile, forKey: "mobile") } }
    private init() {
        news = Testing.still ? ProcessInfo.processInfo.environment["TEST_NEWS"] ?? News.now : d.string(forKey: "news") ?? ""
        size = d.object(forKey: "size") as? Double ?? 17; layout = d.string(forKey: "layout") ?? ""; theme = d.string(forKey: "theme") ?? ""
        lines = d.string(forKey: "lines") ?? ""; lineOpacity = d.object(forKey: "lineOpacity") as? Double ?? -1; gap = d.object(forKey: "gap") as? Double ?? -1; names = d.string(forKey: "names") ?? ""; grey = d.bool(forKey: "grey")
        lock = d.bool(forKey: "lock"); haptics = d.object(forKey: "haptics") as? Bool ?? true; rate = d.double(forKey: "rate"); even1 = d.object(forKey: "even") as? Bool; links1 = d.object(forKey: "links") as? Bool; tones1 = d.object(forKey: "tones") as? Bool
        auto = d.object(forKey: "auto") as? Bool ?? true; limit = d.object(forKey: "limit") as? Double ?? 10; videos = d.object(forKey: "videos") as? Bool ?? true; mobile = d.string(forKey: "mobile") ?? "small"
    }
}

@MainActor enum Buzz {
    static func tap() { if Prefs.shared.haptics { UIImpactFeedbackGenerator(style: .light).impactOccurred() } }
    static func thud() { if Prefs.shared.haptics { UIImpactFeedbackGenerator(style: .medium).impactOccurred() } }
    static func tick() { if Prefs.shared.haptics { UISelectionFeedbackGenerator().selectionChanged() } }
    static func good() { if Prefs.shared.haptics { UINotificationFeedbackGenerator().notificationOccurred(.success) } }
    static func bad() { if Prefs.shared.haptics { UINotificationFeedbackGenerator().notificationOccurred(.warning) } }
}

/// What the widgets and the share sheet get: names, the last words, and small pictures. Nothing else leaves the app.
@MainActor final class Handout {
    static let shared = Handout()
    private var busy = false, more = false, indexed: [String] = []
    func write() async {
        guard Shared.folder != nil else { return }
        if busy { more = true; return }
        busy = true; defer { busy = false }
        repeat {
            more = false; await Core.shared.all()      // (not only the ones read in so far)
            guard var w: WidgetData = await Core.shared.ask("widget"), let p: [SharePerson] = await Core.shared.ask("people") else { return }
            if Prefs.shared.lock { for i in w.recent.indices { w.recent[i].p = "" }; for i in w.online.indices { w.online[i].p = "" } }      // locked: who and when, not what was said
            IconMenu.write(w)
            Shared.write("widget.json", w); Shared.write("people.json", p)
            let names = p.map { $0.f + $0.n }; if names != indexed { indexed = names; await Spotlight.write(p) }
            for a in Set((w.online + w.recent).map(\.a) + p.prefix(30).map(\.a)) where !a.p.isEmpty {
                guard let u = Shared.folder?.appendingPathComponent(Shared.pictureName(a)), !FileManager.default.fileExists(atPath: u.path), let i = await Media.shared.image(a.p, 180) else { continue }
                try? i.jpegData(compressionQuality: 0.85)?.write(to: u, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            }
        } while more
        WidgetCenter.shared.reloadAllTimelines()
        Testing.note("handout \(Shared.folder?.path ?? "none") \((try? FileManager.default.contentsOfDirectory(atPath: Shared.folder?.path ?? "")) ?? [])")
    }
    func clear() { UIApplication.shared.shortcutItems = []; indexed = []; Spotlight.clear(); if let u = Shared.folder, let l = try? FileManager.default.contentsOfDirectory(at: u, includingPropertiesForKeys: nil) { for f in l where f.lastPathComponent.hasPrefix("av-") || ["widget.json", "people.json", "inbox.json"].contains(f.lastPathComponent) { try? FileManager.default.removeItem(at: f) } }; WidgetCenter.shared.reloadAllTimelines() }
}
