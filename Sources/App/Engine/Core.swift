import Foundation
import JavaScriptCore

/// Runs core.js (the rules shared with the PC app) on a thread of its own. It can't reach the network or any file.
final class Core: @unchecked Sendable {
    static let shared = Core()
    private let queue = DispatchQueue(label: "core", qos: .userInitiated)
    private var ctx: JSContext!
    private var core: JSValue!
    private(set) var problem = ""
    /// How long the JavaScript has worked, in ms (for the tests' own log).
    private(set) var spent = 0.0
    /// Conversations handed over but not read in yet (an iPhone takes a second or two for all of them): whoever asks for one gets it first.
    private var waiting: [String: String] = [:]
    /// What came from the computer meanwhile is newer than what was kept.
    private var newer: Set<String> = []

    private init() {
        queue.async { [self] in
            ctx = JSContext()
            ctx.exceptionHandler = { [weak self] _, e in self?.problem = e.map { "\($0) line \($0.objectForKeyedSubscript("line") ?? .init())" } ?? "?"; print("core.js:", self?.problem ?? ""); Trouble.shared.note("core.js: " + String((self?.problem ?? "").prefix(200))) }
            for f in ["shim", "lib/format", "lib/richtext", "lib/markup", "lib/drafts", "lib/talk", "lib/reads", "lib/mute", "lib/bring", "lib/lookback", "lib/savepage", "lib/draw", "shim2", "lib/online", "core"] {
                let u = Bundle.main.bundleURL.appendingPathComponent("core/\(f).js")
                guard let s = try? String(contentsOf: u, encoding: .utf8) else { problem = "\(f).js is missing"; continue }
                ctx.evaluateScript(s, withSourceURL: u)
            }
            core = ctx.evaluateScript("Core")
        }
    }

    private func on<T>(_ work: @escaping () -> T) async -> T { await withCheckedContinuation { c in queue.async { c.resume(returning: work()) } } }
    private func raw(_ name: String, _ args: [JSONValue]) -> String {
        let a = (try? JSONEncoder().encode(args)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        let t = Date(); defer { spent += Date().timeIntervalSince(t) * 1000 }
        return core.invokeMethod("call", withArguments: [name, a])?.toString() ?? "null"
    }
    /// Asks, and reads the answer as T. nil: there isn't one.
    func ask<T: Decodable>(_ name: String, _ args: JSONValue..., as: T.Type = T.self) async -> T? {
        await on { [self] in
            readFirst(args)
            let s = raw(name, args)
            if s == "null" || s == "undefined" { return nil }
            do { return try JSONDecoder().decode(T.self, from: Data(s.utf8)) } catch { problem = "\(name): \(error)"; print("core.js answer:", problem); Trouble.shared.note("The answer to \(name) couldn’t be read: " + String(problem.prefix(300))); return nil }
        }
    }
    func tell(_ name: String, _ args: JSONValue...) async { await on { [self] in _ = raw(name, args) } }

    private func readFirst(_ args: [JSONValue]) {
        guard !waiting.isEmpty, case .str(let f)? = args.first, let t = waiting.removeValue(forKey: f) else { return }
        core.invokeMethod("load", withArguments: [f, t]); core.invokeMethod("ready", withArguments: [])
    }
    /// The whole archive as it was kept, when the app starts: settings and drafts now, the conversations one by one, in the order given.
    func begin(_ files: [(name: String, text: String)], order: [String]) async {
        await on { [self] in for f in files { if let c = Names.conv(f.name), !newer.contains(f.name) { waiting[c] = f.text } } }
        await load(files.filter { Names.conv($0.name) == nil && !newer.contains($0.name) }, kept: true)
        rest = Task {
            for f in order { await on { [self] in readFirst([.str(f)]) } }
            await on { [self] in for f in Array(waiting.keys) { readFirst([.str(f)]) } }
        }
    }
    private var rest: Task<Void, Never>?
    /// Until everything has been read in: for what's about all the conversations together.
    func all() async { await rest?.value }

    /// Reads files in: conversations, drafts and the settings that travel with them (those first).
    func load(_ files: [(name: String, text: String)], gone: [String] = [], kept: Bool = false) async {
        await on { [self] in
            if !kept { for n in files.map(\.name) + gone { newer.insert(n); if let c = Names.conv(n) { waiting[c] = nil } } }
            for f in files where f.name == "data/prefs.json" { core.invokeMethod("setPrefs", withArguments: [f.text]) }
            for f in files { if let c = Names.conv(f.name) { core.invokeMethod("load", withArguments: [c, f.text]) } else if let d = Names.draft(f.name) { core.invokeMethod("loadDraft", withArguments: [d, f.text]) } else if let k = Names.talk(f.name) { core.invokeMethod("loadTalk", withArguments: [k, f.text]) } else if f.name == Names.me { core.invokeMethod("loadMe", withArguments: [f.text]) } }
            for n in gone { if let c = Names.conv(n) { core.invokeMethod("drop", withArguments: [c]) } else if let d = Names.draft(n) { core.invokeMethod("dropDraft", withArguments: [d]) } else if let k = Names.talk(n) { core.invokeMethod("dropTalk", withArguments: [k]) } }
            core.invokeMethod("ready", withArguments: [])
        }
    }
    func setSend(_ json: String) async { await on { [self] in _ = core.invokeMethod("setSend", withArguments: [json]) } }
    func setRead(_ json: String) async { await on { [self] in _ = core.invokeMethod("setRead", withArguments: [json]) } }
}

/// "data/Conversations/Jane Smith.md" → "Jane Smith.md"
enum Names {
    static let me = "data/Me.md"
    static func conv(_ n: String) -> String? { n.hasPrefix("data/Conversations/") && n.hasSuffix(".md") ? String(n.dropFirst(19)) : nil }
    static func draft(_ n: String) -> String? { n.hasPrefix("data/Drafts/") && n.hasSuffix(".md") ? String(n.dropFirst(12).dropLast(3)) : nil }
    static func talk(_ n: String) -> String? { n.hasPrefix("data/Claude/") && n.hasSuffix(".md") ? String(n.dropFirst(12)) : nil }
    static func stem(_ f: String) -> String { f.hasSuffix(".md") ? String(f.dropLast(3)) : f }
}
