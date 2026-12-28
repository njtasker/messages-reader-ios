import SwiftUI

/// A sheet's title and Close. written: there's something in it that would be lost, so it asks first.
private struct Bar: ViewModifier {
    let title: String, written: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var asking = false
    func body(content: Content) -> some View {
        NavigationStack { content.navigationTitle(title).navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { if written { asking = true } else { dismiss() } } } } }
            .notices()
            .interactiveDismissDisabled(written)
            .confirmationDialog("Discard what you’ve written?", isPresented: $asking, titleVisibility: .visible) { Button("Discard", role: .destructive) { dismiss() } }
    }
}
extension View { func bar(_ title: String, written: Bool = false) -> some View { modifier(Bar(title: title, written: written)) } }
extension String { var blank: Bool { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }

struct BigButton: View {
    let t: String; var icon: String? = nil, busy = false, act: () -> Void
    var body: some View { Button(action: act) { HStack(spacing: 8) { if busy { ProgressView().tint(.white) } else if let icon { Image(systemName: icon) }; Text(t) }.font(.headline).frame(maxWidth: .infinity, minHeight: 34) }.buttonStyle(.glassProminent).tint(Theme.solid).disabled(busy) }
}

/// Read it once more, as they will: for someone you only know online, and before a text that may cost.
struct ReviewView: View {
    let x: ThreadModel.Reviewing
    @Environment(\.dismiss) private var dismiss
    @State private var left: Int
    @State private var answered = false
    init(x: ThreadModel.Reviewing) { self.x = x; _left = State(initialValue: x.r.wait) }
    private var go: String { x.only ? "React" : "Send" }
    private func answer(_ a: ThreadModel.Answer) { guard !answered else { return }; answered = true; x.done(a); dismiss() }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(x.r.online == 0 ? "Send by SMS?" : x.only ? "React to this message?" : "Read it once more, as \(x.r.short)").font(.title3.bold())
            if !x.r.lead.isEmpty { Text(x.r.lead).foregroundStyle(Theme.dim) }
            if x.r.online == 1 {
                ScrollView { VStack(alignment: .leading, spacing: 7) {
                    ForEach(x.r.reacts, id: \.self) { r in HStack(spacing: 10) { EmojiView(e: r.e, img: r.img, size: 28); Text("\(Text(r.who).fontWeight(.semibold)) \(r.words)").font(.subheadline).foregroundStyle(Theme.dim).lineLimit(3) } }
                    ForEach(Array(x.r.texts.enumerated()), id: \.offset) { _, t in Text(t).font(.system(size: Prefs.shared.size)).padding(.horizontal, 14).padding(.vertical, 9).background(Theme.them, in: .rect(cornerRadius: 18)) }
                }.frame(maxWidth: .infinity, alignment: .leading) }.scrollBounceBehavior(.basedOnSize).frame(maxHeight: 300).fixedSize(horizontal: false, vertical: true)
            }
            if x.r.cost == 1 { warn("It may be expensive, and you’ve asked Messages to avoid texting.") }
            ForEach(x.r.flags, id: \.self) { warn($0) }
            Button { answer(.send) } label: { Text(left > 0 ? "\(go) · \(left)" : go).font(.headline).monospacedDigit().contentTransition(.numericText()).frame(maxWidth: .infinity, minHeight: 34) }.buttonStyle(.glassProminent).tint(Theme.solid).disabled(left > 0).accessibilityIdentifier("review-send")
            if x.quick { Button { answer(.draft) } label: { Text(x.hasDraft ? "Add to the draft" : "Add to a draft").frame(maxWidth: .infinity, minHeight: 30) }.buttonStyle(.glass) }
            Button { answer(.no) } label: { Text(x.quick ? "Cancel" : "Keep editing").frame(maxWidth: .infinity, minHeight: 30) }.buttonStyle(.glass)
        }
        .padding(22).fitted().presentationBackground(Color(.systemBackground))
        .onDisappear { answer(.no) }
        .task { while left > 0 { try? await Task.sleep(for: .seconds(1)); if Task.isCancelled { return }; withAnimation { left -= 1 } } }
    }
    private func warn(_ t: String) -> some View { Label { Text(t).font(.subheadline) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color(hex: "#d99a00")) }.padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Theme.note, in: .rect(cornerRadius: 14)) }
}

