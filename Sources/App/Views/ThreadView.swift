import SwiftUI
import Translation
import NaturalLanguage
import PhotosUI

struct ThreadView: View {
    let place: Place
    @State private var m: ThreadModel
    /// How tall the message box is, with the draft above it.
    @State private var below: CGFloat = 60
    /// Screenshots of this conversation in another app.
    @State private var shooting = false
    @State private var shots: [PhotosPickerItem] = []
    @Environment(\.scenePhase) private var scene
    @State private var away = false
    private let store = Store.shared, prefs = Prefs.shared
    private var waiting: [ConvRow] { (store.list.online + store.list.rest).filter { $0.u == 1 && $0.f != place.file } }
    init(place: Place) { self.place = place; _m = State(initialValue: ThreadModel(file: place.file)) }

    var body: some View {
        page
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { Button { m.sheet = .details } label: { who }.buttonStyle(.plain).accessibilityHint("Details and notes") }
            // how many others have something new: straight on to the next of them
            if !waiting.isEmpty { ToolbarItem(placement: .topBarLeading) { Button { Buzz.tap(); store.open(waiting[0].f) } label: { Text(waiting.count > 99 ? "99+" : "\(waiting.count)").font(.subheadline.weight(.bold)).monospacedDigit().foregroundStyle(Theme.accent).frame(minWidth: 20) }.accessibilityLabel("\(waiting.count) more with something new. Open the next").accessibilityIdentifier("next-new") } }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Ask Claude", systemImage: "sparkles") { m.sheet = .claude }
                    Button("Search", systemImage: "magnifyingglass") { m.sheet = .find }
                    Button("Go to a date", systemImage: "calendar") { m.sheet = .date }
                    Button("Photos and videos", systemImage: "photo.on.rectangle") { Task { if let l: [Pic] = await Core.shared.ask("pics", .str(place.file)), !l.isEmpty { m.sheet = .photos } else { store.say("No photos yet") } } }
                    Button("Details and notes", systemImage: "person.text.rectangle") { m.sheet = .details }
                    Button("Remind me…", systemImage: "alarm") { m.sheet = .remind(nil) }
                    if Carrier.can { Button("Screenshots for Claude to add", systemImage: "text.viewfinder") { shooting = true } }
                    Button("Reading mode", systemImage: "book") { m.read(true) }
                    Button("Save as a PDF or page", systemImage: "doc.richtext") { m.sheet = .page }
                    Menu("Share a copy, with notes", systemImage: "square.and.arrow.up") { Button("The last 30 days") { m.shareCopy(30) }; Button("The last 6 months") { m.shareCopy(182) }; Button("Everything") { m.shareCopy(0) } }
                } label: { Image(systemName: "ellipsis") }.accessibilityLabel("More")
            }
        }
        .photosPicker(isPresented: $shooting, selection: $shots, maxSelectionCount: 30, matching: .any(of: [.screenshots, .images]))
        .onChange(of: shots) { _, l in guard !l.isEmpty else { return }; shots = []; Task { await Carrier.shared.add(await Outgoing.files(l), place.file) } }
        .task { Reminders.shared.opened(place.file); await m.start(at: place.at, place.q) }
        .onChange(of: store.tick(place.file)) { Task { await m.refresh(); if scene == .active { m.look() } } }
        .onChange(of: Outbox.shared.mine(place.file)) { Task { await m.draw() } }
        .onChange(of: store.list) { Task { await m.refresh() } }
        .onChange(of: scene) { _, s in if s == .active { store.front(place.file); m.back(away); away = false } else { m.lookAway(); if s == .background { away = true; store.front(nil, on: false) } } }
        .onDisappear { m.stop() }
        .sheet(item: $m.sheet, onDismiss: { m.showing = false; m.sheetGone(); Carrier.shared.pump() }) { s in
            Group { switch s {
            case .details: DetailsView(file: place.file, jump: { m.sheet = nil; m.jump($0) })
            case .photos: GalleryView(file: place.file) { m.sheet = nil; m.jump($0) }.bar("Photos and videos")
            case .draft: DraftView(m: m)
            case .find: FindView(file: place.file) { m.sheet = nil; m.find($0) }
            case .page: PageView(file: place.file, first: m.info?.first ?? "")
            case .date: DateView(file: place.file, first: m.info?.first ?? "") { m.sheet = nil; m.toDate($0) }
            case .info(let i): InfoView(i: i)
            case .comment(let i): CommentView(file: place.file, i: i)
            case .fix(let i): FixView(file: place.file, i: i)
            case .amend(let i, let t): AmendView(name: m.info?.short ?? "", group: m.info?.g == 1, app: i.am?.app ?? "discord", text: t) { t in Task { await m.amend(i, t) } }
            case .emoji(let i): EmojiSheet(file: place.file, i: i) { e in m.sheet = nil; Task { await m.react(i, e) } }
            case .remind(let i): RemindView(file: place.file, name: m.info?.n ?? "", key: i?.key ?? "", words: i?.words ?? "")
            case .when(let x): WhenView(file: place.file, name: m.info?.short ?? "", group: m.info?.g == 1, moving: x) { d, h in if let x { m.moved(x, d, h) } else { m.sheet = nil; Task { await m.send(at: d, hold: h) } } }
            case .whenDraft(let x): WhenView(file: place.file, name: m.info?.short ?? "", group: m.info?.g == 1) { d, h in Task { await m.sendDraft(x, at: d, hold: h) } }
            case .words(let t): WordsView(text: t)
            case .file(let u): ShareSheet(items: [u]).presentationDetents([.medium, .large])
            case .bring: BringView(file: place.file, name: m.info?.short ?? "", write: { t in m.sheet = nil; let was = Outbox.shared[place.file].t; Outbox.shared[place.file].t = was.blank ? t : was + "\n" + t; NotificationCenter.default.post(name: .write, object: place.file) }, jump: { m.sheet = nil; m.jump($0) }) { a in m.sheet = nil; Task { if let i: Info = await Core.shared.ask("info", .str(place.file), .num(Double(a.i))) { m.reply(i) } } }
            case .claude: AskView(file: place.file, name: m.info?.short ?? "", way: m.info?.current, write: { t in m.sheet = nil; let was = Outbox.shared[place.file].t; Outbox.shared[place.file].t = was.blank ? t : was + "\n" + t; NotificationCenter.default.post(name: .write, object: place.file) }, draft: { m.sheet = .draft }, copy: { m.sheet = nil; m.shareCopy(30) })
            case .out(let u): ShareSheet(items: u).presentationDetents([.medium, .large])
            case .apple(let u): AppleWindow(to: m.info?.apple ?? [], files: u) { m.sheet = nil; if $0 { Buzz.good(); store.say("Sent by your iPhone. It shows here once your computer has it.") } }.ignoresSafeArea()
            case .share(let t): ShareSheet(items: [t]).presentationDetents([.medium, .large])
            } }.onAppear { m.showing = true }
        }
        .sheet(item: $m.review) { ReviewView(x: $0) }
        .alert(m.deleting?.am?.app == "discord" ? "Delete it for everyone?" : "Unsend it?", isPresented: Binding { m.deleting != nil } set: { if !$0 { m.deleting = nil } }, presenting: m.deleting) { x in
            Button(x.am?.app == "discord" ? "Delete it" : "Unsend it", role: .destructive) { Task { await m.unsend(x) } }; Button("Cancel", role: .cancel) {}
        } message: { x in Text("\(m.info?.g == 1 ? "Nobody will" : (m.info?.short ?? "They") + " won’t") see it on \(x.am?.name ?? "Discord") any more. \(x.am?.app == "imessage" ? "The chat says that you unsent a message. " : "")It can’t be undone, and it may have been read already. It stays here, marked as \(x.am?.app == "imessage" ? "unsent" : "deleted").") }
        .translationPresentation(isPresented: Binding { m.foreign != nil } set: { if !$0 { m.foreign = nil } }, text: m.foreign ?? "")
        .fullScreenCover(item: $m.viewer) { v in ViewerView(file: m.file, pics: v.pics, at: v.at) { p in m.viewer = nil; m.jump(p.i) } }
        .background { MenuWindow(m: m) }
    }
    private var page: some View {
        GeometryReader { g in
            ThreadList(model: m, rows: m.rows, picked: m.picked, style: RowStyle(look: store.look, size: prefs.size, width: g.size.width, group: m.info?.g == 1, links: Prefs.shared.links, quiet: m.plain), insets: g.safeAreaInsets, flash: m.flash).ignoresSafeArea()
                .overlay { VStack(spacing: 0) { EdgeFade(up: true).frame(height: g.safeAreaInsets.top + 18); Spacer(minLength: 0) }.ignoresSafeArea() }
                .overlay { if m.rows.isEmpty, m.info != nil { ContentUnavailableView("No messages yet", systemImage: "bubble.left.and.bubble.right") } }
        }
        .background(Color(.systemBackground))
        .overlay(alignment: .top) { pills }
        .overlay { handle }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottom.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { below = $0 } }
        .overlay(alignment: .bottomTrailing) { corner }
        .overlay { sizing }
        .toolbarVisibility(m.plain ? .hidden : .automatic, for: .navigationBar).statusBarHidden(m.plain).persistentSystemOverlays(m.plain ? .hidden : .automatic)
        .animation(.snappy(duration: 0.2), value: m.far)
        .overlay { if m.busy && m.rows.isEmpty { ProgressView() } }
    }
    /// In a long conversation: dragged up or down, it goes straight there.
    @ViewBuilder private var handle: some View {
        if let n = m.info?.count, n > 250, !m.plain, m.picked == nil, m.dayOn || m.scrub != nil {
            GeometryReader { g in
                let top: CGFloat = 44, room = max(1, g.size.height - top - below - 130)
                HStack(spacing: 10) {
                    if let s = m.scrub { Text(s.day).font(.subheadline.weight(.semibold)).monospacedDigit().padding(.horizontal, 15).padding(.vertical, 9).glassEffect(.regular, in: .capsule) }
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 14, weight: .semibold)).foregroundStyle(m.scrub == nil ? Theme.dim : Theme.accent).frame(width: 32, height: 50).glassEffect(.regular.interactive(), in: .capsule).padding(.leading, 14).contentShape(.rect)
                        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("page")).onChanged { v in m.scrubbed(min(1, max(0, (v.location.y - top - 25) / room))) }.onEnded { _ in m.scrubbed() })
                        .accessibilityElement().accessibilityLabel("Go through the conversation").accessibilityValue(m.day).accessibilityIdentifier("handle")
                }
                .padding(.trailing, 6).frame(maxWidth: .infinity, alignment: .trailing).offset(y: top + room * (m.scrub?.at ?? m.through))
            }.coordinateSpace(.named("page")).transition(.opacity.combined(with: .move(edge: .trailing)))
        }
    }
    /// The day you're scrolling through, or a way back to where you were.
    @ViewBuilder private var pills: some View {
        if m.dayOn, !m.day.isEmpty { Text(m.day).font(.footnote.weight(.semibold)).padding(.horizontal, 13).padding(.vertical, 6).glassEffect(.regular, in: .capsule).padding(.top, 6).transition(.opacity.combined(with: .move(edge: .top))).allowsHitTesting(false) }
        if let b = m.back { Button { m.goBack() } label: { Label("Back to \(b.day)", systemImage: "arrow.up").font(.footnote.weight(.semibold)).padding(.horizontal, 15).padding(.vertical, 10) }.buttonStyle(.plain).foregroundStyle(Theme.accent).glassEffect(.regular.interactive(), in: .capsule).padding(.top, 6).transition(.opacity.combined(with: .move(edge: .top))).accessibilityIdentifier("back-to") }
    }
    @ViewBuilder private var bottom: some View { if !m.plain { Group { if m.picked != nil { PickBar(m: m) } else if m.finding != nil { FindBar(m: m) } else { Composer(m: m) } }.background { EdgeFade(up: false).padding(.top, -22).ignoresSafeArea() } } }
    @ViewBuilder private var corner: some View {
        if m.plain { Button { m.read(false) } label: { Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.dim).frame(width: 44, height: 44) }.glassEffect(.regular.interactive(), in: .circle).opacity(0.7).padding(.trailing, 14).accessibilityLabel("Leave reading mode").accessibilityIdentifier("leave-reading") }
        if m.far && !m.plain { Button { Buzz.tap(); m.list?.toEnd(true) } label: { Image(systemName: "chevron.down").font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44) }.glassEffect(.regular.interactive(), in: .circle)
            .overlay(alignment: .top) { if m.fresh > 0 { Text(m.fresh > 99 ? "99+" : "\(m.fresh)").font(.caption2.weight(.bold)).monospacedDigit().foregroundStyle(Color(light: "#ffffff", dark: "#111114")).padding(.horizontal, 6).frame(minWidth: 20, minHeight: 20).background(Theme.accent, in: .capsule).offset(y: -9).transition(.scale) } }
            .padding(.trailing, 14).padding(.bottom, below + 10).transition(.scale.combined(with: .opacity)).accessibilityLabel("Latest messages").accessibilityValue(m.fresh > 0 ? "\(m.fresh) new" : "") }
    }
    @ViewBuilder private var sizing: some View { if let n = m.sizeNow { Text("Text size \(n)").font(.headline).padding(.horizontal, 20).padding(.vertical, 12).glassEffect(.regular, in: .capsule).allowsHitTesting(false).transition(.opacity) } }
    private var who: some View {
        HStack(spacing: 8) {
            if let i = m.info {
                RingAvatar(a: i.a, o: i.o, size: 34)
                VStack(alignment: .leading, spacing: 0) { Text(i.n).font(.headline).lineLimit(1); if !i.sub.isEmpty { Text(i.sub).font(.caption2).foregroundStyle(Theme.dim).lineLimit(1).minimumScaleFactor(0.8) } }
            }
        }.padding(.horizontal, 8).padding(.vertical, 3).contentShape(.capsule)
    }
}

