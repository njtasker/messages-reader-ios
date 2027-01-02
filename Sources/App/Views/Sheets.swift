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
    var body: some View { Button(action: act) { HStack(spacing: 8) { if busy { ProgressView().tint(.white) } else if let icon { Image(systemName: icon) }; Text(t).lineLimit(1).minimumScaleFactor(0.8) }.font(.headline).frame(maxWidth: .infinity, minHeight: 34) }.buttonStyle(.glassProminent).tint(Theme.solid).disabled(busy) }
}

/// Read it once more, as they will: for someone you only know online, and before a text that may cost.
struct ReviewView: View {
    let x: ThreadModel.Reviewing
    @Environment(\.dismiss) private var dismiss
    @State private var left: Int
    @State private var answered = false
    @State private var spoilers = false
    init(x: ThreadModel.Reviewing) { self.x = x; _left = State(initialValue: x.r.wait) }
    private var go: String { !x.go.isEmpty ? x.go : x.only ? "React" : "Send" }
    /// It can be sent then, rather than only be reminded of (a message, not a draft or with pictures).
    private var then: Bool { Timed.shared.can && x.later }
    private func answer(_ a: ThreadModel.Answer) { guard !answered else { return }; answered = true; x.done(a); dismiss() }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(x.r.online == 0 ? "Send by SMS?" : x.only ? "React to this message?" : "Read it once more, as \(x.r.short)").font(.title3.bold())
            if !x.r.lead.isEmpty { Text(x.r.lead).foregroundStyle(Theme.dim) }
            if x.r.online == 1 {
                ScrollView { VStack(alignment: .leading, spacing: 7) {
                    if !x.pics.isEmpty { ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 8) { ForEach(x.pics, id: \.self) { PicThumb(name: $0, side: 104) } } } }
                    ForEach(x.r.reacts, id: \.self) { r in HStack(spacing: 10) { EmojiView(e: r.e, img: r.img, size: 28); Text("\(Text(r.who).fontWeight(.semibold)) \(r.words)").font(.subheadline).foregroundStyle(Theme.dim).lineLimit(3) } }
                    ForEach(Array(x.r.texts.enumerated()), id: \.offset) { k, t in Group { if k < x.r.b.count { RichView(blocks: x.r.b[k], size: Prefs.shared.size, color: Theme.text, shown: $spoilers) } else { Text(t).font(.system(size: Prefs.shared.size)) } }.padding(.horizontal, 14).padding(.vertical, 9).background(Theme.them, in: .rect(cornerRadius: 18)) }
                }.frame(maxWidth: .infinity, alignment: .leading) }.scrollBounceBehavior(.basedOnSize).frame(maxHeight: 300).fixedSize(horizontal: false, vertical: true)
            }
            if x.r.cost == 1 { warn("It may be expensive, and you’ve asked Messages to avoid texting.") }
            ForEach(x.r.flags, id: \.self) { warn($0) }
            if let t = x.r.there, t.night == 1 { Label("It’s \(t.t) for \(x.r.short)", systemImage: "moon.fill").font(.subheadline).foregroundStyle(Theme.dim) }
            Button { answer(.send) } label: { Text(left > 0 ? "\(go) · \(left)" : go).font(.headline).monospacedDigit().contentTransition(.numericText()).frame(maxWidth: .infinity, minHeight: 34) }.buttonStyle(.glassProminent).tint(Theme.solid).disabled(left > 0).accessibilityIdentifier("review-send")
            if let t = x.r.there, t.night == 1, !x.only, x.go.isEmpty { Button { answer(then ? .later : .wait) } label: { Text((then ? "Send it" : "Remind me") + " in their morning · \(t.morning.formatted(date: .omitted, time: .shortened))").frame(maxWidth: .infinity, minHeight: 30) }.buttonStyle(.glass).accessibilityIdentifier("review-wait") }
            if x.quick { Button { answer(.draft) } label: { Text(x.hasDraft ? "Add to the draft" : "Add to a draft").frame(maxWidth: .infinity, minHeight: 30) }.buttonStyle(.glass) }
            if x.check { Button { answer(.check) } label: { Label("Ask Claude to check it", systemImage: "sparkles").frame(maxWidth: .infinity, minHeight: 30) }.buttonStyle(.glass).accessibilityIdentifier("review-check") }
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
        if a.state == "sent" { if !done.isEmpty { Buzz.good(); Store.shared.say(done) }; return true }
        Buzz.bad(); Store.shared.say((a.state == "unsure" ? "It may have been saved: check before trying again. " : "Not saved. ") + a.why); return false
    }
}

