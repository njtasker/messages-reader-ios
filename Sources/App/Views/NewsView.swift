import SwiftUI

/// What's worth knowing about the app, and what each version brought. Shown once as a card in the list, and always there in Settings.
enum News {
    struct One: Identifiable { let icon: String, t: String; var d = ""; var id: String { t } }
    /// (What's opened goes with it: a sheet opened by a switch can be drawn with what was there before.)
    struct Open: Identifiable { let id = UUID(); var l: [(v: String, l: [One])] = [] }
    static let tips = [
        One(icon: "arrowshape.turn.up.left", t: "Swipe a message right to reply"),
        One(icon: "clock", t: "Swipe left to see when each was sent"),
        One(icon: "hand.tap", t: "Hold a message", d: "React, comment, copy, be reminded about it, or pick several to share."),
        One(icon: "eye", t: "Hold a conversation", d: "See its latest messages without marking them as read."),
        One(icon: "person.crop.circle", t: "Tap the name at the top", d: "Details, notes, photos and how you talk with each other."),
        One(icon: "sparkles", t: "Ask Claude", d: "In a conversation’s menu, beside the message box, or by holding a message."),
        One(icon: "plus", t: "The + beside the message box", d: "Things to bring up, photos to send, and drafts."),
        One(icon: "magnifyingglass", t: "Tap the search box", d: "Every photo, this day in earlier years, your comments and more."),
        One(icon: "textformat.size", t: "Pinch a conversation", d: "The text gets bigger or smaller."),
    ]
    static let all: [(v: String, l: [One])] = [
        ("1.16", [One(icon: "text.bubble", t: "Comment on several messages", d: "Hold a message, choose Select more, tap the others, then the speech bubble. It’s one comment about all of them.")]),
        ("1.15", [One(icon: "text.bubble", t: "What a comment is about", d: "On your computer a comment can now be about some words, or several messages. They’re shown above it here too, and each version of a draft has its own comments.")]),
        ("1.14", [One(icon: "star", t: "Star a message", d: "Hold it and choose Star to find it again: tap the search box, then Starred. It’s the same on your computers, and only you see it.")]),
        ("1.13", [One(icon: "mic", t: "Record a voice message", d: "The microphone in an empty message box, by Discord and iMessage. Listen before you send it."),
                  One(icon: "circle.dashed", t: "Cleaner outlines", d: "Round people with a response time. In their details the outline arrives in the way you’ve chosen on your computer: in pieces, dots, two halves and more."),
                  One(icon: "photo", t: "Pictures in drafts", d: "Add them here or on your computer. They’re kept with every version, and sent with their words."),
                  One(icon: "doc", t: "Files and videos", d: "The + beside the message box sends any file, and videos too, by Discord and iMessage. Your computer sends them; where a video was taken is left out."),
                  One(icon: "chart.bar.xaxis", t: "Compare everyone", d: "Tap the search box, then Activity with everyone: who’s gone quieter, how soon you each usually reply, and who waits longest for you.")]),
        ("1.12", [One(icon: "clock", t: "Photos in messages for later", d: "Choose photos, then hold the send button. They can also go by iMessage from the message box, sent by your computer."),
                  One(icon: "stethoscope", t: "When a computer needs you", d: "If one loses its sign-in to Discord or Instagram, or OpenBubbles stops, you’re told once. Settings → Is everything working? says what to do."),
                  One(icon: "heart", t: "Mark anyone as close", d: "Close people are at the top of the list, and anyone can have the response time outline, without being online only. In their details: tap the name at the top, then About."),
                  One(icon: "square.on.circle", t: "Squares, or circles", d: "Profile pictures have the shapes you choose on the computer, in Settings → Profile pictures there.")]),
        ("1.11", [One(icon: "magnifyingglass", t: "Find by app", d: "In a conversation that’s on more than one app, its search can show only what was said by Discord, iMessage and so on. So can the search of everything."),
                 One(icon: "trash", t: "Deleted messages are easier to read", d: "Still paler than the rest, but not so faint.")]),
        ("1.10", [One(icon: "arrow.uturn.backward", t: "Change or unsend an iMessage", d: "Hold a message you’ve just sent. Apple allows changes for 15 minutes and unsending for 2. Your Instagram messages can be unsent any time. What they said is kept here."),
                 One(icon: "photo.on.rectangle.angled", t: "Photos by Instagram", d: "Choose them with the + beside the message box, or share them from Photos. Your computer sends them, as it does by Discord."),
                 One(icon: "person.3", t: "Write to iMessage groups", d: "In the message box, like anyone else. Your computer sends it, once OpenBubbles has been restarted there.")]),
        ("1.9", [One(icon: "bell.slash", t: "Mute a conversation", d: "Swipe it left, or hold it: no notifications, and it’s faded in the list. It’s the same on your computers and Instagram. Group chats with more than three people start off muted, and still tell you about replies to you and mentions.")]),
        ("1.8", [One(icon: "message.badge", t: "Read and unread, everywhere", d: "What you read here is read on your computers, and the other way round. Swipe a conversation right, or hold a message, to mark it as unread. No read receipts."),
                 One(icon: "person.text.rectangle", t: "You", d: "In Settings: what you’ve written about yourself, to read and change. Claude uses it for drafts that sound like you."),
                 One(icon: "sparkles", t: "Claude remembers things about you", d: "Tell it something about yourself, and it can offer to keep it there.")]),
        ("1.7", [One(icon: "pencil", t: "Change what you’ve sent", d: "On Discord: hold your message to change it, or delete it for everyone. What it said is kept here."),
                 One(icon: "lightbulb", t: "Ideas in your drafts", d: "Tap an idea beside a draft to put it in, or move part of the draft to the ideas. Comment on one message, or discard the draft."),
                 One(icon: "sparkles", t: "Ask Claude from anywhere", d: "Add it to Control Center, the Lock Screen or the Action button, or ask Siri."),
                 One(icon: "stethoscope", t: "Is everything working?", d: "In Settings: tries every part, and says what to do about what isn’t.")]),
        ("1.6", [One(icon: "clock", t: "Send later", d: "Hold the send button, or tap the clock by a draft. Your computer sends it then, even if your phone is off, and not if they write first."),
                One(icon: "bubble.left", t: "When they usually write", d: "One of the times to choose from, worked out from their own messages."),
                One(icon: "sparkles", t: "Ask Claude to check it", d: "In the last look before sending to someone online only. What you wrote stays in the box.")]),
        ("1.5", [One(icon: "photo.on.rectangle.angled", t: "Photos by Discord", d: "Choose them with the + beside the message box, or share them from Photos. Your computer sends them with what you’ve written, and where they were taken is left out."),
                One(icon: "dial.medium", t: "Which Claude answers", d: "Choose the model and how hard it thinks, under the box where you ask. It only ever uses your Claude plan, never anything paid extra.")]),
        ("1.4", [One(icon: "sparkles", t: "Ask Claude", d: "About anyone, or for help with a reply. It runs on your computer with your notes and what’s been said, and drafts are one tap from the message box."),
                 One(icon: "square.and.arrow.up", t: "Share something for later", d: "From Safari and other apps: choose For later, and it’s with the things to bring up. Siri can do it too."),
                 One(icon: "bell", t: "Reminders everywhere", d: "One set here is on your computers too, and the other way round. Writing to them, from anywhere, takes it away."),
                 One(icon: "doc.richtext", t: "Save as a PDF or page", d: "Any days of a conversation, with its pictures, to keep or print. Your own notes and comments are never in it."),
                 One(icon: "laptopcomputer.and.iphone", t: "One look everywhere", d: "How conversations look here can now go to your computers too: in Settings, under How conversations look.")]),
        ("1.3", [One(icon: "moon.stars", t: "Night for them?", d: "Before you send, you can choose to be reminded in their morning instead. What you wrote stays in the box.")]),
        ("1.2", [One(icon: "globe", t: "Their time beside their name", d: "For someone in another time zone. Choose where they are in their details, under About."),
                 One(icon: "textformat", t: "Bold, italic and spoilers", d: "The Aa in the message box, on Discord and Instagram."),
                 One(icon: "lightbulb", t: "For later", d: "Keep something to say next time, in Things to bring up."),
                 One(icon: "photo", t: "Screenshots for Claude", d: "Share screenshots of other apps to My Messages, and ask Claude to add them."),
                 One(icon: "pencil.line", t: "Correct what’s written", d: "Transcripts, picture descriptions and call summaries.")]),
    ]
    static let now: String = { let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""; return v.split(separator: ".").prefix(2).joined(separator: ".") }()
    /// What came since this was last read. (Nothing on a new phone: there it's the tips.)
    @MainActor static var fresh: [(v: String, l: [One])] { let was = Prefs.shared.news; return was.isEmpty ? [] : all.filter { $0.v.compare(was, options: .numeric) == .orderedDescending } }
    @MainActor static var due: Bool { let was = Prefs.shared.news; return was.isEmpty || (was != now && !fresh.isEmpty) }
}