/// Messages fade out under the bars, rather than running into the clock and the message box.
struct EdgeFade: View {
    let up: Bool
    var body: some View {
        let c = Color(.systemBackground).opacity(0.93)
        VStack(spacing: 0) { if up { c }; LinearGradient(colors: up ? [c, c.opacity(0)] : [c.opacity(0), c], startPoint: .top, endPoint: .bottom).frame(height: 28); if !up { c } }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Going through what was found: newest first, up for earlier.
struct FindBar: View {
    let m: ThreadModel
    var body: some View {
        if let x = m.finding {
            HStack(spacing: 4) {
                Text(x.name).fontWeight(.semibold).lineLimit(1); Text("\(x.at + 1) of \(x.hits.count)").monospacedDigit().foregroundStyle(Theme.dim).lineLimit(1).layoutPriority(1); Spacer(minLength: 0)
                b("chevron.up", "Earlier") { m.next(1) }; b("chevron.down", "Later") { m.next(-1) }; b("xmark", "Done searching") { m.find(nil) }
            }.font(.subheadline).padding(.leading, 18).padding(.trailing, 6).frame(height: 52).glassEffect(.regular, in: .capsule).padding(.horizontal, 12).padding(.vertical, 4)
        }
    }
    private func b(_ i: String, _ t: String, _ f: @escaping () -> Void) -> some View { Button(action: f) { Image(systemName: i).font(.system(size: 16, weight: .semibold)).frame(width: 42, height: 44).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel(t) }
}
struct PickBar: View {
    let m: ThreadModel
    private var n: Int { m.picked?.count ?? 0 }
    var body: some View {
        HStack { Button("Cancel") { withAnimation(.snappy) { m.picked = nil } }; Spacer(); Text(n == 0 ? "Choose messages" : "\(n) chosen").foregroundStyle(Theme.dim); Spacer(); if n < 2 || Store.shared.sync.several { Button { m.commentPicked() } label: { Image(systemName: "text.bubble") }.accessibilityLabel("Comment").accessibilityIdentifier("comment-picked").disabled(n == 0).padding(.trailing, 14) }; Menu { Button("Share the words", systemImage: "text.alignleft") { m.sharePicked() }; Button("Share a picture", systemImage: "photo") { m.picturePicked() } } label: { Image(systemName: "square.and.arrow.up") }.accessibilityLabel("Share").accessibilityIdentifier("share-picked").disabled(n == 0).padding(.trailing, 14); Button("Copy") { m.copyPicked() }.fontWeight(.semibold).disabled(n == 0) }
            .padding(.horizontal, 20).frame(height: 52).glassEffect(.regular, in: .capsule).padding(.horizontal, 12).padding(.vertical, 4)
    }
}

/* ------------------------------------------------------------ writing */
struct Composer: View {
    @Bindable var m: ThreadModel
    @FocusState private var on: Bool
    @State private var choosing = false
    @State private var filing = false
    @State private var taking = false
    @State private var chosen: [PhotosPickerItem] = []
    @State private var getting = false
    /// Discord's own emoji, and whether they're shown.
    @State private var own: [Emo] = []
    @State private var picking = false
    /// Bold and so on.
    @State private var marking = false
    private let box = Outbox.shared, prefs = Prefs.shared, rec = Recorder.shared
    private var recording: Bool { rec.file == m.file && !m.file.isEmpty }
    private var typed: Typed { box[m.file] }
    private var empty: Bool { typed.t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var pics: [String] { typed.pics ?? [] }
    /// Nothing to send: no words and no pictures.
    private var bare: Bool { empty && pics.isEmpty && !recording }
    private var way: Way? { m.info?.current }

    var body: some View {
        VStack(spacing: 8) {
            ForEach(Timed.shared.of(m.file).suffix(3)) { x in TimedRow(x: x) { m.timed(x, $0) } }
            if let d = m.info?.draft, !box.draftWent(m.file, d.n, d.w ?? ""), !Timed.shared.of(m.file).contains(where: { $0.draft == d.n && $0.st.isEmpty }) { Button { m.sheet = .draft } label: { HStack(spacing: 7) { Image(systemName: "square.and.pencil").foregroundStyle(Theme.accent); Line(runs: d.t, size: 15, lead: Text("Draft").fontWeight(.semibold).foregroundStyle(Theme.accent)).lineLimit(1); Spacer(minLength: 0) }.padding(.horizontal, 15).padding(.vertical, 10).contentShape(.capsule) }.buttonStyle(.plain).glassEffect(.regular.interactive(), in: .capsule).accessibilityIdentifier("draft") }
            if let i = m.info {
                if i.way.isEmpty, !i.apple.isEmpty, AppleWindow.can { Button { m.sheet = .apple([]) } label: { Label("Write in Apple’s message window", systemImage: "message").font(.subheadline.weight(.semibold)).padding(.vertical, 13).frame(maxWidth: .infinity) }.buttonStyle(.plain).foregroundStyle(Theme.accent).glassEffect(.regular.interactive(), in: .capsule).accessibilityIdentifier("apple") } else if i.way.isEmpty { Text(i.no).font(.footnote).foregroundStyle(Theme.dim).multilineTextAlignment(.center).padding(12).frame(maxWidth: .infinity).glassEffect(.regular, in: .rect(cornerRadius: 20)) } else { writer }
            }
        }
        .padding(.horizontal, 10).padding(.top, 6).padding(.bottom, on ? 8 : 2)
        .onReceive(NotificationCenter.default.publisher(for: .write)) { if $0.object as? String == m.file { on = true } }
        .photosPicker(isPresented: $choosing, selection: $chosen, maxSelectionCount: 10, matching: .any(of: [.images, .videos]), preferredItemEncoding: .compatible)
        .fileImporter(isPresented: $filing, allowedContentTypes: [.data], allowsMultipleSelection: true) { r in guard let l = try? r.get(), !l.isEmpty else { return }; let u = Outgoing.picked(l); if u.isEmpty { Store.shared.say("Those couldn’t be read") } else { Task { try? await Task.sleep(for: .milliseconds(500)); give(u) } } }
        .onChange(of: chosen) { _, l in guard !l.isEmpty else { return }; chosen = []; getting = true; Task { let u = await Outgoing.files(l); try? await Task.sleep(for: .milliseconds(600)); getting = false; if u.isEmpty { Store.shared.say("Those couldn’t be read") } else { give(u) } } }
        .onChange(of: m.info != nil && box.given[m.file] != nil, initial: true) { _, y in if y, let u = box.given.removeValue(forKey: m.file) { Task { try? await Task.sleep(for: .milliseconds(500)); give(u) } } }
        .task(id: way?.id) { if way?.id == "discord" { own = await Core.shared.ask("custom") ?? [] } }
        .fullScreenCover(isPresented: $taking) { CameraView { i in taking = false; if let i, let u = Outgoing.photo(i) { Task { try? await Task.sleep(for: .milliseconds(500)); give([u]) } } }.ignoresSafeArea() }
        .overlay(alignment: .top) { if getting { Label { Text("Getting them ready…") } icon: { ProgressView() }.font(.footnote.weight(.semibold)).padding(.horizontal, 16).padding(.vertical, 10).glassEffect(.regular, in: .capsule).offset(y: -44) } }
    }
    /// By Discord, Instagram and (with its add-on in OpenBubbles) iMessage the computer sends them, with what's written. It can't by the others, or files, videos and moving pictures by Instagram, so the iPhone does: in Apple's own message window for iMessage, otherwise by sharing them to the app. Either way you press Send.
    private func give(_ u: [URL]) {
        let files = !u.allSatisfy(Pics.still); Testing.note("given \(u.count), files \(files), by \(way?.id ?? "nothing"), can \(Store.shared.files(by: way?.id)), \(pics.count) there")
        if files ? Store.shared.files(by: way?.id) : Store.shared.pictures(by: way?.id) && (way?.id != "instagram" || !u.contains(where: { $0.pathExtension.lowercased() == "gif" })) {
            Task {
                // Said only when it takes a while, and put in without an animation: with either, what arrived while nothing else moved was sometimes not drawn until the next touch
                let slow = Task { try? await Task.sleep(for: .milliseconds(400)); if !Task.isCancelled { getting = true } }
                let l = await Pics.ready(u), room = max(0, Pics.most - pics.count); slow.cancel(); if getting { getting = false }
                Testing.note("ready \(l.count)")
                box[m.file].pics = pics + l.prefix(room)
                Pics.drop(Array(l.dropFirst(room)))
                if l.count > room { Store.shared.say("\(Pics.most) in a message at most") } else if l.count < u.count { Store.shared.say((u.count == 1 ? files ? "That" : "That picture" : "Some of those") + " couldn’t be read" + (files ? ", or too big (over 100 MB)" : "")) }
                if !l.isEmpty { on = true }
            }
            return
        }
        let apple = ["imessage", "sms", ""].contains(m.info?.way ?? "") && !(m.info?.apple ?? []).isEmpty
        m.sheet = apple && AppleWindow.can ? .apple(u) : .out(u)
        if m.sheet?.id == "out", let i = m.info { Store.shared.say("Choose \(way?.l ?? "the app"), then \(i.short)") }
    }
    /// What's being typed after a ":", for finding one of Discord's own emoji by its name.
    private var half: String? { guard let r = typed.t.range(of: "(?:^|\\s):(\\w{2,32})$", options: .regularExpression) else { return nil }; return typed.t[r].trimmingCharacters(in: .whitespaces).dropFirst().lowercased() }
    private var offered: [Emo] { if let h = half { return Array(own.filter { $0.e.lowercased().contains(h) }.prefix(12)) }; return picking ? own : [] }
    @ViewBuilder private var emojiRow: some View {
        let l = offered
        if !l.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 2) { ForEach(l) { e in Button { Buzz.tick(); put(e) } label: { EmojiView(e: e.e, img: e.img, size: 32).frame(width: 46, height: 46).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel(e.e).accessibilityIdentifier("own-" + e.e) } }.padding(.horizontal, 10)
            }.frame(height: 50).padding(.top, 4)
        }
    }
    private func put(_ e: Emo) {
        var t = typed.t; if let h = half { t.removeLast(h.count + 1) } else if let c = t.last, !c.isWhitespace { t += " " }
        box[m.file].t = t + e.e + " "
    }
    private var writer: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(alignment: .bottom, spacing: 8) {
                Menu {
                    Picker("Send by", selection: Binding { m.info?.way ?? "" } set: { w in box[m.file].way = w; Task { await m.refresh() } }) { ForEach((m.info?.ways ?? []).filter { $0.ok == 1 }) { w in Text(w.cost == 1 ? w.l + " (may cost you)" : w.l).tag(w.id) } }
                    Divider()
                    Button(empty ? "Ask Claude" : "Ask Claude about this", systemImage: "sparkles") { if !empty { Asker.shared.typed[m.file] = "What do you think of this?\n\n" + typed.t }; m.sheet = .claude }
                    Button("Things to bring up", systemImage: "lightbulb") { m.sheet = .bring }
                    Button("Send photos or videos", systemImage: "photo.on.rectangle.angled") { choosing = true }
                    Button("Send files", systemImage: "doc") { if Testing.still { Task { let u = await Testing.files(); try? await Task.sleep(for: .milliseconds(1200)); give(u) } } else { filing = true } }
                    if UIImagePickerController.isSourceTypeAvailable(.camera) { Button("Take a photo to send", systemImage: "camera") { taking = true } }
                    if UIPasteboard.general.hasImages { Button("Paste the picture", systemImage: "doc.on.clipboard") { if let i = UIPasteboard.general.image, let u = Outgoing.png(i) { give([u]) } else { Store.shared.say("There’s no picture to paste") } } }
                    Divider()
                    if Timed.shared.can { Button("Send later…", systemImage: "clock") { m.sheet = .when(nil) }.disabled(bare || !Timed.shared.canTake(pics)) }
                    Button("Save as a draft", systemImage: "tray.and.arrow.down") { Task { await m.keepDraft() } }.disabled(bare || !pics.isEmpty && !Net.shared.can.contains("draftpics"))
                    if m.info?.draft != nil { Button("See the draft", systemImage: "square.and.pencil") { m.sheet = .draft } }
                } label: { Image(systemName: "plus").font(.system(size: 19, weight: .medium)).foregroundStyle(Theme.text).frame(width: 44, height: 44) }.glassEffect(.regular.interactive(), in: .circle).accessibilityLabel("More ways to send").accessibilityIdentifier("ways")
                VStack(spacing: 0) {
                    if let r = typed.re {
                        HStack(spacing: 8) {
                            Image(systemName: "arrowshape.turn.up.left.fill").font(.footnote).foregroundStyle(Theme.accent)
                            VStack(alignment: .leading, spacing: 1) { Text("\(Text(r.who).fontWeight(.semibold).foregroundStyle(Theme.text)) \(r.words)").lineLimit(1); if r.way != m.info?.way { Text("Quoted, as it was sent another way").font(.caption2) } }.font(.subheadline).foregroundStyle(Theme.dim)
                            Spacer(minLength: 0)
                            Button { withAnimation(.snappy(duration: 0.2)) { box[m.file].re = nil } } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.dim) }.buttonStyle(.plain).accessibilityLabel("Not a reply")
                        }.padding(.leading, 15).padding(.trailing, 12).padding(.top, 10).padding(.bottom, 2)
                    }
                    if !pics.isEmpty { PicRow(l: pics) { n in withAnimation(.snappy(duration: 0.2)) { let l = pics.filter { $0 != n }; box[m.file].pics = l.isEmpty ? nil : l }; Pics.drop([n]) } }
                    if way?.id == "discord" { emojiRow }
                    HStack(alignment: .bottom, spacing: 4) {
                        if recording { RecordBar() } else {
                        TextField(way?.l ?? "Message", text: Binding { typed.t } set: { box[m.file].t = $0 }, axis: .vertical).lineLimit(1...8).font(.system(size: max(16, prefs.size))).focused($on).padding(.leading, 16).padding(.vertical, 11).accessibilityIdentifier("box")
                        if on, let w = way?.id, !Mark.of(w).isEmpty { Button { Buzz.tick(); withAnimation(.snappy(duration: 0.2)) { marking.toggle() } } label: { Image(systemName: "textformat").font(.system(size: 17)).foregroundStyle(marking ? Theme.accent : Theme.dim).frame(width: 34, height: 44).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel("Bold, italic and more").accessibilityIdentifier("marks") }
                        if way?.id == "discord", !own.isEmpty { Button { Buzz.tick(); withAnimation(.snappy(duration: 0.2)) { picking.toggle() } } label: { Image(systemName: picking ? "face.smiling.inverse" : "face.smiling").font(.system(size: 20)).foregroundStyle(picking ? Theme.accent : Theme.dim).frame(width: 34, height: 44).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel("Discord emoji").accessibilityIdentifier("own-emoji") }
                        if bare, Store.shared.files(by: way?.id) { Button { Task { await rec.start(m.file) } } label: { Image(systemName: "mic").font(.system(size: 18)).foregroundStyle(Theme.dim).frame(width: 34, height: 44).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel("Record a voice message").accessibilityIdentifier("mic") }
                        }
                        SendButton(key: "\(way?.id ?? "") \(way?.p.c ?? "") \(bare) \(Timed.shared.can && Timed.shared.canTake(pics) && !recording)", later: Timed.shared.can && Timed.shared.canTake(pics) && !bare && !recording ? { m.sheet = .when(nil) } : nil) { Task { if recording { guard await rec.done() else { return } }; await m.send(); if empty { marking = false } } } label: { Image(systemName: "arrow.up").font(.system(size: 16, weight: .bold)).foregroundStyle(bare ? Theme.dim : Color(hex: way?.p.t ?? "#ffffff")).frame(width: 34, height: 34).background(bare ? AnyShapeStyle(Theme.dim.opacity(0.18)) : AnyShapeStyle(LinearGradient(colors: [Color(hex: way?.p.c2 ?? "#4f46e5"), Color(hex: way?.p.c ?? "#4f46e5")], startPoint: .top, endPoint: .bottom)), in: .circle) }.equatable()
                            .buttonStyle(.plain).disabled(bare).padding(5).accessibilityLabel("Send by \(way?.l ?? "")").accessibilityIdentifier("send").animation(.snappy(duration: 0.18), value: bare)
                    }
                    if on, marking, let w = way?.id, !Mark.of(w).isEmpty { MarkRow(way: w) { if let t = $0.put(), box[m.file].t != t { box[m.file].t = t } } }
                }.glassEffect(.regular.interactive(), in: .rect(cornerRadius: 22, style: .continuous))
            }
        }
    }
}

/// A tap sends; held, it asks when to send it instead. (It was a menu with that one choice. On iOS 27 a menu inside the message box can be seen but not tapped once the box is tall, as with files in it.)
/// key: what it looks like, and whether it can be held. Only that makes it anew, so nothing else that changes can take it away from under your finger.
struct SendButton<L: View>: View, Equatable {
    let key: String
    let later: (() -> Void)?, act: () -> Void
    nonisolated static func == (a: Self, b: Self) -> Bool { a.key == b.key }
    @ViewBuilder let label: () -> L
    @State private var down = false
    var body: some View {
        if let later {
            label().opacity(down ? 0.55 : 1).overlay { TapOrHold(tap: act, hold: { Buzz.thud(); later() }, down: { down = $0 }) }
                .accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton).accessibilityAction { act() }.accessibilityAction(named: "Send later") { later() }
        } else { Button(action: act, label: label) }
    }
}
/// A tap or a hold, told apart by how long the finger was really there: the touches' own times. SwiftUI's two gestures go by when they're dealt with, so a hold while the phone was
/// busy could count as a tap, and send what was to wait.
struct TapOrHold: UIViewRepresentable {
    let tap: () -> Void, hold: () -> Void, down: (Bool) -> Void
    func makeUIView(context: Context) -> Touch { let t = Touch(); t.isAccessibilityElement = false; put(t); return t }
    func updateUIView(_ t: Touch, context: Context) { put(t) }
    private func put(_ t: Touch) { t.tap = tap; t.hold = hold; t.down = down }
    final class Touch: UIControl {
        static let long = 0.4
        var tap = {}, hold = {}, down: (Bool) -> Void = { _ in }
        private var since: TimeInterval?, wait: Task<Void, Never>?
        private func over() { wait?.cancel(); wait = nil; if since != nil { since = nil; down(false) } }
        override func beginTracking(_ t: UITouch, with e: UIEvent?) -> Bool {
            since = t.timestamp; down(true)
            wait = Task { [weak self] in try? await Task.sleep(for: .seconds(Self.long)); guard !Task.isCancelled, let self, self.since != nil else { return }; self.over(); self.hold() }
            return true
        }
        override func continueTracking(_ t: UITouch, with e: UIEvent?) -> Bool { if bounds.insetBy(dx: -30, dy: -30).contains(t.location(in: self)) { return true }; over(); return false }
        override func endTracking(_ t: UITouch?, with e: UIEvent?) {
            guard let s = since, let t else { over(); return }      // (nil: it has been a hold already, or the finger slid away)
            let long = t.timestamp - s >= Self.long; over(); if long { hold() } else { tap() }
        }
        override func cancelTracking(with e: UIEvent?) { over() }
    }
}