struct CommentView: View {
    let file: String, i: Info
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var busy = false
    /// One of your own that's being changed.
    @State private var was: SideNote? = nil
    @State private var gone: SideNote? = nil
    @FocusState private var on: Bool
    private var also: [Point] { i.also ?? [] }
    private var there: [SideNote] { also.isEmpty ? i.cm.filter { !$0.at.isEmpty } : [] }
    private func mine(_ c: SideNote) -> Bool { !(c.raw ?? "").isEmpty && Store.shared.sync.edits }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("\(Text(also.isEmpty ? i.who : "\(also.count + 1) messages").fontWeight(.semibold).foregroundStyle(Theme.text)) \(i.words)").font(.subheadline).foregroundStyle(Theme.dim).lineLimit(3)
                ForEach(there, id: \.self) { c in
                    HStack(alignment: .top, spacing: 8) {
                        VStack(alignment: .leading, spacing: 3) { Text(c.by).font(.caption.weight(.semibold)).foregroundStyle(Theme.accent); if let a = c.ab, !a.isEmpty { AboutWords(t: a) }; Text(c.t).font(.subheadline) }.frame(maxWidth: .infinity, alignment: .leading)
                        if mine(c) { Menu { Button("Change", systemImage: "pencil") { was = c; text = c.t; on = true }; Button("Delete", systemImage: "trash", role: .destructive) { gone = c } } label: { Image(systemName: "ellipsis").foregroundStyle(Theme.dim).frame(width: 36, height: 30).contentShape(.rect) }.accessibilityLabel("Change or delete this comment").accessibilityIdentifier("comment-more") }
                    }.padding(12).background(Theme.card.opacity(was == c ? 1 : 0.6), in: .rect(cornerRadius: 14))
                }
                TextField("Context, a thought, a question for Claude…", text: $text, axis: .vertical).lineLimit(4...10).focused($on).padding(14).background(Theme.card, in: .rect(cornerRadius: 16)).accessibilityIdentifier("comment-box")
                Text("Never sent. It stays with the message\(also.isEmpty ? "" : "s"), where you and Claude can read it.").font(.footnote).foregroundStyle(Theme.dim)
                BigButton(t: was == nil ? "Save comment" : "Save changes", busy: busy) { save(["text": .str(text)], was, was == nil ? "Comment saved" : "Comment changed") }.disabled(text.blank || text == was?.t).accessibilityIdentifier("save-comment")
                if was != nil { Button("Write a new one instead") { was = nil; text = "" }.font(.subheadline).frame(maxWidth: .infinity) }
            }.padding(18)
        }.scrollDismissesKeyboard(.interactively).bar("Comment", written: was == nil ? !text.blank : text != was?.t).presentationDetents([.medium, .large]).onAppear { on = there.isEmpty }
            .confirmationDialog("Delete this comment?", isPresented: Binding { gone != nil } set: { if !$0 { gone = nil } }, titleVisibility: .visible) { Button("Delete", role: .destructive) { if let g = gone { save(["remove": .bool(true), "text": .str("x")], g, "Comment deleted") } } }
    }
    private func save(_ o: [String: JSONValue], _ w: SideNote?, _ done: String) {
        var o = o; o["to"] = .of(i.to); if !also.isEmpty { o["also"] = .of(also) }; if let w { o["was"] = .obj(["by": .str(w.raw ?? ""), "at": .str(w.at), "text": .str(w.t)]) }
        busy = true; Task { if await Saver.go("comment", file, o, done: done) { dismiss() }; busy = false }
    }
}

