import SwiftUI
import ImageIO
import UniformTypeIdentifiers

/// "Share to Messages": puts the words, link or photos in someone's message box. Screenshots of other apps go to the computer, for Claude to add to a conversation.
/// It never sends anything to anyone.
final class ShareController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let h = UIHostingController(rootView: ShareView(screen: { [weak self] in self?.view.window?.windowScene?.screen.nativeBounds.size ?? .zero }, load: { [weak self] in await self?.words() ?? "" }, pics: { [weak self] in await self?.pictures() ?? [] }, done: { [weak self] in self?.extensionContext?.completeRequest(returningItems: nil) }))
        addChild(h); h.view.frame = view.bounds; h.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]; view.addSubview(h.view); h.didMove(toParent: self)
    }
    private func pictures() async -> [URL] {
        let to = FileManager.default.temporaryDirectory.appendingPathComponent("in", isDirectory: true); try? FileManager.default.removeItem(at: to); try? FileManager.default.createDirectory(at: to, withIntermediateDirectories: true)
        var out: [URL] = []
        for i in (extensionContext?.inputItems as? [NSExtensionItem]) ?? [] { for p in i.attachments ?? [] where p.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            let n = out.count
            let got = await withCheckedContinuation { (c: CheckedContinuation<URL?, Never>) in _ = p.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) { u, _ in c.resume(returning: u.flatMap { let mine = to.appendingPathComponent("Photo \(n + 1)").appendingPathExtension($0.pathExtension.isEmpty ? "jpg" : $0.pathExtension.lowercased()); return (try? FileManager.default.copyItem(at: $0, to: mine)) != nil ? mine : nil }) } }
            if let got { out.append(got) }
        } }
        return out
    }
    private func words() async -> String {
        var out: [String] = []
        for i in (extensionContext?.inputItems as? [NSExtensionItem]) ?? [] { for p in i.attachments ?? [] {
            if p.hasItemConformingToTypeIdentifier(UTType.url.identifier), let u = try? await p.loadItem(forTypeIdentifier: UTType.url.identifier) as? URL, !u.isFileURL { out.append(u.absoluteString) } else if p.hasItemConformingToTypeIdentifier(UTType.plainText.identifier), let s = try? await p.loadItem(forTypeIdentifier: UTType.plainText.identifier) as? String { out.append(s) }
        } }
        return out.joined(separator: "\n")
    }
}
struct ShareView: View {
    let screen: () -> CGSize, load: () async -> String, pics: () async -> [URL], done: () -> Void
    @State private var shots: [URL] = []
    private var pictures: Bool { !shots.isEmpty }
    /// Screenshots of another app, for Claude to add, rather than photos to send.
    @State private var claude = false
    private var ready: Bool { put.isEmpty && (pictures || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
    @State private var text = ""
    @State private var q = ""
    @State private var people: [SharePerson] = []
    @State private var put = ""
    @State private var later = false
    var body: some View {
        NavigationStack {
            List {
                if pictures {
                    Section { Picker("What they’re for", selection: $claude) { Text("To send").tag(false); Text("For Claude to add").tag(true) }.pickerStyle(.segmented).listRowBackground(Color.clear).listRowInsets(EdgeInsets()) } footer: {
                        Text(claude ? (shots.count == 1 ? "A screenshot of another app: choose whose conversation it is. It goes" : "\(shots.count) screenshots of another app: choose whose conversation they are. They go") + " to your computer when you next open My Messages, for Claude to add when you ask." : (shots.count == 1 ? "It waits" : "All \(shots.count) wait") + " in the message box of whoever you choose. Nothing is sent until you send it.")
                    }
                    if claude { Section { Button { shoot("") } label: { HStack { Label("Somebody new", systemImage: "person.crop.circle.badge.plus"); Spacer(); if put == "new" { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) } } }.disabled(!put.isEmpty) } }
                } else {
                    Section { TextField("What to share", text: $text, axis: .vertical).lineLimit(2...5); Picker("Where it goes", selection: $later) { Text("Message box").tag(false); Text("For later").tag(true) }.pickerStyle(.segmented) } footer: { Text(later ? "Kept with things to bring up with them. Nothing is sent." : "It waits in the message box. Nothing is sent until you send it.") }
                }
                Section { if people.isEmpty { Text("Open My Messages and connect to your computer first.").foregroundStyle(.secondary) }
                    ForEach(people.filter { q.isEmpty || ($0.n + " " + $0.k).localizedCaseInsensitiveContains(q) }) { p in Button { pick(p) } label: { HStack(spacing: 12) { if let i = Shared.picture(p.a) { Image(uiImage: i).resizable().scaledToFill().frame(width: 38, height: 38).clipShape(.circle) } else { Initials(a: p.a, size: 38) }; Text(p.n).foregroundStyle(Color.primary); Spacer(); if put == p.f { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) } } }.disabled(!ready) } }
            }.listSectionSpacing(.compact).searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "Who for?").navigationTitle("My Messages").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: done) } }
        }.tint(Color(light: "#4f46e5", dark: "#a5a0ff")).task { people = Shared.read("people.json", as: [SharePerson].self) ?? []; text = await load(); if text.isEmpty { let l = await pics(); let s = screen(); claude = !l.isEmpty && l.allSatisfy { Self.shot($0, s) }; shots = l } }
    }
    /// A picture exactly as big as this iPhone's screen is a screenshot.
    private static func shot(_ u: URL, _ b: CGSize) -> Bool {
        guard let s = CGImageSourceCreateWithURL(u as CFURL, nil), let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any], let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int else { return false }
        return min(w, h) == Int(min(b.width, b.height)) && max(w, h) == Int(max(b.width, b.height))
    }
    private func shoot(_ f: String) { guard ready else { return }; put = f.isEmpty ? "new" : f; let l = shots; Task { let n = await Task.detached { Shots.add(l, file: f) }.value; if n == 0 { put = ""; return }; try? await Task.sleep(for: .milliseconds(500)); done() } }
    private func pick(_ p: SharePerson) {
        guard ready else { return }; if claude { shoot(p.f); return }
        var names: [String]? = nil
        if pictures {
            names = []; if let d = Shared.waiting("") { try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]) }
            for u in shots { let n = UUID().uuidString.lowercased() + "." + u.pathExtension; if let to = Shared.waiting(n), (try? FileManager.default.copyItem(at: u, to: to)) != nil { names!.append(n) } }
            if names!.isEmpty { return }
        }
        var l = Shared.read("inbox.json", as: [ShareItem].self) ?? []; l.append(ShareItem(file: p.f, text: pictures ? "" : text, at: Date().timeIntervalSince1970 * 1000, later: later && !pictures ? true : nil, pics: names))
        if Shared.write("inbox.json", l) { put = p.f; Task { try? await Task.sleep(for: .milliseconds(500)); done() } }
    }
}
