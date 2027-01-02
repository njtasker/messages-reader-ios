import SwiftUI

/// One open conversation.
@MainActor @Observable final class ThreadModel {
    let file: String
    var info: OpenInfo? = nil
    var rows: [Row] = []                 // oldest first
    var far = false
    var atEnd = true
    /// A message to translate, by iOS.
    var foreign: String? = nil
    /// How many of theirs came while you were reading further up.
    var fresh = 0
    var day = ""
    var dayOn = false
    /// How far through the conversation the screen is, and the handle on the right while it's dragged.
    var through = 1.0
    struct Scrub: Equatable { var at = 0.0, day = "" }
    var scrub: Scrub? = nil
    /// Reading mode: nothing but the messages, and nothing reacts to a touch but scrolling.
    var plain = false
    /// The text size, shown for a moment while it's being changed.
    var sizeNow: Int? = nil
    @ObservationIgnored private var sizeGone: Task<Void, Never>?
    /// Where you were reading when you left, further up: offered when you come back.
    var back: Spot? = nil
    @ObservationIgnored var reading: Spot? = nil
    var flash: String? = nil
    var busy = false
    var held: Held? = nil                      // the message whose menu is open
    var finding: Finding?
    var picked: Set<Int>?                // choosing several messages
    var sheet: Sheet? = nil
    var review: Reviewing? = nil
    var viewer: Viewing? = nil
    @ObservationIgnored weak var list: ThreadListView? = nil
    @ObservationIgnored private var from = 0
    @ObservationIgnored private var count = 0
    @ObservationIgnored private var new = -1
    @ObservationIgnored private var loading = false
    @ObservationIgnored private var again = false
    @ObservationIgnored private var started = false
    @ObservationIgnored private var base: [Row] = []