/// Puts right what's said in a recording, what a picture shows or what a call was about, with the recording or picture above it.
/// Other words for a message you've sent.
struct AmendView: View {
    let name: String, group: Bool, app: String
    @State var text: String
    let save: (String) -> Void
    @State private var was = ""
    @FocusState private var on: Bool
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                TextField("Your message", text: $text, axis: .vertical).focused($on).font(.system(size: Prefs.shared.size)).padding(14).background(Theme.card, in: .rect(cornerRadius: 18)).accessibilityIdentifier("amend-text")
                Text("\(group ? "They see" : name + " sees") “edited” \(app == "imessage" ? "under it, and can look at what it said before" : "beside it on Discord"). What it said is kept here too.").font(.footnote).foregroundStyle(Theme.dim)
                BigButton(t: "Save") { save(text) }.disabled(text.blank || text == was || (app == "discord" && text.utf16.count > 2000)).accessibilityIdentifier("amend-save")
            }.padding(18)
        }.bar("Change your message", written: text != was).presentationDetents([.medium, .large]).onAppear { if was.isEmpty { was = text }; on = true }
    }
}

struct FixView: View {
    let file: String, i: Info
    @State private var one: Fix? = nil
    var body: some View {
        if let f = one ?? (i.fix.count == 1 ? i.fix[0] : nil) { FixOne(file: file, i: i, f: f) } else {
            List(i.fix) { f in Button { one = f } label: { HStack(spacing: 12) { if let a = f.a, a.k == "image" { GridPicture(a: a, side: 54).clipShape(.rect(cornerRadius: 10)) } else { Image(systemName: f.icon).foregroundStyle(Theme.accent).frame(width: 54) }; VStack(alignment: .leading, spacing: 2) { Text(f.act).foregroundStyle(Theme.text); if !f.t.isEmpty { Text(f.t).font(.caption).foregroundStyle(Theme.dim).lineLimit(2) } } } }.accessibilityIdentifier("fix-" + f.w) }
                .bar("Correct what’s written").presentationDetents([.medium, .large])
        }
    }
}
struct FixOne: View {
    let file: String, i: Info, f: Fix
    var saved: (String) -> Void = { _ in }
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var busy = false
    private var title: String { f.w == "transcript" ? "Transcript" : f.w == "summary" ? "Call summary" : "Picture description" }
    private var hint: String { f.w == "transcript" ? "What’s said. [laughs] is a sound, {um} a filler. Your version is never replaced." : f.w == "summary" ? "What you talked about, and anything to follow up. Never sent: you and Claude can read it." : "What it shows: who, where, what’s going on. Search finds it, and Claude reads it. Your version is never replaced." }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let a = f.a { if a.k == "audio" { VoiceView(a: a) } else if a.k == "image" || a.k == "video" { PhotoView(a: a, video: a.k == "video", most: CGSize(width: 340, height: 220)).frame(maxWidth: .infinity) } }
                TextField(f.w == "summary" ? "What you talked about…" : "What it shows…", text: $text, axis: .vertical).lineLimit(4...16).padding(14).background(Theme.card, in: .rect(cornerRadius: 16)).accessibilityIdentifier("fix-box")
                Text(hint).font(.footnote).foregroundStyle(Theme.dim)
                BigButton(t: "Save", busy: busy) { save() }.disabled(text.blank || text == f.t).accessibilityIdentifier("save-fix")
            }.padding(18)
        }.scrollDismissesKeyboard(.interactively).bar(title, written: !text.isEmpty && text != f.t).presentationDetents([.large]).onAppear { if text.isEmpty { text = f.t } }
    }
    private func save() {
        busy = true
        Task {
            if await Saver.go("comment", file, ["to": .of(i.to), "text": .str(text), "words": .obj(["what": .str(f.w), "file": .str(f.a?.f ?? ""), "was": .str(f.t)])], done: "\(title) saved") { saved(text); dismiss() }
            busy = false
        }
    }
}

