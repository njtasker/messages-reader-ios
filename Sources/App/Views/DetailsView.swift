import SwiftUI
import Charts
import Contacts
import ContactsUI

struct DetailsView: View { let file: String, jump: (Int) -> Void; var body: some View { DetailsPage(file: file, jump: jump).bar("Details") } }
struct DetailsPage: View {
    let file: String, jump: ((Int) -> Void)?
    @State private var d: Details? = nil
    @State private var noting = false
    @State private var canAdd = false
    @State private var adding: Adding? = nil
    private struct Adding: Identifiable { let id = UUID(), c: CNContact }
    @State private var look: ThreadModel.Viewing?
    @Environment(\.openURL) private var open
    var body: some View {
        List {
            if let d {
                VStack(spacing: 10) {
                    Button { show(d, d.photos.firstIndex(of: d.a.p) ?? 0) } label: { RingAvatar(a: d.a, o: d.o, size: 104) }.buttonStyle(.plain).disabled(d.a.p.isEmpty).accessibilityLabel("See the picture")
                    Text(d.n).font(.title.bold()).multilineTextAlignment(.center)
                    if let o = d.o, !o.tip.isEmpty { Text(o.tip).font(.subheadline).foregroundStyle(Theme.dim).multilineTextAlignment(.center) }
                }.frame(maxWidth: .infinity).listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                if d.o != nil { ReplySection(f: file) }
                if !d.about.isEmpty { Section("About") { rich(d.about) } }
                Section {
                    if d.pics > 0 { NavigationLink { GalleryView(file: file, jump: go) } label: { LabeledContent { Text("\(d.pics)") } label: { Label("Photos and videos", systemImage: "photo.on.rectangle") } }.accessibilityIdentifier("photos") }
                    if d.links > 0 { NavigationLink { LinksView(file: file, jump: go) } label: { LabeledContent { Text("\(d.links)") } label: { Label("Links", systemImage: "link") } } }
                    if d.files > 0 { NavigationLink { FilesView(file: file, jump: go) } label: { LabeledContent { Text("\(d.files)") } label: { Label("Voice messages and files", systemImage: "waveform") } }.accessibilityIdentifier("files") }
                    NavigationLink { ActivityView(file: file, jump: go) } label: { Label("Activity", systemImage: "chart.bar.xaxis") }.accessibilityIdentifier("activity")
                }
                Section("Details") { ForEach(d.kv, id: \.self) { x in if let u = URL(string: x.u), !x.u.isEmpty { Button { open(u) } label: { LabeledContent(x.k) { Text(x.v).foregroundStyle(Theme.accent) } }.foregroundStyle(Theme.text) } else { LabeledContent(x.k, value: x.v) } } }
                if canAdd { Section { Button("Add to this iPhone’s contacts", systemImage: "person.crop.circle.badge.plus") { add() }.accessibilityIdentifier("add-contact") } }
                if !d.people.isEmpty { Section("\(d.people.count) people") { ForEach(d.people, id: \.self) { p in Person(p: p) } } }
                ForEach(d.notes, id: \.self) { g in Section { ForEach(Array(g.e.enumerated()), id: \.offset) { _, e in NoteRow(e: e) } } header: { Text(g.n) } footer: { if !g.d.isEmpty { Text(g.d) } } }
                Section { Button("Add a note", systemImage: "square.and.pencil") { noting = true }.accessibilityIdentifier("add-note") }
                if d.photos.count > 1 { Section("Pictures over time") { ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 12) { ForEach(Array(d.photos.enumerated()), id: \.offset) { i, f in Button { show(d, i) } label: { AvatarView(a: Avatar(p: f, t: d.a.t, h: d.a.h, g: d.a.g), size: 74) }.buttonStyle(.plain).accessibilityLabel("Picture \(i + 1)") } }.padding(.vertical, 4) } } }
                if !d.log.isEmpty { Section("Who joined and left") { ForEach(Array(d.log.enumerated()), id: \.offset) { Text($0.element).font(.subheadline) } } }
            }
        }
        .overlay { if d == nil { ProgressView() } }
        .navigationTitle("Details").navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $look) { v in ViewerView(pics: v.pics, at: v.at, go: nil) }
        .task(id: Store.shared.tick(file)) { d = await Core.shared.ask("details", .str(file)) ?? d; canAdd = await Core.shared.ask("contact", .str(file), as: ContactCard.self) != nil }
        .sheet(item: $adding) { AddContact(c: $0.c).ignoresSafeArea() }
        .sheet(isPresented: $noting) { NoteView(file: file, groups: d?.groups ?? []) }
    }
    /// Opens iOS's own form, filled in: nothing is saved until you say so there.
    private func add() {
        Task {
            guard let k: ContactCard = await Core.shared.ask("contact", .str(file)) else { return }
            guard (try? await CNContactStore().requestAccess(for: .contacts)) == true else { Store.shared.say("My Messages isn’t allowed to add contacts. You can allow it in the iPhone’s Settings, under Apps."); return }
            let c = CNMutableContact(); c.givenName = k.first; c.familyName = k.last; c.nickname = k.nick
            c.phoneNumbers = k.phones.map { CNLabeledValue(label: CNLabelPhoneNumberMobile, value: CNPhoneNumber(stringValue: $0)) }
            c.emailAddresses = k.emails.map { CNLabeledValue(label: CNLabelHome, value: $0 as NSString) }
            let b = k.birthday.split(separator: "-").compactMap { Int($0) }
            if b.count == 3 { c.birthday = DateComponents(calendar: Calendar(identifier: .gregorian), year: b[0], month: b[1], day: b[2]) }
            if !k.photo.isEmpty, let i = await Media.shared.image(k.photo, 720) { c.imageData = i.jpegData(compressionQuality: 0.9) }
            adding = Adding(c: c)
        }
    }
    private var go: (Int) -> Void { jump ?? { Store.shared.open(file, at: $0) } }
    /// Their pictures over the years, the newest first. The name of each file starts with its date.
    private func show(_ d: Details, _ i: Int) {
        let l = d.photos.isEmpty ? [d.a.p] : d.photos; if l[0].isEmpty { return }
        look = .init(pics: l.enumerated().map { k, f in Pic(f: f, i: k, v: 0, who: d.n, t: ((f as NSString).lastPathComponent as NSString).deletingPathExtension, d: "") }, at: min(i, l.count - 1))
    }
    private func rich(_ b: [Block]) -> some View { RichView(blocks: b, size: Prefs.shared.size, color: Theme.text, shown: .constant(true)) }
}
/// iOS's own "New contact".
struct AddContact: UIViewControllerRepresentable {
    let c: CNContact
    @Environment(\.dismiss) private var dismiss
    func makeUIViewController(context: Context) -> UINavigationController { let v = CNContactViewController(forNewContact: c); v.contactStore = CNContactStore(); v.delegate = context.coordinator; return UINavigationController(rootViewController: v) }
    func updateUIViewController(_ v: UINavigationController, context: Context) {}
    func makeCoordinator() -> Done { let d = dismiss; return Done { d() } }
    @MainActor final class Done: NSObject, CNContactViewControllerDelegate {
        let over: () -> Void
        init(_ f: @escaping () -> Void) { over = f }
        func contactViewController(_ v: CNContactViewController, didCompleteWith c: CNContact?) { over(); if c != nil { Store.shared.say("Added to your contacts") } }
    }
}
struct Person: View {
    let p: Member
    var body: some View { if p.f.isEmpty { row } else { NavigationLink { DetailsPage(file: p.f, jump: nil) } label: { row } } }
    private var row: some View { HStack(spacing: 12) { AvatarView(a: p.a, size: 38); VStack(alignment: .leading) { Text(p.n); if !p.was.isEmpty { Text(p.was).font(.caption).foregroundStyle(Theme.dim) } } } }
}
struct ReplySection: View {
    let f: String
    @State private var items: [MenuItem] = []
    var body: some View { Section { ForEach(items) { i in Button(i.t) { Task { await Store.shared.set("mark", f, .str(i.id)) } } } }.task(id: Store.shared.tick(f)) { items = await Core.shared.ask("replyMenu", .str(f)) ?? [] } }
}
struct NoteRow: View {
    let e: NoteEntry
    @State private var open = false
    private var long: Bool { e.b.reduce(0) { $0 + ($1.r ?? []).reduce(0) { $0 + $1.t.count } } > 400 }
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) { Text(e.t).font(.headline); Spacer(); if !e.d.isEmpty { Text(e.d).font(.caption).foregroundStyle(Theme.dim) } }
            RichView(blocks: long && !open ? Array(e.b.prefix(2)) : e.b, size: Prefs.shared.size, color: Theme.text, shown: .constant(true)).frame(maxHeight: long && !open ? 150 : nil, alignment: .top).clipped()
            if long { Button(open ? "Show less" : "Show all") { withAnimation { open.toggle() } }.font(.footnote.weight(.semibold)).buttonStyle(.borderless) }
        }.padding(.vertical, 3)
    }
}

