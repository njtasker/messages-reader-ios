import SwiftUI

/* What core.js answers with. Short names keep the JSON small; each is explained where core.js makes it. */

struct Plat: Codable, Hashable { var n = "iMessage", c = "#0A7CFF", c2 = "#0A7CFF", t = "#ffffff" }
/// A few words drawn alike. b i u s: bold, italic, underlined, struck; sp spoiler; c code; m mention; hl found; a link; e emoji picture
struct Run: Codable, Hashable { var t = "", b: Int? = nil, i: Int? = nil, u: Int? = nil, s: Int? = nil, sp: Int? = nil, c: Int? = nil, m: Int? = nil, hl: Int? = nil, a: String? = nil, e: String? = nil }
struct Block: Codable, Hashable { var k = "p", r: [Run]? = nil, b: [Block]? = nil, lang: String? = nil, n: String? = nil, d: Int? = nil }
/// A link's card. h its site, p its address, c not to be opened by itself
struct LinkRef: Codable, Hashable { var u = "", h = "", p = "", c = 0 }
struct Att: Codable, Hashable { var k = "", f = "", d = "", len: String? = nil, tr: String? = nil, ds: String? = nil, url: String? = nil, mk: [String]? = nil /* found in what's said */ }
struct Quote: Codable, Hashable { var i = -1, s = "", t: [Run] = [], f = "" }
struct Reaction: Codable, Hashable, Identifiable { var e = "", id = "", img = "", n = 1, me = 0, w: [String] = [], pend: Int? = nil }
struct SideNote: Codable, Hashable { var by = "", t = "", at = "", raw: String? = nil /* your name there, on one of your own comments */, ab: String? = nil /* the words or messages it's about */ }
struct PlatCount: Codable, Hashable { var p = Plat(), n = "" }

/// One thing in a conversation. k: m message, d day, t time, p platform, s event, c call, n new, i the top, o on its way
struct Row: Codable, Hashable, Identifiable {
    var k = "m", id = "", i: Int? = nil
    var me: Int? = nil, s: String? = nil, fst: Int? = nil, lst: Int? = nil, a: Avatar? = nil, hue: Int? = nil, p: Plat? = nil, aw: Int? = nil, tm: String? = nil, day: String? = nil
    var b: [Block]? = nil, j: Int? = nil, none: String? = nil, at: [Att]? = nil, re: Quote? = nil, rx: [Reaction]? = nil, sub: String? = nil, bad: Int? = nil, gone: Int? = nil, sch: Int? = nil, cm: [SideNote]? = nil, str: Int? = nil, ln: [LinkRef]? = nil, lo: Int? = nil /* the message is only a link */, ru: Int? = nil /* a line above it; 2: and a long gap; -1: straight under a heading */
    var t: String? = nil, sum: String? = nil, miss: Int? = nil, vid: Int? = nil, n: String? = nil, ps: [PlatCount]? = nil
    var out: String? = nil, st: String? = nil
    var mine: Bool { me == 1 }
    var first: Bool { fst == 1 }
    var last: Bool { lst == 1 }
}

struct RingState: Codable, Hashable { var k = "none", r = 0.0, since = 0.0, limit = 24.0, chip = "", tip = "", z = 0 }
struct ConvRow: Codable, Hashable, Identifiable {
    var f = "", n = "", a = Avatar(), t = "", p: [Run] = [], u = 0 /* unread */, un = 0 /* how many, if known */, mu = 0 /* muted */, hu = 0 /* … and nothing new in it is for you */, d = 0, o: RingState? = nil, g = 0, h = 0, b = 0 /* their birthday: 1 today, 2 tomorrow */, m: [MenuItem]? = nil
    var id: String { f }
    var fresh: Bool { u == 1 && hu == 0 }
}
struct Nudge: Codable, Hashable { var f = "", title = "", text = "", more = 0, late = 0, go = "" }
struct ListData: Codable, Hashable { var nudge: Nudge? = nil, online: [ConvRow] = [], rest: [ConvRow] = [], away: [ConvRow] = [], unread = 0, total = 0 }