struct NoteView: View {
    let file: String, groups: [String]
    /// The note being changed, if it isn't a new one.
    var was: NoteWas? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var group = ""
    @State private var date = Date()
    @State private var dated = true
    @State private var title = ""
    @State private var text = ""
    @State private var busy = false
    @State private var gone = false
    private var written: Bool { if let was { text != was.text || title != was.title || group != was.group || day != was.date } else { !text.blank || !title.blank } }
    private var day: String { let c = Calendar.current.dateComponents([.year, .month, .day], from: date); return dated ? String(format: "%04d-%02d-%02d", c.year ?? 2000, c.month ?? 1, c.day ?? 1) : "" }
    var body: some View {
        Form {
            Section { Picker("Group", selection: $group) { ForEach(groups.isEmpty ? ["Notes"] : groups, id: \.self) { Text($0) } }; Toggle("Has a date", isOn: $dated).tint(Theme.toggle); if dated { DatePicker("Date", selection: $date, displayedComponents: .date) } }
            Section { TextField("Title (optional)", text: $title); TextField("What happened, or what you think", text: $text, axis: .vertical).lineLimit(6...18) }
            Section { BigButton(t: was == nil ? "Save note" : "Save changes", busy: busy) { save() }.disabled((text.blank && title.blank) || (was != nil && !written)).listRowInsets(EdgeInsets()).listRowBackground(Color.clear).accessibilityIdentifier("save-note") }
            if was != nil { Section { Button("Delete this note", role: .destructive) { gone = true } } }
        }.bar(was == nil ? "New note" : "Edit note", written: written).onAppear {
            guard let was else { group = groups.first { $0.localizedCaseInsensitiveContains("real") || $0.localizedCaseInsensitiveContains("interaction") } ?? groups.first ?? "Notes"; return }
            group = was.group; title = was.title; text = was.text; let p = was.date.split(separator: "-").compactMap { Int($0) }; dated = p.count == 3; if dated { date = Calendar.current.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12)) ?? date }
        }
        .confirmationDialog("Delete this note? Your computer keeps a backup.", isPresented: $gone, titleVisibility: .visible) { Button("Delete", role: .destructive) { go(["was": .of(was ?? NoteWas()), "remove": .bool(true), "title": .str("note")], "Note deleted") } }
    }
    private func save() {
        var o: [String: JSONValue] = ["group": .str(group), "date": .str(day), "title": .str(title), "text": .str(text)]
        if let was { o["was"] = .of(was); if day == was.date { o["time"] = .str(was.time) } }
        go(o, was == nil ? "Note saved" : "Note changed")
    }
    private func go(_ o: [String: JSONValue], _ done: String) { busy = true; Task { if await Saver.go("note", file, o, done: done) { dismiss() }; busy = false } }
}

/// A few lines on who they are, and their birthday.
/// Where somebody is, by city.
struct ZoneView: View {
    @Binding var zone: String
    @Environment(\.dismiss) private var dismiss
    @State private var q = ""
    @FocusState private var typing: Bool
    private func choose(_ z: String) { zone = z; typing = false; dismiss() }
    private static let all: [(id: String, city: String, part: String)] = TimeZone.knownTimeZoneIdentifiers.filter { $0.contains("/") }.map { ($0, city($0), String($0.prefix { $0 != "/" })) }.sorted { $0.city < $1.city }
    static func city(_ z: String) -> String { z.split(separator: "/").dropFirst().reversed().joined(separator: ", ").replacingOccurrences(of: "_", with: " ") }
    var body: some View {
        List {
            // (A plain field: with iOS's own search box, going back from here sometimes left the box behind, or didn't happen.)
            HStack(spacing: 8) { Image(systemName: "magnifyingglass").foregroundStyle(Theme.dim); TextField("A big city near them", text: $q).focused($typing).autocorrectionDisabled().submitLabel(.done).accessibilityIdentifier("city") }.padding(.horizontal, 14).padding(.vertical, 11).background(Theme.card, in: .capsule).listRowSeparator(.hidden)
            if q.isEmpty { Button { choose("") } label: { HStack { Text("Not set"); Spacer(); if zone.isEmpty { Image(systemName: "checkmark").foregroundStyle(Theme.accent) } } }.foregroundStyle(Theme.text) }
            ForEach(Self.all.filter { q.isEmpty || ($0.city + " " + $0.part).localizedStandardContains(q) }, id: \.id) { z in
                Button { choose(z.id) } label: { HStack { VStack(alignment: .leading, spacing: 1) { Text(z.city); Text(z.part).font(.caption).foregroundStyle(Theme.dim) }; Spacer(); Text(Self.now(z.id)).foregroundStyle(Theme.dim).monospacedDigit(); if zone == z.id { Image(systemName: "checkmark").foregroundStyle(Theme.accent) } } }.foregroundStyle(Theme.text)
            }
        }.listStyle(.plain).scrollDismissesKeyboard(.immediately).navigationTitle("Where they are").navigationBarTitleDisplayMode(.inline)
    }
    private static func now(_ z: String) -> String { var f = Date.FormatStyle(date: .omitted, time: .shortened); f.timeZone = TimeZone(identifier: z) ?? .current; return Date().formatted(f) }
}