struct GalleryView: View {
    let file: String, jump: (Int) -> Void
    @State private var l: [Pic] = []
    @State private var view: ThreadModel.Viewing? = nil
    @State private var q = ""
    private struct Month: Identifiable { var id: String, l: [Pic] }
    private var shown: [Pic] { q.blank ? l : l.filter { $0.d.localizedStandardContains(q) || $0.who.localizedStandardContains(q) } }
    private var months: [Month] { shown.reduce(into: []) { a, p in let m = p.m ?? ""; if a.last?.id == m { a[a.count - 1].l.append(p) } else { a.append(Month(id: m, l: [p])) } } }
    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 2)], spacing: 2) {
                ForEach(months) { m in
                    Section { ForEach(m.l) { p in square(p) } } header: { Text(m.id).font(.headline).padding(.horizontal, 14).padding(.top, 16).padding(.bottom, 6).frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader) }
                }
            }
        }
        .overlay { if !q.blank, shown.isEmpty { ContentUnavailableView.search(text: q) } }
        .searchable(text: $q, prompt: "What’s in it, or who sent it")
        .navigationTitle("Photos and videos").navigationBarTitleDisplayMode(.inline).task { l = await Core.shared.ask("pics", .str(file)) ?? [] }
        .fullScreenCover(item: $view) { v in ViewerView(pics: v.pics, at: v.at) { i in view = nil; jump(i) } }
    }
    private func square(_ p: Pic) -> some View {
        Color.clear.aspectRatio(1, contentMode: .fit).overlay { Tile(p: p) }.clipped().contentShape(.rect).onTapGesture { let r = Array(shown.reversed()); view = .init(pics: r, at: r.firstIndex(of: p) ?? 0) }
            .accessibilityLabel("\(p.v == 1 ? "Video" : "Photo") from \(p.who), \(p.t)").accessibilityAddTraits(.isButton).accessibilityIdentifier("tile")
    }
}
struct Tile: View {
    let p: Pic; @State private var i: UIImage? = nil
    var body: some View { ZStack { Theme.card; if let i = i ?? Media.shared.ready(p.f, p.v == 1 ? 1 : 320) { Image(uiImage: i).resizable().scaledToFill() }; if p.v == 1 { Image(systemName: "play.fill").foregroundStyle(.white).shadow(radius: 3) } }.task { i = p.v == 1 ? await Media.shared.still(p.f) : await Media.shared.image(p.f, 320) } }
}
struct LinksView: View {
    let file: String, jump: (Int) -> Void
    @State private var l: [LinkItem] = []
    @Environment(\.openURL) private var open
    var body: some View {
        List(l, id: \.self) { x in Button { if let u = URL(string: x.u) { open(u) } } label: { VStack(alignment: .leading, spacing: 3) { Text(x.h).font(.headline).foregroundStyle(Theme.text); if !x.r.isEmpty { Text(x.r).font(.subheadline).foregroundStyle(Theme.accent).lineLimit(2) }; Text("\(x.who) · \(x.t)").font(.caption).foregroundStyle(Theme.dim) } }
            .contextMenu { Button("Go to the message", systemImage: "arrow.right") { jump(x.i) }; Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = x.u } } }
            .listStyle(.plain).navigationTitle("Links").navigationBarTitleDisplayMode(.inline).task { l = await Core.shared.ask("links", .str(file)) ?? [] }
    }
}

