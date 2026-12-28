import AppIntents
import Foundation

/// Straight to Ask Claude: from Control Center, the Lock Screen, the Action button, Siri or Shortcuts. (In the widgets too, for the control.)
struct AskClaude: AppIntent {
    static let title: LocalizedStringResource = "Ask Claude"
    static let description = IntentDescription("Opens Ask Claude, about anyone. It runs on your own computer, on your own plan.")
    static let openAppWhenRun = true
    @Parameter(title: "Question") var question: String?
    static var parameterSummary: some ParameterSummary { Summary("Ask Claude \(\.$question)") }
    @MainActor func perform() async throws -> some IntentResult { Self.go(question ?? ""); return .result() }

    /// What was asked for, until the app has opened it (it may only be starting).
    @MainActor static var wanted: String? = nil
    static let asked = Notification.Name("askClaude")
    @MainActor static func go(_ q: String) { wanted = q; NotificationCenter.default.post(name: asked, object: nil) }
}