struct AboutView: View {
    let file: String, name: String, was: String, born: String, group: Bool, zone: String, online: Bool, near: Bool, timed: Bool, within: Double
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var known = false
    @State private var began = false
    @State private var place = ""
    @State private var only = false
    @State private var close = false
    @State private var timer = false
    @State private var hours = 24.0
    private var asksOnline: Bool { !group && Store.shared.sync.fixes }
    /// The two that come with it, by themselves; an older computer only knows them together.
    private var asksClose: Bool { Store.shared.sync.close }
    private var waits: Bool { asksClose ? timer : only }
    private var marked: Bool { asksOnline && (only != online || (waits && hours != within)) || asksClose && (close != near || (!group && timer != timed)) }
    private var onlyOn: Binding<Bool> { Binding { only } set: { v in withAnimation { only = v; if v { close = true; timer = true } } } }
    private static func said(_ h: Double) -> String { h != h.rounded() ? "\(Int((h * 60).rounded()))m" : h < 48 || h.truncatingRemainder(dividingBy: 24) != 0 ? "\(Int(h))h" : "\(Int(h / 24)) days" }
    private static func words(_ h: Double) -> String { h != h.rounded() ? "\(Int((h * 60).rounded())) minutes" : h == 168 ? "1 week" : h < 48 || h.truncatingRemainder(dividingBy: 24) != 0 ? "\(Int(h)) hours" : "\(Int(h / 24)) days" }
    private var choices: [Double] { let l = [6.0, 12, 24, 48, 72, 168]; return l.contains(within) ? l : (l + [within]).sorted() }
    @State private var date = Date()
    @State private var busy = false
    private var day: String { let c = Calendar.current.dateComponents([.year, .month, .day], from: date); return known ? String(format: "%04d-%02d-%02d", c.year ?? 2000, c.month ?? 1, c.day ?? 1) : "" }
    private var written: Bool { text != was || (!group && day != born) || (asksOnline && place != zone) || marked }
    var body: some View {
        Form {
            Section { TextField("Who they are and how you know them", text: $text, axis: .vertical).lineLimit(5...16).accessibilityIdentifier("about-text") } footer: { Text("Claude reads this first when helping with a reply.") }
            if !group { Section { Toggle("I know their birthday", isOn: $known).tint(Theme.toggle); if known { DatePicker("Birthday", selection: $date, in: ...Date(), displayedComponents: .date) } } }
            if asksOnline { Section { NavigationLink { ZoneView(zone: $place) } label: { LabeledContent("Where they are", value: place.isEmpty ? "Not set" : ZoneView.city(place)) }.accessibilityIdentifier("zone") } footer: { Text("If that’s another time zone, their time is shown beside their name.") } }
            if asksOnline { Section { Toggle("I know them mainly online", isOn: onlyOn).tint(Theme.toggle).accessibilityIdentifier("online-only") } footer: { Text(asksClose ? "You see each message once more before it goes. Turning this on turns on the two below; either can be off." : "They’re at the top of the list with how long they’ve waited, and you see each message once more before it goes. The same on your computers.") } }
            if asksClose { Section { Toggle("Close / important", isOn: $close).tint(Theme.toggle).accessibilityIdentifier("close"); if !group { Toggle("Response time indicator", isOn: $timer.animation()).tint(Theme.toggle).accessibilityIdentifier("timer") }; if waits, !group { within_ } } footer: { Text(group ? "At the top of the list, here and on your computers." : "Close people are at the top of the list. The outline shows how long they’ve waited. The same on your computers.") } } else if asksOnline, only { Section { within_ } }
        }
        // at the top: the form is longer than the screen
        .toolbar { ToolbarItem(placement: .confirmationAction) { if busy { ProgressView() } else { Button("Save") { save() }.disabled(!written).accessibilityIdentifier("save-about") } } }
        .bar("About \(name)", written: written).onAppear {
            guard !began else { return }; began = true      // (coming back from choosing a place)
            text = was; place = zone; only = online; close = near; timer = timed; hours = within; let p = born.split(separator: "-").compactMap { Int($0) }; known = p.count == 3
            date = Calendar.current.date(from: DateComponents(year: known ? p[0] : 2000, month: known ? p[1] : 1, day: known ? p[2] : 1, hour: 12)) ?? date
        }
    }
    private var within_: some View { Picker("Aim to reply within", selection: $hours) { ForEach(choices, id: \.self) { Text(Self.words($0)).tag($0) } } }
    private func save() {
        var a: [String: JSONValue] = ["notes": .str(text)], w: [String: JSONValue] = ["notes": .str(was)]; if !group { a["birthday"] = .str(day); w["birthday"] = .str(born) }
        if asksOnline, place != zone { a["time_zone"] = .str(place); w["time_zone"] = .str(zone) }
        if marked {
            var x: [String: JSONValue] = ["on": .bool(only), "within": .str(Self.said(hours))], y: [String: JSONValue] = ["on": .bool(online), "within": .str(Self.said(within))]
            if asksClose { x["close"] = .bool(close); y["close"] = .bool(near); if !group { x["timer"] = .bool(timer); y["timer"] = .bool(timed) } }
            a["online"] = .obj(x); w["online"] = .obj(y)
        }
        a["was"] = .obj(w)
        busy = true; Task { if await Saver.go("note", file, ["about": .obj(a), "title": .str("About")], done: "Saved") { dismiss() }; busy = false }
    }
}

