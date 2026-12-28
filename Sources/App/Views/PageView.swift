import QuickLook
import SwiftUI
import WebKit

/// A conversation, or some days of it, as a PDF or a web page of its own: to keep, print or give someone. (core.page says what goes in.)
/// It's shown first, by iOS's own viewer, which has the share button.
struct PageView: View {
    let file: String, first: String
    @State private var from = Date()
    @State private var to = Date()
    @State private var pics = true
    @State private var gone = false
    @State private var pdf = true
    @State private var n = 0
    @State private var busy = ""
    @State private var made: URL?
    @State private var job: Task<Void, Never>?
    init(file: String, first: String) {
        self.file = file; self.first = first
        let z = Date(), a = Self.day(first) ?? z; _to = State(initialValue: z); _from = State(initialValue: max(a, Calendar.current.date(byAdding: .day, value: -30, to: z) ?? a))
    }
    private static func day(_ s: String) -> Date? { let p = s.split(separator: "-").compactMap { Int($0) }; return p.count == 3 ? Calendar.current.date(from: DateComponents(year: p[0], month: p[1], day: p[2])) : nil }
    private static func iso(_ d: Date) -> String { let c = Calendar.current.dateComponents([.year, .month, .day], from: d); return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0) }
    private var start: Date { Self.day(first) ?? .distantPast }
    private var want: JSONValue { .obj(["from": .str(Self.iso(from)), "to": .str(Self.iso(to)), "pics": .bool(pics), "gone": .bool(gone)]) }
    private struct What: Hashable { var a: String, b: String, gone: Bool }
    var body: some View {
        Form {
            Section {
                DatePicker("From", selection: $from, in: min(start, to)...to, displayedComponents: .date)
                DatePicker("To", selection: $to, in: from...max(from, Date()), displayedComponents: .date)
                if Self.iso(from) != Self.iso(max(start, .distantPast)) || Self.iso(to) != Self.iso(Date()) { Button("The whole conversation") { withAnimation { from = start; to = Date() } } }
            }
            Section {
                Picker("As", selection: $pdf) { Text("PDF").tag(true); Text("Web page").tag(false) }.pickerStyle(.segmented)
                Toggle("Pictures", isOn: $pics).tint(Theme.toggle)
                Toggle("Deleted and unsent messages", isOn: $gone).tint(Theme.toggle)
            } footer: { Text("Your comments, notes, call summaries, transcripts, picture descriptions and what edited messages said before are never in it.") }
            Section { BigButton(t: !busy.isEmpty ? busy : n == 0 ? "No messages then" : "Make it · \(n.formatted()) message\(n == 1 ? "" : "s")", icon: "doc.richtext", busy: !busy.isEmpty) { make() }.disabled(n == 0).accessibilityIdentifier("page-make") }.listRowBackground(Color.clear).listRowInsets(EdgeInsets())
        }
        .disabled(!busy.isEmpty)
        .bar("Save as a page").presentationDetents([.large])
        .task(id: What(a: Self.iso(from), b: Self.iso(to), gone: gone)) { n = await Core.shared.ask("pageCount", .str(file), want) ?? 0 }
        .quickLookPreview($made)
        .onDisappear { if made == nil { job?.cancel() } }
    }
    private func make() {
        busy = "Making it…"; let w = want, f = file, asPDF = pdf
        job = Task {
            do {
                guard let p: Page = await Core.shared.ask("page", .str(f), w) else { throw CocoaError(.fileReadUnknown) }
                let r = try await p.whole { k in busy = "Pictures: \(k) of \(p.pics.count)" }; busy = asPDF ? "Making the PDF…" : "Making it…"
                let u = try await Paper.file(r.html, name: "\(p.name), \(p.range)", pdf: asPDF); guard !Task.isCancelled else { return }
                if r.left > 0 { Store.shared.say("\(r.left) picture\(r.left == 1 ? "" : "s") couldn’t be had or didn’t fit") }
                busy = ""; Buzz.good(); made = u
            } catch { if !Task.isCancelled { busy = ""; Store.shared.say("That didn’t work. Try fewer days, or no pictures.") } }
        }
    }
}

