import SwiftUI

struct Talk: Codable, Hashable {
    struct Msg: Codable, Hashable { var raw = "", t = "", b: [Block] = [], re = "", reQ = "" }
    struct Part: Codable, Hashable { var k = "", t = "", b: [Block] = [], m: [Msg] = [], done = 0 }
    struct Turn: Codable, Hashable, Identifiable { var id = 0, me = 0, at = "", about = "", t = "", p: [Part] = [] }
    struct Idea: Codable, Hashable { var t = "", q = "" }
    var l: [Turn] = [], ideas: [Idea] = []
}

/// Claude, about one conversation (or all of them): questions and help with a reply. It can only read; a draft or a note it suggests is kept with a tap.
struct AskView: View {
    let file: String
    var name = "", way: Way? = nil
    /// Puts words in the message box, opens the draft, gives a copy to share (nil: there's no conversation open).
    var write: ((String) -> Void)? = nil, draft: (() -> Void)? = nil, copy: (() -> Void)? = nil
    @State private var talk: Talk? = nil
    @State private var clearing = false
    @State private var busy = ""
    @State private var spoilers = false
    @FocusState private var on: Bool
    @Bindable private var asker = Asker.shared
    @Bindable private var prefs = Prefs.shared
    private let store = Store.shared
    private var one: Asker.One? { asker.now[file] }
    private var going: Bool { one?.state == "going" }
    private var text: String { asker.typed[file] ?? "" }
    /// Why it can't be asked at all.
    private var cannot: String? { !Net.shared.can.contains("claude") ? "old" : ["none", "out", "key"].contains(store.claude) ? store.claude : nil }
    private struct Now: Equatable { var one: Asker.One?, tick: Int }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if let t = talk {
                    if t.l.isEmpty { start(t) } else { ForEach(t.l) { turn($0) } }
                    if let x = one, x.state != "done" { status(x) }
                }
            }.padding(.horizontal, 18).padding(.vertical, 14).frame(maxWidth: .infinity, alignment: .leading)
        }
        .defaultScrollAnchor(.bottom, for: .initialOffset).defaultScrollAnchor(.bottom, for: .sizeChanges)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) { if cannot == nil { bottom } }
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Menu {
            HowClaude()
            if let copy { Button("Share a copy instead", systemImage: "square.and.arrow.up") { copy() } }
            if talk?.l.isEmpty == false { Button("Start again", systemImage: "arrow.counterclockwise") { clearing = true }.disabled(going) }
        } label: { Image(systemName: "ellipsis") }.accessibilityLabel("More").accessibilityIdentifier("ask-more") } }
        .bar(file == Asker.everyone ? "Ask Claude" : "Claude · \(name)")
        .task(id: Now(one: one, tick: store.tick("claude/" + file) + store.tick(file) + store.tick(YouView.file))) { await look() }
        .onAppear { asker.open = file; asker.resume() }.onDisappear { if asker.open == file { asker.open = nil } }
        .confirmationDialog("Start again? What was said is put away on your computer.", isPresented: $clearing, titleVisibility: .visible) { Button("Start again") { Task { await asker.fresh(file); await look() } } }
    }
    private func look() async {
        let x = one; let live: JSONValue = x.map { .obj(["q": .str($0.q), "about": .str($0.about), "a": .str($0.text), "state": .str($0.state)]) } ?? .null
        if let t: Talk = await Core.shared.ask("talk", .str(file), live), !Task.isCancelled { talk = t }
    }

    /* ---- nothing asked yet */
    @ViewBuilder private func start(_ t: Talk) -> some View {
        if let c = cannot { unable(c) } else {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: "sparkles").font(.system(size: 30)).foregroundStyle(Theme.accent).padding(.bottom, 4)
                Text(file == Asker.everyone ? "Ask about your messages" : "Ask about \(name), or for help with a reply").font(.title3.weight(.semibold))
                Text("Claude runs on your computer, with your notes and what’s been said. It can only read: nothing is sent, and a draft or a note is kept only when you tap it.").font(.subheadline).foregroundStyle(Theme.dim)
            }.padding(.top, 10)
            VStack(spacing: 9) { ForEach(t.ideas, id: \.self) { i in
                Button { Buzz.tap(); asker.ask(file, i.q) } label: { HStack { Text(i.t); Spacer(minLength: 8); Image(systemName: "arrow.up").font(.footnote.weight(.bold)).foregroundStyle(Theme.dim) }.foregroundStyle(Theme.text).padding(.horizontal, 16).frame(minHeight: 48).background(Theme.card, in: .rect(cornerRadius: 18, style: .continuous)).contentShape(.rect) }.buttonStyle(.plain).disabled(going)
            } }
        }
    }
    private func unable(_ c: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: "desktopcomputer").font(.system(size: 30)).foregroundStyle(Theme.accent)
            Text(c == "out" ? "Sign in to Claude on your computer" : c == "key" ? "Sign in with your Claude plan" : c == "none" ? "Your computer needs Claude Code" : "Your computer needs its update first").font(.title3.weight(.semibold))
            Text(c == "old" ? "Asking Claude from here needs a newer Messages Phone there. It updates by itself when both computers are on." : c == "key" ? "Claude on your computer is signed in to an account that pays for what it uses, so it isn’t used. There, right-click Messages by the clock, choose “iPhone and computers…” and sign in with your plan." : "It’s set up once, on the computer this phone is connected to. There, right-click Messages by the clock, choose “iPhone and computers…” and press the button under Claude. It uses your own Claude plan, and never anything paid extra.").foregroundStyle(Theme.dim)
            if let copy { Text("Until then, a copy of the conversation can go to the Claude app.").foregroundStyle(Theme.dim); BigButton(t: "Share a copy", icon: "square.and.arrow.up") { copy() } }
        }.padding(.top, 10)
    }

    /* ---- what was said */
    @ViewBuilder private func turn(_ t: Talk.Turn) -> some View {
        if t.me == 1 {
            VStack(alignment: .trailing, spacing: 5) {
                VStack(alignment: .leading, spacing: 6) {
                    if !t.about.isEmpty { Text(t.about).font(.footnote).foregroundStyle(Theme.dim).lineLimit(3).padding(.leading, 9).overlay(alignment: .leading) { Capsule().fill(Theme.accent.opacity(0.6)).frame(width: 3) } }
                    Text(t.t).font(.system(size: prefs.size)).foregroundStyle(Theme.text).textSelection(.enabled)
                }.padding(.horizontal, 15).padding(.vertical, 11).background(Theme.accent.opacity(0.17), in: .rect(cornerRadius: 20, style: .continuous))
                if !t.at.isEmpty { Text(t.at).font(.caption).foregroundStyle(Theme.dim).padding(.trailing, 6) }
            }.frame(maxWidth: .infinity, alignment: .trailing).padding(.leading, 40)
        } else {
            VStack(alignment: .leading, spacing: 14) { ForEach(Array(t.p.enumerated()), id: \.offset) { i, p in part(p, "\(t.id)-\(i)", t) } }
                .contextMenu { Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = t.t; store.say("Copied") } }
        }
    }
    @ViewBuilder private func part(_ p: Talk.Part, _ id: String, _ t: Talk.Turn) -> some View {
        // (while it's still coming, there's nothing to press yet)
        let ready = !(going && t.at.isEmpty)
        switch p.k {
        case "draft":
            VStack(alignment: .leading, spacing: 11) {
                ForEach(p.m, id: \.self) { m in
                    VStack(alignment: .leading, spacing: 5) {
                        if !m.reQ.isEmpty { Label(m.reQ, systemImage: "arrowshape.turn.up.left.fill").font(.footnote).foregroundStyle(Theme.dim).lineLimit(1) }
                        RichView(blocks: m.b, size: prefs.size, color: way.map { Color(hex: $0.p.t) } ?? Theme.text, link: way.map { Color(hex: $0.p.t) } ?? Theme.accent, shown: $spoilers)
                            .padding(.horizontal, 14).padding(.vertical, 9).background(way.map { Color(hex: $0.p.c) } ?? Theme.them, in: .rect(cornerRadius: 19, style: .continuous))
                            .contextMenu { if let write { Button("Put it in the message box", systemImage: "square.and.pencil") { write(m.t) } }; Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = m.t; store.say("Copied") } }
                    }
                }
                if ready { HStack(spacing: 9) {
                    if let write, p.m.count == 1 { small("Use it", "square.and.pencil", strong: true, id: "ask-use") { write(p.m[0].t) } }
                    if let draft { small(p.done == 1 ? "See the draft" : p.m.count == 1 ? "Keep as a draft" : "Use as the draft", p.done == 1 ? "checkmark" : "tray.and.arrow.down", strong: p.m.count > 1, busy: busy == id, id: "ask-keep") { if p.done == 1 { draft() } else { keep(p, id, draft) } } }
                    if write == nil { small("Copy", "doc.on.doc", id: "ask-copy") { UIPasteboard.general.string = p.t; store.say("Copied") } }
                } }
            }.padding(14).frame(maxWidth: .infinity, alignment: .leading).background(Theme.card, in: .rect(cornerRadius: 24, style: .continuous)).accessibilityElement(children: .contain).accessibilityIdentifier("ask-draft")
        case "note", "me":
            VStack(alignment: .leading, spacing: 10) {
                Label(p.k == "me" ? "To remember about you" : "To remember", systemImage: "note.text").font(.footnote.weight(.semibold)).foregroundStyle(Theme.dim)
                Text(p.t).font(.system(size: prefs.size - 1)).foregroundStyle(Theme.text).textSelection(.enabled)
                if ready, file != Asker.everyone || p.k == "me" { if p.done == 1 { Label(p.k == "me" ? "In your notes about yourself" : "In your notes", systemImage: "checkmark").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.dim) } else { small("Keep this note", "plus", busy: busy == id, id: "ask-note") { note(p, id) } } }
            }.padding(14).frame(maxWidth: .infinity, alignment: .leading).background(Theme.note, in: .rect(cornerRadius: 20, style: .continuous))
        default: RichView(blocks: p.b, size: prefs.size, color: Theme.text, shown: $spoilers).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    private func small(_ t: String, _ icon: String, strong: Bool = false, busy: Bool = false, id: String, _ act: @escaping () -> Void) -> some View {
        Button { Buzz.tap(); act() } label: { HStack(spacing: 6) { if busy { ProgressView().controlSize(.small) } else { Image(systemName: icon).font(.footnote.weight(.bold)) }; Text(t).font(.subheadline.weight(.semibold)) }.foregroundStyle(strong ? .white : Theme.accent).padding(.horizontal, 14).frame(minHeight: 38).background(strong ? AnyShapeStyle(Theme.solid) : AnyShapeStyle(Theme.accent.opacity(0.15)), in: .capsule).contentShape(.capsule) }.buttonStyle(.plain).disabled(busy).accessibilityIdentifier(id)
    }
    private func keep(_ p: Talk.Part, _ id: String, _ then: @escaping () -> Void) {
        busy = id
        Task { if await Saver.go("draft", file, ["messages": .arr(p.m.map { .str($0.raw) }), "md": .bool(true), "by": .str("Claude"), "replies": .arr(p.m.map { $0.re.isEmpty ? .null : .str($0.re) })], done: "Saved as the draft") { then() }; busy = "" }
    }
    private func note(_ p: Talk.Part, _ id: String) {
        let d = Calendar.current.dateComponents([.year, .month, .day], from: Date()), day = String(format: "%04d-%02d-%02d", d.year ?? 0, d.month ?? 0, d.day ?? 0)
        busy = id; Task { _ = await Saver.go("note", p.k == "me" ? YouView.file : file, ["group": .str("Things to remember"), "date": .str(day), "text": .str(p.t)], done: "In your notes"); busy = "" }
    }

    /* ---- how it's going */
    @ViewBuilder private func status(_ x: Asker.One) -> some View {
        switch x.state {
        case "going": HStack(spacing: 9) { Image(systemName: "sparkles").symbolEffect(.pulse, options: .repeating, isActive: !Testing.still).foregroundStyle(Theme.accent); Text(!x.doing.isEmpty ? x.doing + "…" : x.text.isEmpty ? "Thinking…" : "Writing…").foregroundStyle(Theme.dim).contentTransition(.opacity).animation(.default, value: x.doing) }.font(.subheadline).accessibilityIdentifier("ask-doing")
        case "stopped": again("Stopped", x)
        default: again(x.why.isEmpty ? "Claude couldn’t answer." : x.why, x)
        }
    }
    private func again(_ t: String, _ x: Asker.One) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(t).font(.subheadline).foregroundStyle(x.state == "stopped" ? Theme.dim : Theme.red)
            HStack(spacing: 9) { small("Ask again", "arrow.clockwise", id: "ask-again") { asker.again(file) }; small("Change it", "pencil", id: "ask-change") { asker.typed[file] = x.q; asker.about[file] = x.about.isEmpty ? nil : x.about; asker.forget(file); on = true } }
        }.accessibilityElement(children: .contain).accessibilityIdentifier("ask-failed")
    }

    private var bottom: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let t = talk, !t.l.isEmpty, !going, text.blank, asker.about[file] == nil {
                ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 8) { ForEach(t.ideas, id: \.self) { i in Button { Buzz.tap(); asker.ask(file, i.q) } label: { Text(i.t).font(.subheadline.weight(.medium)).padding(.horizontal, 14).frame(height: 36) }.buttonStyle(.plain).foregroundStyle(Theme.accent).glassEffect(.regular.interactive(), in: .capsule) } }.padding(.horizontal, 14) }.scrollClipDisabled()
            }
            VStack(alignment: .leading, spacing: 0) {
                if let a = asker.about[file] {
                    HStack(spacing: 8) { Image(systemName: "text.bubble").font(.footnote).foregroundStyle(Theme.accent); Text(a).font(.footnote).foregroundStyle(Theme.dim).lineLimit(2); Spacer(minLength: 0); Button { asker.about[file] = nil } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.dim) }.buttonStyle(.plain).accessibilityLabel("Not about this message") }.padding(.leading, 15).padding(.trailing, 12).padding(.top, 10)
                }
                HStack(alignment: .bottom, spacing: 4) {
                    TextField(file == Asker.everyone ? "Ask about your messages" : "Ask, or say what you want to write", text: Binding { text } set: { asker.typed[file] = $0 }, axis: .vertical).lineLimit(1...8).font(.system(size: max(16, prefs.size))).focused($on).padding(.leading, 16).padding(.vertical, 11).accessibilityIdentifier("ask-text")
                    if going { Button { Buzz.tap(); asker.stop(file) } label: { Image(systemName: "stop.fill").font(.system(size: 13, weight: .bold)).foregroundStyle(.white).frame(width: 34, height: 34).background(Theme.solid, in: .circle) }.buttonStyle(.plain).padding(5).accessibilityLabel("Stop").accessibilityIdentifier("ask-stop") }
                    else { Button { let t = text; asker.typed[file] = nil; on = false; asker.ask(file, t) } label: { Image(systemName: "arrow.up").font(.system(size: 16, weight: .bold)).foregroundStyle(text.blank ? Theme.dim : .white).frame(width: 34, height: 34).background(text.blank ? AnyShapeStyle(.clear) : AnyShapeStyle(Theme.solid), in: .circle) }.buttonStyle(.plain).disabled(text.blank).padding(5).accessibilityLabel("Ask").accessibilityIdentifier("ask-go") }
                }
            }.glassEffect(.regular.interactive(), in: .rect(cornerRadius: 22, style: .continuous)).padding(.horizontal, 12)
            if !on, !going { Menu { HowClaude(open: true) } label: { HStack(spacing: 4) { Text(prefs.how); Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .bold)) }.font(.footnote.weight(.medium)).foregroundStyle(Theme.dim).padding(.horizontal, 26).frame(minHeight: 30).contentShape(.rect) }.menuOrder(.fixed).accessibilityLabel("Model and effort: \(prefs.how)").accessibilityIdentifier("ask-how") }
        }.padding(.top, 8).padding(.bottom, on || going ? 8 : 0)
    }
}