/// A sheet as tall as what's in it.
struct Fitted: ViewModifier {
    @State private var h: CGFloat = 320
    func body(content: Content) -> some View { content.fixedSize(horizontal: false, vertical: true).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { h = $0 }.frame(maxHeight: .infinity, alignment: .top).presentationDetents([.height(h + 12)]).presentationDragIndicator(.visible) }
}
extension View { func fitted() -> some View { modifier(Fitted()) } }

struct InfoView: View {
    let i: Info
    var body: some View {
        List {
            Section { row("From", i.who); if !i.when.isEmpty { row("When", i.when) }; row("Sent by", i.plat); if !i.status.isEmpty { row("Status", i.status) }; if i.ai == 1 { Text("Copied from a screenshot by AI, so small mistakes are possible.").font(.footnote).foregroundStyle(Theme.dim) } }
            if !i.rx.isEmpty { Section("Reactions") { ForEach(i.rx) { r in HStack { EmojiView(e: r.e, img: r.img, size: 22); Text(r.w.joined(separator: ", ")) } } } }
            if !i.ds.isEmpty { Section("What it shows") { ForEach(i.ds, id: \.self) { d in VStack(alignment: .leading, spacing: 4) { Text(d.t).textSelection(.enabled); Text(d.by).font(.caption).foregroundStyle(Theme.dim) } } } }
            if !i.was.isEmpty { Section("Before it was edited") { ForEach(i.was, id: \.self) { d in VStack(alignment: .leading, spacing: 4) { Text(d.t).textSelection(.enabled); if !d.by.isEmpty { Text(d.by).font(.caption).foregroundStyle(Theme.dim) } } } } }
            if !i.links.isEmpty { Section("Links") { ForEach(i.links, id: \.self) { u in if let l = URL(string: u) { Link(u, destination: l).lineLimit(2) } } } }
        }.bar("Info").presentationDetents([.medium, .large])
    }
    private func row(_ k: String, _ v: String) -> some View { LabeledContent(k, value: v) }
}

struct WordsView: View {
    let text: String
    var body: some View { Selectable(text: text, size: Prefs.shared.size + 1).padding(.horizontal, 14).bar("Select words").presentationDetents([.medium, .large]) }
}
struct Selectable: UIViewRepresentable {
    let text: String, size: CGFloat
    func makeUIView(context: Context) -> UITextView { let v = UITextView(); v.isEditable = false; v.backgroundColor = .clear; v.dataDetectorTypes = [.link, .phoneNumber, .address]; v.alwaysBounceVertical = true; return v }
    func updateUIView(_ v: UITextView, context: Context) { v.text = text; v.font = .systemFont(ofSize: size) }
}

/// Saves something on the computer, and stays open with what was written if that didn't work.
struct Saver {
    @MainActor static func go(_ kind: String, _ file: String, _ o: [String: JSONValue], done: String) async -> Bool {
        let a = await Asking.sure(kind, file, o)
        if a.state == "sent" { Buzz.good(); Store.shared.say(done); return true }
        Buzz.bad(); Store.shared.say((a.state == "unsure" ? "It may have been saved: check before trying again. " : "Not saved. ") + a.why); return false
    }
}

