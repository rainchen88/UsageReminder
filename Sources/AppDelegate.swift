import Cocoa
import Darwin
import Carbon.HIToolbox
import UniformTypeIdentifiers
import SwiftUI
import ServiceManagement

// MARK: - App

class AppDelegate: NSObject, NSApplicationDelegate {
    let debugMode = CommandLine.arguments.contains("--debug")
    let testAlertMode = CommandLine.arguments.contains("--test-alert")
    let showStatsMode = CommandLine.arguments.contains("--show-stats")
    let testDashboardMode = CommandLine.arguments.contains("--test-dashboard")
    let testSettingsMode = CommandLine.arguments.contains("--test-settings")

    private var status: NSStatusItem?
    private var scene = SceneMode.regular
    private var gate = TimingGate()
    private let cloud = CloudBridge()
    private let widgets = WidgetBridge()
    private let ambience = Soundscape()
    private var freeFocus = false
    private var focusStart: Date?
    private var focusTask = ""
    private var rounds = 0
    private var lastGoalCelebration = ""
    private var lastScene = SceneMode.regular
    private let launched = ProcessInfo.processInfo.systemUptime
    private var rhythm = Rhythm()
    private let calendarQuiet = CalendarQuiet()
    private let hotKeys = HotKeys()
    private let updates = Updates()
    private var meetingNow = false
    private var presentationHidden = false
    private var restStarted: Date?
    private var lastGap = Date.distantPast
    var config = Config()
    var stats = StatsStore()
    var configModDate: Date?
    let island = NotchIslandController()
    let controlCenter = ControlCenterController()

    var sessionStart: Date?
    private let pollInterval: TimeInterval = 5
    private var lastPoll = Date()
    private var lastAwakePoll = systemAwakeSeconds()
    private var availability = SessionAvailability()
    private var suspendedAt: Date?
    private var earliestSessionStart: Date?
    private var observers: [NSObjectProtocol] = []
    private lazy var bootTime = systemBootTime()
    private lazy var bootID = systemBootID(bootTime: bootTime)
    var lastWaterAlert: Date?
    var lastStandAlert: Date?
    let strongAlert = StrongReminderController()
    var lastFlush = Date()
    var fullscreenNow = false          // 前台 App 是否全屏（会议/视频自动免打扰）
    var waterEscalation = 0            // 喝水提醒连续被忽略次数
    var standEscalation = 0            // 站立提醒连续被忽略次数
    var termSignalSource: DispatchSourceSignal?   // 持有 SIGTERM 监听，防止被释放

    // 数据目录：统一放 ~/Library/Application Support/UsageReminder/
    // 不管 app 从哪里运行（应用程序 / 下载 / 桌面），数据都指向同一个家，更新绝不丢数据。
    // 只有带 --dev-data 旗标的调试运行才用可执行文件旁边的目录。
    lazy var baseDir: URL = {
        let support = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/UsageReminder")
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)

        let exe = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        let exeDir = exe.deletingLastPathComponent()
        if CommandLine.arguments.contains("--dev-data") {
            return exeDir   // 开发调试
        }