struct Page: Decodable, Sendable {
    var html = "", n = 0, range = "", name = "", pics: [String] = [], emos: [String] = []
    /// The most its pictures may add up to: a bigger page is slow to open anywhere.
    static let most = 25_000_000
    /// With its pictures inside it. left: how many aren't.
    @MainActor func whole(_ progress: (Int) -> Void) async throws -> (html: String, left: Int) {
        var css = "", out = "", left = 0, size = 0
        for (i, f) in emos.enumerated() { if let p = await Media.shared.image(f, 96, asked: true), let d = p.pngData() { css += ".e\(i){content:url(data:image/png;base64,\(d.base64EncodedString()))}\n" } }
        let parts = html.components(separatedBy: "src=\"pic:"); out = parts[0].replacingOccurrences(of: "/*EMOJI*/", with: css)
        for s in parts.dropFirst() {
            try Task.checkCancellation(); let q = s.firstIndex(of: "\"") ?? s.startIndex, i = Int(s[..<q]) ?? 0; progress(i + 1); var data = ""
            if size < Self.most, i < pics.count, let p = await Media.shared.image(pics[i], 900, asked: true) { data = await Task.detached { Self.jpeg(p)?.base64EncodedString() ?? "" }.value }
            if data.isEmpty { left += 1; out += "src=\"data:,\" hidden" + s[s.index(after: q)...] } else { size += data.count; out += "src=\"data:image/jpeg;base64," + data + s[q...] }
        }
        return (out, left)
    }
    /// On white: a see-through picture would have a black ground otherwise.
    nonisolated private static func jpeg(_ p: UIImage) -> Data? {
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true; let s = CGSize(width: p.size.width * p.scale, height: p.size.height * p.scale)
        return UIGraphicsImageRenderer(size: s, format: f).image { c in UIColor.white.setFill(); c.fill(CGRect(origin: .zero, size: s)); p.draw(in: CGRect(origin: .zero, size: s)) }.jpegData(compressionQuality: 0.82)
    }
}

/// A page as a file: as it is, or printed on A4 as a PDF by the web view that draws it.
@MainActor final class Paper: NSObject, WKNavigationDelegate {
    private var go: CheckedContinuation<Void, Error>?
    static func file(_ html: String, name: String, pdf: Bool) async throws -> URL {
        let bad = CharacterSet(charactersIn: "/\\:*?\"<>|\n"), dir = FileManager.default.temporaryDirectory.appendingPathComponent("share", isDirectory: true); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let to = dir.appendingPathComponent(name.components(separatedBy: bad).joined(separator: " ")), page = to.appendingPathExtension("html"), d = Data(html.utf8)
        try d.write(to: page, options: [.atomic, .completeFileProtectionUnlessOpen]); guard pdf else { return page }
        defer { try? FileManager.default.removeItem(at: page) }
        let out = to.appendingPathExtension("pdf"); try await Paper().print(page).write(to: out, options: [.atomic, .completeFileProtectionUnlessOpen]); return out
    }
    private func print(_ u: URL) async throws -> Data {
        let c = WKWebViewConfiguration(); c.defaultWebpagePreferences.allowsContentJavaScript = false; c.websiteDataStore = .nonPersistent()
        let sheet = CGRect(x: 0, y: 0, width: 595.2, height: 841.8), v = WKWebView(frame: sheet, configuration: c); v.navigationDelegate = self
        try await withCheckedThrowingContinuation { k in go = k; v.loadFileURL(u, allowingReadAccessTo: u) }
        let r = UIPrintPageRenderer(); r.addPrintFormatter(v.viewPrintFormatter(), startingAtPageAt: 0)
        r.setValue(NSValue(cgRect: sheet), forKey: "paperRect"); r.setValue(NSValue(cgRect: sheet.insetBy(dx: 42, dy: 46)), forKey: "printableRect")
        let d = NSMutableData(); UIGraphicsBeginPDFContextToData(d, sheet, nil); let n = r.numberOfPages; r.prepare(forDrawingPages: NSRange(location: 0, length: n))
        for i in 0..<n { UIGraphicsBeginPDFPage(); r.drawPage(at: i, in: UIGraphicsGetPDFContextBounds()); if i % 20 == 19 { await Task.yield(); if Task.isCancelled { break } } }
        UIGraphicsEndPDFContext(); try Task.checkCancellation(); guard n > 0, d.length > 0 else { throw CocoaError(.fileWriteUnknown) }; return d as Data
    }
    func webView(_ v: WKWebView, didFinish n: WKNavigation!) { go?.resume(); go = nil }
    func webView(_ v: WKWebView, didFail n: WKNavigation!, withError e: Error) { go?.resume(throwing: e); go = nil }
    func webView(_ v: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) { go?.resume(throwing: e); go = nil }
    func webViewWebContentProcessDidTerminate(_ v: WKWebView) { go?.resume(throwing: CocoaError(.fileReadTooLarge)); go = nil }
}