struct NewsCard: View {
    let open: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "sparkles").font(.title3).foregroundStyle(Theme.accent).frame(width: 30)
            VStack(alignment: .leading, spacing: 2) { Text(News.fresh.isEmpty ? "A few things worth knowing" : "New in \(News.now)").font(.subheadline.weight(.semibold)); Text(News.fresh.isEmpty ? "Swipes, holding, and where things are." : News.fresh.flatMap(\.l).map(\.t).joined(separator: " · ")).font(.footnote).foregroundStyle(Theme.dim).lineLimit(2) }.frame(maxWidth: .infinity, alignment: .leading)
            Button { withAnimation(.snappy) { Prefs.shared.news = News.now } } label: { Image(systemName: "xmark").font(.footnote.weight(.bold)).foregroundStyle(Theme.dim).frame(width: 34, height: 34).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel("Don’t show this again").accessibilityIdentifier("news-close")
        }.padding(.vertical, 12).padding(.leading, 14).padding(.trailing, 8).background(Theme.card, in: .rect(cornerRadius: 18)).contentShape(.rect).onTapGesture(perform: open).accessibilityElement(children: .contain).accessibilityIdentifier("news")
    }
}

/// Only what's new, right after an update; otherwise everything.
struct NewsView: View {
    var only: [(v: String, l: [News.One])] = []
    var body: some View {
        List {
            if only.isEmpty { Section("Good to know") { rows(News.tips) } }
            ForEach(only.isEmpty ? News.all : only, id: \.v) { x in Section("New in \(x.v)") { rows(x.l) } }
        }.navigationTitle(only.isEmpty ? "What it can do" : "What’s new").navigationBarTitleDisplayMode(.inline)
    }
    private func rows(_ l: [News.One]) -> some View {
        ForEach(l) { x in Label { VStack(alignment: .leading, spacing: 2) { Text(x.t); if !x.d.isEmpty { Text(x.d).font(.footnote).foregroundStyle(Theme.dim) } } } icon: { Image(systemName: x.icon).foregroundStyle(Theme.accent) } }
    }
}
