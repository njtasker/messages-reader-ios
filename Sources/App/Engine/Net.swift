import Foundation
import Security
import CryptoKit
import os

struct Server: Codable, Equatable, Identifiable { var url: URL, key: String; var id: String { url.absoluteString }; var name: String { String((url.host() ?? "").prefix { $0 != "." }) } }

enum NetError: LocalizedError {
    /// never: there was no connection at all, so it certainly didn't arrive. lost: it may have.
    case out, lost, never, said(String)
    var errorDescription: String? { switch self { case .out: "This phone isn’t connected to your computer any more."; case .lost, .never: "Can’t reach your computer. Is Tailscale on?"; case .said(let s): s } }
}

/// Talks to Messages on your own computer, and to nothing else. There can be two of them, with the same messages: when one doesn't answer
/// (it's off, or asleep), the other is asked.
final class Net: @unchecked Sendable {
    static let shared = Net()
    private struct Mine { var l: [Server] = [], at = 0 }
    private let mine = OSAllocatedUnfairLock(initialState: Mine())
    /// The one being used, and all of them.
    var server: Server? { mine.withLock { $0.at < $0.l.count ? $0.l[$0.at] : nil } }
    var servers: [Server] { mine.withLock { $0.l } }
    func of(_ id: String) -> Server? { mine.withLock { $0.l.first { $0.id == id } } }
    private let session: URLSession
    private init() {
        let c = URLSessionConfiguration.default
        c.httpShouldSetCookies = false; c.httpCookieAcceptPolicy = .never; c.httpCookieStorage = nil; c.urlCache = nil
        c.requestCachePolicy = .reloadIgnoringLocalCacheData; c.waitsForConnectivity = false; c.httpMaximumConnectionsPerHost = 8; c.timeoutIntervalForRequest = 90
        session = URLSession(configuration: c)
        let l = Keys.load(); mine.withLock { $0.l = l }
    }
    func set(_ s: Server?) { put(s.map { [$0] } ?? []) }
    private func put(_ l: [Server]) { mine.withLock { $0 = Mine(l: l) }; Keys.save(l) }
    /// Another one, or a new key for one that's here already. It's the one used from now on.
    func add(_ s: Server) { put([s] + servers.filter { $0.id != s.id }) }
    func remove(_ id: String) { let now = server?.id; put(servers.filter { $0.id != id }.sorted { a, _ in a.id == now }) }
    /// This one works: it's asked first from now on.
    func works() { let l = mine.withLock { m -> [Server]? in guard m.at > 0, m.at < m.l.count else { return nil }; m.l.insert(m.l.remove(at: m.at), at: 0); m.at = 0; return m.l }; if let l { Keys.save(l); Task { @MainActor in Keeper.shared.look() } } }
    /// With two computers: the one that answers first, the one used last with a head start. A sleeping computer doesn't say no, it says nothing.
    /// false: neither does.
    @discardableResult func pick() async -> Bool {
        let l = servers; guard l.count > 1 else { return true }; let first = server?.id
        let won = await withTaskGroup(of: String?.self) { g -> String? in
            for s in l { g.addTask { [session] in
                if s.id != first { try? await Task.sleep(for: .seconds(1.5)) }
                guard !Task.isCancelled, let u = URL(string: "/alive", relativeTo: s.url), let (_, x) = try? await session.data(for: URLRequest(url: u, timeoutInterval: 7)), let h = x as? HTTPURLResponse, h.statusCode < 500 else { return nil }
                return s.id
            } }
            for await x in g { if let x { g.cancelAll(); return x } }
            return nil
        }
        if let won { mine.withLock { m in if let i = m.l.firstIndex(where: { $0.id == won }) { m.at = i } } }
        return won != nil
    }

    private static let plain = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()")
    /// A value in an address: "+" would arrive as a space.
    static func value(_ v: String) -> String { v.addingPercentEncoding(withAllowedCharacters: plain) ?? "" }
    static func path(_ name: String) -> String { "/" + name.split(separator: "/", omittingEmptySubsequences: false).map { $0.addingPercentEncoding(withAllowedCharacters: plain) ?? "" }.joined(separator: "/") }
    /// Where something is on the computer: emoji are part of the program there, everything else is in the archive.
    static func at(_ name: String) -> String { name.hasPrefix("emoji/") ? name : "data/" + name }
    func url(_ path: String) -> URL? { server.flatMap { URL(string: path, relativeTo: $0.url)?.absoluteURL } }

