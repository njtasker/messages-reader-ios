import SwiftUI
import UniformTypeIdentifiers

/// "Share to Messages": puts the words or link in someone's message box. It never sends anything.
final class ShareController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let h = UIHostingController(rootView: ShareView(load: { [weak self] in await self?.words() ?? "" }, done: { [weak self] in self?.extensionContext?.completeRequest(returningItems: nil) }))
        addChild(h); h.view.frame = view.bounds; h.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]; view.addSubview(h.view); h.didMove(toParent: self)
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
    let load: () async -> String, done: () -> Void
    @State private var text = ""
    @State private var q = ""
    @State private var people: [SharePerson] = []
    @State private var put = ""
    var body: some View {
        NavigationStack {
            List {
                Section { TextField("What to put in the message box", text: $text, axis: .vertical).lineLimit(2...5) } footer: { Text("It waits in the message box. Nothing is sent until you send it.") }
                Section { if people.isEmpty { Text("Open My Messages and connect to your computer first.").foregroundStyle(.secondary) }
                    ForEach(people.filter { q.isEmpty || ($0.n + " " + $0.k).localizedCaseInsensitiveContains(q) }) { p in Button { pick(p) } label: { HStack(spacing: 12) { if let i = Shared.picture(p.a) { Image(uiImage: i).resizable().scaledToFill().frame(width: 38, height: 38).clipShape(.circle) } else { Initials(a: p.a, size: 38) }; Text(p.n).foregroundStyle(.primary); Spacer(); if put == p.f { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) } } }.disabled(text.isEmpty || !put.isEmpty) } }
            }.searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "Who for?").navigationTitle("My Messages").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: done) } }
        }.task { people = Shared.read("people.json", as: [SharePerson].self) ?? []; text = await load() }
    }
    private func pick(_ p: SharePerson) {
        guard put.isEmpty, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        var l = Shared.read("inbox.json", as: [ShareItem].self) ?? []; l.append(ShareItem(file: p.f, text: text, at: Date().timeIntervalSince1970 * 1000))
        if Shared.write("inbox.json", l) { put = p.f; Task { try? await Task.sleep(for: .milliseconds(500)); done() } }
    }
}