struct CommentView: View {
    let file: String, i: Info
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var busy = false
    @FocusState private var on: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("\(Text(i.who).fontWeight(.semibold).foregroundStyle(Theme.text)) \(i.words)").font(.subheadline).foregroundStyle(Theme.dim).lineLimit(3)
            TextField("Context, a thought, a question for Claude…", text: $text, axis: .vertical).lineLimit(4...10).focused($on).padding(14).background(Theme.card, in: .rect(cornerRadius: 16)).accessibilityIdentifier("comment-box")
            Text("Never sent. It stays with the message, where you and Claude can read it.").font(.footnote).foregroundStyle(Theme.dim)
            BigButton(t: "Save comment", busy: busy) { busy = true; Task { if await Saver.go("comment", file, ["to": .of(i.to), "text": .str(text)], done: "Comment saved") { dismiss() }; busy = false } }.disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Spacer(minLength: 0)
        }.padding(18).bar("Comment", written: !text.blank).presentationDetents([.medium, .large]).onAppear { on = true }
    }
}

struct NoteView: View {
    let file: String, groups: [String]
    @Environment(\.dismiss) private var dismiss
    @State private var group = ""
    @State private var date = Date()
    @State private var dated = true
    @State private var title = ""
    @State private var text = ""
    @State private var busy = false
    var body: some View {
        Form {
            Section { Picker("Group", selection: $group) { ForEach(groups.isEmpty ? ["Notes"] : groups, id: \.self) { Text($0) } }; Toggle("Has a date", isOn: $dated).tint(Theme.toggle); if dated { DatePicker("Date", selection: $date, displayedComponents: .date) } }
            Section { TextField("Title (optional)", text: $title); TextField("What happened, or what you think", text: $text, axis: .vertical).lineLimit(6...18) }
            Section { BigButton(t: "Save note", busy: busy) { busy = true; Task { let c = Calendar.current.dateComponents([.year, .month, .day], from: date); if await Saver.go("note", file, ["group": .str(group), "date": .str(dated ? String(format: "%04d-%02d-%02d", c.year ?? 2000, c.month ?? 1, c.day ?? 1) : ""), "title": .str(title), "text": .str(text)], done: "Note saved") { dismiss() }; busy = false } }.disabled((text + title).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }.listRowBackground(Color.clear).listRowInsets(EdgeInsets())
        }.bar("New note", written: !text.blank || !title.blank).onAppear { group = groups.first { $0.localizedCaseInsensitiveContains("real") || $0.localizedCaseInsensitiveContains("interaction") } ?? groups.first ?? "Notes" }
    }
}

struct EmojiSheet: View {
    let file: String, i: Info, pick: (Emo) -> Void
    @State private var l = EmojiChoices()
    @State private var typed = ""
    @FocusState private var on: Bool
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                TextField("Type any emoji", text: $typed).focused($on).padding(14).background(Theme.card, in: .rect(cornerRadius: 16))
                    .onChange(of: typed) { _, t in Task { if let e: String = await Core.shared.ask("oneEmoji", .str(t)), !e.isEmpty { pick(Emo(id: e, e: e, img: "")) } } }
                grid("The ones you use", l.mine); grid("From this conversation", l.theirs)
            }.padding(18)
        }.bar("React").presentationDetents([.medium, .large]).task { l = await Core.shared.ask("emojis", .str(file), .num(Double(i.i))) ?? l; if l.mine.isEmpty { on = true } }
    }
    @ViewBuilder private func grid(_ t: String, _ e: [Emo]) -> some View {
        if !e.isEmpty { Text(t).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.dim); LazyVGrid(columns: [GridItem(.adaptive(minimum: 48))], spacing: 6) { ForEach(e) { x in Button { pick(x) } label: { EmojiView(e: x.e, img: x.img, size: 30).frame(width: 48, height: 48) }.buttonStyle(.plain) } } }
    }
}

struct DateView: View {
    let file: String, first: String, go: (Date) -> Void
    @State private var d = Date()
    @State private var days: [String: Int] = [:]
    private var from: Date { let p = first.split(separator: "-").compactMap { Int($0) }; return p.count == 3 ? Calendar.current.date(from: DateComponents(year: p[0], month: p[1], day: p[2])) ?? .distantPast : .distantPast }
    private var n: Int { let c = Calendar.current.dateComponents([.year, .month, .day], from: d); return days[String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)] ?? 0 }
    var body: some View {
        VStack(spacing: 14) {
            DatePicker("Date", selection: $d, in: min(from, Date())...Date(), displayedComponents: .date).datePickerStyle(.graphical)
            BigButton(t: n == 0 ? "Go to the next message after this" : "Go to this day · \(n) message\(n == 1 ? "" : "s")") { go(d) }
        }.padding(18).bar("Go to a date").presentationDetents([.height(560)]).task { days = await Core.shared.ask("days", .str(file)) ?? [:] }
    }
}