        // 旧版本数据迁移：app 旁边有数据、统一目录里没有 → 搬过来
        var legacyDir = exeDir
        if exeDir.lastPathComponent == "MacOS",
           exeDir.deletingLastPathComponent().lastPathComponent == "Contents" {
            let bundle = exeDir.deletingLastPathComponent().deletingLastPathComponent()
            if bundle.pathExtension == "app" {
                legacyDir = bundle.deletingLastPathComponent()
            }
        }
        let fm = FileManager.default
        let legacyConfig = legacyDir.appendingPathComponent("config.json")
        let newConfig = support.appendingPathComponent("config.json")
        if !fm.fileExists(atPath: newConfig.path), fm.fileExists(atPath: legacyConfig.path) {
            try? fm.copyItem(at: legacyConfig, to: newConfig)
            let legacyData = legacyDir.appendingPathComponent("data")
            if fm.fileExists(atPath: legacyData.path) {
                try? fm.copyItem(at: legacyData, to: support.appendingPathComponent("data"))
            }
        }
        return support
    }()
    lazy var configURL: URL = baseDir.appendingPathComponent("config.json")
    lazy var dataDir: URL = baseDir.appendingPathComponent("data")
    lazy var statsURL: URL = dataDir.appendingPathComponent("stats.json")

    let dayFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    let weekdayFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "EEE"
        return f
    }()

    func todayKey() -> String { dayFmt.string(from: Date()) }

    func today() -> DayStats { stats.days[todayKey()] ?? DayStats() }

    // MARK: 生命周期

    func applicationDidFinishLaunching(_ notification: Notification) {
        try? FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        let firstLaunch = !FileManager.default.fileExists(atPath: configURL.path)
        loadConfig()
        configureRhythm(previous: nil)
        loadStats()
        configureWellness()
        if firstLaunch && !testSettingsMode && !debugMode && !testAlertMode && !testDashboardMode && !showStatsMode {
            controlCenter.model.onboarding = true
            DispatchQueue.main.async { self.controlCenter.show(actions: self.wireControlCenter, tab: .overview) }
        }
        observeSessionAvailability()
        restoreSession(now: Date())

        // 灵动岛：左键看板，右键控制台
        island.model.onStartEyeBreak = { [weak self] in
            guard let self = self, self.availability.isAvailable else { return }
            self.island.beginEyeBreak { [weak self] in self?.recordEyeBreak() }
        }
        island.model.onMarkEyeBreak = { [weak self] in self?.recordEyeBreak() }
        island.onRightClick = { [weak self] in self?.quickMenu() }
        island.applyAppearance(width: CGFloat(config.islandWidth), expandedHeight: CGFloat(config.expandedHeight), earPadding: CGFloat(config.pillPadding),
                               pillHeightTrim: CGFloat(config.pillHeightTrim))
        updateIsland(Date())
        if availability.isAvailable && !presentationHidden { island.start(enabled: config.islandEnabled) }
        Timer.scheduledTimer(withTimeInterval: pollInterval, repeats: true) { [weak self] _ in self?.poll() }

        // 优雅处理 SIGTERM（更新/覆盖安装前的 pkill）：先落盘再退出，最多不丢一秒
        signal(SIGTERM, SIG_IGN)
        let termSrc = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        termSrc.setEventHandler { [weak self] in
            self?.saveStats()
            exit(0)
        }
        termSrc.resume()
        termSignalSource = termSrc

        if testAlertMode {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                self.showReminder(icon: "figure.stand",
                                  title: L.t("测试提醒 🧪", "Test alert 🧪"),
                                  message: L.t("提醒样式预览。点一下关闭。",
                                               "Reminder style preview. Tap to dismiss."),
                                  snoozeKey: nil)
            }
        }
        if showStatsMode {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                self.openStatsWindow()
            }
        }
        if testDashboardMode {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                self.island.toggleDashboard()
            }
        }
        if testSettingsMode {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                let tabArg = CommandLine.arguments.first(where: { $0.hasPrefix("--test-tab=") })
                let tab = tabArg
                    .flatMap { Int($0.split(separator: "=")[1]) }
                    .flatMap { ControlTab(rawValue: $0) }
                self.controlCenter.show(actions: { self.wireControlCenter($0) }, tab: tab)
            }
        }
        log("started, baseDir=\(baseDir.path)")
    }

    func applicationWillTerminate(_ notification: Notification) {
        saveStats()
    }

    private func observeSessionAvailability() {
        let workspace = NSWorkspace.shared.notificationCenter
        let distributed = DistributedNotificationCenter.default()
        func observe(_ center: NotificationCenter, _ name: Notification.Name,
                     _ cause: SessionAvailability.Cause, _ active: Bool) {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.setUnavailable(cause, active: active)
            })
        }
        // The workspace session notifications also cover fast user switching.
        observe(workspace, NSWorkspace.sessionDidResignActiveNotification, .inactiveUser, true)
        observe(workspace, NSWorkspace.sessionDidBecomeActiveNotification, .inactiveUser, false)
        observe(workspace, NSWorkspace.willSleepNotification, .sleep, true)
        observe(workspace, NSWorkspace.didWakeNotification, .sleep, false)
        observe(workspace, NSWorkspace.willPowerOffNotification, .shutdown, true)
        distributed.addObserver(self, selector: #selector(screenLocked(_:)),
                                name: Notification.Name("com.apple.screenIsLocked"), object: nil,
                                suspensionBehavior: .deliverImmediately)
        distributed.addObserver(self, selector: #selector(screenUnlocked(_:)),
                                name: Notification.Name("com.apple.screenIsUnlocked"), object: nil,
                                suspensionBehavior: .deliverImmediately)

        let console = CGSessionCopyCurrentDictionary() as? [String: Any]
        availability.set(.lock, active: console?["CGSSessionScreenIsLocked"] as? Bool == true)
        availability.set(.inactiveUser, active: console?[kCGSessionOnConsoleKey as String] as? Bool == false)
    }

    @objc private func screenLocked(_ notification: Notification) { setUnavailable(.lock, active: true) }
    @objc private func screenUnlocked(_ notification: Notification) { setUnavailable(.lock, active: false) }

    private func restoreSession(now: Date) {
        defer {
            if !availability.isAvailable, suspendedAt == nil { beginSuspension(at: now) }
            if availability.isAvailable, suspendedAt != nil { resumeSession(at: now) }
        }
        guard let saved = stats.ongoingSessionStart else { return }
        let start = Date(timeIntervalSince1970: saved)
        guard SessionTiming.canRestore(stats, now: now.timeIntervalSince1970, bootID: bootID,
                                       bootTime: bootTime, awakeTime: systemAwakeSeconds(),
                                       idle: systemIdleSeconds(), breakSeconds: idleBreakSeconds) else {
            let end = Date(timeIntervalSince1970: stats.lastActiveAt ?? saved)
            earliestSessionStart = now
            endSession(start: start, end: min(end, now), rested: false)
            return
        }
        sessionStart = start
        suspendedAt = stats.sessionSuspendedAt.map { Date(timeIntervalSince1970: $0) }
        if suspendedAt != nil, !availability.isAvailable { island.suspend() }
        lastWaterAlert = stats.sessionWaterAlert
        lastStandAlert = stats.sessionStandAlert
    }

    private var idleBreakSeconds: TimeInterval { Double(max(1, config.breakResetMinutes)) * 60 }

    private func continuous(at now: Date) -> TimeInterval {
        guard let start = sessionStart else { return 0 }
        return SessionTiming.continuous(start: start, until: suspendedAt ?? now,
                                        excluded: stats.sessionExcludedSeconds ?? 0)
    }

    private func setUnavailable(_ cause: SessionAvailability.Cause, active: Bool) {
        let wasAvailable = availability.isAvailable
        availability.set(cause, active: active)
        let now = Date()
        if active, cause == .shutdown {
            if let start = sessionStart {
                endSession(start: start, end: suspendedAt ?? now, rested: false)
            }
        }
        if wasAvailable, !availability.isAvailable {
            beginSuspension(at: now)
        } else if !wasAvailable, availability.isAvailable {
            resumeSession(at: now)
        }
        updateIsland(now)
    }

    private func beginSuspension(at now: Date) {
        cancelFocus()
        rhythm.phase = .ready
        rhythm.awaySince = nil
        restStarted = nil
        suspendedAt = now
        if sessionStart != nil { stats.sessionSuspendedAt = now.timeIntervalSince1970 }
        island.suspend()
        strongAlert.close()
        saveStats()
    }

    private func resumeSession(at now: Date) {
        defer {
            suspendedAt = nil
            stats.sessionSuspendedAt = nil
            earliestSessionStart = now
            lastPoll = now
            lastAwakePoll = systemAwakeSeconds()
            if !presentationHidden { island.start(enabled: config.islandEnabled) }
            saveStats()
        }
        guard let pausedAt = suspendedAt, let start = sessionStart else { return }
        let gap = now.timeIntervalSince(pausedAt)
        if SessionTiming.isRest(suspension: gap, lockMinutes: config.lockResetMinutes) {
            endSession(start: start, end: pausedAt)
        } else {
            stats.sessionExcludedSeconds = (stats.sessionExcludedSeconds ?? 0) + gap
            lastWaterAlert = lastWaterAlert?.addingTimeInterval(gap)
            lastStandAlert = lastStandAlert?.addingTimeInterval(gap)
            checkpoint(at: now, awake: systemAwakeSeconds())
        }
    }

    private func checkpoint(at now: Date, awake: TimeInterval) {
        stats.lastActiveAt = now.timeIntervalSince1970
        stats.sessionBootID = bootID
        stats.sessionAwakeTime = awake
        stats.sessionWaterAlert = lastWaterAlert
        stats.sessionStandAlert = lastStandAlert
    }

    // MARK: 主循环（每 5 秒）

    func poll() {
        let now = Date()
        reloadConfigIfChanged()
        guard availability.isAvailable else { return }

        let awake = systemAwakeSeconds()
        let elapsed = now.timeIntervalSince(lastPoll)
        let awakeElapsed = awake - lastAwakePoll
        let interrupted = abs(elapsed - awakeElapsed) >= 2 || elapsed < 0
        if interrupted {
            rhythm.awaySince = nil
            restStarted = nil
            if let start = sessionStart { endSession(start: start, end: lastPoll, rested: false) }
            earliestSessionStart = now
        }
        scene = config.wellness.scenes[NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""] ?? config.wellness.mode
        if lastScene == .reading && scene != .reading { earliestSessionStart = now }
        lastScene = scene
        let measuredInput = scene == .reading ? now : now.addingTimeInterval(-max(0, systemIdleSeconds()))
        let input = max(measuredInput, earliestSessionStart ?? measuredInput)
        let idle = now.timeIntervalSince(input)
        lastPoll = now
        lastAwakePoll = awake
        fullscreenNow = config.fullscreenPause && isFrontmostFullscreen()

        updateContext(now)
        if case .rest(let end) = rhythm.phase {
            if interrupted { command("stop") }
            else if now >= end { finishRest(at: now) }
            updateIsland(now)
            return
        }
        if idle >= 20 && rhythm.awaySince == nil && !island.isEyeCountdownRunning && sessionStart != nil {
            rhythm.awaySince = input
        }
        if idle < 20, let away = rhythm.awaySince {
            rhythm.awaySince = nil
            gate.returned = now
            let duration = input.timeIntervalSince(away)
            if duration >= idleBreakSeconds {
                if let start = sessionStart { endSession(start: start, end: away) }
                if !quiet && config.breakPraiseEnabled {
                    island.showCelebration(title: L.t("欢迎回来", "Welcome back"),
                        message: L.t("已休息 \(fmtDuration(duration))", "Away for \(fmtDuration(duration))"))
                }
            } else if duration >= 20 && config.rhythm.smartEyes && config.eyeReminderEnabled && sessionStart != nil && !island.isEyeCountdownRunning {
                island.cancelEyeReminder()
                recordEyeBreak()
            }
        }
        if idle < idleBreakSeconds {
            let starting = sessionStart == nil
            if starting {
                sessionStart = input
                stats.ongoingSessionStart = input.timeIntervalSince1970
            }
            checkpoint(at: now, awake: awake)
            var d = today()
            d.goals = config.wellness.goals
            if !interrupted { d.totalActiveSeconds += min(max(0, elapsed), pollInterval) }
            stats.days[todayKey()] = d
            if starting { saveStats() }
            if case .focus(let end) = rhythm.phase, now >= end, !quiet,
               !island.isPresentingReminder && !strongAlert.isShowing {
                completeFocus(end)
                suggestBreak(L.t("专注完成", "Focus complete"))
            }
            checkReminders(now: now)
        } else if let start = sessionStart {
            endSession(start: start, end: input)
        }

        updateIsland(now)
        if controlCenter.isVisible { fillStats(controlCenter.model) }
        exportSnapshot()
        if config.wellness.recap && !quiet && !island.isPresentingReminder && !strongAlert.isShowing &&
            stats.lastRecap != todayKey() && today().totalActiveSeconds > 0 &&
            Calendar.current.component(.hour, from: now) >= config.wellness.endHour {
            summaryNow()
        }
        checkWeeklyReport(now: now)

        if now.timeIntervalSince(lastFlush) > 60 {
            saveStats()
            lastFlush = now
        }
        if debugMode {
            log("idle=\(Int(idle))s continuous=\(Int(continuous(at: now)))s total=\(Int(today().totalActiveSeconds))s quiet=\(inQuietHours(now))")
        }
    }

    func endSession(start: Date, end: Date, rested: Bool = true) {
        let secs = SessionTiming.continuous(start: start, until: end, excluded: stats.sessionExcludedSeconds ?? 0)
        cancelFocus()
        rhythm.phase = .ready
        stats.deferred = nil
        sessionStart = nil
        stats.ongoingSessionStart = nil
        stats.lastActiveAt = nil
        stats.sessionBootID = nil
        stats.sessionAwakeTime = nil
        stats.sessionSuspendedAt = nil
        stats.sessionExcludedSeconds = nil
        stats.sessionWaterAlert = nil
        stats.sessionStandAlert = nil
        stats.sessionEyeReminderAt = nil
        lastWaterAlert = nil
        lastStandAlert = nil
        waterEscalation = 0
        standEscalation = 0
        island.clearPresentation()
        strongAlert.close()
        guard secs > 0 else { saveStats(); return }
        let dayKey = dayFmt.string(from: end)
        var d = stats.days[dayKey] ?? DayStats()
        d.sessions.append(Session(start: start.timeIntervalSince1970, end: end.timeIntervalSince1970, targetMinutes: rested ? config.standReminderMinutes : nil, seconds: secs))
        d.longestSessionSeconds = max(d.longestSessionSeconds, secs)
        if rested { d.breaks += 1 }
        stats.days[dayKey] = d
        saveStats()
        log("session ended: \(Int(secs))s")

    }

    // 全屏检测：前台 App 的窗口铺满整块屏（开会/看视频）→ 自动免打扰
    func isFrontmostFullscreen() -> Bool {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return false }
        let screens = NSScreen.screens.compactMap { $0.displayID }.map { CGDisplayBounds($0) }
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return false }
        for w in list {
            guard let owner = w[kCGWindowOwnerPID as String] as? Int32, owner == pid,
                  let layer = w[kCGWindowLayer as String] as? Int, layer == 0,
                  let bounds = w[kCGWindowBounds as String] as? [String: CGFloat] else { continue }
            let wf = CGRect(x: bounds["X"] ?? 0, y: bounds["Y"] ?? 0,
                            width: bounds["Width"] ?? 0, height: bounds["Height"] ?? 0)
            if screens.contains(where: { screen in
                abs(wf.minX - screen.minX) <= 4 && abs(wf.minY - screen.minY) <= 4 &&
                abs(wf.maxX - screen.maxX) <= 4 && abs(wf.maxY - screen.maxY) <= 4
            }) { return true }
        }
        return false
    }

    // MARK: 提醒

    func inQuietHours(_ now: Date) -> Bool {
        let h = Calendar.current.component(.hour, from: now)
        for period in config.quietPeriods {
            guard period.count == 2 else { continue }
            let s = period[0], e = period[1]
            let inside = s <= e ? (h >= s && h < e) : (h >= s || h < e)  // 支持跨午夜
            if inside { return true }
        }
        return false
    }

    private func recordEyeBreak() {
        guard config.eyeReminderEnabled, availability.isAvailable else { return }
        guard sessionStart != nil else { return }
        rhythm.awaySince = nil
        stats.sessionEyeReminderAt = continuous(at: Date())
        stats.deferred?["eye"] = nil
        var day = today()
        day.eyes = (day.eyes ?? 0) + 1
        stats.days[todayKey()] = day
        saveStats()
        island.dismissDashboard()
    }

    func checkReminders(now: Date) {
        guard !island.isPresentingReminder, !strongAlert.isShowing, !rhythm.resting else { return }
        guard !quiet, sessionStart != nil else {
            island.cancelEyeReminder()
            return
        }
        let cont = continuous(at: now)
        let repeatSecs = Double(config.repeatReminderMinutes) * 60

        func due(_ key: String, _ last: Date?, _ thresholdMinutes: Int, within: Double = 0) -> Bool {
            guard thresholdMinutes > 0 else { return false }
            guard cont + within >= Double(thresholdMinutes) * 60 else { return false }
            return Rhythm.due(key, at: now, deferred: stats.deferred,
                              normal: last.map { now.timeIntervalSince($0) + within >= repeatSecs } ?? true)
        }

        var stand = scene != .coding && due("stand",lastStandAlert,config.standReminderMinutes)
        var water = scene != .coding && due("water",lastWaterAlert,remainingWaterMinutes(now))
        var eyes = config.eyeReminderEnabled && Rhythm.due("eye",at:now,deferred:stats.deferred,
            normal:SessionTiming.eyeReminderDue(continuous:cont,since:stats.sessionEyeReminderAt))
        if config.wellness.smartTiming && !gate.allow(now:now,due:stand || water || eyes,idle:systemIdleSeconds()) { return }
        // Bundle nearby deadlines only after one alert really is due. Never shorten an explicit snooze.
        if config.wellness.combined && (stand || water || eyes) {
            stand = scene != .coding && due("stand",lastStandAlert,config.standReminderMinutes,within:60)
            water = scene != .coding && due("water",lastWaterAlert,remainingWaterMinutes(now),within:60)
            eyes = config.eyeReminderEnabled && Rhythm.due("eye",at:now,deferred:stats.deferred,
                normal:SessionTiming.eyeReminderDue(continuous:cont + 60,since:stats.sessionEyeReminderAt))
        }
        let keys = [(stand,"stand"),(water,"water"),(eyes,"eye")].filter { $0.0 }.map { $0.1 }
        if config.wellness.combined && keys.count > 1 {
            var d = today()
            var prompts = [String]()
            if stand {
                d.standReminders += 1
                lastStandAlert = now
                stats.sessionStandAlert = now
                prompts.append(L.t("起身走走","Stand up"))
            }
            if water {
                d.waterReminders += 1
                lastWaterAlert = now
                stats.sessionWaterAlert = now
                prompts.append(L.t("喝杯水","Drink water"))
            }
            if eyes { stats.sessionEyeReminderAt = cont; prompts.append(L.t("远眺 20 秒","Look away for 20 seconds")) }
            for key in keys { stats.deferred?[key] = nil }
            stats.days[todayKey()] = d
            saveStats()
            if !night { playChime(config.wellness.sound) }
            island.showReminder(icon:"leaf.fill",title:L.t("休息一下","Take a break"),message:prompts.joined(separator:" · "),
                kind:keys.joined(separator:","),later:{ [weak self] in self?.delay(keys.joined(separator:",")) },
                startRest:{ [weak self] in
                    guard let self else { return }
                    self.island.dismissReminder()
                    if stand { self.command("rest") } else { self.island.model.onStartEyeBreak() }
                },onAcknowledge:{})
            return
        }
        if stand {
            stats.deferred?["stand"] = nil
            lastStandAlert = now
            lastWaterAlert = now
            stats.sessionStandAlert = now
            stats.sessionWaterAlert = now
            var d = today(); d.standReminders += 1; stats.days[todayKey()] = d; saveStats()
            let tip = L.isZh ? (standTipsZh.randomElement() ?? "") : (standTipsEn.randomElement() ?? "")
            let mins = Int(cont / 60)
            let c = reminderCopy(kind: "stand", mins: mins, tip: tip)
            showReminder(icon: "figure.stand",
                         title: c.title, message: c.message,
                         snoozeKey: "stand", level: standEscalation)
        } else if water {
            stats.deferred?["water"] = nil
            lastWaterAlert = now
            stats.sessionWaterAlert = now
            var d = today(); d.waterReminders += 1; stats.days[todayKey()] = d; saveStats()
            let tip = L.isZh ? (waterTipsZh.randomElement() ?? "") : (waterTipsEn.randomElement() ?? "")
            let mins = Int(cont / 60)
            let c = reminderCopy(kind: "water", mins: mins, tip: tip)
            showReminder(icon: "drop.fill",
                         title: c.title, message: c.message,
                         snoozeKey: "water", level: waterEscalation)
        } else if eyes {
            stats.deferred?["eye"] = nil
            stats.sessionEyeReminderAt = cont
            saveStats()
            if !night { playChime(config.wellness.sound) }
            island.showEyeReminder(later: { [weak self] in self?.delay("eye") }, onCompleted: { [weak self] in self?.recordEyeBreak() },
                                   onAlreadyRested: { [weak self] in self?.recordEyeBreak() })
        }
    }

    func bumpEscalation(_ key: String?) {
        guard config.escalateReminders else { return }
        if key == "water" { waterEscalation += 1 }
        if key == "stand" { standEscalation += 1 }
        if max(standEscalation,waterEscalation) >= 2 {
            controlCenter.model.warning = L.t("连续错过了几次提醒，可以在「通用」里调整间隔。","Several reminders were missed. Consider adjusting intervals in General.")
        }
    }

    func resetEscalation(_ key: String?) {
        if key == "water" { waterEscalation = 0 }
        if key == "stand" { standEscalation = 0 }
    }

    // 提醒分发：灵动岛胶囊（默认）/ 弹窗强提醒 / 普通通知
    // 升级机制：提醒被忽略 → 下次更大且必须手动点掉；再忽略 → 升级为强弹窗
    func showReminder(icon: String, title: String, message: String, snoozeKey: String?, level: Int = 0) {
        guard availability.isAvailable else { return }
        if !night { playChime(config.wellness.sound) }
        let effLevel = config.escalateReminders && !night ? level : 0
        switch night ? ReminderStyle.notch : config.reminderStyle {
        case .notch:
            if effLevel >= 2 {
                showStrongAlert(title: title, message: message, snoozeKey: snoozeKey)
            } else {
                island.showReminder(icon: icon, title: title, message: message, level: effLevel,
                                    kind: snoozeKey, later: snoozeKey.map { key in { [weak self] in self?.delay(key) } },
                                    startRest: snoozeKey == "stand" ? { [weak self] in self?.command("rest") } : nil,
                                    marked: snoozeKey == "stand" ? { [weak self] in self?.command("done") } : nil,
                                    onAcknowledge: { self.resetEscalation(snoozeKey) },
                                    onIgnored: { self.bumpEscalation(snoozeKey) })
            }
        case .gentle:
            showNotification(title, message)
        case .strong:
            showStrongAlert(title: title, message: message, snoozeKey: snoozeKey)
        }
    }

    // 温和通知（自动消失，不打断）
    func showNotification(_ title: String, _ message: String) {
        let tone = config.wellness.sound == "system" ? " sound name \"Glass\"" : ""
        let script = "display notification \"\(esc(message))\" with title \"\(esc(title))\"" + tone
        DispatchQueue.global().async {
            let p = Process()
            p.launchPath = "/usr/bin/osascript"
            p.arguments = ["-e", script]
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            p.launch()
        }
    }

    // 强提醒弹窗：「知道了」点掉；「不再提醒」直接关闭该类型提醒
    func showStrongAlert(title: String, message: String, snoozeKey: String?) {
        guard availability.isAvailable else { return }
        let onDisable: (() -> Void)? = snoozeKey.map { key in
            { [weak self] in self?.snoozeReminder(key) }
        }
        strongAlert.show(title: title, message: message, display: config.reminderDisplay, onDisable: onDisable,
                         later: snoozeKey.map { key in { [weak self] in self?.delay(key) } },
                         rest: snoozeKey == "stand" ? { [weak self] in self?.command("rest") } : nil)
    }

    func snoozeReminder(_ key: String) {
        if key == "water" { config.waterReminderMinutes = 0 }
        if key == "stand" { config.standReminderMinutes = 0 }
        saveConfig()
        let model = controlCenter.model
        model.isRefreshing = true
        model.waterMinutes = config.waterReminderMinutes
        model.standMinutes = config.standReminderMinutes
        model.isRefreshing = false
        updateIsland(Date())
    }

    // MARK: 灵动岛状态刷新

    // 把当前状态喂给常驻灵动岛
    func updateIsland(_ now: Date) {
        island.setEyeActionsEnabled(config.eyeReminderEnabled)
        let unit = L.t("分", "m")
        let d = today()
        var icon = "cup.and.saucer"
        var text = ""
        var tint = Color.white
        var line1 = L.t("当前休息中 ☕️", "Resting ☕️")

        let cont = continuous(at: now)
        let overdue = availability.isAvailable && scene != .coding && !quiet && !rhythm.resting && (stats.deferred?["stand"] ?? .distantPast) <= now
            ? SessionTiming.overdue(cont, standMinutes: config.standReminderMinutes) : nil
        if sessionStart != nil {
            let mins = Int(cont / 60)
            icon = "figure.seated.side"
            text = " \(mins)\(unit)"
            line1 = L.t("已连续使用 \(fmtDuration(cont))", "Active for \(fmtDuration(cont))")
            if let overdue = overdue {
                icon = "exclamationmark.triangle.fill"
                tint = .red
                text = " +\(Int(overdue / 60))\(unit)"
            }
            if config.paused {
                icon = "pause.circle"
                tint = Color(white: 0.55)
                line1 = L.t("已暂停提醒 ⏸", "Reminders paused ⏸")
            }
        }

        let line2 = L.t("今日累计 \(fmtDuration(d.totalActiveSeconds)) · 休息 \(d.breaks) 次",
                        "Today \(fmtDuration(d.totalActiveSeconds)) · \(d.breaks) breaks")
        var line3 = ""
        if inQuietHours(now) {
            line3 = L.t("免打扰中 🌙", "Quiet hours 🌙")
        } else if fullscreenNow {
            line3 = L.t("全屏免打扰中 🎬", "Fullscreen — auto quiet 🎬")
        } else if config.paused {
            line3 = L.t("提醒已暂停", "Reminders paused")
        } else if let overdue = overdue {
            let duration = fmtDuration(overdue)
            line3 = L.t("站立提醒已超时 \(duration)", "Stand break overdue by \(duration)")
        } else {
            line3 = L.t("暂无待提醒事项", "No pending reminders")
        }
        if sessionStart == nil { icon = "cup.and.saucer"; tint = Color(white: 0.9); text = "" }

        let target = Double(config.standReminderMinutes) * 60
        island.model.style = config.wellness.theme == .minimal ? .minimal : config.rhythm.style
        let upcomingLabels = quiet || sessionStart == nil || rhythm.resting ? [] : upcoming(now)
        if scene.quiet { line3 = scene.title + L.t(" · 免打扰"," · Quiet") }
        if !config.wellness.weekdays.contains(Calendar.current.component(.weekday,from:now)) {
            line3 = L.t("今天关闭提醒","Reminders off today")
        }
        island.model.next = upcomingLabels.map(\.compact)
        controlCenter.model.next = upcomingLabels
        if !upcomingLabels.isEmpty && overdue == nil { line3 = island.model.next.joined(separator:"  ·  ") }
        if overdue == nil && !quiet && sessionStart != nil { tint = island.model.accent }
        island.model.progress = target > 0 ? min(1, cont / target) : 0
        island.model.silent = night || quiet
        if sessionStart != nil && !quiet && target > cont && target - cont <= 300 { tint = .orange }
        if meetingNow { line3 = L.t("会议免打扰", "Meeting quiet mode") }
        if let until = rhythm.pauseUntil, until > now {
            line3 = L.t("暂停至 ", "Paused until ") + until.formatted(date: .omitted, time: .shortened)
            icon = "pause.circle"
        } else if !quiet, let date = stats.deferred?.values.min(), date > now {
            line3 = L.t("稍后提醒 ", "Snoozed until ") + date.formatted(date: .omitted, time: .shortened)
        }
        switch rhythm.phase {
        case .ready: break
        case .focus(let end), .rest(let end):
            let minutes = max(0, Int(ceil(end.timeIntervalSince(now) / 60)))
            icon = rhythm.resting ? "figure.stand" : "timer"
            text = "\(minutes)\(unit)"
            line1 = (rhythm.resting ? L.t("站立休息", "Stand break") : L.t("专注", "Focus")) + " · " + text
            tint = rhythm.resting ? .green : .teal
        }
        if freeFocus, let start = focusStart {
            icon = "timer"
            text = "\(Int(max(0,now.timeIntervalSince(start))/60))m"
            line1 = L.t("自由专注 ","Free focus ") + text
        }
        controlCenter.model.running = freeFocus || rhythm.phase != .ready ? line1 : ""
        controlCenter.model.rhythmStatus = line1 + " · " + line3
        if config.breakPraiseEnabled && !quiet && !rhythm.resting && !island.isPresentingReminder && !strongAlert.isShowing,
           lastGoalCelebration != todayKey(), config.wellness.goals.progress(d) == 1 {
            lastGoalCelebration = todayKey()
            island.showCelebration(title:L.t("今日目标已完成","Daily goals complete"),message:Report(days:[d]).summary)
        }
        island.setOverdue(overdue != nil)
        island.update(icon: icon, text: text, tint: tint,
                      line1: line1, line2: line2, line3: line3)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        controlCenter.show(actions: wireControlCenter)
        return true
    }

    // MARK: 控制台（右键灵动岛打开）

    func toggleSettings() {
        controlCenter.toggle { [weak self] m in self?.wireControlCenter(m) }
    }

    func wireControlCenter(_ m: ControlCenterModel) {
        m.wellness = config.wellness
        m.key = { [weak self] in self?.dayFmt.string(from:$0) ?? "" }
        m.saveWellness = { [weak self,weak m] in
            guard let self, let m else { return }
            let old = self.config.wellness
            self.config.wellness = m.wellness
            if old.goals != m.wellness.goals {
                var d = self.today()
                d.goals = m.wellness.goals
                self.stats.days[self.todayKey()] = d
                self.saveStats()
            }
            if self.focusStart != nil && old.ambience != m.wellness.ambience { self.ambience.play(m.wellness.ambience) }
            self.configureWellness()
            self.saveConfig()
            self.updateIsland(Date())
            self.fillStats(m)
        }
        m.correct = { [weak self,weak m] key,index in
            guard let self, let m else { return }
            self.stats.days[key]?.correct(index)
            self.saveStats()
            self.exportSnapshot(force:true)
            self.fillStats(m)
        }
        m.onExport = { [weak m] count,palette in
            guard let m else { return }
            Task { @MainActor in
                do { try ShareCard(report:m.period(count),count:count,palette:palette).save() }
                catch { m.warning = error.localizedDescription }
            }
        }
        m.rhythm = config.rhythm
        m.command = { [weak self] in self?.command($0) }
        m.saveRhythm = { [weak self, weak m] in
            guard let self, let m else { return }
            let old = self.config.rhythm
            self.config.rhythm = m.rhythm
            self.configureRhythm(previous: old)
            self.saveConfig()
            self.updateIsland(Date())
        }
        m.paused = config.paused
        m.launchAtLogin = SMAppService.mainApp.status == .enabled
        m.islandEnabled = config.islandEnabled
        m.waterMinutes = config.waterReminderMinutes
        m.standMinutes = config.standReminderMinutes
        m.repeatMinutes = config.repeatReminderMinutes
        m.breakMinutes = config.breakResetMinutes
        m.lockMinutes = config.lockResetMinutes
        m.reminderDisplay = config.reminderDisplay
        m.quietPeriods = config.quietPeriods
        m.reminderStyle = config.reminderStyle
        m.escalateReminders = config.escalateReminders
        m.breakPraiseEnabled = config.breakPraiseEnabled
        m.fullscreenPause = config.fullscreenPause
        m.eyeReminderEnabled = config.eyeReminderEnabled
        m.weeklyReportEnabled = config.weeklyReportEnabled
        m.islandWidth = config.islandWidth
        m.expandedHeight = config.expandedHeight
        m.pillPadding = config.pillPadding
        m.pillHeightTrim = config.pillHeightTrim
        m.waterTitle = config.waterTitle
        m.waterMessage = config.waterMessage
        m.standTitle = config.standTitle
        m.standMessage = config.standMessage
        m.onChanged = { self.applySettings(m) }
        m.onStylePreview = { self.previewReminderStyle() }
        m.onPreview = { kind in self.previewReminder(kind) }
        m.onRefreshStats = { self.fillStats(m) }
        m.onOpenDataFolder = { NSWorkspace.shared.open(self.baseDir) }
        m.onExportData = { self.exportData() }
        m.onQuit = { self.quitApp() }
    }

    // 控制台任何字段变化都落到这里
    func applySettings(_ m: ControlCenterModel) {
        config.paused = m.paused
        config.islandEnabled = m.islandEnabled
        config.waterReminderMinutes = m.waterMinutes
        config.standReminderMinutes = m.standMinutes
        config.repeatReminderMinutes = m.repeatMinutes
        config.breakResetMinutes = m.breakMinutes
        config.lockResetMinutes = m.lockMinutes
        config.reminderDisplay = m.reminderDisplay
        config.quietPeriods = m.quietPeriods
        config.reminderStyle = m.reminderStyle
        config.escalateReminders = m.escalateReminders
        config.breakPraiseEnabled = m.breakPraiseEnabled
        config.fullscreenPause = m.fullscreenPause
        if config.eyeReminderEnabled != m.eyeReminderEnabled {
            config.eyeReminderEnabled = m.eyeReminderEnabled
            stats.sessionEyeReminderAt = m.eyeReminderEnabled && sessionStart != nil ? continuous(at: Date()) : nil
            if !m.eyeReminderEnabled { island.cancelEyeReminder() }
            saveStats()
        }
        if m.paused && !rhythm.resting { island.clearPresentation(); strongAlert.close() }
        let previousDeferred = stats.deferred
        if !m.eyeReminderEnabled { stats.deferred?["eye"] = nil }
        if m.standMinutes == 0 { stats.deferred?["stand"] = nil }
        if m.waterMinutes == 0 { stats.deferred?["water"] = nil }
        if stats.deferred != previousDeferred { saveStats() }
        config.weeklyReportEnabled = m.weeklyReportEnabled
        config.islandWidth = m.islandWidth
        config.expandedHeight = m.expandedHeight
        config.pillPadding = m.pillPadding
        config.pillHeightTrim = m.pillHeightTrim
        config.waterTitle = m.waterTitle
        config.waterMessage = m.waterMessage
        config.standTitle = m.standTitle
        config.standMessage = m.standMessage
        saveConfig()

        island.applyAppearance(width: CGFloat(m.islandWidth), expandedHeight: CGFloat(m.expandedHeight), earPadding: CGFloat(m.pillPadding),
                               pillHeightTrim: CGFloat(m.pillHeightTrim))
        island.display = config.reminderDisplay
        if availability.isAvailable && !presentationHidden { island.start(enabled: config.islandEnabled) }
        applyLaunchAtLogin(m.launchAtLogin)
        updateIsland(Date())
    }

    // 把最新统计填进控制台的统计页
    func fillStats(_ m: ControlCenterModel) {
        let now = Date()
        let cal = Calendar.current
        var bars: [DayBar] = []
        var weekTotal: TimeInterval = 0
        for offset in stride(from: 6, through: 0, by: -1) {
            guard let date = cal.date(byAdding: .day, value: -offset, to: now) else { continue }
            let key = dayFmt.string(from: date)
            let day = stats.days[key]
            let label = offset == 0 ? L.t("今天", "Today") : weekdayFmt.string(from: date)
            let secs = day?.totalActiveSeconds ?? 0
            weekTotal += secs
            bars.append(DayBar(label: label, minutes: secs / 60, isToday: offset == 0))
        }
        m.report = summary(before: cal.date(byAdding: .day, value: 1, to: now) ?? now)
        m.previous = summary(before: cal.date(byAdding: .day, value: -6, to: now) ?? now)
        m.history = stats.days
        if m.tab == .privacy { m.resource = usageText(since:launched) }
        m.currentStart = sessionStart
        m.bars = bars
        m.weekTotal = weekTotal
        m.todayStats = today()
        m.currentContinuous = continuous(at: now)
    }

    // 提醒文案：用户自定义优先（支持 {分钟} 占位符），否则默认文案 + 随机小贴士
    func reminderCopy(kind: String, mins: Int, tip: String) -> (title: String, message: String) {
        let defTitle = kind == "water"
            ? L.t("喝口水吧 💧", "Drink some water 💧")
            : L.t("该起来活动了 🧍", "Time to stand up 🧍")
        let customTitle = kind == "water" ? config.waterTitle : config.standTitle
        let customMsg = kind == "water" ? config.waterMessage : config.standMessage
        let title = customTitle.isEmpty ? defTitle : customTitle
        let message: String
        if customMsg.isEmpty {
            message = L.t("已连续使用 \(mins) 分钟。\(tip)", "\(mins) minutes straight. \(tip)")
        } else {
            message = customMsg
                .replacingOccurrences(of: "{分钟}", with: "\(mins)")
                .replacingOccurrences(of: "{minutes}", with: "\(mins)")
        }
        return (title, message)
    }

    // 控制台「效果预览」：真实弹一次对应效果
    func previewReminder(_ kind: String) {
        let tip = L.isZh ? (waterTipsZh.randomElement() ?? "") : (waterTipsEn.randomElement() ?? "")
        switch kind {
        case "water":
            let c = reminderCopy(kind: "water", mins: 42, tip: tip)
            showReminder(icon: "drop.fill", title: c.title, message: c.message, snoozeKey: nil)
        case "stand":
            let c = reminderCopy(kind: "stand", mins: 63, tip: tip)
            showReminder(icon: "figure.stand", title: c.title, message: c.message, snoozeKey: nil)
        case "eye":
            island.showEyeReminder()
        case "escalated":
            // 直接演示升级形态（更大、必须手动关闭），不受升级开关影响
            island.showReminder(icon: "exclamationmark.triangle.fill",
                                title: L.t("升级版提醒长这样", "This is the escalated one"),
                                message: L.t("忽略普通提醒后，下一次会变得更大，而且必须手动点掉。",
                                             "Ignored reminders come back bigger and must be dismissed manually."),
                                level: 1, onAcknowledge: {})
        case "celebration":
            island.showCelebration(title: L.t("休息完成 ✅", "Break complete ✅"),
                                   message: L.t("连续工作 1 小时 5 分后休息了一次，这是今日第 3 次休息。",
                                                "You took a real break after 1h 5m — break #3 today."))
        case "weekly":
            island.showCelebration(title: L.t("上周健康报告 📊", "Weekly report 📊"),
                                   message: L.t("上周共用 38 小时 20 分 · 日均 7 小时 40 分 · 最长连续 2 小时 15 分 · 休息 21 次。比上上周多 8%，注意休息。",
                                                "Last week: 38h 20m total · 7h 40m/day · longest 2h 15m · 21 breaks. 8% more than the week before — remember to rest."),
                                   duration: 15)
        default: break
        }
    }

    func previewReminderStyle() {
        showReminder(icon: "sparkles",
                     title: L.t("提醒方式已切换", "Reminder style updated"),
                     message: L.t("以后提醒会长这样。点一下关闭。", "Future reminders will look like this. Tap to dismiss."),
                     snoozeKey: nil)
    }

    func applyLaunchAtLogin(_ enable: Bool) {
        do {
            if enable && SMAppService.mainApp.status != .enabled {
                try SMAppService.mainApp.register()
            } else if !enable && SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            showStrongAlert(title: L.t("设置失败", "Setup failed"),
                            message: L.t("无法自动设置开机启动。\n请手动前往：系统设置 → 通用 → 登录项与扩展 → 添加「久坐提醒」。",
                                         "Couldn't set launch-at-login automatically.\nPlease go to System Settings → General → Login Items and add UsageReminder manually."),
                            snoozeKey: nil)
        }
    }

    // MARK: 每周健康报告（每周一 9 点后第一次轮询弹出）

    private func summary(before date: Date) -> WeekSummary {
        WeekSummary(days: (1...7).compactMap { offset in
            Calendar.current.date(byAdding: .day, value: -offset, to: date).flatMap { stats.days[dayFmt.string(from: $0)] }
        })
    }

    func checkWeeklyReport(now: Date) {
        guard config.weeklyReportEnabled, !quiet, !island.isPresentingReminder, !strongAlert.isShowing else { return }
        let cal = Calendar.current
        let weekday = cal.component(.weekday, from: now)   // 2 = 周一
        let hour = cal.component(.hour, from: now)
        guard weekday == 2, hour >= 9, sessionStart != nil else { return }
        guard let monday = cal.date(byAdding: .day, value: -(weekday - 2), to: now) else { return }
        let weekKey = dayFmt.string(from: monday)
        guard stats.lastWeeklyReportWeek != weekKey else { return }
        stats.lastWeeklyReportWeek = weekKey
        saveStats()

        let last = weekStats(endingBefore: monday)
        let prev = weekStats(endingBefore: cal.date(byAdding: .day, value: -7, to: monday) ?? monday)
        guard last.total > 0 else { return }   // 上周没数据就不打扰

        let avg = last.days > 0 ? last.total / Double(last.days) : 0
        var msg = L.t("上周共用 \(fmtDuration(last.total)) · 日均 \(fmtDuration(avg)) · 最长连续 \(fmtDuration(last.longest)) · 休息 \(last.breaks) 次。",
                      "Last week: \(fmtDuration(last.total)) total · \(fmtDuration(avg))/day · longest \(fmtDuration(last.longest)) · \(last.breaks) breaks.")
        if prev.total > 0 {
            let diff = Int(((last.total - prev.total) / prev.total) * 100)
            if abs(diff) >= 3 {
                msg += L.t(diff > 0 ? "比上上周多 \(diff)%，注意休息。" : "比上上周少 \(abs(diff))%，保持得不错。",
                           diff > 0 ? " \(diff)% more than the week before — remember to rest." : " \(abs(diff))% less than the week before. Nice.")
            }
        }
        island.showCelebration(title: L.t("上周健康报告 📊", "Weekly report 📊"), message: msg + " " + summary(before: monday).detail, duration: 15)
    }

    // 汇总某个周一之前 7 天的数据
    func weekStats(endingBefore monday: Date) -> (total: TimeInterval, days: Int, longest: TimeInterval, breaks: Int) {
        let cal = Calendar.current
        var total: TimeInterval = 0, longest: TimeInterval = 0
        var breaks = 0, activeDays = 0
        for i in 1...7 {
            guard let day = cal.date(byAdding: .day, value: -i, to: monday) else { continue }
            if let d = stats.days[dayFmt.string(from: day)], d.totalActiveSeconds > 0 {
                total += d.totalActiveSeconds
                longest = max(longest, d.longestSessionSeconds)
                breaks += d.breaks
                activeDays += 1
            }
        }
        return (total, activeDays, longest, breaks)
    }

    // MARK: 导出数据

    func exportData() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSSavePanel()
        panel.nameFieldStringValue = L.t("久坐提醒数据-\(todayKey()).json", "UsageReminder-data-\(todayKey()).json")
        panel.begin { resp in
            guard resp == .OK, let url = panel.url else { return }
            try? FileManager.default.copyItem(at: self.statsURL, to: url)
        }
    }

    @objc func openStats() {
        openStatsWindow()
    }

    // 统计已并入控制台：直接打开控制台并切到统计页
    func openStatsWindow() {
        controlCenter.show(actions: { [weak self] m in self?.wireControlCenter(m) }, tab: .stats)
    }

    @objc func openDataFolder() {
        NSWorkspace.shared.open(baseDir)
    }

    @objc func quit() {
        quitApp()
    }

    func quitApp() {
        saveStats()
        NSApplication.shared.terminate(nil)
    }

    // MARK: 配置 / 数据读写

    func loadConfig() {
        guard let data = try? Data(contentsOf: configURL),
              let c = try? JSONDecoder().decode(Config.self, from: data) else {
            saveConfig()
            return
        }
        config = c
        if !c.eyeReminderEnabled { island.cancelEyeReminder() }
        island.display = config.reminderDisplay
        configModDate = try? configURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    func reloadConfigIfChanged() {
        guard let mod = try? configURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { return }
        if configModDate == nil || mod > configModDate! {
            configModDate = mod
            let old = config.rhythm
            loadConfig()
            configureRhythm(previous: old)
            configureWellness()
            log("config reloaded")
        }
    }

    func saveConfig() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? enc.encode(config) else { return }
        try? data.write(to: configURL, options: .atomic)
        configModDate = try? configURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    func loadStats() {
        guard let data = try? Data(contentsOf: statsURL),
              let s = try? JSONDecoder().decode(StatsStore.self, from: data) else { return }
        stats = s
    }

    func saveStats() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? enc.encode(stats) else { return }
        try? data.write(to: statsURL, options: .atomic)
    }

    func log(_ msg: String) {
        if debugMode { FileHandle.standardOutput.write("[\(Date())] \(msg)\n".data(using: .utf8)!) }
    }
}

