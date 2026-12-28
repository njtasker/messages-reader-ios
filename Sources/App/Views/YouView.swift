import SwiftUI

/// What you've written about yourself: who you are, how you write, and notes. Claude reads it when it helps with a reply. The same page is
/// in Messages on the computer (Settings → You).
struct YouView: View {
    static let file = "Me.md"
    @State private var you: You? = nil
    @State private var editing = false
    @State private var noting = false
    @State private var changing: NoteEntry? = nil
    private var edits: Bool { Store.shared.sync.me }
    var body: some View {
        List {
            if let y = you {
                let short = y.fields.filter { $0.long == 0 && !$0.v.isEmpty }
                ForEach(y.fields.filter { $0.long == 1 }) { f in Section(f.l) { if f.b.isEmpty { Text(f.k == "writing" ? "Nothing yet. Say how you write: long or short, capitals, emoji, things you’d never say." : "Nothing yet. Say who you are: family, friends, interests, what’s going on.").foregroundStyle(Theme.dim) } else { RichView(blocks: f.b, size: Prefs.shared.size, color: Theme.text, shown: .constant(true)) } } }
                if !short.isEmpty { Section("Details") { ForEach(short) { f in LabeledContent(f.l) { Text(f.s).multilineTextAlignment(.trailing).textSelection(.enabled) } } } }
                if edits { Section { Button("Edit", systemImage: "pencil") { editing = true }.accessibilityIdentifier("edit-you") } }
                ForEach(y.notes, id: \.self) { g in Section { ForEach(Array(g.e.enumerated()), id: \.offset) { _, e in NoteRow(e: e).accessibilityElement(children: .contain).accessibilityIdentifier("note").contextMenu { if edits { Button("Edit", systemImage: "pencil") { changing = e } }; Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = e.was.text } }.swipeActions { if edits { Button("Edit", systemImage: "pencil") { changing = e }.tint(Theme.solid) } } } } header: { Text(g.n) } footer: { if !g.d.isEmpty { Text(g.d) } } }
                Section { if edits { Button("Add a note", systemImage: "square.and.pencil") { noting = true }.accessibilityIdentifier("add-note") } } footer: { Text(edits ? "Claude reads this when it helps you. Nobody you write to sees it, and it’s the same on your computers." : "To change it here, your computer needs a newer Messages: close it from the tray and open it again.") }
            }
        }
        .overlay { if you == nil { ProgressView() } }
        .contentMargins(.top, 6, for: .scrollContent).navigationTitle("You").navigationBarTitleDisplayMode(.inline)
        .task(id: Store.shared.tick(Self.file)) { you = await Core.shared.ask("you") ?? you }
        .sheet(isPresented: $editing) { if let you { YouEdit(was: you.fields) } }
        .sheet(item: $changing) { e in NoteView(file: Self.file, groups: groups, was: e.was) }
        .sheet(isPresented: $noting) { NoteView(file: Self.file, groups: groups) }
    }
    private var groups: [String] { let g = you?.groups ?? []; return g.isEmpty ? ["Things to remember"] : g }
}

struct YouEdit: View {
    let was: [YouField]
    @Environment(\.dismiss) private var dismiss
    @State private var now: [String: String] = [:]
    @State private var busy = false
    private func has(_ f: YouField) -> String { now[f.k] ?? f.v }
    private var changed: [YouField] { was.filter { has($0).trimmingCharacters(in: .whitespacesAndNewlines) != $0.v } }
    var body: some View {
        Form {
            ForEach(was.filter { $0.long == 1 }) { f in Section { TextField(f.k == "writing" ? "Short messages, lower case, few emoji…" : "Who you are, and what’s going on", text: text(f), axis: .vertical).lineLimit(4...14).accessibilityIdentifier("you-" + f.k) } header: { Text(f.l) } footer: { Text(f.k == "writing" ? "For drafts that sound like you." : "The first thing Claude reads about you.") } }
            Section("Details") { ForEach(was.filter { $0.long == 0 }) { f in if f.k == "birthday" { born(f) } else { LabeledContent(f.l) { TextField("Not set", text: text(f)).multilineTextAlignment(.trailing).textInputAutocapitalization(f.k == "email" ? .never : .sentences).autocorrectionDisabled(f.k != "work").keyboardType(f.k == "email" ? .emailAddress : f.k == "phone" ? .numbersAndPunctuation : .default).accessibilityLabel(f.l).accessibilityIdentifier("you-" + f.k) } } } }
            Section { BigButton(t: "Save", busy: busy) { save() }.disabled(changed.isEmpty).listRowInsets(EdgeInsets()).listRowBackground(Color.clear).accessibilityIdentifier("save-you") }
        }.bar("About you", written: !changed.isEmpty)
    }
    private func text(_ f: YouField) -> Binding<String> { Binding { has(f) } set: { now[f.k] = $0 } }
    @ViewBuilder private func born(_ f: YouField) -> some View {
        let v = has(f)
        Toggle(f.l, isOn: Binding { !v.isEmpty } set: { now[f.k] = $0 ? (f.v.isEmpty ? "2000-01-01" : f.v) : "" }).tint(Theme.toggle)
        if !v.isEmpty { DatePicker("Date", selection: Binding { Self.date(v) } set: { now[f.k] = Self.day($0) }, in: ...Date(), displayedComponents: .date) }
    }
    private static func date(_ s: String) -> Date { let p = s.split(separator: "-").compactMap { Int($0) }; return p.count == 3 ? Calendar.current.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12)) ?? Date() : Date() }
    private static func day(_ d: Date) -> String { let c = Calendar.current.dateComponents([.year, .month, .day], from: d); return String(format: "%04d-%02d-%02d", c.year ?? 2000, c.month ?? 1, c.day ?? 1) }
    private func save() {
        var a: [String: JSONValue] = [:], w: [String: JSONValue] = [:]
        for f in changed { a[f.k] = .str(has(f).trimmingCharacters(in: .whitespacesAndNewlines)); w[f.k] = .str(f.v) }
        a["was"] = .obj(w); busy = true
        Task { if await Saver.go("note", YouView.file, ["about": .obj(a), "title": .str("About you")], done: "Saved") { dismiss() }; busy = false }
    }
}
