import SwiftUI
import UniformTypeIdentifiers

/// "Share to Messages": puts the words or link in someone's message box. Screenshots go to the computer, for Claude to add to a conversation.
/// It never sends anything to anyone.
final class ShareController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let h = UIHostingController(rootView: ShareView(load: { [weak self] in await self?.words() ?? "" }, pics: { [weak self] in await self?.pictures() ?? [] }, done: { [weak self] in self?.extensionContext?.completeRequest(returningItems: nil) }))
        addChild(h); h.view.frame = view.bounds; h.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]; view.addSubview(h.view); h.didMove(toParent: self)
    }
    private func pictures() async -> [URL] {
        let to = FileManager.default.temporaryDirectory.appendingPathComponent("in", isDirectory: true); try? FileManager.default.removeItem(at: to); try? FileManager.default.createDirectory(at: to, withIntermediateDirectories: true)
        var out: [URL] = []
        for i in (extensionContext?.inputItems as? [NSExtensionItem]) ?? [] { for p in i.attachments ?? [] where p.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            let mine = to.appendingPathComponent("\(out.count)")
            let ok = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in _ = p.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) { u, _ in c.resume(returning: u.map { (try? FileManager.default.copyItem(at: $0, to: mine)) != nil } ?? false) } }
            if ok { out.append(mine) }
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
    let load: () async -> String, pics: () async -> [URL], done: () -> Void
    @State private var shots: [URL] = []
    private var claude: Bool { !shots.isEmpty }
    private var ready: Bool { put.isEmpty && (claude || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
    @State private var text = ""
    @State private var q = ""
    @State private var people: [SharePerson] = []
    @State private var put = ""
    @State private var later = false
    var body: some View {
        NavigationStack {
            List {
                if claude {
                    Section { Label(shots.count == 1 ? "1 screenshot for Claude to add" : "\(shots.count) screenshots for Claude to add", systemImage: "text.viewfinder") } footer: { Text("Choose whose conversation it is. It goes to your computer when you next open My Messages, and Claude adds it there when you ask.") }
                    Section { Button { shoot("") } label: { HStack { Label("Somebody new", systemImage: "person.crop.circle.badge.plus"); Spacer(); if put == "new" { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) } } }.disabled(!put.isEmpty) }
                } else {
                    Section { TextField("What to share", text: $text, axis: .vertical).lineLimit(2...5); Picker("Where it goes", selection: $later) { Text("Message box").tag(false); Text("For later").tag(true) }.pickerStyle(.segmented) } footer: { Text(later ? "Kept with things to bring up with them. Nothing is sent." : "It waits in the message box. Nothing is sent until you send it.") }
                }
                Section { if people.isEmpty { Text("Open My Messages and connect to your computer first.").foregroundStyle(.secondary) }
                    ForEach(people.filter { q.isEmpty || ($0.n + " " + $0.k).localizedCaseInsensitiveContains(q) }) { p in Button { pick(p) } label: { HStack(spacing: 12) { if let i = Shared.picture(p.a) { Image(uiImage: i).resizable().scaledToFill().frame(width: 38, height: 38).clipShape(.circle) } else { Initials(a: p.a, size: 38) }; Text(p.n).foregroundStyle(Color.primary); Spacer(); if put == p.f { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) } } }.disabled(!ready) } }
            }.searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "Who for?").navigationTitle("My Messages").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: done) } }
        }.tint(Color(light: "#4f46e5", dark: "#a5a0ff")).task { people = Shared.read("people.json", as: [SharePerson].self) ?? []; text = await load(); if text.isEmpty { shots = await pics() } }
    }
    private func shoot(_ f: String) { guard ready else { return }; put = f.isEmpty ? "new" : f; let l = shots; Task { let n = await Task.detached { Shots.add(l, file: f) }.value; if n == 0 { put = ""; return }; try? await Task.sleep(for: .milliseconds(500)); done() } }
    private func pick(_ p: SharePerson) {
        guard ready else { return }; if claude { shoot(p.f); return }
        var l = Shared.read("inbox.json", as: [ShareItem].self) ?? []; l.append(ShareItem(file: p.f, text: text, at: Date().timeIntervalSince1970 * 1000, later: later ? true : nil))
        if Shared.write("inbox.json", l) { put = p.f; Task { try? await Task.sleep(for: .milliseconds(500)); done() } }
    }
}