    struct Spot: Codable, Equatable { var i: Int, day: String, at = Date().timeIntervalSince1970 }
    private var spots: [String: Spot] { get { UserDefaults.standard.data(forKey: "spots").flatMap { try? JSONDecoder().decode([String: Spot].self, from: $0) } ?? [:] } set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "spots") } }
    struct Finding: Equatable { var q: String, name = "", hits: [Hit], at: Int }
    struct Held: Equatable { var row: Row, frame: CGRect, info: Info? }
    enum Sheet: Identifiable { case details, photos, draft, find, date, info(Info), comment(Info), fix(Info), emoji(Info), remind(Info?), words(String), share(String), file(URL), out([URL]), apple([URL]), bring, claude, page, when(Timed.One?), whenDraft(Draft), amend(Info, String); var id: String { switch self { case .amend: "amend"; case .page: "page"; case .when: "when"; case .whenDraft: "whenDraft"; case .details: "details"; case .photos: "photos"; case .draft: "draft"; case .find: "find"; case .date: "date"; case .info(let i): "i" + i.id; case .comment(let i): "c" + i.id; case .fix(let i): "f" + i.id; case .emoji(let i): "e" + i.id; case .remind: "remind"; case .words: "words"; case .share: "share"; case .file: "file"; case .out: "out"; case .bring: "bring"; case .claude: "claude"; case .apple: "apple" } } }
    struct Reviewing: Identifiable { let id = UUID(); var r: Review, pics: [String] = [], only: Bool, way: String, quick: Bool, hasDraft: Bool, go = "", later = false, check = false, done: (Answer) -> Void }
    /// (wait: not now, but in their morning: a reminder, or later: it's sent then. check: Claude looks at it first)
    enum Answer { case send, draft, no, wait, later, check }
    struct Viewing: Identifiable { let id = UUID(); var pics: [Pic], at: Int }

    init(file: String) { self.file = file }
    private let store = Store.shared, box = Outbox.shared, core = Core.shared
    private var f: JSONValue { .str(file) }
    private var mark: JSONValue { finding.map { .str($0.q) } ?? .null }
    var canReply: Bool { !(info?.way.isEmpty ?? true) }
    var actions: RowActions { RowActions(jump: { [weak self] i in self?.jump(i) }, photo: { [weak self] a, r in self?.photo(a, r) }, out: { [weak self] id, a in self?.out(id, a) }, info: { [weak self] r in self?.hold(r, .zero) }) }

    /* ------------------------------------------------------------ reading */
    /// q: the words searched for in every conversation, to go through them here.
    func start(at i: Int?, _ q: String?) async {
        guard !started else { return }; started = true; let t0 = Date(), was = core.spent
        await store.ready()
        if let i, let q, let l: [Hit] = await core.ask("find", f, .str(q)), let k = l.firstIndex(where: { $0.i == i }) { finding = Finding(q: q, name: "“\(q)”", hits: l, at: k) }
        await refresh(); Testing.note("opened \(count) messages in \(Int(Date().timeIntervalSince(t0) * 1000)) ms, \(Int(core.spent - was)) of them JavaScript")
        if let i { jump(i) } else if new < 0, let s = spots[file], s.i < count - 5, Date().timeIntervalSince1970 - s.at < 7 * 86400 {
            withAnimation(.snappy) { back = s }; Task { try? await Task.sleep(for: .seconds(9)); withAnimation { back = nil } }
        }
        look()
        store.front(file); Voice.shared.following = { [weak self] f in self?.afterwards(f) }
    }
    private func afterwards(_ f: String) -> String? {
        let l = rows.filter { $0.k == "m" }; guard let i = l.firstIndex(where: { ($0.at ?? []).contains { $0.f == f } }), i + 1 < l.count, l[i].me == l[i + 1].me else { return nil }
        return (l[i + 1].at ?? []).first { $0.k == "audio" }?.f
    }
    /// Loading more, and starting again after a change, take turns: together they could lose or repeat rows.
    @ObservationIgnored private var turn: Task<Void, Never>?
    private func inTurn(_ work: @escaping @MainActor () async -> Void) async { let was = turn, t = Task { await was?.value; await work() }; turn = t; await t.value }
    func refresh() async {
        if loading { again = true; return }
        loading = true; defer { loading = false }
        repeat { again = false; await inTurn { await self.reload() } } while again
    }
    private func reload() async {
        await box.settle(file)
        let typed = box[file]
        guard let o: OpenInfo = await core.ask("open", f, typed.way.map { .str($0) } ?? .null) else { if store.list.total > 0 { store.path.removeAll { $0.file == file } }; return }
        if count == 0 { new = await core.ask("newAt", f) ?? -1; from = max(0, o.count - 70); if new >= 0 { from = min(from, max(0, new - 20)) } }
        // a long way back is open: the latest part first, the rest after it
        let part = o.count - from > 900 && !base.isEmpty ? o.count - 300 : from
        guard let late: [Row] = await rows(part, o.count) else { return }
        if count > 0, o.count > count, !atEnd { fresh += late.filter { $0.k == "m" && $0.me != 1 && ($0.i ?? 0) >= count }.count }
        info = o; count = o.count
        if part > from { base = base.filter { ($0.i ?? -1) < part && $0.k != "n" } + late; await draw(); if let all = await rows(from, o.count) { base = all } } else { base = late }
        await draw()
    }
    private func rows(_ a: Int, _ b: Int) async -> [Row]? { await core.ask("rows", f, .num(Double(a)), .num(Double(b)), .num(Double(new)), mark) }
    /// What's on its way goes under the last message.
    func draw() async {
        var l = base
        for (k, x) in box.mine(file).enumerated() {
            guard let p: PendingLook = await core.ask("pending", f, .str(x.text), .bool(x.md), .str(x.app)) else { continue }
            var r = Row(); r.k = "o"; r.id = "o" + x.id; r.out = x.id; r.me = 1; r.b = p.b; r.j = p.j; r.p = p.p; r.a = p.a; r.s = p.s; r.lst = 1; r.st = x.state
            r.fst = k == 0 && !(base.last?.k == "m" && base.last?.me == 1) ? 1 : 0
            if let l = x.pics { r.at = l.map { Pics.picture($0) ? Att(k: "image", f: $0) : Att(k: "file", f: $0, d: Pics.called($0)) }; if x.text.isEmpty { r.b = [] } }
            if x.reply != nil { r.re = Quote(i: -1, s: x.replyWho, t: [Run(t: x.replyWords)], f: "") }
            r.t = x.state == "sent" ? "Sent by " + p.l : x.state == "failed" || x.state == "unsure" ? x.why : x.asked && store.link == .offline ? "Waiting for a connection…" : "Sending by " + p.l + "…"
            l.append(r)
        }
        var had: Set<String> = []; l = l.filter { had.insert($0.id).inserted }      // (the list can't have a row twice)
        if l != rows { rows = l }
    }
    func older() {
        guard !busy, from > 0, count > 0 else { return }
        busy = true
        Task { await inTurn { await self.earlier(max(0, self.from - 140)) }; busy = false }
    }
    private func earlier(_ at: Int) async { guard at < from, let l = await rows(at, from) else { return }; base = l + base; from = at; await draw() }

    /* ------------------------------------------------------------ going through what was found, and choosing messages */
    func find(_ x: Finding?) { let was = finding?.q; withAnimation(.snappy) { finding = x }; Task { if x?.q != was { await refresh() }; if let x, x.at < x.hits.count { jump(x.hits[x.at].i) } } }
    func next(_ by: Int) { guard var x = finding, !x.hits.isEmpty else { return }; x.at = (x.at + by + x.hits.count) % x.hits.count; Buzz.tick(); find(x) }
    func pick(_ i: Int?) { guard let i, picked != nil else { return }; Buzz.tick(); if picked!.contains(i) { picked!.remove(i) } else { picked!.insert(i) } }
    func shareCopy(_ days: Int) { let f = file; Task { if let u = await store.copy(of: f, days: days) { sheet = .file(u) } else { store.say("That couldn’t be copied") } } }
    func sharePicked() { let l = (picked ?? []).sorted(); guard !l.isEmpty else { return }; Task { if let t: String = await core.ask("copy", f, .of(l)) { sheet = .share(t) }; withAnimation(.snappy) { picked = nil } } }
    /// The chosen messages as one picture, looking as they do here. Your comments aren't in it.
    func picturePicked() {
        let want = picked ?? []; guard !want.isEmpty else { return }
        var l: [Row] = [], day: Row? = nil, was: Row? = nil
        for r in rows {
            if r.k == "d" { day = r } else if r.k == "m", let i = r.i, want.contains(i) {
                if let d = day { l.append(d); day = nil; was = nil }
                var x = r; x.cm = nil; if was == nil { x.ru = nil }; if was?.s != r.s || was?.me != r.me { x.fst = 1 }; l.append(x); was = r
            }
        }
        busy = true
        Task {
            let i = await Snapshot.picture(l, RowStyle(look: store.look, size: Prefs.shared.size, width: 390, group: info?.g == 1, links: Prefs.shared.links)); busy = false
            guard let i, let u = Outgoing.png(i) else { store.say("That’s too much for one picture"); return }
            Testing.keep(u); sheet = .out([u]); withAnimation(.snappy) { picked = nil }
        }
    }
    /// A comment about all the chosen messages (or the one).
    func commentPicked() { let l = (picked ?? []).sorted(); guard !l.isEmpty else { return }; guard l.count <= 60 else { store.say("Choose up to 60 messages to comment on"); return }; Task { if let x: Info = await core.ask("infoOf", f, .of(l)), x.comment == 1 { sheet = .comment(x) }; withAnimation(.snappy) { picked = nil } } }
    func copyPicked() { let l = (picked ?? []).sorted(); guard !l.isEmpty else { return }; Task { if let t: String = await core.ask("copy", f, .of(l)) { UIPasteboard.general.string = t; store.say(l.count == 1 ? "Copied" : "\(l.count) messages copied") }; withAnimation(.snappy) { picked = nil } } }

    func jump(_ i: Int) {
        Task {
            let i = await core.ask("shown", f, .num(Double(i))) ?? i
            if i < from + 15, from > 0 { await inTurn { await self.earlier(max(0, i - 60)) } }
            guard let r = base.last(where: { $0.i == i && ["m", "c", "s"].contains($0.k) }) ?? base.first(where: { ($0.i ?? -1) >= i }) else { return }
            try? await Task.sleep(for: .milliseconds(60))      // (the list has the new rows by then)
            list?.show(r.id); flash = r.id
            try? await Task.sleep(for: .milliseconds(1300)); if flash == r.id { withAnimation { flash = nil } }
        }
    }
    func scrubbed(_ x: Double) {
        if scrub == nil { Buzz.tap() }; scrub = Scrub(at: x, day: scrub?.day ?? day)
        Task { if let r: OnDate = await core.ask("dayAt", f, .num(x)), scrub != nil, scrub?.day != r.day { scrub?.day = r.day; Buzz.tick() } }
    }
    func scrubbed() {
        guard let s = scrub else { return }; through = s.at
        Task { if let r: OnDate = await core.ask("dayAt", f, .num(s.at)) { jump(r.i) }; try? await Task.sleep(for: .milliseconds(900)); if scrub == s || scrub?.at == s.at { withAnimation { scrub = nil } } }
    }
    func toDate(_ d: Date) {
        let s = d.formatted(.iso8601.year().month().day().timeZone(separator: .omitted)).prefix(10), c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        let day = c.year.map { String(format: "%04d-%02d-%02d", $0, c.month ?? 1, c.day ?? 1) } ?? String(s)
        Task { if let r: OnDate = await core.ask("onDate", f, .str(day)) { jump(r.i); if r.exact == 0 { store.say("Nothing on that day. This is " + r.day) } } }
    }
    /// What's unread is read once its end has been on screen for a moment (a glance for a few words, up to ten seconds for a lot), as on the computers.
    /// Not after you've marked it unread yourself: then when you next open it.
    @ObservationIgnored private var looking: Task<Void, Never>?
    @ObservationIgnored private var kept = false
    func look() {
        looking?.cancel()
        looking = Task {
            guard !kept, atEnd || rows.isEmpty, let ms: Int = await core.ask("lookFor", f, .str(Prefs.shared.reads)), ms >= 0 else { return }
            try? await Task.sleep(for: .milliseconds(ms)); if !Task.isCancelled, !kept, atEnd || rows.isEmpty, sheet == nil { await store.seen(file) }
        }
    }
    func lookAway() { looking?.cancel(); looking = nil }
    func reachedEnd() { fresh = 0; look() }
    func unread(from i: Int) { kept = true; lookAway(); Task { if await store.unseen(file, from: i) { await fromHere(); store.say("Marked as unread") } else { kept = false } } }
    /// The line above what's new, put where it belongs now.
    func fromHere() async { new = await core.ask("newAt", f) ?? -1; await refresh() }
    /// The app is in front again: what came meanwhile gets the line.
    func back(_ was: Bool) { Task { await store.ready(); if was, !kept, let i: Int = await core.ask("newAt", f), i >= 0 { new = i; await refresh() }; look() } }
    func stop() {
        lookAway()
        var l = spots; if let r = reading { l[file] = r } else if back == nil { l[file] = nil }; spots = l.filter { Date().timeIntervalSince1970 - $0.value.at < 7 * 86400 }
        store.front(nil); Voice.shared.following = nil; Voice.shared.stop(); if plain { UIApplication.shared.isIdleTimerDisabled = false }
    }
    func read(_ on: Bool) { withAnimation(.snappy) { plain = on }; UIApplication.shared.isIdleTimerDisabled = on; if on { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) } }
    func sized(_ n: Double) { sizeNow = Int(n); sizeGone?.cancel(); sizeGone = Task { try? await Task.sleep(for: .seconds(1)); if !Task.isCancelled { withAnimation { sizeNow = nil } } } }
    func goBack() { guard let s = back else { return }; withAnimation(.snappy) { back = nil }; Buzz.tap(); jump(s.i) }

    private func photo(_ a: Att, _ r: Row) {
        Task { if let l: [Pic] = await core.ask("pics", f) { let p = Array(l.reversed()); if let k = p.firstIndex(where: { $0.f == a.f && $0.i == r.i }) ?? p.firstIndex(where: { $0.f == a.f }) { viewer = Viewing(pics: p, at: k) } } }
    }

    /* ------------------------------------------------------------ one message */
    func hold(_ r: Row, _ frame: CGRect) {
        guard let i = r.i else { return }
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        Task { if let x: Info = await core.ask("info", f, .num(Double(i))) { if frame == .zero { sheet = .info(x) } else { withAnimation(.spring(duration: 0.32, bounce: 0.22)) { held = Held(row: r, frame: frame, info: x) } } } }
    }
    func reply(_ r: Row) { guard let i = r.i else { return }; Task { if let x: Info = await core.ask("info", f, .num(Double(i))), x.reply == 1 { reply(x) } } }
    func reply(_ x: Info) {
        var t = box[file]; t.re = ReplyTo(to: x.to, who: x.who, words: x.words, way: x.way, i: x.i)
        if !x.way.isEmpty, x.way != "sms", info?.ways.contains(where: { $0.id == x.way && $0.ok == 1 }) == true { t.way = x.way }
        withAnimation(.snappy(duration: 0.22)) { box[file] = t }
        NotificationCenter.default.post(name: .write, object: file); Task { await refresh() }
    }

    /// A sheet can only open once the last one has really gone.
    @ObservationIgnored private var gone: (() -> Void)?
    func sheetGone() { gone?(); gone = nil; look() }
    @ObservationIgnored var showing = false
    /// The message you're about to delete for everyone.
    var deleting: Info? = nil
    private func closed() async {
        guard showing || sheet != nil else { return }
        await withCheckedContinuation { c in var told = false; let go = { if !told { told = true; c.resume() } }; gone = go; sheet = nil; Task { try? await Task.sleep(for: .seconds(3)); go() } }
    }

    /* ------------------------------------------------------------ sending */
    private func ask(_ texts: [String], way: String, md: Bool, reacts: [(String, Int)], quick: Bool, pics: [String] = [], go: String = "") async -> Answer {
        guard let r: Review = await core.ask("review", f, .of(texts), .str(way), .arr(reacts.map { .obj(["emoji": .str($0.0), "i": .num(Double($0.1))]) }), .bool(md), .num(Double(pics.count))) else { return .no }
        if !r.long.isEmpty { store.say(r.long); return .no }
        if r.online == 0 && r.cost == 0 { return .send }
        await closed()
        return await withCheckedContinuation { c in var told = false; review = Reviewing(r: r, pics: pics, only: texts.isEmpty && pics.isEmpty, way: way, quick: quick, hasDraft: info?.draft != nil, go: go, later: !quick && (pics.isEmpty ? !texts.isEmpty : Timed.shared.canTake(pics)) && go != "Change it", check: go != "Change it" && r.online == 1 && !quick && !texts.isEmpty && store.claude == "ok" && Net.shared.can.contains("claude") && !Asker.shared.going(file)) { [weak self, file] a in
            if a == .later { self?.dawn = r.there?.morning }; if a == .check, !told { self?.check(r.texts) }; if !told { told = true; if a == .wait, let t = r.there { Task { _ = await Reminders.shared.set(file, r.short, key: "", at: t.morning) } }; c.resume(returning: a == .wait || a == .check ? .no : a) } } }
    }
    /// What's in the box stays there; Claude says what it thinks beside it.
    private func check(_ texts: [String]) {
        Asker.shared.ask(file, "Check this before I send it. Could any of it be misread or come across as cold? Keep it sounding like me. If something should change, suggest the smallest change.\n\n" + texts.map { "> " + $0.replacingOccurrences(of: "\n", with: "\n> ") }.joined(separator: "\n\n"))
        Task { try? await Task.sleep(for: .milliseconds(450)); sheet = .claude }
    }
    /// One at a time: a second tap while the first is still being looked over mustn't send it again.
    @ObservationIgnored private var sending = false
    /// Nine o'clock where they are, chosen when it was read again.
    @ObservationIgnored private var dawn: Date? = nil
    /// at: not now but then (Timed). hold: not if they write first.
    func send(at: Date? = nil, hold: Bool = true) async {
        guard !sending else { return }; sending = true; defer { sending = false }; var at = at, hold = hold
        let t = box[file], text = t.t.trimmingCharacters(in: .whitespacesAndNewlines); let pics = t.pics ?? []; guard !text.isEmpty || !pics.isEmpty, let way = info?.way, !way.isEmpty else { return }
        let some = pics.allSatisfy(Pics.picture) ? "Pictures" : "Files"
        if !pics.isEmpty, some == "Files" ? !store.files(by: way) : way != "discord" && !store.pictures(by: way) { store.say("\(some) can’t go that way from here: choose another, or take them out"); return }
        if at != nil, !Timed.shared.canTake(pics) { store.say("\(some) can’t wait for later until Messages on your computer is newer: send them now, or take them out"); return }
        switch await ask(text.isEmpty ? [] : [text], way: way, md: false, reacts: [], quick: false, pics: pics, go: at == nil ? "" : "Send it then") { case .send: break; case .later: at = dawn; hold = info?.g != 1; default: return }
        let words = way == "discord" ? (await core.ask("spell", .str(text), .str(way)) ?? text) : text      // (:name: is one of Discord's own emoji)
        if let at {
            guard await Timed.shared.set(Timed.One(f: file, app: way, l: info?.current?.l ?? "", t: text, raw: words, at: at.timeIntervalSince1970 * 1000, hold: hold ? 1 : 0, reply: t.re?.to, pics: pics)) else { Buzz.bad(); return }
            if box[file].t == t.t { box[file] = Typed(way: box[file].way) } else { box[file].re = nil; box[file].pics = nil }
            Buzz.good(); return
        }
        box.add(file, [words], way: way, md: false, reply: t.re, refs: [], count: count, pics: pics)
        if box[file].t == t.t { box[file] = Typed(way: box[file].way) } else { box[file].re = nil; box[file].pics = nil }
        Buzz.tap(); await draw(); list?.toEnd(true)
    }
    /// One that waits: now after all, another time, back in the box, or not.
    func timed(_ x: Timed.One, _ a: String) {
        if a == "when" { sheet = .when(x); return }
        if a == "edit", x.steps != nil, info?.draft != nil { sheet = .draft; return }      // (it still goes as it is, unless it's changed there)
        if a == "now", x.steps != nil || !x.pics.isEmpty { moved(x, Date(), false); return }      // a draft goes the same way as it would have then, and so do pictures: the computer has them
        Task {
            var back: [String] = []
            if a == "edit", !x.pics.isEmpty { guard let l = await Pics.back(x.pics, x.names) else { store.say("Its pictures couldn’t be fetched. Try again when you’re connected."); Buzz.bad(); return }; back = l }
            guard await Timed.shared.off(x) else { Pics.drop(back); Buzz.bad(); return }
            switch a {
            case "now": box.add(file, [x.raw], way: x.app, md: x.md == 1, reply: x.reply.map { ReplyTo(to: $0, who: "", words: "", way: x.app, i: -1) }, refs: [x.ref.isEmpty ? nil : x.ref], count: count); await draw(); list?.toEnd(true)
            case "edit": box.put(file, x.t); if !back.isEmpty { box[file].pics = Array(((box[file].pics ?? []) + back).prefix(Pics.most)) }; if box[file].way != x.app { box[file].way = x.app; await refresh() }; if let r = x.reply { box[file].re = ReplyTo(to: r, who: r.sender == "Me" ? "You" : r.sender, words: r.text, way: x.app, i: -1) }; NotificationCenter.default.post(name: .write, object: file)
            default: store.say(x.st.isEmpty ? "Called off" : "Removed")
            }
            Buzz.tap()
        }
    }
    func moved(_ x: Timed.One, _ at: Date, _ hold: Bool) { sheet = nil; var y = x; y.at = at.timeIntervalSince1970 * 1000; y.hold = hold ? 1 : 0; y.th = ""; Task { if await Timed.shared.set(y, instead: x.id) { Buzz.good() } else { Buzz.bad() } } }
    func sendDraft(_ d: Draft, at: Date? = nil, hold: Bool = true) async {
        guard !sending else { return }; sending = true; defer { sending = false }; var at = at, hold = hold
        let newest = await Asking.version(file); guard newest == d.n else { Buzz.bad(); store.say(newest == 0 ? "This draft has gone" : "A newer version has arrived. Have a look, then send it."); return }
        await closed()
        let rx = d.reacts.filter { $0.can == 1 && $0.done == 0 && $0.i >= 0 }
        guard !d.way.isEmpty || d.msgs.isEmpty, case let a = await ask(d.msgs.map(\.raw), way: d.way, md: d.md == 1, reacts: rx.map { ($0.id, $0.i) }, quick: false, go: at == nil ? "" : "Send it then") else { return }
        switch a { case .send: break; case .later: at = dawn; hold = info?.g != 1; default: return }
        let waits = Timed.shared.of(file).filter { $0.steps != nil }
        if let at {
            let l: [JSONValue] = rx.map { .obj(["kind": .str("react"), "app": .str($0.app), "emoji": .str($0.id), "to": $0.to.map { .of($0) } ?? .null]) } + d.msgs.map { .obj(["kind": .str("send"), "app": .str(d.way), "text": .str($0.raw), "md": .bool(d.md == 1), "ref": .str($0.re)]) }
            let one = Timed.One(f: file, app: d.way, l: d.wayL, t: d.msgs.first?.t ?? "", raw: d.msgs.first?.raw ?? "", md: d.md, at: at.timeIntervalSince1970 * 1000, hold: hold ? 1 : 0, draft: d.n, of: l.count, n: d.msgs.count, steps: .arr(l))
            for x in waits.dropFirst() { guard await Timed.shared.off(x) else { return } }
            if await Timed.shared.set(one, instead: waits.first?.id ?? "") { Buzz.good() } else { Buzz.bad() }
            return
        }
        for x in waits { guard await Timed.shared.off(x) else { Buzz.bad(); return } }      // now, instead of then
        box.draftGone[file] = (d.n, Date(), d.msgs.map(\.raw).joined(separator: "\n\n"))
        for r in rx {      // its reactions go first
            let a = await Asking.sure("react", file, ["app": .str(r.app), "to": r.to.map { .of($0) } ?? .null, "emoji": .str(r.id), "on": .bool(true), "inDraft": .bool(true)])
            if a.state != "sent" { box.draftGone[file] = nil; store.say("Stopped: \(r.e) didn’t go. \(a.why) The draft is as it was."); return }
        }
        if !d.msgs.isEmpty { box.add(file, d.msgs.map(\.raw), way: d.way, md: d.md == 1, reply: nil, refs: d.msgs.map { $0.re.isEmpty ? nil : $0.re }, count: count); await draw(); list?.toEnd(true) }
        Buzz.tap()
    }
    private func out(_ id: String, _ a: String) {
        switch a {
        case "retry": box.retry(id)
        case "again": box.sendAgain(id, count: count)
        case "edit": if let x = box.out.first(where: { $0.id == id }) { box.drop(id, keep: true); if let p = x.pics { box[file].pics = (box[file].pics ?? []) + p }; Task { box.put(file, x.md ? (await core.ask("review", f, .arr([.str(x.text)]), .str(x.app), .arr([]), .bool(true), as: Review.self)?.texts.first ?? x.text) : x.text.replacingOccurrences(of: "<a?:(\\w+):\\d+>", with: ":$1:", options: .regularExpression)); if let r = x.reply { box[file].re = ReplyTo(to: r, who: x.replyWho, words: x.replyWords, way: x.app, i: -1) }; NotificationCenter.default.post(name: .write, object: file) } }
        default: box.drop(id)
        }
        Task { await draw(); await store.redraw() }
    }

    /* ------------------------------------------------------------ reactions */
    /// straight: at once, even though there's a draft it could go in.
    /// Changes a message of yours where it was sent, or takes it back there for everyone (the computer does it, and keeps what it said).
    func amend(_ x: Info, _ t: String) async {
        guard let s: String = await core.ask("amended", f, .num(Double(x.i)), .str(t)) else { return }
        if s.isEmpty { sheet = nil; return }
        let a = x.am ?? Amend(app: "discord")
        guard await ask([s], way: a.app, md: a.app == "discord", reacts: [], quick: false, go: "Change it") == .send else { sheet = .amend(x, t); return }
        sheet = nil; await amending(x, ["text": .str(s)], "Changed on \(a.name)", "changed") { [weak self] in self?.sheet = .amend(x, t) }
    }
    func unsend(_ x: Info) async { let d = (x.am?.app ?? "discord") == "discord"; await amending(x, ["gone": .bool(true)], d ? "Deleted on Discord. It’s kept here." : "Unsent. It’s kept here.", d ? "deleted" : "unsent") }
    private func amending(_ x: Info, _ o: [String: JSONValue], _ done: String, _ what: String, failed: () -> Void = {}) async {
        let a = x.am ?? Amend(app: "discord"); store.say(what == "deleted" ? "Deleting it on Discord…" : what == "unsent" ? "Unsending it…" : "Changing it on \(a.name)…")
        let r = await Asking.sure("amend", file, o.merging(["app": .str(a.app), "to": .of(x.to)]) { $1 })
        if r.state == "sent" { Buzz.good(); store.say(done) } else { Buzz.bad(); store.say((r.state == "unsure" ? "It may have been \(what): look in \(a.name). " : "Not \(what). ") + r.why); if r.state != "unsure" { failed() } }
    }
    /// On or off, drawn at once; the computer writes it in the conversation's file, and its copy follows.
    func star(_ x: Info) async {
        let on = x.star != 1
        if let k = base.firstIndex(where: { $0.i == x.i && $0.k == "m" && $0.id == x.key }) { base[k].str = on ? 1 : nil; await draw() }
        if await !Saver.go("comment", file, ["to": .of(x.to), "star": .bool(on), "text": .str("star")], done: on ? "Starred" : "Star taken off") { await refresh() }
    }
    func react(_ x: Info, _ e: Emo, straight: Bool = false) async {
        guard !x.react.isEmpty else { return }
        let have = x.mine.contains(e.id)
        if !straight, x.held.contains(e.id) { await hold(x, e, false); return }
        if !straight, !have, x.hasDraft == 1 { await hold(x, e, true); return }
        if !have { switch await ask([], way: x.react, md: false, reacts: [(e.id, x.i)], quick: true) { case .no, .wait, .later, .check: return; case .draft: await hold(x, e, true); return; case .send: break } }
        // drawn at once; the computer's own copy follows
        if let k = base.firstIndex(where: { $0.i == x.i && $0.k == "m" && $0.id == x.key }) {
            var l = base[k].rx ?? []
            if have { l = l.compactMap { var r = $0; if r.id == e.id { r.n -= 1; r.me = 0; return r.n > 0 ? r : nil }; return r } } else {
                if x.react != "discord" { l = l.compactMap { var r = $0; if r.me == 1 { r.n -= 1; r.me = 0; return r.n > 0 ? r : nil }; return r } }
                if let j = l.firstIndex(where: { $0.id == e.id }) { l[j].n += 1; l[j].me = 1; l[j].pend = 1 } else { l.append(Reaction(e: e.e, id: e.id, img: e.img, n: 1, me: 1, w: ["You"], pend: 1)) }
            }
            base[k].rx = l.isEmpty ? nil : l; await draw()
        }
        Buzz.tap()
        let a = await Asking.sure("react", file, ["app": .str(x.react), "to": .of(x.to), "emoji": .str(e.id), "on": .bool(!have)])
        if a.state != "sent" { Buzz.bad(); store.say((have ? "Still there. " : "Not reacted. ") + a.why); await refresh() }
    }
    /// Into the draft, or out of it: Messages on the computer changes it, as a new version.
    func hold(_ x: Info, _ e: Emo, _ on: Bool) async {
        let a = await Asking.sure("draft", file, ["messages": .arr([]), "react": .obj(["emoji": .str(e.id), "on": .bool(on), "to": .of(x.to)])])
        store.say(a.state == "sent" ? (on ? "In the draft: it goes when you send it" : "Taken out of the draft") : "Not saved. " + a.why)
    }
    func keepDraft() async {
        let t = box[file], own = t.pics ?? []; guard !t.t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !own.isEmpty else { return }
        var ref: JSONValue = .null; if let r = t.re, r.i >= 0, let s: String = await core.ask("ref", f, .num(Double(r.i))) { ref = .str(s) }
        store.say("Saving…")
        let spelt: String? = info?.way == "discord" ? (await core.ask("spellDraft", .str(t.t), .str("discord"))) : nil
        // its pictures go to the computer first; their lines are in the draft's own markup, so the words have to be too
        var words = spelt ?? t.t
        if !own.isEmpty { guard let l = await Pics.toDraft(own) else { Buzz.bad(); return }; let safe: String = spelt == nil ? await core.ask("escapeMd", .str(t.t)) ?? t.t : words; words = [Pics.lines(l), safe].filter { !$0.blank }.joined(separator: "\n") }
        let a = await Asking.sure("draft", file, ["messages": .arr([.str(words)]), "md": .bool(spelt != nil || !own.isEmpty), "replies": .arr([ref])])
        if a.state == "sent" { if box[file].t == t.t { box[file] = Typed(way: t.way); Pics.drop(own) }; Buzz.good(); store.say("Saved as a draft") } else { store.say("Not saved. " + a.why) }
    }
}

extension Notification.Name { static let write = Notification.Name("write") }