    /// to: this computer, rather than the one being used.
    func request(_ path: String, _ timeout: TimeInterval, to: Server? = nil) throws -> URLRequest {
        guard let s = to ?? server, let u = URL(string: path, relativeTo: s.url)?.absoluteURL else { throw NetError.out }
        var r = URLRequest(url: u, timeoutInterval: timeout)
        r.setValue("Bearer " + s.key, forHTTPHeaderField: "Authorization"); r.setValue("1", forHTTPHeaderField: "X-Messages")
        return r
    }
    private func go(_ r: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (d, x) = try await session.data(for: r, delegate: Meter.shared)
            guard let h = x as? HTTPURLResponse else { throw NetError.lost }
            if h.statusCode == 401 { throw NetError.out }
            return (d, h)
        } catch let e as NetError { throw e } catch is CancellationError { throw CancellationError() } catch let e as URLError where e.code == .cancelled { throw CancellationError() }
        catch let e as URLError where [.cannotConnectToHost, .cannotFindHost, .dnsLookupFailed, .notConnectedToInternet, .dataNotAllowed].contains(e.code) { throw NetError.never } catch { throw NetError.lost }
    }
    func get(_ path: String, timeout: TimeInterval = 30, to: Server? = nil) async throws -> Data {
        let (d, h) = try await go(request(path, timeout, to: to))
        guard h.statusCode == 200 else { throw h.statusCode >= 500 ? NetError.lost : NetError.said(Self.why(d)) }
        return d
    }
    /// What this computer's Messages Phone can do beyond the first version: "small" pictures, only the "end" of a file that has grown.
    var can: Set<String> { get { box.withLock { $0 } } set { box.withLock { $0 = newValue } } }
    private let box = OSAllocatedUnfairLock<Set<String>>(initialState: Set(UserDefaults.standard.stringArray(forKey: "can") ?? []))
    /// A text file that's here already, but older: only what changed at its end is fetched, if the computer can do that. (A new message in a
    /// long conversation would otherwise bring all of it again.)
    func newer(_ path: String, than old: Data?) async throws -> Data {
        guard let old, old.count > 6000, can.contains("end") else { return try await get(path) }
        // where it may still be the same up to: a little before the end, more, and a lot
        let cuts = [4_000, 24_000, 120_000].map { old.count - $0 }.filter { $0 > 1000 }
        guard !cuts.isEmpty else { return try await get(path) }
        var r = try request(path, 30); r.setValue(cuts.map { "\($0):" + Self.hash(old.prefix($0)) }.joined(separator: ","), forHTTPHeaderField: "X-Have")
        let (d, h) = try await go(r)
        guard h.statusCode == 200 else { throw h.statusCode >= 500 ? NetError.lost : NetError.said(Self.why(d)) }
        guard let from = h.value(forHTTPHeaderField: "X-From").flatMap(Int.init), from <= old.count else { return d }
        let whole = old.prefix(from) + d
        return Self.hash(whole) == h.value(forHTTPHeaderField: "X-Hash") ? Data(whole) : try await get(path)
    }
    private static func hash(_ d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }
    /// A photo, recording or video, straight to a file. small: no more than this many pixels each way, if it's a picture the computer can make smaller.
    func download(_ name: String, small: Int? = nil) async throws -> URL {
        do {
            let r = try request(Self.path(Self.at(name)) + (small.map { "?small=\($0)" } ?? ""), 120)
            let (u, x) = try await session.download(for: r, delegate: Meter.shared)
            guard (x as? HTTPURLResponse)?.statusCode == 200 else { throw NetError.said("It isn’t on your computer yet.") }
            return u
        } catch let e as NetError { throw e } catch let e as URLError where e.code == .cancelled { throw CancellationError() } catch is CancellationError { throw CancellationError() } catch { throw NetError.lost }
    }
    /// A screenshot for Claude: a picture as it is, and beside it where it belongs.
    func shot(_ u: URL, _ file: String, _ id: String, _ n: Int, _ at: String) async throws {
        var r = try request("/api/shot", 120); r.httpMethod = "POST"; r.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        r.setValue(file.addingPercentEncoding(withAllowedCharacters: .alphanumerics), forHTTPHeaderField: "X-To"); r.setValue(id, forHTTPHeaderField: "X-Id"); r.setValue("\(n)", forHTTPHeaderField: "X-N"); r.setValue(at, forHTTPHeaderField: "X-At")
        do {
            let (d, x) = try await session.upload(for: r, fromFile: u, delegate: Meter.shared); let s = (x as? HTTPURLResponse)?.statusCode ?? 0
            if s == 400 { throw NetError.said(Self.why(d)) }; if s != 200 { throw NetError.lost }
        } catch let e as NetError { throw e } catch { throw NetError.lost }
    }
    /// One picture that goes with a message: the message is asked for afterwards, with the same id.
    func picture(_ u: URL, _ id: String, _ n: Int, to: Server?) async throws {
        var r = try request("/api/picture", 120, to: to); r.httpMethod = "POST"; let e = u.pathExtension
        // (a file goes with its name; what it is, the computer looks at)
        if Pics.picture(u.lastPathComponent) { r.setValue("image/" + (e == "jpg" ? "jpeg" : e), forHTTPHeaderField: "Content-Type") } else { r.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type"); r.setValue(Pics.called(u.lastPathComponent).addingPercentEncoding(withAllowedCharacters: .alphanumerics), forHTTPHeaderField: "X-File") }
        r.setValue(id, forHTTPHeaderField: "X-Id"); r.setValue("\(n)", forHTTPHeaderField: "X-N")
        guard FileManager.default.fileExists(atPath: u.path) else { throw NetError.said("It isn’t on this iPhone any more.") }
        do {
            let (d, x) = try await session.upload(for: r, fromFile: u, delegate: Meter.shared); let s = (x as? HTTPURLResponse)?.statusCode ?? 0
            if s == 400 || s == 413 { throw NetError.said(Self.why(d)) }; if s != 200 { throw NetError.lost }
        } catch let e as NetError { throw e } catch { throw NetError.lost }
    }
    @discardableResult func post(_ path: String, _ body: [String: JSONValue], timeout: TimeInterval = 35, to: Server? = nil) async throws -> [String: JSONValue] {
        var r = try request(path, timeout, to: to); r.httpMethod = "POST"; r.setValue("application/json", forHTTPHeaderField: "Content-Type"); r.httpBody = try JSONEncoder().encode(body)
        let (d, h) = try await go(r)
        if h.statusCode >= 500 { throw NetError.lost }
        guard h.statusCode == 200 else { throw NetError.said(Self.why(d)) }
        guard let o = try? JSONDecoder().decode([String: JSONValue].self, from: d) else { throw NetError.lost }
        return o
    }
    private static func why(_ d: Data) -> String { if let o = try? JSONDecoder().decode([String: JSONValue].self, from: d), case .str(let s)? = o["error"] { return s }; return "Your computer said no." }

    /// The code shown on the computer, for a key of this phone's own.
    func pair(_ address: String, code: String, name: String, adding: Bool = false) async throws {
        var a = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if !a.contains("://") { a = "https://" + a }
        guard var c = URLComponents(string: a), let host = c.host, !host.isEmpty else { throw NetError.said("That address doesn’t look right.") }
        let local = host == "localhost" || host == "127.0.0.1"
        guard local || (c.scheme == "https" && host.hasSuffix(".ts.net")) else { throw NetError.said("It should be the private address from Messages Phone, ending in .ts.net") }
        c.path = "/"; c.query = nil; c.fragment = nil
        guard let base = c.url, let u = URL(string: "/api/pair", relativeTo: base) else { throw NetError.said("That address doesn’t look right.") }
        var r = URLRequest(url: u, timeoutInterval: 20); r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type"); r.setValue("1", forHTTPHeaderField: "X-Messages")
        r.httpBody = try JSONEncoder().encode(["code": code, "name": name])
        let (d, h) = try await go(r)
        guard h.statusCode == 200 else { throw h.statusCode >= 500 ? NetError.lost : NetError.said(Self.why(d)) }
        guard let k = h.value(forHTTPHeaderField: "Set-Cookie")?.components(separatedBy: "mp_key=").dropFirst().first?.components(separatedBy: ";").first, !k.isEmpty else { throw NetError.said("Your computer answered, but not as expected. Is Messages up to date there?") }
        let s = Server(url: base, key: k); if adding { add(s) } else { set(s) }
    }
}

/// The key that lets this phone in, kept in the Keychain on this phone only.
enum Keys {
    private static let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "messagesreader", kSecAttrAccount as String: "server"]
    static func load() -> [Server] {
        var r: AnyObject? = nil
        guard SecItemCopyMatching(q.merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &r) == errSecSuccess, let d = r as? Data else { return [] }
        return (try? JSONDecoder().decode([Server].self, from: d)) ?? (try? JSONDecoder().decode(Server.self, from: d)).map { [$0] } ?? []      // (it was only one at first)
    }
    static func save(_ l: [Server]) {
        SecItemDelete(q as CFDictionary)
        guard !l.isEmpty, let d = try? JSONEncoder().encode(l) else { return }
        let e = SecItemAdd(q.merging([kSecValueData as String: d, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { $1 } as CFDictionary, nil)
        if e != errSecSuccess { print("Keychain:", e) }
    }
}
