import Cocoa
import SwiftUI
import ScreenCaptureKit

// Run on a logged-in Mac. All configuration and statistics live in a temporary directory.
@main
struct RhythmIntegration {
    @MainActor static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        if ProcessInfo.processInfo.environment["CHECK_ISLAND_CPU"] == "1" {
            app.finishLaunching()
            checkIslandCPU()
            return
        }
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
        if let screen = model.capsuleScreen {
            let id = screen.preferenceID
            model.islandWidth = 240
            model.wellness.screens[id] = ScreenStyle(width:350,trim:0,theme:.classic)
            model.wellness.screens["other"] = ScreenStyle(width:400,trim:3,theme:.mint)
            let minimum = screen.capsuleMinimum
            precondition(model.capsuleWidth.wrappedValue == max(minimum,350))
            for width in [minimum, 320, 350, 405, 560] {
                model.capsuleWidth.wrappedValue = width
                let expected = max(minimum,width)
                precondition(delegate.island.model.pillWidth == expected)
                precondition(delegate.config.wellness.screens[id]?.width == expected)
                precondition(delegate.config.islandWidth == 240 && model.wellness.screens["other"]?.width == 400)
            }
            model.capsuleTrim.wrappedValue = 2
            precondition(delegate.island.model.pillHeightTrim == 2 && model.pillHeightTrim == 0)
            model.wellness.screens[id] = nil
            precondition(delegate.island.model.pillWidth == minimum)
            model.capsuleWidth.wrappedValue = 365
            precondition(delegate.island.model.pillWidth == max(365,minimum))
            print("Screen override, slider and fallback passed. Minimum: \(minimum)")
        }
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
        model.wellness.goals = Goals(moves: 6, eyes: 8, water: 1500)
        model.command("drink:250")
        precondition(delegate.today().ml == 250)
        model.command("undo")
        precondition(delegate.today().ml == 0)
        model.task = "Private task"
        model.command("free")
        model.command("finishFree")
        precondition(delegate.today().work?.last?.task == "Private task")
        let data = try JSONEncoder().encode(RemoteDay(delegate.today()))
        precondition(!String(decoding:data,as:UTF8.self).contains("Private"))
        model.wellness.combined = true
        delegate.config.waterReminderMinutes = 45
        delegate.sessionStart = Date().addingTimeInterval(-3720)
        delegate.checkReminders(now:Date())
        precondition(island.pendingKind == "stand,water,eye")
        island.later?()
        precondition(delegate.stats.deferred?.count == 3)
        model.correct(delegate.todayKey(),0)
        precondition(delegate.today().breaks == 0)
        model.correct(delegate.todayKey(),0)
        for tab in ControlTab.allCases {
            model.tab = tab
            let view = NSHostingView(rootView:ControlCenterView(model:model))
            view.frame = NSRect(x:0,y:0,width:960,height:680)
            view.layoutSubtreeIfNeeded()
            precondition(view.fittingSize.width.isFinite)
        }
        if let path = ProcessInfo.processInfo.environment["REMINDER_PREVIEW"] {
            model.tab = .overview
            model.wellness.language = "zh"
            var day = delegate.today()
            day.totalActiveSeconds = 15300
            day.breaks = 4
            day.eyes = 5
            day.drinks = [Drink(at:Date(),ml:750)]
            model.todayStats = day
            model.next = [.init(title:"护眼", minutes:8), .init(title:"喝水", minutes:13), .init(title:"站立", minutes:28)]
            guard let window = app.windows.first(where:{ $0.contentViewController is NSHostingController<ControlCenterView> }),
                  let view = window.contentView else { fatalError("Control Center unavailable") }
            window.setContentSize(NSSize(width:960,height:680))
            for (tab, dark) in [(ControlTab.overview, false),(.overview,true),(.general,false),(.appearance,true)] {
                model.tab = tab
                RunLoop.main.run(until:Date().addingTimeInterval(0.12))
                model.todayStats = day
                model.next = [.init(title:"护眼", minutes:8), .init(title:"喝水", minutes:13), .init(title:"站立", minutes:28)]
                window.appearance = NSAppearance(named:dark ? .darkAqua : .aqua)
                app.activate(ignoringOtherApps:true)
                window.makeKeyAndOrderFront(nil)
                RunLoop.main.run(until:Date().addingTimeInterval(0.35))
                view.layoutSubtreeIfNeeded()
                window.display()
                let suffix = (tab == .overview ? "" : "-tab\(tab.rawValue)") + (dark ? "-dark" : "")
                let dest = path.replacingOccurrences(of:".png",with:suffix + ".png")
                if #available(macOS 14.4, *) {
                    try capture(window, to: URL(fileURLWithPath:dest))
                }
            }
        }
        delegate.controlCenter.close()
        print("Control Center, island actions, deferred reminders, timer cancellation and completion passed")
    }

    // CHECK_ISLAND_CPU=1 bash Tests/ui.sh on an unlocked Mac with animations enabled.
    // Keep timing assertions separate from the functional suite.
    @MainActor static func checkIslandCPU() {
        func cpuSeconds() -> Double {
            var usage = rusage()
            precondition(getrusage(RUSAGE_SELF, &usage) == 0)
            return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec)
                + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1_000_000
        }
        let island = NotchIslandController()
        island.model.style = .ring
        island.model.progress = 1
        island.start(enabled: true)
        for overdue in [false, true, false] {
            island.setOverdue(overdue)
            island.update(icon: overdue ? "exclamationmark.triangle.fill" : "figure.seated.side",
                          text: overdue ? "+1m" : "1m", tint: overdue ? .red : .white,
                          line1: "", line2: "", line3: "")
            RunLoop.main.run(until: Date().addingTimeInterval(2))
            let start = ProcessInfo.processInfo.systemUptime
            let cpu = cpuSeconds()
            RunLoop.main.run(until: Date().addingTimeInterval(4))
            let percent = 100 * (cpuSeconds() - cpu) / (ProcessInfo.processInfo.systemUptime - start)
            print("Pill overdue=\(overdue), CPU=\(percent)%")
            precondition(percent < 3, "Check for continuous pill animations")
        }
    }

    // Capture only this test process's window, including AppKit toolbar and sidebar layers.
    @available(macOS 14.4, *)
    @MainActor static func capture(_ window: NSWindow, to url: URL) throws {
        var result: Result<Void, Error>?
        Task { @MainActor in
            do {
                let content = try await SCShareableContent.currentProcess
                guard let target = content.windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) })
                else { throw CocoaError(.fileNoSuchFile) }
                let filter = SCContentFilter(desktopIndependentWindow:target)
                let options = SCStreamConfiguration()
                options.width = Int(target.frame.width * window.backingScaleFactor)
                options.height = Int(target.frame.height * window.backingScaleFactor)
                options.ignoreShadowsSingleWindow = true
                let image = try await SCScreenshotManager.captureImage(contentFilter:filter, configuration:options)
                try NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:])!.write(to:url)
                result = .success(())
            } catch { result = .failure(error) }
        }
        let timeout = Date().addingTimeInterval(8)
        while result == nil && Date() < timeout { RunLoop.main.run(until:Date().addingTimeInterval(0.05)) }
        guard let result else { throw CocoaError(.fileReadUnknown) }
        try result.get()
    }
}
