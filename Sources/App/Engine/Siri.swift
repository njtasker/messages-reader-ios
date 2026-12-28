import AppIntents
import CoreSpotlight

/// People and groups, for Siri, Shortcuts and the iPhone's own search. Only names: no messages.
struct ChatEntity: AppEntity, IndexedEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Conversation"
    static let defaultQuery = ChatQuery()
    var id: String
    @Property(title: "Name") var name: String
    init(_ p: SharePerson) { id = p.f; name = p.n }
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}
struct ChatQuery: EntityStringQuery {
    private var all: [SharePerson] { Shared.read("people.json", as: [SharePerson].self) ?? [] }
    func entities(for ids: [String]) async throws -> [ChatEntity] { all.filter { ids.contains($0.f) }.map(ChatEntity.init) }
    func entities(matching s: String) async throws -> [ChatEntity] { all.filter { ($0.n + " " + $0.k).localizedCaseInsensitiveContains(s) }.map(ChatEntity.init) }
    func suggestedEntities() async throws -> [ChatEntity] { all.prefix(12).map(ChatEntity.init) }
}
struct OpenChat: OpenIntent {
    static let title: LocalizedStringResource = "Open a conversation"
    @Parameter(title: "Conversation") var target: ChatEntity
    @MainActor func perform() async throws -> some IntentResult { Store.shared.open(target.id); return .result() }
}
struct WhosWaiting: AppIntent {
    static let title: LocalizedStringResource = "Who’s waiting for a reply?"
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let now = Date(), l = (Shared.read("widget.json", as: WidgetData.self)?.online ?? []).filter { $0.k == "theirs" && !$0.snoozed(now) }
        if l.isEmpty { return .result(dialog: "Nobody’s waiting.") }
        return .result(dialog: "\(l.map { "\($0.n): \($0.chip(now))" }.joined(separator: ". "))")
    }
}
/// Something to say to somebody next time. It goes to the computer when the app is next open.
struct KeepLater: AppIntent {
    static let title: LocalizedStringResource = "Keep something for later"
    static let description = IntentDescription("Something to say to somebody next time. It’s never sent: it’s in Things to bring up.")
    @Parameter(title: "Who for", requestValueDialog: "Who for?") var who: ChatEntity
    @Parameter(title: "What", requestValueDialog: "What do you want to say later?") var what: String
    static var parameterSummary: some ParameterSummary { Summary("Keep \(\.$what) for later with \(\.$who)") }
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog { Laters.shared.add(who.id, what); return .result(dialog: "Kept for later with \(who.name).") }
}
struct MessagesShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: WhosWaiting(), phrases: ["Who’s waiting in \(.applicationName)"], shortTitle: "Who’s waiting", systemImageName: "clock.badge.exclamationmark")
        AppShortcut(intent: OpenChat(), phrases: ["Open \(\.$target) in \(.applicationName)"], shortTitle: "Open a conversation", systemImageName: "bubble.left")
        AppShortcut(intent: AskClaude(), phrases: ["Ask Claude in \(.applicationName)"], shortTitle: "Ask Claude", systemImageName: "sparkles")
        AppShortcut(intent: KeepLater(), phrases: ["Keep something for later in \(.applicationName)", "Something for \(\.$who) later in \(.applicationName)"], shortTitle: "Keep for later", systemImageName: "lightbulb")
    }
}
enum Spotlight {
    static func write(_ p: [SharePerson]) async { try? await CSSearchableIndex.default().indexAppEntities(p.map(ChatEntity.init)); MessagesShortcuts.updateAppShortcutParameters() }
    static func clear() { CSSearchableIndex.default().deleteAllSearchableItems() }
}