/* ------------------------------------------------------------ holding a message */
/// In a window of its own, so it's over the navigation bar and the keyboard too.
struct MenuWindow: UIViewRepresentable {
    let m: ThreadModel
    func makeUIView(context: Context) -> UIView { UIView() }
    func updateUIView(_ v: UIView, context: Context) {
        let c = context.coordinator
        if let h = m.held, c.window == nil, let s = v.window?.windowScene {
            let w = UIWindow(windowScene: s); w.windowLevel = .alert - 1; w.backgroundColor = .clear; w.overrideUserInterfaceStyle = v.window?.overrideUserInterfaceStyle ?? .unspecified; if Prefs.shared.grey { w.traitOverrides.userInterfaceLevel = .elevated }; w.tintColor = v.tintColor
            let style = RowStyle(look: Store.shared.look, size: Prefs.shared.size, width: h.frame.width, group: m.info?.g == 1, links: Prefs.shared.links)
            let host = UIHostingController(rootView: MessageMenu(m: m, held: h, style: style)); host.view.backgroundColor = .clear; w.rootViewController = host; w.isHidden = false; c.window = w
        } else if m.held == nil, let w = c.window { c.window = nil; UIView.animate(withDuration: 0.16, animations: { w.alpha = 0 }) { _ in w.isHidden = true } }
    }
    static func dismantleUIView(_ v: UIView, coordinator: Coordinator) { coordinator.window?.isHidden = true; coordinator.window = nil }
    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var window: UIWindow? }
}

