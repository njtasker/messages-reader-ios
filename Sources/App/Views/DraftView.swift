import SwiftUI

/// The draft for a conversation: written with Claude or on the computer. Every change is a new version; none is ever lost.
struct DraftView: View {
    let m: ThreadModel
    @State private var d: Draft? = nil
    @State private var edit: [String]? = nil
    /// The version being changed: another can arrive while you write.
    @State private var base: Draft? = nil
    @State private var older = false
    @State private var changes = false
    @State private var say = ""
    @State private var to: Int? = nil
    @State private var busy = false
    @State private var dropping = false
    @FocusState private var on: Bool
    private var changed: Bool { edit != nil && edit != base?.msgs.map(\.edit) }
    var body: some View {
        ScrollView {
            if let d {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .top) {
                        about(d); Spacer(minLength: 8)
                        if edit == nil, !d.ch.isEmpty { Toggle("Changes", isOn: $changes.animation(.snappy(duration: 0.2))).toggleStyle(.button).buttonBorderShape(.capsule).font(.subheadline.weight(.semibold)).tint(Theme.accent).accessibilityIdentifier("draft-changes") }
                    }
                    if edit != nil { editor(d) } else if changes, !d.ch.isEmpty { compared(d) } else { body(d) }
                    if edit == nil {
                        if !d.ideas.isEmpty { head("Ideas"); ForEach(d.ideas) { i in note(i) { UIPasteboard.general.string = i.t; Store.shared.say("Copied") } } }
                        head("Comments"); ForEach(d.threads, id: \.self) { t in VStack(alignment: .leading, spacing: 8) { note(t.root); ForEach(t.re) { note($0).padding(.leading, 18) }; Button("Answer") { to = t.root.id; on = true }.font(.subheadline.weight(.semibold)) } }
                        commenter(d)
                        if !d.older.isEmpty { DisclosureGroup("Earlier versions · \(d.older.count)", isExpanded: $older) { VStack(alignment: .leading, spacing: 16) { ForEach(d.older, id: \.self) { v in VStack(alignment: .leading, spacing: 6) { Text(["Version \(v.n)", v.by, v.at].filter { !$0.isEmpty }.joined(separator: " · ")).font(.footnote.weight(.semibold)).foregroundStyle(Theme.dim); if !v.note.isEmpty { Text(v.note).font(.footnote).foregroundStyle(Theme.dim) }; ForEach(Array(v.t.enumerated()), id: \.offset) { Text($0.element).textSelection(.enabled).padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Theme.card, in: .rect(cornerRadius: 14)) } } } }.padding(.top, 12) }.font(.subheadline.weight(.semibold)).tint(Theme.text) }
                    }
                }.padding(18)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaBar(edge: .bottom) { if let d, edit == nil, !on { foot(d) } }.scrollEdgeEffectStyle(.hard, for: .bottom)
        .toolbar { if edit == nil { ToolbarItem(placement: .topBarTrailing) { Button("Ask Claude", systemImage: "sparkles") { m.sheet = .claude }.accessibilityIdentifier("draft-ask") } } }
        .bar("Draft", written: changed || !say.blank)
        .task(id: Store.shared.tick(m.file)) { let x: Draft? = await Core.shared.ask("draft", .str(m.file), .str(m.info?.way ?? "")); if let x { d = x } else if d != nil { m.sheet = nil } }
        .confirmationDialog("Discard your changes?", isPresented: $dropping, titleVisibility: .visible) { Button("Discard", role: .destructive) { edit = nil } }
    }
    /// A version of it that waits to be sent, or how to send it.
    private func foot(_ d: Draft) -> some View {
        let waits = Timed.shared.of(m.file).filter { $0.steps != nil }, this = waits.contains { $0.draft == d.n && $0.st.isEmpty }
        return VStack(spacing: 10) {
            ForEach(waits) { x in TimedRow(x: x, title: x.draft == d.n ? "This draft" : "Version \(x.draft), not this one", inDraft: true) { m.timed(x, $0) } }
            HStack(spacing: 10) {
                Button { base = d; edit = d.msgs.map(\.edit) } label: { Text("Edit").font(.headline).frame(minWidth: 52, maxWidth: this ? .infinity : nil, minHeight: 34) }.buttonStyle(.glass).disabled(d.msgs.isEmpty).accessibilityIdentifier("draft-edit")
                if !this {
                    BigButton(t: d.wayL.isEmpty ? "Can’t send now" : "Send by " + d.wayL) { Task { await m.sendDraft(d) } }.disabled((d.wayL.isEmpty && !d.msgs.isEmpty) || (d.msgs.isEmpty && !d.reacts.contains { $0.can == 1 && $0.done == 0 })).accessibilityIdentifier("draft-send")
                    if Timed.shared.can, !d.wayL.isEmpty, !d.msgs.isEmpty { Button { m.sheet = .whenDraft(d) } label: { Image(systemName: "clock").font(.headline).frame(width: 22, height: 34) }.buttonStyle(.glass).buttonBorderShape(.circle).accessibilityLabel("Send later").accessibilityIdentifier("draft-later") }
                }
            }
        }.padding(.horizontal, 18).padding(.bottom, 8)
    }
    private func about(_ d: Draft) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Version \(d.n)" + (d.by.isEmpty ? "" : " · " + d.by)).font(.headline)
            Text([d.at, d.wayL].filter { !$0.isEmpty }.joined(separator: " · ")).font(.subheadline).foregroundStyle(Theme.dim)
            if !d.note.isEmpty { Text(d.note).font(.subheadline).foregroundStyle(Theme.dim).padding(.top, 3) }
        }
    }
    /// What's different from the version before: new words underlined, removed ones struck through.
    private func compared(_ d: Draft) -> some View {
        VStack(alignment: .leading, spacing: 8) { ForEach(Array(d.ch.enumerated()), id: \.offset) { _, l in Text(Self.marked(l)).font(.system(size: Prefs.shared.size)).padding(.horizontal, 14).padding(.vertical, 11).frame(maxWidth: .infinity, alignment: .leading).background(Theme.card, in: .rect(cornerRadius: 18)) } }
    }
    private static func marked(_ l: [Changed]) -> AttributedString {
        var out = AttributedString()
        for x in l {
            var a = AttributedString(x.t)
            if x.o == "+" { a.underlineStyle = .single; a.foregroundColor = Theme.accent } else if x.o == "-" { a.strikethroughStyle = .single; a.foregroundColor = Theme.dim; if out.characters.last.map({ !$0.isWhitespace }) == true { out += AttributedString(" ") }; a += AttributedString(" ") } else { a.foregroundColor = Theme.text }
            out += a
        }
        return out
    }
    private func head(_ t: String) -> some View { Text(t).font(.headline).padding(.top, 6) }
    @ViewBuilder private func body(_ d: Draft) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(d.reacts, id: \.self) { r in HStack(spacing: 10) { EmojiView(e: r.e, img: r.img, size: 26); Text("\(Text(r.who).fontWeight(.semibold)) \(r.words)").lineLimit(2); Spacer(minLength: 0); if r.done == 1 { Text("Done") } else if r.can == 0 { Text("Can’t go from here") } }.font(.subheadline).foregroundStyle(Theme.dim).padding(12).background(Theme.card, in: .rect(cornerRadius: 14)) }
            ForEach(Array(d.msgs.enumerated()), id: \.offset) { _, x in VStack(alignment: .leading, spacing: 6) { if !x.reQ.isEmpty { Label(x.reQ, systemImage: "arrowshape.turn.up.left.fill").font(.footnote).foregroundStyle(Theme.dim).lineLimit(1) }; RichView(blocks: x.b, size: Prefs.shared.size, color: Theme.text, shown: .constant(true)) }.padding(.horizontal, 14).padding(.vertical, 11).frame(maxWidth: .infinity, alignment: .leading).background(Theme.accent.opacity(0.12), in: .rect(cornerRadius: 18)).contextMenu { Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = x.t } } }
        }
    }
    private func editor(_ d: Draft) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(edit!.indices, id: \.self) { i in TextField("Message", text: Binding { edit.map { i < $0.count ? $0[i] : "" } ?? "" } set: { if edit != nil, i < edit!.count { edit![i] = $0 } }, axis: .vertical).font(.system(size: Prefs.shared.size)).padding(14).background(Theme.card, in: .rect(cornerRadius: 18)).accessibilityIdentifier("draft-\(i)") }
            if let b = base, b.n != d.n { Label("Version \(d.n) arrived while you were writing. Yours will be saved after it; both are kept.", systemImage: "info.circle").font(.footnote).foregroundStyle(Theme.dim) }
            Button("Another message", systemImage: "plus") { edit!.append("") }.font(.subheadline.weight(.semibold))
            BigButton(t: "Save as a new version", busy: busy) { save(base ?? d) }.disabled(edit!.allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }).accessibilityIdentifier("draft-save")
            Button { if changed { dropping = true } else { edit = nil } } label: { Text("Cancel").frame(maxWidth: .infinity, minHeight: 30) }.buttonStyle(.glass)
        }
    }
    private func save(_ d: Draft) {
        let l = edit ?? []; busy = true
        Task {
            var out: [JSONValue] = [], re: [JSONValue] = []
            for (i, t) in l.enumerated() where !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let was = i < d.msgs.count ? d.msgs[i] : nil
                // unchanged ones keep their formatting exactly; plain ones are made safe for the draft's own
                if let was, was.edit == t { out.append(.str(was.raw)) } else if was?.free == 0 { out.append(.str(t)) } else { out.append(.str(await Core.shared.ask("escapeMd", .str(t)) ?? t)) }
                re.append(was.flatMap { $0.re.isEmpty ? nil : .str($0.re) } ?? .null)
            }
            if await Saver.go("draft", m.file, ["messages": .arr(out), "md": .bool(true), "replies": .arr(re)], done: "Saved as a new version") { edit = nil }
            busy = false
        }
    }
    private func note(_ n: DraftNote, copy: (() -> Void)? = nil) -> some View {
        VStack(alignment: .leading, spacing: 3) { Text([n.by, n.at].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption.weight(.semibold)).foregroundStyle(Theme.dim); Text(n.t).textSelection(.enabled) }.padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Theme.note, in: .rect(cornerRadius: 14)).contextMenu { if let copy { Button("Copy", systemImage: "doc.on.doc", action: copy) } }
    }
    private func commenter(_ d: Draft) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let to { HStack { Text("Answering: " + (d.threads.first { $0.root.id == to }?.root.t ?? "")).lineLimit(1); Spacer(); Button("Cancel") { self.to = nil } }.font(.footnote).foregroundStyle(Theme.dim) }
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Comment for Claude, or for later", text: $say, axis: .vertical).lineLimit(1...6).focused($on).padding(12).background(Theme.card, in: .rect(cornerRadius: 16)).accessibilityIdentifier("draft-comment")
                Button { busy = true; let t = say; Task { if await Saver.go("draft", m.file, ["text": .str(t), "replyTo": to.map { .num(Double($0)) } ?? .null], done: "Comment saved") { say = ""; to = nil; on = false }; busy = false } } label: { Image(systemName: "arrow.up").fontWeight(.bold).frame(width: 30, height: 30) }.buttonStyle(.glassProminent).tint(Theme.solid).buttonBorderShape(.circle).disabled(busy || say.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).accessibilityLabel("Save comment")
            }
        }
    }
}