extension AppDelegate {
    private var quiet: Bool {
        scene.quiet || !config.wellness.weekdays.contains(Calendar.current.component(.weekday,from:Date())) || config.paused || rhythm.paused(Date()) || fullscreenNow || meetingNow || inQuietHours(Date())
    }

    private var night: Bool { scene == .night || config.rhythm.gentle(at: Calendar.current.component(.hour, from: Date())) }

    private func configureRhythm(previous: RhythmSettings?) {
        let options = config.rhythm
        let model = controlCenter.model
        if previous?.shortcuts != options.shortcuts {
            hotKeys.action = { [weak self] code in
                switch Int(code) {
                case kVK_ANSI_B: self?.command("rest")
                case kVK_ANSI_P: self?.command("pause")
                default: self?.openStatsWindow()
                }
            }
            if !hotKeys.configure(options.shortcuts) {
                model.warning = L.t("快捷键已被占用，请先解除冲突。", "A shortcut is unavailable.")
                disableOption(\.shortcuts)
            }
        }
        if previous?.updates != options.updates { updates.configure(options.updates) }
        if previous?.calendar != options.calendar {
            calendarQuiet.reset()
            if options.calendar && !calendarQuiet.authorized {
                if previous == nil {
                    disableOption(\.calendar)
                } else {
                    calendarQuiet.enable { [weak self] granted in
                        guard let self, self.config.rhythm.calendar, !granted else { return }
                        model.warning = L.t("日历未授权，可在系统设置中允许访问。", "Allow Calendar access in System Settings.")
                        self.disableOption(\.calendar)
                    }
                }
            }
        }
    }

