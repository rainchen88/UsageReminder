import AppIntents
import Cocoa

struct TakeBreakIntent: AppIntent {
    static var title: LocalizedStringResource = "Start a standing break"
    static var openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult {
        try invokeReminder("rest")
        return .result()
    }
}
struct LogCupIntent: AppIntent {
    static var title: LocalizedStringResource = "Log a cup of water"
    static var openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult {
        try invokeReminder("cup")
        return .result()
    }
}
struct StartFocusIntent: AppIntent {
    static var title: LocalizedStringResource = "Start focus"
    static var openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult {
        try invokeReminder("focus")
        return .result()
    }
}
@MainActor private func invokeReminder(_ command: String) throws {
    guard let app = NSApp.delegate as? AppDelegate else { throw CocoaError(.featureUnsupported) }
    app.runShortcut(command)
}