/// What they've asked, what you've noted lately and what the last calls were about: for a reply that misses nothing, or a new conversation.
struct BringView: View {
    let file: String, name: String, write: (String) -> Void, jump: (Int) -> Void, reply: (Asked) -> Void
    @State private var b: Bring? = nil
    @State private var later = ""
    private func keep() { guard !later.blank else { return }; Laters.shared.add(file, later.trimmingCharacters(in: .whitespacesAndNewlines)); later = ""; Buzz.good() }
    /// (The words go twice: Messages Phone wants some with everything about a draft.)
    private func said(_ i: Idea) { b?.ideas.removeAll { $0.id == i.id }; Task { if await !Saver.go("draft", file, ["idea": .obj(["done": .num(Double(i.id)), "was": .str(i.raw)]), "text": .str(i.raw)], done: "Put away") { await load() } } }
    private func load() async { b = await Core.shared.ask("bring", .str(file)) ?? Bring() }
    var body: some View {
        List {
            if let b {
                if Store.shared.sync.fixes || !b.ideas.isEmpty {
                    Section {
                        ForEach(b.ideas) { i in
                            Button { write(i.t) } label: { VStack(alignment: .leading, spacing: 3) { Text(i.t).foregroundStyle(Theme.text); Text([i.by, i.at].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(Theme.dim) }.multilineTextAlignment(.leading) }.accessibilityIdentifier("idea")
                                .swipeActions { if Store.shared.sync.fixes { Button("Said it", systemImage: "checkmark") { said(i) }.tint(Theme.solid) } }
                                .contextMenu { Button("Put it in the message box", systemImage: "square.and.pencil") { write(i.t) }; Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = i.t; Store.shared.say("Copied") }; if Store.shared.sync.fixes { Button("Said it: put it away", systemImage: "checkmark") { said(i) } } }
                        }
                        ForEach(Laters.shared.of(file)) { x in VStack(alignment: .leading, spacing: 3) { Text(x.text); Text(Store.shared.link == .ok ? "On its way to your computer" : "Goes to your computer when it can be reached").font(.caption) }.foregroundStyle(Theme.dim).swipeActions { Button("Remove", systemImage: "trash", role: .destructive) { Laters.shared.remove(x.id) } } }
                        if Store.shared.sync.fixes { HStack(alignment: .bottom, spacing: 8) { TextField("Something to say later", text: $later, axis: .vertical).lineLimit(1...5).accessibilityIdentifier("later"); if !later.blank { Button { keep() } label: { Image(systemName: "arrow.up.circle.fill").font(.title2) }.buttonStyle(.plain).foregroundStyle(Theme.accent).accessibilityLabel("Keep it").accessibilityIdentifier("later-keep") } } }
                    } header: { Text("For later") } footer: { Text(b.ideas.isEmpty ? "Never sent. It’s kept here and with the ideas on your computer, where Claude sees it too." : "Tap one to put it in the message box. Swipe it away once it’s said.") }
                }
                if !b.up.isEmpty { Section { Label(b.up, systemImage: "birthday.cake.fill").foregroundStyle(Theme.cake) } }
                if !b.asked.isEmpty { Section { ForEach(b.asked, id: \.self) { a in Button { reply(a) } label: { VStack(alignment: .leading, spacing: 3) { Text(a.t).foregroundStyle(Theme.text); Text(a.who + " · " + a.d).font(.caption).foregroundStyle(Theme.dim) }.multilineTextAlignment(.leading) }.accessibilityIdentifier("asked") } } header: { Text("Asked since you wrote") } footer: { Text("Tap one to reply to it.") } }
                if !b.notes.isEmpty { Section("Your notes lately") { ForEach(b.notes, id: \.self) { NoteRow(e: $0) } } }
                if !b.calls.isEmpty { Section("The last calls") { ForEach(b.calls, id: \.self) { c in Button { if let i = c.i { jump(i) } } label: { NoteRow(e: c) }.foregroundStyle(Theme.text) } } }
            }
        }
        .overlay { if let b, b.asked.isEmpty, b.notes.isEmpty, b.calls.isEmpty, b.up.isEmpty, b.ideas.isEmpty, !Store.shared.sync.fixes { ContentUnavailableView("Nothing noted yet", systemImage: "lightbulb", description: Text("Notes you add about \(name), and summaries of your calls, show up here.")) } }
        .bar("Things to bring up").presentationDetents([.medium, .large]).task(id: Store.shared.tick(file)) { await load() }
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
    private var apps: [MenuItem] { f.kinds.filter { $0.id.hasPrefix("app:") } }
    private var name: String { let l = [q.trimmingCharacters(in: .whitespaces).isEmpty ? "" : "“\(q)”", f.kinds.first { $0.id == kind }?.t ?? "", f.who.first { $0.id == who }.map { "from " + ($0.t == "You" ? "you" : $0.t) } ?? ""].filter { !$0.isEmpty }; return l.joined(separator: " ") }
    var body: some View {
        List {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Menu { Picker("From", selection: $who) { Text("Anyone").tag(""); ForEach(f.who) { Text($0.t).tag($0.id) } } } label: { chip(f.who.first { $0.id == who }.map { "From " + ($0.t == "You" ? "you" : $0.t) } ?? "Anyone", !who.isEmpty, true) }
                    if !apps.isEmpty { Menu { Picker("App", selection: $kind) { Text("Any app").tag(""); ForEach(apps) { Text($0.t).tag($0.id) } } } label: { chip(apps.first { $0.id == kind }?.t ?? "By app", apps.contains { $0.id == kind }, true) }.accessibilityIdentifier("find-app") }
                    ForEach(f.kinds.filter { !$0.id.hasPrefix("app:") }) { k in Button { Buzz.tick(); kind = kind == k.id ? "" : k.id } label: { chip(k.t, kind == k.id, false) }.buttonStyle(.plain).accessibilityAddTraits(kind == k.id ? .isSelected : []) }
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