struct HitText: View { let h: Hit; var body: some View { Text("\(h.who.isEmpty ? Text("") : Text(h.who + ": "))\(Text(h.b))\(Text(h.h).fontWeight(.bold).foregroundStyle(Theme.text))\(Text(h.z))").font(.subheadline).foregroundStyle(Theme.dim).lineLimit(2) } }

struct FindView: View {
    let file: String, go: (ThreadModel.Finding) -> Void
    @State private var q = ""
    @State private var who = ""
    @State private var kind = ""
    @State private var hits: [Hit] = []
    @State private var asked: [String]?
    @State private var f = Filters()
    @FocusState private var on: Bool
    private var want: [String] { [q, who, kind] }
    private var name: String { let l = [q.trimmingCharacters(in: .whitespaces).isEmpty ? "" : "“\(q)”", f.kinds.first { $0.id == kind }?.t ?? "", f.who.first { $0.id == who }.map { "from " + ($0.t == "You" ? "you" : $0.t) } ?? ""].filter { !$0.isEmpty }; return l.joined(separator: " ") }
    var body: some View {
        List {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Menu { Picker("From", selection: $who) { Text("Anyone").tag(""); ForEach(f.who) { Text($0.t).tag($0.id) } } } label: { chip(f.who.first { $0.id == who }.map { "From " + ($0.t == "You" ? "you" : $0.t) } ?? "Anyone", !who.isEmpty, true) }
                    ForEach(f.kinds) { k in Button { Buzz.tick(); kind = kind == k.id ? "" : k.id } label: { chip(k.t, kind == k.id, false) }.buttonStyle(.plain).accessibilityAddTraits(kind == k.id ? .isSelected : []) }
                }.padding(.horizontal, 16)
            }.listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 8, trailing: 0)).listRowSeparator(.hidden)
            if !hits.isEmpty { Text(hits.count == 300 ? "The latest 300" : "\(hits.count) found").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.dim).listRowSeparator(.hidden) }
            ForEach(Array(hits.enumerated()), id: \.element.i) { k, h in Button { go(.init(q: q.trimmingCharacters(in: .whitespaces), name: name, hits: hits, at: k)) } label: { VStack(alignment: .leading, spacing: 3) { HStack { Text(h.n).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text); Spacer(); Text(h.t).font(.caption).foregroundStyle(Theme.dim) }; HitText(h: h) } }.accessibilityIdentifier("find-hit") }
        }.listStyle(.plain).overlay { if asked == want, hits.isEmpty, q.count > 1 || !who.isEmpty || !kind.isEmpty { ContentUnavailableView("Nothing found", systemImage: "magnifyingglass") } }
            .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search this conversation").searchFocused($on)
            .task { f = await Core.shared.ask("filters", .str(file)) ?? f }
            .task(id: want) { let w = want; try? await Task.sleep(for: .milliseconds(160)); if Task.isCancelled { return }; let l: [Hit] = await Core.shared.ask("find", .str(file), .str(q), .str(who), .str(kind)) ?? []; if !Task.isCancelled { hits = l; asked = w } }
            .bar("Search").onAppear { on = true }
    }
    private func chip(_ t: String, _ on: Bool, _ menu: Bool) -> some View {
        HStack(spacing: 4) { Text(t); if menu { Image(systemName: "chevron.down").font(.caption2.weight(.bold)) } }.font(.subheadline.weight(.medium)).foregroundStyle(on ? Color.white : Theme.text).padding(.horizontal, 13).padding(.vertical, 7).background(on ? Theme.solid : Theme.card, in: .capsule)
    }
}
