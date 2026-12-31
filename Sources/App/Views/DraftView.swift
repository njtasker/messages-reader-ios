import SwiftUI
import PhotosUI

/// The draft for a conversation: written with Claude or on the computer. Every change is a new version; none is ever lost.
struct DraftView: View {
    let m: ThreadModel
    @State private var d: Draft? = nil
    @State private var edit: [Line]? = nil
    @State private var aside: [Aside] = []
    /// The version being changed: another can arrive while you write.
    @State private var base: Draft? = nil
    @State private var older = false
    @State private var changes = false
    @State private var say = ""
    @State private var to: Int? = nil
    /// The message a comment is about.
    @State private var about: Int? = nil
    @State private var ending = false
    @State private var busy = false
    @State private var dropping = false
    @FocusState private var on: Bool
    /// The message pictures are being added to.
    @State private var into: UUID? = nil
    @State private var choosing = false
    @State private var filing = false
    @State private var chosen: [PhotosPickerItem] = []
    @State private var getting = false
    private var changed: Bool { guard let l = edit, let b = base else { return false }; return !aside.isEmpty || l.count != b.msgs.count || zip(l, b.msgs.enumerated()).contains { $0.t != $1.element.edit || $0.pre != $1.element.pre || $0.m != $1.offset } }
    var body: some View {
        ScrollViewReader { page in ScrollView {
            if let d {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .top) {
                        about(d); Spacer(minLength: 8)
                        if edit == nil, !d.ch.isEmpty { Toggle("Changes", isOn: $changes.animation(.snappy(duration: 0.2))).toggleStyle(.button).buttonBorderShape(.capsule).font(.subheadline.weight(.semibold)).tint(Theme.accent).accessibilityIdentifier("draft-changes") }
                    }
                    if edit != nil { editor(d) } else if changes, !d.ch.isEmpty { compared(d) } else { body(d) }
                    ideas(d)
                    if edit == nil {
                        head("Comments"); ForEach(d.threads.filter { $0.done == 0 && ($0.k < 0 || changes && !d.ch.isEmpty) }) { thread($0) }
                        commenter(d).id("say")
                        let done = d.threads.filter { $0.done == 1 }
                        if !done.isEmpty { DisclosureGroup("Done · \(done.count)") { VStack(alignment: .leading, spacing: 16) { ForEach(done) { thread($0) } }.padding(.top, 12) }.font(.subheadline.weight(.semibold)).tint(Theme.text) }
                        if !d.older.isEmpty { DisclosureGroup("Earlier versions · \(d.older.count)", isExpanded: $older) { VStack(alignment: .leading, spacing: 16) { ForEach(d.older, id: \.self) { v in VStack(alignment: .leading, spacing: 6) { Text(["Version \(v.n)", v.by, v.at].filter { !$0.isEmpty }.joined(separator: " · ")).font(.footnote.weight(.semibold)).foregroundStyle(Theme.dim); if !v.note.isEmpty { Text(v.note).font(.footnote).foregroundStyle(Theme.dim) }; ForEach(Array(v.t.enumerated()), id: \.offset) { Text($0.element).textSelection(.enabled).padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Theme.card, in: .rect(cornerRadius: 14)) } } } }.padding(.top, 12) }.font(.subheadline.weight(.semibold)).tint(Theme.text) }
                    }
                }.padding(18)
            }
        }
        .onChange(of: on) { if on { Task { try? await Task.sleep(for: .milliseconds(420)); withAnimation(.snappy(duration: 0.25)) { page.scrollTo("say", anchor: UnitPoint(x: 0.5, y: 0.86)) } } } }
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaBar(edge: .bottom) { if let d, edit == nil, !on { foot(d) } }.scrollEdgeEffectStyle(.hard, for: .bottom)
        .toolbar { if let d, let l = edit {
            // (the one under the messages is behind the keyboard while you write)
            ToolbarItem(placement: .topBarTrailing) { Button("Save") { save(base ?? d) }.fontWeight(.semibold).disabled(!changed || getting || busy || l.allSatisfy(\.empty)).accessibilityLabel("Save as a new version").accessibilityIdentifier("draft-save-top") }
        } else if edit == nil {
            ToolbarItem(placement: .topBarTrailing) { Button("Ask Claude", systemImage: "sparkles") { m.sheet = .claude }.accessibilityIdentifier("draft-ask") }
            if let d, !d.msgs.isEmpty { ToolbarItem(placement: .topBarTrailing) { Menu("More", systemImage: "ellipsis") {
                Button("Copy all of it", systemImage: "doc.on.doc") { UIPasteboard.general.string = d.msgs.map(\.t).joined(separator: "\n\n"); Store.shared.say("Copied") }
                if Store.shared.sync.drafts, !Timed.shared.of(m.file).contains(where: { $0.steps != nil }) { Button("Discard this draft…", systemImage: "trash", role: .destructive) { ending = true } }
            }.accessibilityIdentifier("draft-menu")
                .confirmationDialog("Discard this draft?", isPresented: $ending, titleVisibility: .visible) { Button("Discard the draft", role: .destructive) { discard(d) } } message: { Text("Every version is kept on your computer, and its ideas stay for the next one.") } } }
        } }

        .photosPicker(isPresented: $choosing, selection: $chosen, maxSelectionCount: Pics.most, matching: .any(of: [.images, .videos]), preferredItemEncoding: .compatible)
        .onChange(of: chosen) { _, l in guard !l.isEmpty else { return }; chosen = []; getting = true; Task { add(await Outgoing.files(l)) } }
        .fileImporter(isPresented: $filing, allowedContentTypes: [.data], allowsMultipleSelection: true) { r in if let l = try? r.get(), !l.isEmpty { add(Outgoing.picked(l)) } }
        .bar("Draft", written: changed || !say.blank)
        .task(id: Store.shared.tick(m.file)) { let x: Draft? = await Core.shared.ask("draft", .str(m.file), .str(m.info?.way ?? "")); if let x { d = x } else if d != nil { m.sheet = nil } }
        .confirmationDialog("Discard your changes?", isPresented: $dropping, titleVisibility: .visible) { Button("Discard", role: .destructive) { edit = nil; aside = [] } }
    }
    /// A version of it that waits to be sent, or how to send it.
    private func foot(_ d: Draft) -> some View {
        let waits = Timed.shared.of(m.file).filter { $0.steps != nil }, this = waits.contains { $0.draft == d.n && $0.st.isEmpty }
        return VStack(spacing: 10) {
            ForEach(waits) { x in TimedRow(x: x, title: x.draft == d.n ? "This draft" : "Version \(x.draft), not this one", inDraft: true) { m.timed(x, $0) } }
            HStack(spacing: 10) {
                Button { begin(d) } label: { Text("Edit").font(.headline).frame(minWidth: 52, maxWidth: this ? .infinity : nil, minHeight: 34) }.buttonStyle(.glass).disabled(d.msgs.isEmpty).accessibilityIdentifier("draft-edit")
                if !this {
                    BigButton(t: due ? "One moment…" : d.wayL.isEmpty ? "Can’t send now" : "Send by " + d.wayL) { Task { await m.sendDraft(d) } }.disabled(due || (d.wayL.isEmpty && !d.msgs.isEmpty) || (d.msgs.isEmpty && !d.reacts.contains { $0.can == 1 && $0.done == 0 })).accessibilityIdentifier("draft-send")
                    if Timed.shared.can, !due, !d.wayL.isEmpty, !d.msgs.isEmpty { Button { m.sheet = .whenDraft(d) } label: { Image(systemName: "clock").font(.headline).frame(width: 22, height: 34) }.buttonStyle(.glass).buttonBorderShape(.circle).accessibilityLabel("Send later").accessibilityIdentifier("draft-later") }
                }
            }
        }.padding(.horizontal, 18).padding(.bottom, 8)
    }
    /// A newer version is on its way here.
    private var due: Bool { Outbox.shared.draftDue.contains(m.file) }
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
    /// Its pictures and files, from the computer.
    @ViewBuilder static func pics(_ l: [DraftFile]?) -> some View {
        if let l, !l.isEmpty { ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 8) { ForEach(l, id: \.self) { PicThumb(name: $0.f, side: 96, called: $0.n).accessibilityElement(children: .ignore).accessibilityLabel($0.n).accessibilityIdentifier("draft-pic") } } }.scrollBounceBehavior(.basedOnSize, axes: .horizontal) }
    }
    private func head(_ t: String) -> some View { Text(t).font(.headline).padding(.top, 6) }
    @ViewBuilder private func body(_ d: Draft) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(d.reacts, id: \.self) { r in HStack(spacing: 10) { EmojiView(e: r.e, img: r.img, size: 26); Text("\(Text(r.who).fontWeight(.semibold)) \(r.words)").lineLimit(2); Spacer(minLength: 0); if r.done == 1 { Text("Done") } else if r.can == 0 { Text("Can’t go from here") } }.font(.subheadline).foregroundStyle(Theme.dim).padding(12).background(Theme.card, in: .rect(cornerRadius: 14)) }
            ForEach(Array(d.msgs.enumerated()), id: \.offset) { i, x in
                VStack(alignment: .leading, spacing: 6) { if !x.reQ.isEmpty { Label(x.reQ, systemImage: "arrowshape.turn.up.left.fill").font(.footnote).foregroundStyle(Theme.dim).lineLimit(1) }; Self.pics(x.files); if x.pre.isEmpty || !x.t.blank { RichView(blocks: x.b, size: Prefs.shared.size, color: Theme.text, shown: .constant(true)) } }.padding(.horizontal, 14).padding(.vertical, 11).frame(maxWidth: .infinity, alignment: .leading).background(Theme.accent.opacity(0.12), in: .rect(cornerRadius: 18)).contextMenu { if Store.shared.sync.drafts { Button("Comment on it", systemImage: "text.bubble") { to = nil; about = i; on = true } }; Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = x.t } }.accessibilityElement(children: .combine).accessibilityValue((x.files ?? []).isEmpty ? "" : "With " + (x.files ?? []).map(\.n).joined(separator: ", ")).accessibilityIdentifier("draft-msg-\(i)")
                ForEach(d.threads.filter { $0.k == i && $0.done == 0 }) { thread($0).padding(.leading, 18).padding(.bottom, 4) }
            }
        }
    }
    /// A comment with its answers, and what to do with it.
    private func thread(_ t: DraftThread) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if !t.about.isEmpty { Text(t.about).font(.footnote).foregroundStyle(Theme.dim).lineLimit(2) }
            note(t.root); ForEach(t.re) { note($0).padding(.leading, 18) }
            HStack(spacing: 20) {
                if t.done == 0 { Button("Answer") { to = t.root.id; about = nil; on = true }.accessibilityIdentifier("answer-\(t.id)") }
                if Store.shared.sync.drafts { Button(t.done == 1 ? "Open it again" : "Done") { settle(t) }.accessibilityIdentifier("done-\(t.id)") }
            }.font(.subheadline.weight(.semibold)).buttonStyle(Easy()).padding(.vertical, 4)
        }
    }
    /// (The words go too: Messages Phone wants some with everything about a draft.)
    private func settle(_ t: DraftThread) {
        let now = t.done == 0, set = { (v: Bool) in withAnimation(.snappy(duration: 0.25)) { if let k = d?.threads.firstIndex(where: { $0.id == t.id }) { d!.threads[k].done = v ? 1 : 0 } } }
        set(now); Buzz.tap(); Task { if await !Saver.go("draft", m.file, ["resolve": .obj(["id": .num(Double(t.id)), "on": .bool(now)]), "text": .str(t.root.t)], done: "") { set(!now) } }
    }
    private func discard(_ d: Draft) { Task { if await Saver.go("draft", m.file, ["discard": .obj(["n": .num(Double(d.n))]), "text": .str(d.msgs.first?.t ?? "-")], done: "Draft discarded") { m.sheet = nil } } }
    /* ---- a new version */
    /// A message of the version being written: what it says, and where it's from.
    private struct Line: Identifiable, Equatable {
        let id = UUID(); var t = ""; var m: Int? = nil; var idea: DraftIdea? = nil
        /// What it said, to keep its formatting if it's left alone.
        var was = "", keep = "", free = 1, re = "", reQ = ""
        /// Its pictures, and their lines as they are in the draft.
        var files: [DraftFile] = [], pre = "", had = ""
        var empty: Bool { t.blank && pre.isEmpty }
        init() {}
        init(_ x: DraftMsg, _ i: Int) { t = x.edit; m = i; was = x.edit; keep = x.keep; free = x.free; re = x.re; reQ = x.reQ; files = x.files ?? []; pre = x.pre; had = x.pre }
        init(_ x: DraftIdea) { t = x.edit; idea = x; was = x.edit; keep = x.keep; free = x.free; re = x.re; reQ = x.reQ; files = x.files ?? []; pre = x.pre; had = x.pre }
    }
    /// A message put with the ideas; instead: the one that took its place.
    private struct Aside: Identifiable, Equatable { var line: Line, instead: UUID? = nil; var id: UUID { line.id } }
    private func begin(_ d: Draft) { base = d; aside = []; edit = d.msgs.enumerated().map { Line($0.element, $0.offset) } }
    /// An idea becomes a message: at the end, or in place of the one it's an alternative to.
    private func use(_ i: DraftIdea, in d: Draft, instead: Bool) {
        if edit == nil { begin(d) }
        var x = Line(i)
        withAnimation(.snappy(duration: 0.25)) {
            if instead, let k = edit?.firstIndex(where: { $0.m == i.k }), let old = edit?[k] { if x.re.isEmpty { x.re = old.re; x.reQ = old.reQ }; edit![k] = x; aside.append(Aside(line: old, instead: x.id)) } else { edit?.append(x) }
        }
        Buzz.tap()
    }
    /// Out of the draft: an idea goes back to the ideas (and what it replaced comes back), a message joins them if you want to keep it.
    private func out(_ x: Line, keep: Bool) {
        withAnimation(.snappy(duration: 0.25)) {
            guard let k = edit?.firstIndex(where: { $0.id == x.id }) else { return }
            if x.idea != nil, let j = aside.firstIndex(where: { $0.instead == x.id }) { edit![k] = aside.remove(at: j).line } else { edit!.remove(at: k); if keep { aside.append(Aside(line: x)) } }
        }
    }
    private func back(_ a: Aside) { withAnimation(.snappy(duration: 0.25)) { aside.removeAll { $0.id == a.id }; edit?.append(a.line) } }
    private func move(_ x: Line, _ by: Int) { guard let k = edit?.firstIndex(where: { $0.id == x.id }), edit!.indices.contains(k + by) else { return }; withAnimation(.snappy(duration: 0.25)) { edit!.swapAt(k, k + by) } }
    private func editor(_ d: Draft) -> some View {
        let l = edit ?? []
        return VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(l.enumerated()), id: \.element.id) { i, x in
                VStack(alignment: .leading, spacing: 5) {
                    if !x.reQ.isEmpty { Label(x.reQ, systemImage: "arrowshape.turn.up.left.fill").font(.footnote).foregroundStyle(Theme.dim).lineLimit(1) }
                    Self.pics(x.files)
                    HStack(alignment: .top, spacing: 6) {
                        TextField("Message", text: Binding { edit?.first { $0.id == x.id }?.t ?? "" } set: { t in if let k = edit?.firstIndex(where: { $0.id == x.id }) { edit![k].t = t } }, axis: .vertical).font(.system(size: Prefs.shared.size)).accessibilityIdentifier("draft-\(i)")
                        Menu {
                            if i > 0 { Button("Move up", systemImage: "arrow.up") { move(x, -1) } }
                            if i < l.count - 1 { Button("Move down", systemImage: "arrow.down") { move(x, 1) } }
                            if Net.shared.can.contains("draftpics"), !getting, x.files.count < Pics.most {
                                Button("Add photos or videos", systemImage: "photo.on.rectangle.angled") { into = x.id; choosing = true }
                                Button("Add files", systemImage: "doc") { into = x.id; if Testing.still { Task { add(await Testing.files()) } } else { filing = true } }
                            }
                            if !x.files.isEmpty { Button(x.files.count == 1 ? "Take the file out" : "Take the files out", systemImage: "photo.badge.minus") { if let k = edit?.firstIndex(where: { $0.id == x.id }) { withAnimation(.snappy(duration: 0.25)) { edit![k].files = []; edit![k].pre = "" } } } }
                            if l.count > 1 || aside.contains(where: { $0.instead == x.id }) {
                                if x.idea != nil { Button("Back to the ideas", systemImage: "lightbulb") { out(x, keep: false) } }
                                else { if x.m != nil { Button("Put with the ideas", systemImage: "lightbulb") { out(x, keep: true) } }; Button("Take it out", systemImage: "trash", role: .destructive) { out(x, keep: false) } }
                            }
                        } label: { Image(systemName: "ellipsis").foregroundStyle(Theme.dim).frame(width: 32, height: 26).contentShape(.rect) }.accessibilityLabel("Message \(i + 1)").accessibilityIdentifier("draft-more-\(i)")
                    }
                }.padding(.leading, 14).padding(.trailing, 6).padding(.vertical, 13).background(Theme.card, in: .rect(cornerRadius: 18))
            }
            if let b = base, b.n != d.n { Label("Version \(d.n) arrived while you were writing. Yours will be saved after it; both are kept.", systemImage: "info.circle").font(.footnote).foregroundStyle(Theme.dim) }
            if getting { Label { Text("Getting them ready…") } icon: { ProgressView() }.font(.footnote.weight(.semibold)).foregroundStyle(Theme.dim) }
            Button("Another message", systemImage: "plus") { edit!.append(Line()) }.font(.subheadline.weight(.semibold))
            BigButton(t: "Save as a new version", busy: busy) { save(base ?? d) }.disabled(!changed || getting || l.allSatisfy(\.empty)).accessibilityIdentifier("draft-save")
            Button { if changed { dropping = true } else { edit = nil } } label: { Text("Cancel").frame(maxWidth: .infinity, minHeight: 30) }.buttonStyle(.glass)
        }
    }
    /// Into the message they were chosen for: on the computer already, so any version can have them.
    private func add(_ u: [URL]) {
        guard let id = into, let had = edit?.first(where: { $0.id == id })?.files.count else { getting = false; return }
        getting = true
        Task {
            defer { getting = false }
            let all = await Pics.ready(u), l = Array(all.prefix(max(0, Pics.most - had))); Pics.drop(Array(all.dropFirst(l.count)))
            guard !l.isEmpty else { Buzz.bad(); Store.shared.say("Those couldn’t be read"); return }
            let to = await Pics.toDraft(l); Pics.drop(l); guard let there = to else { Buzz.bad(); return }
            guard let k = edit?.firstIndex(where: { $0.id == id }) else { return }
            withAnimation(.snappy(duration: 0.25)) { edit![k].files += there; edit![k].pre = Pics.lines(edit![k].files) }; Buzz.tap()
            if all.count > l.count { Store.shared.say("\(Pics.most) in a message at most") } else if l.count < u.count { Store.shared.say("Some of those couldn’t be read") }
        }
    }
    private func save(_ d: Draft) {
        let l = edit ?? [], gone = aside; busy = true
        Task {
            var out: [JSONValue] = [], re: [JSONValue] = [], used: [JSONValue] = [], place: [UUID: Int] = [:]
            for x in l where !x.empty {
                place[x.id] = out.count
                if let i = x.idea { used.append(.obj(["id": .num(Double(i.id)), "was": .str(i.was), "m": .num(Double(out.count))])) }
                // unchanged ones keep their formatting exactly; plain ones are made safe for the draft's own
                if x.m != nil || x.idea != nil, x.was == x.t, x.pre == x.had { out.append(.str(x.keep)) } else {
                    let t: String = x.free == 0 ? x.t : await Core.shared.ask("escapeMd", .str(x.t)) ?? x.t
                    out.append(.str([x.pre, t].filter { !$0.blank }.joined(separator: "\n")))
                }
                re.append(x.re.isEmpty ? .null : .str(x.re))
            }
            let away: [JSONValue] = gone.compactMap { a in a.line.m.map { .obj(["m": .num(Double($0)), "instead": a.instead.flatMap { place[$0] }.map { .num(Double($0)) } ?? .null]) } }
            if await Saver.go("draft", m.file, ["messages": .arr(out), "md": .bool(true), "replies": .arr(re), "from": .num(Double(d.n)), "used": .arr(used), "aside": .arr(away)], done: "Saved as a new version") { edit = nil; aside = [] }
            busy = false
        }
    }
    /* ---- ideas */
    @ViewBuilder private func ideas(_ d: Draft) -> some View {
        let l = d.ideas.filter { i in !(edit ?? []).contains { $0.idea?.id == i.id } }
        if !l.isEmpty || (edit != nil && !aside.isEmpty) {
            head("Ideas")
            if edit != nil { ForEach(aside) { a in card("From this draft", a.line.t) { Button("Put it back", systemImage: "arrow.up") { back(a) } } } }
            ForEach(l) { i in
                let now = edit.map { $0.contains { $0.m == i.k } } ?? (i.k >= 0)
                card([i.by, i.at].filter { !$0.isEmpty }.joined(separator: " · "), i.t, i.k >= 0 && now ? "Instead of “" + ((base ?? d).msgs.indices.contains(i.k) ? (base ?? d).msgs[i.k].w : "") + "”" : "") {
                    if i.k >= 0, now { Button("Use it instead", systemImage: "arrow.left.arrow.right") { use(i, in: d, instead: true) } }
                    Button("Add to the draft", systemImage: "plus") { use(i, in: d, instead: false) }
                    Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = i.t; Store.shared.say("Copied") }
                    if edit == nil, Store.shared.sync.fixes { Button("Put it away", systemImage: "archivebox") { away(i) } }
                }.accessibilityIdentifier("draft-idea-\(i.id)")
            }
        }
    }
    private func away(_ i: DraftIdea) { let was = d; d?.ideas.removeAll { $0.id == i.id }; Task { if await !Saver.go("draft", m.file, ["idea": .obj(["done": .num(Double(i.id)), "was": .str(i.was)]), "text": .str(i.was)], done: "Put away") { d = was } } }
    /// Tapping it says what it can do.
    private func card<L: View>(_ top: String, _ t: String, _ under: String = "", @ViewBuilder _ menu: @escaping () -> L) -> some View {
        Menu(content: menu) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) { Text(top).font(.caption.weight(.semibold)).foregroundStyle(Theme.dim); Text(t).foregroundStyle(Theme.text); if !under.isEmpty { Text(under).font(.caption).foregroundStyle(Theme.dim).lineLimit(1) } }.multilineTextAlignment(.leading)
                Spacer(minLength: 0); Image(systemName: "ellipsis").foregroundStyle(Theme.dim).padding(.top, 3)
            }.padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Theme.note, in: .rect(cornerRadius: 14)).contentShape(.rect(cornerRadius: 14))
        }.buttonStyle(.plain)
    }
    private func note(_ n: DraftNote) -> some View {
        VStack(alignment: .leading, spacing: 3) { Text([n.by, n.at].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption.weight(.semibold)).foregroundStyle(Theme.dim); Text(n.t).textSelection(.enabled) }.padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Theme.note, in: .rect(cornerRadius: 14))
    }
    private func commenter(_ d: Draft) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let about, d.msgs.indices.contains(about) { HStack { Text("About: " + d.msgs[about].w).lineLimit(1); Spacer(); Button("Cancel") { self.about = nil }.buttonStyle(Easy()) }.font(.footnote).foregroundStyle(Theme.dim) }
            if let to { HStack { Text("Answering: " + (d.threads.first { $0.root.id == to }?.root.t ?? "")).lineLimit(1); Spacer(); Button("Cancel") { self.to = nil }.buttonStyle(Easy()) }.font(.footnote).foregroundStyle(Theme.dim) }
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Comment for Claude, or for later", text: $say, axis: .vertical).lineLimit(1...6).focused($on).padding(12).background(Theme.card, in: .rect(cornerRadius: 16)).accessibilityIdentifier("draft-comment")
                Button { busy = true; let t = say, k = about; Task { if await Saver.go("draft", m.file, ["text": .str(t), "replyTo": to.map { .num(Double($0)) } ?? .null, "on": k.map { .obj(["v": .num(Double(d.n)), "m": .num(Double($0))]) } ?? .null], done: "Comment saved") { say = ""; to = nil; about = nil; on = false }; busy = false } } label: { Image(systemName: "arrow.up").fontWeight(.bold).frame(width: 30, height: 30) }.buttonStyle(.glassProminent).tint(Theme.solid).buttonBorderShape(.circle).disabled(busy || say.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).accessibilityLabel("Save comment")
            }
        }
    }
}