struct Way: Codable, Hashable, Identifiable { var id = "", ok = 1, l = "", cost = 0, p = Plat() }
struct DraftPeek: Codable, Hashable { var n = 0, t: [Run] = [], w: String? = nil }
struct OpenInfo: Codable, Hashable {
    var f = "", n = "", short = "", sub = "", a = Avatar(), o: RingState? = nil, count = 0, g = 0, first = "", ways: [Way] = [], way = "", no = "", apple: [String] = [], draft: DraftPeek? = nil
    var current: Way? { ways.first { $0.id == way } }
}
/// A message pointed at exactly, for the computer to find it by.
struct Point: Codable, Hashable { var date = "", time = "", sender = "", text = "", len = 0, nth = 0 }
struct Emo: Codable, Hashable, Identifiable { var id = "", e = "", img = "" }
struct Said: Codable, Hashable { var t = "", by = "" }
struct Info: Codable, Hashable, Identifiable {
    var i = 0, key = "", who = "", me = 0, when = "", plat = "", status = "", ai = 0, text = "", words = "", to = Point(), way = ""
    var react = "", quick: [Emo] = [], mine: [String] = [], held: [String] = [], hasDraft = 0, reply = 0, comment = 0, rx: [Reaction] = [], links: [String] = [], ds: [Said] = [], was: [Said] = [], cm: [SideNote] = [], fix: [Fix] = []
    /// The others, when several messages were chosen together (this is the last of them).
    var also: [Point]? = nil
    /// 1 starred, 0 not, -1 can't be.
    var star = -1
    /// am: what can still be done with it where it was sent, as it's yours; typed: its words as you'd type them.
    var am: Amend? = nil, typed = ""
    var id: String { key }
}
/// A message of yours that can be changed (edit) or taken back (gone) in the app it was sent with.
struct Amend: Codable, Hashable {
    var app = "", edit = 0, gone = 0
    var name: String { app == "imessage" ? "iMessage" : app == "instagram" ? "Instagram" : "Discord" }
    /// Discord came first; the others need a newer Messages on the computer.
    var ok: Bool { Net.shared.can.contains(app == "discord" ? "amend" : "unsend") }
}
/// Something written about a message that can be put right here. a: the recording or picture.
struct Fix: Codable, Hashable, Identifiable {
    var w = "", t = "", a: Att? = nil
    var id: String { w + (a?.f ?? "") }
    var icon: String { w == "transcript" ? "waveform" : w == "summary" ? "phone" : "photo" }
    var act: String { w == "transcript" ? "Correct the transcript" : w == "summary" ? (t.isEmpty ? "Add a summary" : "Change the summary") : t.isEmpty ? "Describe the picture" : "Correct the description" }
}
struct EmojiChoices: Codable { var mine: [Emo] = [], theirs: [Emo] = [] }
struct ReviewReact: Codable, Hashable { var id = "", e = "", img = "", who = "", words = "" }
/// What time it is for somebody who lives elsewhere.
struct There: Codable, Hashable { var t = "", off = "", night = 0, up = 0.0; var morning: Date { Date(timeIntervalSince1970: up / 1000) } }
struct Review: Codable, Hashable { var b: [[Block]] = [], there: There? = nil, online = 0, cost = 0, long = "", wait = 0, lead = "", flags: [String] = [], short = "", texts: [String] = [], reacts: [ReviewReact] = [] }
struct PendingLook: Codable { var b: [Block] = [], j = 0, p = Plat(), l = "", a = Avatar(), s = "" }

struct Hit: Codable, Hashable { var f = "", i = 0, n = "", a = Avatar(), t = "", who = "", b = "", h = "", z = "" }
struct Found: Codable { var people: [ConvRow] = [], hits: [Hit] = [], more = 0, notes: [Hit] = [] }
struct MenuItem: Codable, Hashable, Identifiable { var id = "", t = "" }
struct Filters: Codable, Hashable { var who: [MenuItem] = [], kinds: [MenuItem] = [] }
struct OnDate: Codable { var i = 0, exact = 1, day = "" }

struct KV: Codable, Hashable { var k = "", v = "", u = "" }
/// A note exactly as it's in the file: what the computer needs to find it when it's changed.
struct NoteWas: Codable, Hashable { var group = "", date = "", time = "", title = "", text = "" }
struct NoteEntry: Codable, Hashable, Identifiable { var id: String { was.group + was.date + was.time + was.title + String(was.text.count) }; var t = "", d = "", b: [Block] = [], was = NoteWas(), i: Int? = nil /* the message it belongs to, if it does */ }
struct NoteGroup: Codable, Hashable { var n = "", d = "", e: [NoteEntry] = [] }
struct Member: Codable, Hashable { var n = "", was = "", a = Avatar(), f = "" }
struct Details: Codable, Hashable { var f = "", n = "", a = Avatar(), o: RingState? = nil, g = 0, kv: [KV] = [], about: [Block] = [], people: [Member] = [], log: [String] = [], photos: [String] = [], groups: [String] = [], notes: [NoteGroup] = [], aboutT = "", born = "", zone = "", onl = 0, close = 0, timer = 0, within = 24.0, pics = 0, links = 0, files = 0 }
/// What you've written about yourself. s: how it's shown; v: as it's written.
struct YouField: Codable, Hashable, Identifiable { var k = "", l = "", v = "", s = "", long = 0, b: [Block] = []; var id: String { k } }
struct You: Codable, Hashable { var fields: [YouField] = [], groups: [String] = [], notes: [NoteGroup] = [] }
struct Pic: Codable, Hashable, Identifiable { var f = "", i = 0, v = 0, who = "", t = "", d = "", m: String? = nil /* its month */, c: String? = nil /* its conversation, when looking through all of them */; var id: String { "\(i)|\(f)" } }
/// This day in an earlier year.
struct Past: Codable, Hashable { var y = "", d = "", l: [Hit] = [], p: [Pic] = [] }
struct Talked: Codable, Hashable { var f = "", n = "", a = Avatar(), me = 0, them = 0, s: String? = nil /* compared with before, and how soon you each reply */ }
struct Everyone: Codable, Hashable { var me = 0, them = 0, months: [MonthCount] = [], hours: [Int] = [], facts: [KV] = [], people: [Talked] = [], quiet: [Talked]? = nil, slow: [Talked]? = nil }
/// Things to bring up with somebody.
/// Something put aside to say later (an idea, beside the draft on the computer).
struct Idea: Codable, Hashable, Identifiable { var id = 0, raw = "", t = "", by = "", at = "" }
struct Bring: Codable, Hashable { var up = "", ideas: [Idea] = [], asked: [Asked] = [], calls: [NoteEntry] = [], notes: [NoteEntry] = [] }
struct Asked: Codable, Hashable { var i = 0, key = "", who = "", t = "", d = "" }
struct Browse: Codable, Hashable { var drafts: Int? = nil, pics = 0, past = 0, said = 0, stars = 0 }
struct FileItem: Codable, Hashable { var i = 0, a = Att(), who = "", t = "" }
struct LinkItem: Codable, Hashable { var u = "", i = 0, h = "", r = "", who = "", t = "" }
struct MonthCount: Codable, Hashable { var m = "", me = 0, them = 0 }
struct PlatN: Codable, Hashable { var p = Plat(), n = 0 }
struct Before: Codable, Hashable { var i = 0, t = "", d = "", n = 0, who = "", w = "" }
struct Activity: Codable, Hashable { var me = 0, them = 0, them_ = "", months: [MonthCount] = [], hours: [Int] = [], plats: [PlatN] = [], facts: [KV] = [], back: [Before] = [] }