    private func disableOption(_ key: WritableKeyPath<RhythmSettings, Bool>) {
        config.rhythm[keyPath: key] = false
        let model = controlCenter.model
        model.isRefreshing = true
        model.rhythm = config.rhythm
        model.isRefreshing = false
        saveConfig()
    }

    private func command(_ name: String) {
        let now = Date()
        guard availability.isAvailable else { return }
        if name.hasPrefix("drink:"), let amount = Int(name.dropFirst(6)) { recordDrink(amount); updateIsland(now); return }
        switch name {
        case "cup": recordDrink(config.wellness.cup); island.dismissDashboard()
        case "undo": recordDrink(nil)
        case "recap": summaryNow()
        case "backup","restore","delete","clearCloud": manageData(name)
        case "free":
            guard rhythm.phase == .ready && focusStart == nil else { return }
            beginFocus(now,free:true)
        case "finishFree":
            guard freeFocus else { return }
            completeFocus(now)
        case "add":
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.applicationBundle]
            panel.canChooseDirectories = false
            panel.directoryURL = URL(fileURLWithPath: "/Applications")
            if panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier,
               !config.rhythm.matches(id) { controlCenter.model.rhythm.apps += ", " + id }
        case "focus":
            guard rhythm.phase == .ready && focusStart == nil else { return }
            beginFocus(now,free:false)
            island.dismissDashboard()
            rhythm.phase = .focus(now.addingTimeInterval(Double(config.rhythm.focusMinutes) * 60))
        case "rest":
            guard !rhythm.resting && !presentationHidden else { return }
            island.clearPresentation()
            strongAlert.close()
            if freeFocus { completeFocus(now) } else { cancelFocus() }
            let long = config.wellness.multiRound && rounds >= 4
            if long { rounds = 0 }
            let end = now.addingTimeInterval(Double(long ? config.wellness.longBreak : config.rhythm.restMinutes) * 60)
            rhythm.phase = .rest(end)
            DispatchQueue.main.asyncAfter(deadline: .now() + end.timeIntervalSince(now)) { [weak self] in
                guard let self, self.availability.isAvailable, self.rhythm.phase == .rest(end) else { return }
                self.finishRest(at: Date())
                self.updateIsland(Date())
            }
            restStarted = now
            island.showStandCountdown(until: end) { [weak self] in
                self?.command("stop")
            }
        case "done":
            finishRest(at: now)
        case "stop":
            guard rhythm.phase != .ready || freeFocus else { return }
            cancelFocus()
            rhythm.phase = .ready
            restStarted = nil
            island.clearPresentation()
        case "pause":
            if rhythm.paused(now) { rhythm.pauseUntil = nil }
            else {
                config.paused.toggle()
                let model = controlCenter.model
                model.isRefreshing = true
                model.paused = config.paused
                model.isRefreshing = false
                saveConfig()
            }
        case "update": updates.check()
        case "settings": toggleSettings()
        default:
            if let minutes = Int(name) { rhythm.pauseUntil = now.addingTimeInterval(Double(minutes) * 60) }
        }
        if quiet && !rhythm.resting { island.clearPresentation(); strongAlert.close() }
        exportSnapshot(force:true)
        if controlCenter.isVisible { fillStats(controlCenter.model) }
        updateIsland(now)
    }

    private func finishRest(at now: Date) {
        if let start = sessionStart { endSession(start: start, end: restStarted ?? now) }
        earliestSessionStart = now
        lastPoll = now
        lastAwakePoll = systemAwakeSeconds()
        rhythm = Rhythm(pauseUntil: rhythm.pauseUntil)
        restStarted = nil
        island.clearPresentation()
        if !quiet && config.breakPraiseEnabled {
            island.showCelebration(title: L.t("休息完成", "Break complete"), message: L.t("新一轮计时已开始", "A fresh start"))
        }
    }

    private func delay(_ key: String) {
        var requests = stats.deferred ?? [:]
        for part in key.split(separator:",") {
            requests[String(part)] = Date().addingTimeInterval(300)
            resetEscalation(String(part))
        }
        stats.deferred = requests
        resetEscalation(key)
        island.dismissReminder()
        strongAlert.close()
        saveStats()
        updateIsland(Date())
    }

    private func updateContext(_ now: Date) {
        let options = config.rhythm
        if options.calendar { calendarQuiet.refresh(at: now) }
        let events = options.calendar ? calendarQuiet.intervals : []
        meetingNow = options.matches(NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
            || Rhythm.busy(at: now, intervals: events)
        let hidden = scene == .presentation || (options.hide && (meetingNow || fullscreenNow))
        if quiet && !rhythm.resting, let key = island.model.pendingKind { delay(key) }
        if hidden != presentationHidden {
            presentationHidden = hidden
            if hidden { island.suspend() }
            else { island.start(enabled: config.islandEnabled) }
        }
        if quiet {
            if !rhythm.resting && island.isPresentingReminder {
                island.clearPresentation()
            }
            strongAlert.close()
        } else if !rhythm.resting && !island.isPresentingReminder && !strongAlert.isShowing,
                  now.timeIntervalSince(lastGap) >= 60, sessionStart != nil,
                  Rhythm.gap(at: now, intervals: events, duration: Double(options.restMinutes) * 60) {
            lastGap = now
            suggestBreak(L.t("会间休息", "Between meetings"))
        }
    }

    private func suggestBreak(_ title: String) {
        island.showReminder(icon: "figure.stand", title: title,
            message: L.t("起身走走，放松肩膀。", "Stand up and relax your shoulders."),
            startRest: { [weak self] in self?.command("rest") }, onAcknowledge: {})
    }

    private func quickMenu() {
        let menu = NSMenu()
        func add(_ title: String, _ action: String) {
            let item = menu.addItem(withTitle: title, action: #selector(handleMenu(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = action
        }
        add(L.t("打开控制台", "Control Center"), "settings")
        add(L.t("站立休息", "Stand break"), "rest")
        add(L.t("喝一杯","Drink") + " · \(config.wellness.cup) ml","cup")
        if rhythm.phase != .ready || freeFocus { add(L.t("取消计时", "Cancel timer"), "stop") }
        menu.addItem(.separator())
        if rhythm.paused(Date()) || config.paused { add(L.t("恢复提醒", "Resume reminders"), "pause") }
        else {
            for minutes in [15, 30, 60] { add(L.t("暂停 \(minutes) 分钟", "Pause for \(minutes)m"), String(minutes)) }
        }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    @objc private func handleMenu(_ item: NSMenuItem) {
        if let name = item.representedObject as? String { command(name) }
    }
}

extension AppDelegate {
    private func configureWellness() {
        let w = config.wellness
        L.language = w.language
        island.theme = w.theme
        island.screenStyles = w.screens
        island.hoverEnabled = w.hover
        island.model.sound = w.sound
        island.model.action = { [weak self] name in self?.command(name) }
        island.refreshStyle()
        controlCenter.appearance()
        if w.statusItem && status == nil {
            status = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
            status?.button?.image = NSImage(systemSymbolName:"leaf",accessibilityDescription:"UsageReminder")
            status?.button?.target = self
            status?.button?.action = #selector(menuClick)
        } else if !w.statusItem, let item = status {
            NSStatusBar.system.removeStatusItem(item)
            status = nil
        }
        controlCenter.model.syncStatus = CloudBridge.available
            ? L.t("每台设备单独显示，最多保留 365 天，不上传任务名。","Per-device totals for up to 365 days. Task names stay local.")
            : L.t("此构建未配置 iCloud 签名。可使用本地备份迁移。","This build has no iCloud entitlement. Local backups are available.")
        cloud.receive = { [weak self] prefs, days in
            guard let self, self.config.wellness.cloud else { return }
            self.controlCenter.model.remoteDays = days
            if let prefs {
                prefs.apply(to:&self.config)
                self.saveConfig()
                self.refreshControls()
            }
        }
        cloud.configure(w.cloud)
        if !w.cloud { controlCenter.model.remoteDays = [:] }
        exportSnapshot(force:true)
    }

    @objc private func menuClick() { quickMenu() }
    private func refreshControls() {
        let m = controlCenter.model
        m.isRefreshing = true
        wireControlCenter(m)
        m.isRefreshing = false
        fillStats(m)
    }
    private func exportSnapshot(force: Bool = false) {
        cloud.push(config,stats.days,force:force)
        let end: Date?
        if case .focus(let date) = rhythm.phase { end = date } else { end = nil }
        guard widgets.ready(force:force) else { return }
        let week = (0...6).reversed().map { offset -> Int in
            let date = Calendar.current.date(byAdding:.day,value:-offset,to:Date()) ?? Date()
            return Int((stats.days[dayFmt.string(from:date)]?.totalActiveSeconds ?? 0)/60)
        }
        widgets.write(today(),goals:config.wellness.goals,end:end,week:week,force:force)
    }
    private func recordDrink(_ ml: Int?) {
        var day = today()
        var entries = day.drinks ?? []
        if let ml {
            guard (1...2000).contains(ml) else { return }
            entries.append(Drink(at:Date(),ml:ml))
            lastWaterAlert = Date()
            stats.sessionWaterAlert = lastWaterAlert
            stats.deferred?["water"] = nil
        } else {
            guard !entries.isEmpty else { return }
            entries.removeLast()
            lastWaterAlert = entries.last?.at
            stats.sessionWaterAlert = lastWaterAlert
        }
        day.drinks = entries
        day.goals = config.wellness.goals
        stats.days[todayKey()] = day
        saveStats()
        fillStats(controlCenter.model)
        exportSnapshot(force:true)
    }
    private func beginFocus(_ now: Date, free: Bool) {
        focusStart = now
        freeFocus = free
        focusTask = String(controlCenter.model.task.prefix(160))
        ambience.play(config.wellness.ambience)
    }
    private func cancelFocus() {
        focusStart = nil
        freeFocus = false
        focusTask = ""
        ambience.stop()
    }
    private func completeFocus(_ end: Date) {
        guard let start = focusStart else { return }
        var d = today()
        var work = d.work ?? []
        work.append(FocusRecord(ended:end,seconds:max(0,end.timeIntervalSince(start)),task:focusTask))
        d.work = work
        d.focus = (d.focus ?? 0) + 1
        if !freeFocus { rounds += 1 }
        stats.days[todayKey()] = d
        cancelFocus()
        rhythm.phase = .ready
        saveStats()
        exportSnapshot(force:true)
    }

    private func remainingWaterMinutes(_ now: Date) -> Int {
        let end = Calendar.current.date(bySettingHour:config.wellness.endHour,minute:0,second:0,of:now) ?? now
        return config.wellness.waterMinutes(config.waterReminderMinutes,day:today(),remainingMinutes:end.timeIntervalSince(now)/60)
    }
    private func upcoming(_ now: Date) -> [UpcomingReminder] {
        let elapsed = continuous(at:now)
        var result: [(Double,String)] = []
        func add(_ key: String, _ label: String, _ target: Int, _ last: Date?) {
            guard target > 0 else { return }
            let initial = Double(target)*60 - elapsed
            let repeatGap = last.map { Double(config.repeatReminderMinutes)*60 - now.timeIntervalSince($0) } ?? 0
            let left = stats.deferred?[key]?.timeIntervalSince(now) ?? max(initial,repeatGap)
            result.append((left,label))
        }
        if scene != .coding {
            add("water",L.t("喝水","Water"),remainingWaterMinutes(now),lastWaterAlert)
            add("stand",L.t("站立","Stand"),config.standReminderMinutes,lastStandAlert)
        }
        if config.eyeReminderEnabled {
            let remaining = stats.deferred?["eye"]?.timeIntervalSince(now) ?? (1200 + (stats.sessionEyeReminderAt ?? 0) - elapsed)
            result.append((remaining,L.t("护眼","Eyes")))
        }
        return result.sorted { $0.0 < $1.0 }.map { UpcomingReminder(title: $0.1, minutes: max(0, Int(ceil($0.0 / 60)))) }
    }

    private func summaryNow() {
        stats.lastRecap = todayKey()
        saveStats()
        controlCenter.show(actions:wireControlCenter,tab:.overview)
        controlCenter.model.showSummary = true
    }

    private func confirm(_ title:String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.alertStyle = .warning
        alert.addButton(withTitle:L.t("取消","Cancel"))
        alert.addButton(withTitle:L.t("确认","Confirm"))
        return alert.runModal() == .alertSecondButtonReturn
    }

    private func manageData(_ name:String) {
        do {
            if name == "backup" {
                let panel = NSSavePanel()
                panel.nameFieldStringValue = "UsageReminder-\(todayKey()).json"
                panel.allowedContentTypes = [.json]
                guard panel.runModal() == .OK, let url = panel.url else { return }
                try JSONEncoder().encode(Backup(config:config,days:stats.days)).write(to:url,options:.atomic)
                return
            }
            if name == "clearCloud" {
                guard confirm(L.t("移除此 Mac 的云端汇总并停止同步？","Remove this Mac’s cloud totals and turn off sync?")) else { return }
                cloud.clear()
                controlCenter.model.wellness.cloud = false
                return
            }
            var days = [String:DayStats]()
            if name == "restore" {
                let panel = NSOpenPanel()
                panel.allowedContentTypes = [.json]
                guard panel.runModal() == .OK, let url = panel.url else { return }
                let backup = try JSONDecoder().decode(Backup.self,from:Data(contentsOf:url))
                guard backup.valid else { throw CocoaError(.fileReadCorruptFile) }
                guard confirm(L.t("替换本机设置和历史记录？","Replace local settings and history?")) else { return }
                var next = backup.config
                next.rhythm.calendar = config.rhythm.calendar
                next.rhythm.updates = config.rhythm.updates
                next.rhythm.shortcuts = config.rhythm.shortcuts
                next.rhythm.meeting = config.rhythm.meeting
                next.wellness.cloud = config.wellness.cloud
                config = next
                days = backup.days
            } else {
                guard name == "delete", confirm(L.t("永久删除所有本地使用记录？已导出的备份和其他设备不受影响。","Permanently erase local history? Exports and other devices are unaffected.")) else { return }
                if config.wellness.cloud { config.wellness.cloud = false; cloud.configure(false) }
            }
            cancelFocus()
            restStarted = nil
            sessionStart = nil
            lastWaterAlert = nil
            lastStandAlert = nil
            controlCenter.model.task = ""
            rhythm = Rhythm()
            earliestSessionStart = Date()
            island.clearPresentation()
            strongAlert.close()
            stats = StatsStore(days:days)
            try JSONEncoder().encode(stats).write(to:statsURL,options:.atomic)
            saveConfig()
            island.display = config.reminderDisplay
            island.applyAppearance(width:config.islandWidth, expandedHeight:config.expandedHeight, earPadding:config.pillPadding,pillHeightTrim:config.pillHeightTrim)
            configureWellness()
            refreshControls()
            if !presentationHidden { island.start(enabled:config.islandEnabled) }
        } catch { controlCenter.model.warning = error.localizedDescription }
    }
}

extension AppDelegate {
    func runShortcut(_ value: String) {
        guard ["cup","rest","focus"].contains(value) else { return }
        command(value)
    }
}
