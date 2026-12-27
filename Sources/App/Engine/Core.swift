import Foundation
import JavaScriptCore

/// Runs core.js (the rules shared with the PC app) on a thread of its own. It can't reach the network or any file.
final class Core: @unchecked Sendable {
    static let shared = Core()
    private let queue = DispatchQueue(label: "core", qos: .userInitiated)
    private var ctx: JSContext!
    private var core: JSValue!
    private(set) var problem = ""

    private init() {
        queue.async { [self] in
            ctx = JSContext()
            ctx.exceptionHandler = { [weak self] _, e in self?.problem = e.map { "\($0) line \($0.objectForKeyedSubscript("line") ?? .init())" } ?? "?"; print("core.js:", self?.problem ?? "") }
            for f in ["shim", "lib/format", "lib/richtext", "lib/markup", "lib/drafts", "lib/draw", "shim2", "lib/online", "core"] {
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
        return core.invokeMethod("call", withArguments: [name, a])?.toString() ?? "null"
    }
    /// Asks, and reads the answer as T. nil: there isn't one.
    func ask<T: Decodable>(_ name: String, _ args: JSONValue..., as: T.Type = T.self) async -> T? {
        await on { [self] in
            let s = raw(name, args)
            if s == "null" || s == "undefined" { return nil }
            do { return try JSONDecoder().decode(T.self, from: Data(s.utf8)) } catch { problem = "\(name): \(error)"; print("core.js answer:", problem); return nil }
        }
    }
    func tell(_ name: String, _ args: JSONValue...) async { await on { [self] in _ = raw(name, args) } }

    /// Reads files in: conversations, drafts and the settings that travel with them (those first).
    func load(_ files: [(name: String, text: String)], gone: [String] = []) async {
        await on { [self] in
            for f in files where f.name == "data/prefs.json" { core.invokeMethod("setPrefs", withArguments: [f.text]) }
            for f in files { if let c = Names.conv(f.name) { core.invokeMethod("load", withArguments: [c, f.text]) } else if let d = Names.draft(f.name) { core.invokeMethod("loadDraft", withArguments: [d, f.text]) } }
            for n in gone { if let c = Names.conv(n) { core.invokeMethod("drop", withArguments: [c]) } else if let d = Names.draft(n) { core.invokeMethod("dropDraft", withArguments: [d]) } }
            core.invokeMethod("ready", withArguments: [])
        }
    }
    func setSend(_ json: String) async { await on { [self] in _ = core.invokeMethod("setSend", withArguments: [json]) } }
    func setRead(_ json: String) async { await on { [self] in _ = core.invokeMethod("setRead", withArguments: [json]) } }
}

/// "data/Conversations/Jane Smith.md" → "Jane Smith.md"
enum Names {
    static func conv(_ n: String) -> String? { n.hasPrefix("data/Conversations/") && n.hasSuffix(".md") ? String(n.dropFirst(19)) : nil }
    static func draft(_ n: String) -> String? { n.hasPrefix("data/Drafts/") && n.hasSuffix(".md") ? String(n.dropFirst(12).dropLast(3)) : nil }
    static func stem(_ f: String) -> String { f.hasSuffix(".md") ? String(f.dropLast(3)) : f }
}
