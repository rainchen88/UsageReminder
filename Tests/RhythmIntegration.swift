import Cocoa

// Run on a logged-in Mac. All configuration and statistics live in a temporary directory.
@main
struct RhythmIntegration {
    @MainActor static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let delegate = AppDelegate()
        delegate.baseDir = root
        delegate.config.islandEnabled = false
        delegate.config.eyeReminderEnabled = true
        delegate.config.breakPraiseEnabled = false
        delegate.config.fullscreenPause = false
        delegate.config.weeklyReportEnabled = false
        delegate.saveConfig()
        delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        let model = delegate.controlCenter.model
        delegate.controlCenter.show(actions: delegate.wireControlCenter, tab: .rhythm)
        model.rhythm.style = .ring
        precondition(delegate.island.model.style == .ring)
        delegate.sessionStart = Date().addingTimeInterval(-3601)
        delegate.checkReminders(now: Date())
        let island = delegate.island.model
        precondition(island.later != nil && island.startRest != nil && island.marked != nil)
        island.later?()
        precondition((delegate.stats.deferred?["stand"] ?? .distantPast) > Date())
        delegate.config.waterReminderMinutes = 0
        delegate.checkReminders(now: Date())
        precondition(island.eyeAction != nil && island.later != nil)
        island.later?()
        precondition(delegate.stats.deferred?.count == 2)
        model.command("focus")
        precondition(island.pillIcon == "timer")
        model.command("rest")
        precondition(island.standEnd != nil && island.later == nil)
        island.onDismissReminder()
        precondition(delegate.today().breaks == 0 && island.standEnd == nil)
        model.command("rest")
        model.command("done")
        precondition(delegate.today().breaks == 1 && delegate.stats.deferred == nil && delegate.sessionStart == nil)
        model.command("15")
        precondition(island.pillIcon == "pause.circle")
        model.command("pause")
        precondition(!delegate.config.paused)
        delegate.openStatsWindow()
        precondition(model.report.timely == 100)
        delegate.controlCenter.close()
        print("Control Center, island actions, deferred reminders, timer cancellation and completion passed")
    }
}