/// Which Claude answers and how hard it thinks, in a menu: the two one after the other (open), or behind their names. The same on the computers.
struct HowClaude: View {
    var open = false
    private let prefs = Prefs.shared
    private var new: Bool { Net.shared.can.contains("effort") }
    var body: some View {
        if open { Section("Model") { models }; if new { Section("Effort") { efforts } } }
        else { Menu("Model", systemImage: "cpu") { models }; if new { Menu("Effort", systemImage: "gauge.with.needle") { efforts } } }
    }
    private var models: some View { ForEach(Prefs.models.filter { new || $0.0 != "haiku" }, id: \.0) { x in Toggle(isOn: Binding { prefs.model == x.0 } set: { _ in prefs.model = x.0 }) { Text(x.1); Text(x.2) } } }
    private var efforts: some View { ForEach(Prefs.efforts, id: \.0) { x in Toggle(x.1, isOn: Binding { prefs.effort == x.0 } set: { _ in prefs.effort = x.0 }) } }
}

/// Settings: the same choices with what they mean, and that it only ever uses the plan.
struct ClaudeSettings: View {
    @Bindable private var prefs = Prefs.shared
    private let store = Store.shared
    private var new: Bool { Net.shared.can.contains("effort") }
    var body: some View {
        List {
            Section { ForEach(Prefs.models.filter { new || $0.0 != "haiku" }, id: \.0) { m in row(m.1, m.2, prefs.model == m.0) { prefs.model = m.0 } } } header: { Text("Model") }
            if new { Section { ForEach(Prefs.efforts, id: \.0) { e in row(e.1, e.0.isEmpty ? "As Claude sees fit" : "", prefs.effort == e.0) { prefs.effort = e.0 } } } header: { Text("Effort") } footer: { Text("More effort thinks longer, and uses more of your plan’s limit.") } }
            Section {
                LabeledContent("On your computer", value: ["ok": "Ready", "out": "Not signed in", "none": "Not installed", "key": "Not on your plan"][store.claude] ?? "Not known yet")
                Link(destination: URL(string: "https://claude.ai/settings/usage")!) { Label("How much of your plan is used", systemImage: "chart.bar") }
            } footer: { Text("Claude runs on your computer, on your own Claude plan. It isn’t used with an account that pays for what it uses, and it’s stopped if an answer would use paid usage credits. To be certain, leave usage credits off on that page.") }
            Section { Link(destination: URL(string: "https://claude.ai/code")!) { Label("Open the Claude app", systemImage: "arrow.up.forward.app") } } footer: { Text("For bigger jobs: under Code there, choose the computer and its Messages folder. Drafts and notes it makes are here by themselves.") }
        }.contentMargins(.top, 6, for: .scrollContent).navigationTitle("Claude").navigationBarTitleDisplayMode(.inline)
    }
    private func row(_ t: String, _ s: String, _ on: Bool, _ act: @escaping () -> Void) -> some View {
        Button { Buzz.tap(); act() } label: { HStack { VStack(alignment: .leading, spacing: 1) { Text(t).foregroundStyle(Theme.text); if !s.isEmpty { Text(s).font(.footnote).foregroundStyle(Theme.dim) } }; Spacer(); if on { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Theme.accent) } }.contentShape(.rect) }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}
