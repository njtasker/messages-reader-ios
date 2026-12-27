import SwiftUI

/* What core.js answers with. Short names keep the JSON small; each is explained where core.js makes it. */

struct Plat: Codable, Hashable { var n = "iMessage", c = "#0A7CFF", c2 = "#0A7CFF", t = "#ffffff" }
/// A few words drawn alike. b i u s: bold, italic, underlined, struck; sp spoiler; c code; m mention; hl found; a link; e emoji picture
struct Run: Codable, Hashable { var t = "", b: Int?, i: Int?, u: Int?, s: Int?, sp: Int?, c: Int?, m: Int?, hl: Int?, a: String?, e: String? }
struct Block: Codable, Hashable { var k = "p", r: [Run]?, b: [Block]?, lang: String?, n: String?, d: Int? }
struct Att: Codable, Hashable { var k = "", f = "", d = "", len: String?, tr: String?, ds: String?, url: String? }
struct Quote: Codable, Hashable { var i = -1, s = "", t: [Run] = [], f = "" }
struct Reaction: Codable, Hashable, Identifiable { var e = "", id = "", img = "", n = 1, me = 0, w: [String] = [], pend: Int? }
struct SideNote: Codable, Hashable { var by = "", t = "", at = "" }
struct PlatCount: Codable, Hashable { var p = Plat(), n = "" }

/// One thing in a conversation. k: m message, d day, t time, p platform, s event, c call, n new, i the top, o on its way
struct Row: Codable, Hashable, Identifiable {
    var k = "m", id = "", i: Int?
    var me: Int?, s: String?, fst: Int?, lst: Int?, a: Avatar?, hue: Int?, p: Plat?, aw: Int?, tm: String?, day: String?
    var b: [Block]?, j: Int?, none: String?, at: [Att]?, re: Quote?, rx: [Reaction]?, sub: String?, bad: Int?, gone: Int?, sch: Int?, cm: [SideNote]?
    var t: String?, sum: String?, miss: Int?, vid: Int?, n: String?, ps: [PlatCount]?
    var out: String?, st: String?
    var mine: Bool { me == 1 }
    var first: Bool { fst == 1 }
    var last: Bool { lst == 1 }
}

struct RingState: Codable, Hashable { var k = "none", r = 0.0, since = 0.0, limit = 24.0, chip = "", tip = "", z = 0 }
struct ConvRow: Codable, Hashable, Identifiable {
    var f = "", n = "", a = Avatar(), t = "", p: [Run] = [], u = 0 /* unread */, un = 0 /* how many, if known */, d = 0, o: RingState?, g = 0, h = 0, m: [MenuItem]?
    var id: String { f }
}
struct Nudge: Codable, Hashable { var f = "", title = "", text = "", more = 0, late = 0, go = "" }
struct ListData: Codable, Hashable { var nudge: Nudge?, online: [ConvRow] = [], rest: [ConvRow] = [], away: [ConvRow] = [], unread = 0, total = 0 }

struct Way: Codable, Hashable, Identifiable { var id = "", ok = 1, l = "", cost = 0, p = Plat() }
struct DraftPeek: Codable, Hashable { var n = 0, t: [Run] = [] }
struct OpenInfo: Codable, Hashable {
    var f = "", n = "", short = "", sub = "", a = Avatar(), o: RingState?, count = 0, g = 0, first = "", ways: [Way] = [], way = "", no = "", draft: DraftPeek?
    var current: Way? { ways.first { $0.id == way } }
}
/// A message pointed at exactly, for the computer to find it by.
struct Point: Codable, Hashable { var date = "", time = "", sender = "", text = "", len = 0, nth = 0 }
struct Emo: Codable, Hashable, Identifiable { var id = "", e = "", img = "" }
struct Said: Codable, Hashable { var t = "", by = "" }
struct Info: Codable, Hashable, Identifiable {
    var i = 0, key = "", who = "", me = 0, when = "", plat = "", status = "", ai = 0, text = "", words = "", to = Point(), way = ""
    var react = "", quick: [Emo] = [], mine: [String] = [], held: [String] = [], hasDraft = 0, reply = 0, comment = 0, rx: [Reaction] = [], links: [String] = [], ds: [Said] = [], was: [Said] = [], cm: [SideNote] = []
    var id: String { key }
}
struct EmojiChoices: Codable { var mine: [Emo] = [], theirs: [Emo] = [] }
struct ReviewReact: Codable, Hashable { var id = "", e = "", img = "", who = "", words = "" }
struct Review: Codable, Hashable { var online = 0, cost = 0, long = "", wait = 0, lead = "", flags: [String] = [], short = "", texts: [String] = [], reacts: [ReviewReact] = [] }
struct PendingLook: Codable { var b: [Block] = [], j = 0, p = Plat(), l = "", a = Avatar(), s = "" }