/// keep: its words in Messages' own markup; edit: as they're typed (free: without any markup).
struct DraftMsg: Codable, Hashable { var raw = "", t = "", w = "" /* plain words, the start */, edit = "", free = 1, keep = "", b: [Block] = [], re = "", reQ = "", files: [DraftFile]? = nil, pre = "" }
/// A picture or file in it (1.13): where it is on the computers, and what it's called.
struct DraftFile: Codable, Hashable { var f = "", n = "" }
/// k: the message it's an alternative to, or -1.
struct DraftIdea: Codable, Hashable, Identifiable { var id = 0, by = "", at = "", t = "", was = "", edit = "", free = 1, keep = "", re = "", reQ = "", k = -1, files: [DraftFile]? = nil, pre = "" }
struct DraftReact: Codable, Hashable { var id = "", e = "", img = "", ref = "", i = -1, who = "", words = "", done = 0, can = 0, app = "", to: Point? = nil }
struct DraftVersion: Codable, Hashable { var n = 0, by = "", at = "", note = "", t: [String] = [] }
struct DraftNote: Codable, Hashable, Identifiable { var id = 0, by = "", at = "", t = "" }
/// k: the message it's about, or -1 (about says what else, if it isn't the whole draft).
struct DraftThread: Codable, Hashable, Identifiable { var root = DraftNote(), re: [DraftNote] = [], done = 0, k = -1, about = ""; var id: Int { root.id } }
/// Words that stayed (=), are new (+) or went (-) since the version before.
struct Changed: Codable, Hashable { var o = "=", t = "" }
struct Draft: Codable, Hashable { var ch: [[Changed]] = [], n = 0, by = "", at = "", note = "", plat = "", way = "", wayL = "", md = 0, msgs: [DraftMsg] = [], reacts: [DraftReact] = [], older: [DraftVersion] = [], ideas: [DraftIdea] = [], threads: [DraftThread] = [] }

/// How conversations look, as set in Messages on the computer.
struct Look: Codable, Hashable { var small = 50.0, large = 50.0, reads = "look", layout = "transcript", theirs = "transcript", gap = 45.0, lines = false, lineOpacity = 5.0, dateLine = 7.0, names = "plain", meName = "", themName = "", theme = "system", rate = 1.0, times = false, links = true, even = true, tones = true, model = "opus", effort = "", myName = "", ring = "after", idle = "still", pieces = 3.0, turns = 1.0, speed = 1.0 }

/// JSON as it comes, for the few things passed straight on to the computer.
enum JSONValue: Codable, Hashable {
    case null, bool(Bool), num(Double), str(String), arr([JSONValue]), obj([String: JSONValue])
    init(from d: Decoder) throws {
        let c = try d.singleValueContainer()
        if c.decodeNil() { self = .null } else if let b = try? c.decode(Bool.self) { self = .bool(b) } else if let n = try? c.decode(Double.self) { self = .num(n) } else if let s = try? c.decode(String.self) { self = .str(s) } else if let a = try? c.decode([JSONValue].self) { self = .arr(a) } else { self = .obj(try c.decode([String: JSONValue].self)) }
    }
    func encode(to e: Encoder) throws {
        var c = e.singleValueContainer()
        switch self { case .null: try c.encodeNil(); case .bool(let b): try c.encode(b); case .num(let n): if n == n.rounded(), abs(n) < 9e15 { try c.encode(Int64(n)) } else { try c.encode(n) }; case .str(let s): try c.encode(s); case .arr(let a): try c.encode(a); case .obj(let o): try c.encode(o) }
    }
    static func of<T: Encodable>(_ v: T) -> JSONValue { (try? JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(v))) ?? .null }
}