struct MessageMenu: View {
    let m: ThreadModel, held: ThreadModel.Held, style: RowStyle
    @State private var up = false
    @State private var straight = false
    private var x: Info { held.info ?? Info() }
    private func close(_ then: @escaping () -> Void = {}) { withAnimation(.easeOut(duration: 0.14)) { up = false }; m.held = nil; Task { try? await Task.sleep(for: .milliseconds(180)); then() } }
    var body: some View {
        GeometryReader { g in
            let safe = g.safeAreaInsets, bar: CGFloat = x.react.isEmpty ? 0 : x.hasDraft == 1 ? 86 : 60, each = max(36, min(46, (g.size.height - bar - 108) / CGFloat(max(1, items.count)))) /* (closer together on a small iPhone, so all of them fit) */, menu = CGFloat(items.count) * each + 10, room = g.size.height - bar - menu - 28
            let tall = held.frame.height, k = min(1, max(0.35, room / max(1, tall))), h = tall * k
            let top = min(max(held.frame.minY - safe.top, bar + 10), max(bar + 10, g.size.height - menu - h - 14))
            ZStack(alignment: .topLeading) {
                Rectangle().fill(.ultraThinMaterial).overlay(Color.black.opacity(0.12)).ignoresSafeArea().opacity(up ? 1 : 0).contentShape(.rect).onTapGesture { close() }.accessibilityLabel("Close").accessibilityAddTraits(.isButton)
                RowView(row: held.row, style: style, act: RowActions()).frame(width: held.frame.width).allowsHitTesting(false).scaleEffect(up ? k : 1, anchor: right ? .topTrailing : .topLeading).offset(x: held.frame.minX, y: up ? top : held.frame.minY - safe.top)
                if !x.react.isEmpty { VStack(alignment: right ? .trailing : .leading, spacing: 4) { reactions; if x.hasDraft == 1 { Button(straight ? "Reacts straight away. Add to the draft instead" : "Goes in your draft. React now instead") { Buzz.tick(); straight.toggle() }.font(.caption.weight(.semibold)).padding(.horizontal, 12).frame(height: 24) } }.frame(width: g.size.width - 24, alignment: right ? .trailing : .leading).offset(x: 12, y: top - bar).scaleEffect(up ? 1 : 0.6, anchor: right ? .bottomTrailing : .bottomLeading).opacity(up ? 1 : 0) }
                actions(each).frame(width: g.size.width - 28, alignment: right ? .trailing : .leading).offset(x: 14, y: top + h + 8).scaleEffect(up ? 1 : 0.7, anchor: right ? .topTrailing : .topLeading).opacity(up ? 1 : 0)
            }
        }
        .tint(Theme.accent)
        .onAppear { withAnimation(.spring(duration: 0.34, bounce: 0.24)) { up = true } }
        .accessibilityAction(.escape) { close() }
    }
    private var right: Bool { held.row.mine && !style.transcript && !style.aligned }
    private var reactions: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(x.quick) { e in
                    let on = x.mine.contains(e.id), inDraft = x.held.contains(e.id)
                    Button { close { Task { await m.react(x, e, straight: straight) } } } label: { EmojiView(e: e.e, img: e.img, size: 27).frame(width: 44, height: 44).background(on ? Theme.accent.opacity(0.28) : .clear, in: .circle).overlay { if inDraft { Circle().strokeBorder(Theme.accent, style: StrokeStyle(lineWidth: 2, dash: [4, 3])) } } }.buttonStyle(.plain).accessibilityLabel("React \(e.e)").accessibilityAddTraits(on ? .isSelected : [])
                }
                Button { close { m.sheet = .emoji(x) } } label: { Image(systemName: "face.smiling").font(.system(size: 21)).foregroundStyle(Theme.dim).frame(width: 44, height: 44) }.buttonStyle(.plain).accessibilityLabel("Another emoji")
            }.padding(.horizontal, 6).padding(.vertical, 4)
        }.scrollBounceBehavior(.basedOnSize).fixedSize(horizontal: x.quick.count < 8, vertical: true).glassEffect(.regular, in: .capsule)
    }
    private struct Item: Identifiable { var t: String, icon: String, act: () -> Void; var id: String { t } }
    private var items: [Item] {
        var l: [Item] = []
        if x.reply == 1 { l.append(Item(t: "Reply", icon: "arrowshape.turn.up.left") { m.reply(x) }) }
        if !x.text.isEmpty { l.append(Item(t: "Copy", icon: "doc.on.doc") { UIPasteboard.general.string = x.text; Store.shared.say("Copied") }); l.append(Item(t: "Select words", icon: "selection.pin.in.out") { m.sheet = .words(x.text) }) }
        if let u = x.links.first { l.append(Item(t: "Copy link", icon: "link") { UIPasteboard.general.string = u; Store.shared.say("Copied") }) }
        if Foreign.is(x.text) { l.append(Item(t: "Translate", icon: "translate") { m.foreign = x.text }) }
        if x.comment == 1 { l.append(Item(t: "Comment", icon: "text.bubble") { m.sheet = .comment(x) }) }
        if x.star >= 0, held.row.k == "m", Store.shared.sync.stars { l.append(Item(t: x.star == 1 ? "Take off the star" : "Star", icon: x.star == 1 ? "star.slash" : "star") { Task { await m.star(x) } }) }
        if !x.fix.isEmpty, Store.shared.sync.fixes { l.append(Item(t: x.fix.count == 1 ? x.fix[0].act : "Correct what’s written", icon: "pencil.line") { m.sheet = .fix(x) }) }
        if let a = x.am, a.ok {
            if a.edit == 1, !x.typed.blank { l.append(Item(t: "Change it", icon: "pencil") { m.sheet = .amend(x, x.typed) }) }
            if a.gone == 1 { l.append(Item(t: a.app == "discord" ? "Delete for everyone" : "Unsend", icon: a.app == "discord" ? "trash" : "arrow.uturn.backward") { m.deleting = x }) }
        }
        if held.row.k == "m", !x.words.isEmpty { l.append(Item(t: "Ask Claude", icon: "sparkles") { Asker.shared.about[m.file] = [x.who, x.when].filter { !$0.isEmpty }.joined(separator: ", ") + ": " + (x.text.blank ? x.words : x.text); m.sheet = .claude }) }
        if x.me == 0, held.row.k == "m" { l.append(Item(t: "Remind me", icon: "alarm") { m.sheet = .remind(x) }) }
        if x.me == 0, let i = held.row.i, held.row.k == "m", Net.shared.can.contains("reads") { l.append(Item(t: "Mark as unread", icon: "message.badge") { m.unread(from: i) }) }
        if let i = held.row.i, held.row.k == "m" { l.append(Item(t: "Select more", icon: "checkmark.circle") { withAnimation(.snappy) { m.picked = [i] } }) }
        l.append(Item(t: "Info", icon: "info.circle") { m.sheet = .info(x) })
        return l
    }
    private func actions(_ each: CGFloat) -> some View {
        VStack(spacing: 0) { ForEach(items) { i in Button { close(i.act) } label: { HStack(spacing: 13) { Image(systemName: i.icon).frame(width: 24); Text(i.t); Spacer(minLength: 0) }.font(.body).foregroundStyle(Theme.text).padding(.horizontal, 16).frame(height: each).contentShape(.rect) }.buttonStyle(.plain) } }
            .padding(.vertical, 5).frame(width: 220).glassEffect(.regular, in: .rect(cornerRadius: 26, style: .continuous))
    }
}

/// Whether something's written in a language this iPhone isn't used in. Short things are too hard to tell.
enum Foreign {
    static func `is`(_ t: String) -> Bool {
        guard t.count > 14 else { return false }
        let r = NLLanguageRecognizer(); r.processString(t)
        guard let l = r.dominantLanguage, let p = r.languageHypotheses(withMaximum: 1)[l], p > 0.75 else { return false }
        return !Locale.preferredLanguages.contains { $0.hasPrefix(l.rawValue.prefix(2)) }
    }
}