struct Hit: Codable, Hashable { var f = "", i = 0, n = "", a = Avatar(), t = "", who = "", b = "", h = "", z = "" }
struct Found: Codable { var people: [ConvRow] = [], hits: [Hit] = [], more = 0 }
struct MenuItem: Codable, Hashable, Identifiable { var id = "", t = "" }
struct OnDate: Codable { var i = 0, exact = 1, day = "" }

struct KV: Codable, Hashable { var k = "", v = "", u = "" }
struct NoteEntry: Codable, Hashable { var t = "", d = "", b: [Block] = [] }
struct NoteGroup: Codable, Hashable { var n = "", d = "", e: [NoteEntry] = [] }
struct Member: Codable, Hashable { var n = "", was = "", a = Avatar(), f = "" }
struct Details: Codable, Hashable { var f = "", n = "", a = Avatar(), o: RingState?, g = 0, kv: [KV] = [], about: [Block] = [], people: [Member] = [], log: [String] = [], photos: [String] = [], groups: [String] = [], notes: [NoteGroup] = [], pics = 0, links = 0 }
struct Pic: Codable, Hashable, Identifiable { var f = "", i = 0, v = 0, who = "", t = "", d = ""; var id: String { "\(i)|\(f)" } }
struct LinkItem: Codable, Hashable { var u = "", i = 0, h = "", r = "", who = "", t = "" }
struct MonthCount: Codable, Hashable { var m = "", me = 0, them = 0 }
struct PlatN: Codable, Hashable { var p = Plat(), n = 0 }
struct Activity: Codable, Hashable { var me = 0, them = 0, them_ = "", months: [MonthCount] = [], hours: [Int] = [], plats: [PlatN] = [] }

struct DraftMsg: Codable, Hashable { var raw = "", t = "", edit = "", free = 1, b: [Block] = [], re = "", reQ = "" }
struct DraftReact: Codable, Hashable { var id = "", e = "", img = "", ref = "", i = -1, who = "", words = "", done = 0, can = 0, app = "", to: Point? }
struct DraftVersion: Codable, Hashable { var n = 0, by = "", at = "", note = "", t: [String] = [] }
struct DraftNote: Codable, Hashable, Identifiable { var id = 0, by = "", at = "", t = "" }
struct DraftThread: Codable, Hashable { var root = DraftNote(), re: [DraftNote] = [] }
struct Draft: Codable, Hashable { var n = 0, by = "", at = "", note = "", plat = "", way = "", wayL = "", md = 0, msgs: [DraftMsg] = [], reacts: [DraftReact] = [], older: [DraftVersion] = [], ideas: [DraftNote] = [], threads: [DraftThread] = [] }

/// How conversations look, as set in Messages on the computer.
struct Look: Codable, Hashable { var layout = "transcript", theirs = "transcript", gap = 45.0, lines = false, lineOpacity = 5.0, names = "plain", meName = "", themName = "", theme = "system", rate = 1.0, times = false, myName = "" }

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