/// Everything to listen to or open, the newest first.
struct FilesView: View {
    let file: String, jump: (Int) -> Void
    @State private var l: [FileItem]? = nil
    var body: some View {
        List(l ?? [], id: \.self) { x in
            VStack(alignment: .leading, spacing: 6) {
                HStack { Text("\(x.who) · \(x.t)").font(.footnote).foregroundStyle(Theme.dim).lineLimit(1); Spacer(); Button("Go to it") { jump(x.i) }.font(.footnote.weight(.semibold)).buttonStyle(.borderless) }
                AttView(a: x.a, row: Row(), style: RowStyle(look: Store.shared.look, size: 16), act: RowActions())
            }.padding(.vertical, 3).listRowSeparator(.hidden)
        }.listStyle(.plain).navigationTitle("Voice messages and files").navigationBarTitleDisplayMode(.inline).task { l = await Core.shared.ask("files", .str(file)) ?? [] }
    }
}

struct ActivityView: View {
    let file: String, jump: (Int) -> Void
    @State private var a: Activity? = nil
    @State private var scroll = Date()
    private struct Bar: Identifiable { var d: Date, who: String, n: Int; var id: String { who + d.description } }
    private var bars: [Bar] { (a?.months ?? []).flatMap { m -> [Bar] in let p = m.m.split(separator: "-").compactMap { Int($0) }; guard p.count == 2, let d = Calendar.current.date(from: DateComponents(year: p[0], month: p[1])) else { return [] }; return [Bar(d: d, who: "You", n: m.me), Bar(d: d, who: a?.them_ ?? "Them", n: m.them)] } }
    private let mine = Theme.solid, theirs = Color(light: "#0f9488", dark: "#2fb8aa")
    var body: some View {
        List {
            if let a {
                Section { HStack { big(a.me, "You", mine); Divider(); big(a.them, a.them_, theirs) }.padding(.vertical, 6) }
                if !a.facts.isEmpty { Section { ForEach(a.facts, id: \.self) { LabeledContent($0.k, value: $0.v) } } }
                if !a.back.isEmpty { Section("This day before") { ForEach(a.back, id: \.self) { b in Button { jump(b.i) } label: { VStack(alignment: .leading, spacing: 3) { HStack { Text(b.t).font(.headline).foregroundStyle(Theme.text); Spacer(); Text("\(b.d) · \(b.n) message\(b.n == 1 ? "" : "s")").font(.caption).foregroundStyle(Theme.dim) }; if !b.w.isEmpty { Text("\(Text(b.who).fontWeight(.semibold)) \(b.w)").font(.subheadline).foregroundStyle(Theme.dim).lineLimit(2) } } } } } }
                Section("Messages each month") {
                    Chart(bars) { b in BarMark(x: .value("Month", b.d, unit: .month), y: .value("Messages", b.n)).foregroundStyle(by: .value("Who", b.who)) }
                        .chartForegroundStyleScale(domain: ["You", a.them_], range: [mine, theirs]).chartScrollableAxes(bars.count > 24 ? .horizontal : []).chartXVisibleDomain(length: 86400 * 31 * max(6, min(12, a.months.count))).chartScrollPosition(x: $scroll).frame(height: 220).padding(.vertical, 8)
                }
                Section("Time of day") { Chart(Array(a.hours.enumerated()), id: \.offset) { h, n in BarMark(x: .value("Hour", h), y: .value("Messages", n), width: 8).foregroundStyle(mine) }.chartXScale(domain: -0.5...23.5).chartXAxis { AxisMarks(values: [0, 6, 12, 18]) { v in AxisGridLine(); AxisValueLabel { Text(["12 am", "6 am", "12 pm", "6 pm"][(v.as(Int.self) ?? 0) / 6]) } } }.frame(height: 150).padding(.vertical, 8) }
                if a.plats.count > 1 { Section("Where") { ForEach(a.plats, id: \.self) { p in LabeledContent { Text(p.n.formatted()) } label: { HStack { Circle().fill(Color(hex: p.p.c)).frame(width: 9, height: 9); Text(p.p.n) } } } } }
            }
        }.navigationTitle("Activity").navigationBarTitleDisplayMode(.inline)
        .task { a = await Core.shared.ask("activity", .str(file)); scroll = Calendar.current.date(byAdding: .month, value: -11, to: bars.last?.d ?? Date()) ?? Date() }
    }
    private func big(_ n: Int, _ t: String, _ c: Color) -> some View { VStack(spacing: 2) { Text(n.formatted()).font(.title.bold()).monospacedDigit(); HStack(spacing: 5) { Circle().fill(c).frame(width: 8, height: 8); Text(t).lineLimit(1) }.font(.subheadline).foregroundStyle(Theme.dim) }.frame(maxWidth: .infinity) }
}
