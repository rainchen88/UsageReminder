import Cocoa
import SwiftUI

// MARK: - 控制台（右键灵动岛打开）
// 今日概览、工作节奏、趋势与偏好设置。
// 左侧导航栏，右侧内容区；窗口位置自动记忆。

enum ControlTab: Int, CaseIterable {
    case general, appearance, reminder, stats, rhythm, overview, goals, history, scenes, privacy

    var title: String {
        switch self {
        case .overview: return L.t("今日概览", "Today")
        case .goals: return L.t("健康目标", "Goals")
        case .history: return L.t("时间轴", "Timeline")
        case .scenes: return L.t("工作场景", "Scenes")
        case .privacy: return L.t("数据与同步", "Data & sync")
        case .general:    return L.t("通用", "General")
        case .appearance: return L.t("外观", "Appearance")
        case .reminder:   return L.t("提醒", "Reminders")
        case .rhythm:     return L.t("工作节奏", "Rhythm")
        case .stats:      return L.t("统计", "Stats")
        }
    }
    var symbolColor: Color {
        switch self {
        case .overview: return .orange
        case .history, .reminder: return .blue
        case .stats, .goals: return .teal
        case .rhythm: return .indigo
        case .scenes: return .purple
        case .general, .privacy: return .secondary
        case .appearance: return .pink
        }
    }
    var icon: String {
        switch self {
        case .overview: return "sun.max"
        case .goals: return "circle.dotted"
        case .history: return "clock"
        case .scenes: return "square.stack.3d.up"
        case .privacy: return "lock.shield"
        case .general:    return "gearshape"
        case .appearance: return "rectangle.expand.vertical"
        case .reminder:   return "bell.badge"
        case .rhythm:     return "timer"
        case .stats:      return "chart.bar"
        }
    }
}

struct UpcomingReminder: Hashable {
    let title: String
    let minutes: Int
    var compact: String { "\(title)  \(minutes)m" }
}

class ControlCenterModel: ObservableObject {
    @Published var rhythm = RhythmSettings() { didSet { if !isRefreshing { saveRhythm() } } }
    @Published var onboarding = false
    @Published var rhythmStatus = ""
    @Published var warning = ""
    @Published var report = WeekSummary(days: [])
    @Published var previous = WeekSummary(days: [])
    var saveRhythm: () -> Void = {}
    var command: (String) -> Void = { _ in }
    var isRefreshing = false   // 从配置同步值时不触发保存

    @Published var tab: ControlTab = .overview
    @Published var wellness = Wellness() { didSet { if !isRefreshing { saveWellness() } } }
    @Published var history: [String:DayStats] = [:]
    @Published var task = ""
    @Published var running = ""
    @Published var search = ""
    @Published var selectedDate = Date()
    @Published var next: [UpcomingReminder] = []
    @Published var resource = ""
    @Published var syncStatus = ""
    @Published var remoteDays = [String:RemoteDay]()
    @Published var currentStart: Date?
    @Published var showSummary = false
    var saveWellness: () -> Void = {}
    var correct: (String,Int) -> Void = { _,_ in }
    var key: (Date) -> String = { _ in "" }
    var onExport: (Int,Int) -> Void = { _,_ in }
    func period(_ count: Int, before: Int = 0) -> Report {
        Report(days: (before..<(before + count)).compactMap { offset in
            Calendar.current.date(byAdding: .day, value: -offset, to: Date()).flatMap { history[key($0)] }
        })
    }

    // 通用
    @Published var paused = false { didSet { changed() } }
    @Published var launchAtLogin = false { didSet { changed() } }
    @Published var islandEnabled = true { didSet { changed() } }
    @Published var waterMinutes = 45 { didSet { changed() } }
    @Published var standMinutes = 60 { didSet { changed() } }
    @Published var repeatMinutes = 15 { didSet { changed() } }
    @Published var breakMinutes = 5 { didSet { changed() } }
    @Published var lockMinutes = 3 { didSet { changed() } }
    @Published var reminderDisplay: ReminderDisplay = .notch { didSet { changed() } }
    @Published var quietPeriods: [[Int]] = [] { didSet { changed() } }
    @Published var escalateReminders = true { didSet { changed() } }
    @Published var breakPraiseEnabled = true { didSet { changed() } }
    @Published var fullscreenPause = true { didSet { changed() } }
    @Published var eyeReminderEnabled = false { didSet { changed() } }
    @Published var weeklyReportEnabled = true { didSet { changed() } }

    // 外观（滑条实时预览）
    @Published var islandWidth: Double = 320 { didSet { changed() } }
    @Published var expandedHeight: Double = 122 { didSet { changed() } }
    @Published var pillHeightTrim = Config.defaultPillHeightTrim { didSet { changed() } }
    @Published var pillPadding: Double = 20 { didSet { changed() } }

    // 提醒
    @Published var reminderStyle: ReminderStyle = .notch { didSet { changed() } }
    @Published var waterTitle = "" { didSet { changed() } }
    @Published var waterMessage = "" { didSet { changed() } }
    @Published var standTitle = "" { didSet { changed() } }
    @Published var standMessage = "" { didSet { changed() } }

    // 统计快照（由 AppDelegate 填充）
    @Published var bars: [DayBar] = []
    @Published var todayStats = DayStats()
    @Published var currentContinuous: TimeInterval = 0
    @Published var weekTotal: TimeInterval = 0

    private func changed() { if !isRefreshing { onChanged() } }

    // 动作回调（由 AppDelegate 接线）
    var onChanged: () -> Void = {}
    var onStylePreview: () -> Void = {}
    var onPreview: (String) -> Void = { _ in }   // water / stand / escalated / celebration / weekly
    var onRefreshStats: () -> Void = {}
    var onOpenDataFolder: () -> Void = {}
    var onExportData: () -> Void = {}
    var onQuit: () -> Void = {}
}

// 原生分段选择器
struct SegmentedOptions: View {
    let title: String
    let options: [(label: String, value: Int)]
    @Binding var value: Int

    var body: some View {
        Picker(title, selection: $value) {
            ForEach(options, id: \.value) { option in
                Text(option.label).tag(option.value)
            }
            if !options.contains(where: { $0.value == value }) {
                Text("\(value)").tag(value)
            }
        }
        .pickerStyle(.segmented)
    }
}

private struct CustomMinutes: View {
    @Binding var value: Int
    @State private var text = ""

    private var validMinutes: Int? {
        guard let minutes = Int(text.trimmingCharacters(in: .whitespaces)), minutes > 0 else { return nil }
        return minutes
    }

    var body: some View {
        HStack(spacing: 8) {
            TextField(L.t("自定义分钟", "Custom minutes"), text: $text)
                .textFieldStyle(.roundedBorder)
                .frame(width: 125)
                .onSubmit(apply)
            Button(L.t("应用", "Apply"), action: apply)
                .disabled(validMinutes == nil)
        }
        .font(.system(size: 12))
        .onAppear { sync() }
        .onChange(of: value) { _, _ in sync() }
    }

    private func apply() {
        if let minutes = validMinutes {
            value = minutes
            sync()
        }
    }

    private func sync() { text = value > 0 ? String(value) : "" }
}

struct ControlCenterView: View {
    @ObservedObject var model: ControlCenterModel

    let quietPresets: [(start: Int, end: Int, zh: String, en: String)] = [
        (12, 14, "午休 12–14 点", "Lunch 12–14"),
        (18, 22, "晚间 18–22 点", "Evening 18–22"),
        (22, 8,  "夜间 22–08 点", "Night 22–08")
    ]

    var body: some View {
        NavigationSplitView {
            sidebar.navigationSplitViewColumnWidth(min: 178, ideal: 208, max: 270)
        } detail: {
            content
                .navigationTitle(model.tab.title)
                .toolbar {
                    ToolbarItemGroup(placement: .primaryAction) {
                        if model.tab == .overview {
                            Button { model.command("recap") } label: {
                                Label(L.t("结束今天", "End day"), systemImage: "moon.stars")
                            }.help(L.t("结束今天并查看总结", "End day and view summary"))
                        }
                        Button { model.onRefreshStats() } label: {
                            Label(L.t("刷新", "Refresh"), systemImage: "arrow.clockwise")
                        }.help(L.t("刷新统计", "Refresh stats"))
                    }
                }
        }
        .navigationSplitViewStyle(.balanced)
        .onChange(of: model.tab) { _, _ in model.onRefreshStats() }
        .sheet(isPresented: $model.showSummary) { summarySheet }
    }

    private func links(_ tabs: [ControlTab], _ title: String) -> some View {
        let results = tabs.filter { filteredTabs.contains($0) }
        return Group {
            if !results.isEmpty {
                Section(title) {
                    ForEach(results, id: \.self) { tab in
                        Label {
                            Text(tab.title)
                        } icon: {
                            Image(systemName: tab.icon).symbolVariant(.fill).foregroundStyle(tab.symbolColor)
                        }.tag(tab)
                    }
                }
            }
        }
    }

    private var sidebar: some View {
        List(selection: Binding<ControlTab?>(
            get: { model.tab },
            set: { if let tab = $0 { model.tab = tab } }
        )) {
            links([.overview, .history, .stats], L.t("概览", "Overview"))
            links([.goals, .rhythm, .scenes], L.t("计划", "Plan"))
            links([.general, .appearance, .reminder, .privacy], L.t("设置", "Settings"))
        }
        .listStyle(.sidebar)
        .searchable(text: $model.search, placement: .sidebar, prompt: L.t("搜索设置", "Search settings"))
        .overlay {
            if filteredTabs.isEmpty { Text(L.t("未找到相关设置", "No matches")).foregroundStyle(.secondary) }
        }
        .safeAreaInset(edge: .bottom, alignment: .leading) {
            HStack(spacing: 7) {
                Circle().fill(model.paused ? Color.secondary : .green).frame(width: 7, height: 7)
                Text(model.paused ? L.t("已暂停", "Paused") : L.t("正在运行", "Running"))
                    .font(.callout).foregroundStyle(.secondary)
            }.padding(16)
        }
    }

    @ViewBuilder private var content: some View {
        if [.general, .appearance, .reminder, .rhythm, .scenes, .privacy].contains(model.tab) {
            Form {
                if !model.warning.isEmpty { Text(model.warning).foregroundStyle(.orange) }
                switch model.tab {
                case .appearance: themePage; appearancePage
                case .reminder: reminderPage
                case .rhythm: focusOptions; rhythmPage
                case .scenes: scenesPage
                case .privacy: dataPage
                default: preferences; generalPage
                }
            }.formStyle(.grouped).toggleStyle(.switch).id(model.tab)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !model.warning.isEmpty { Text(model.warning).foregroundStyle(.orange) }
                    switch model.tab {
                    case .overview: overview
                    case .goals: goalsPage
                    case .history: timelinePage
                    case .stats: statsPage; Trends(model: model)
                    case .general, .appearance, .reminder, .rhythm, .scenes, .privacy: EmptyView()
                    }
                }
                .frame(maxWidth: 820, alignment: .leading)
                .padding(.horizontal, 26).padding(.vertical, 20)
                .frame(maxWidth: .infinity)
            }.id(model.tab).toggleStyle(.switch)
                .background(Color(nsColor: .windowBackgroundColor))
        }
    }

    // MARK: 通用

    @ViewBuilder var generalPage: some View {
        Section(L.t("启动与显示", "Startup & display")) {
            Toggle(L.t("暂停提醒", "Pause reminders"), isOn: $model.paused)
            Toggle(L.t("开机自动启动", "Launch at login"), isOn: $model.launchAtLogin)
            Toggle(L.t("灵动岛常驻显示", "Always-on island"), isOn: $model.islandEnabled)

        }
        Section(L.t("智能行为", "Smart behavior")) {
            Toggle(L.t("提醒被忽略后逐渐加强", "Escalate ignored reminders"), isOn: $model.escalateReminders)
            Toggle(L.t("休息打卡鼓励", "Break celebration"), isOn: $model.breakPraiseEnabled)
            Toggle(L.t("全屏时自动免打扰（会议/视频）", "Auto quiet when fullscreen"), isOn: $model.fullscreenPause)
            Toggle(L.t("每周一健康报告", "Weekly report on Mondays"), isOn: $model.weeklyReportEnabled)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Toggle(L.t("20-20-20 护眼提醒", "20-20-20 eye break"), isOn: $model.eyeReminderEnabled)
                    Spacer()
                    Button(L.t("预览", "Preview")) { model.onPreview("eye") }
                }
                Text(L.t("每用屏 20 分钟，提醒你看向约 6 米外 20 秒。",
                         "Every 20 minutes of screen time, look about 20 feet away for 20 seconds."))
                    .font(.caption)
                    .foregroundStyle(.primary.opacity(0.55))
            }

        }
        Section(L.t("提醒阈值", "Thresholds")) {
            Group {
                SegmentedOptions(title: L.t("喝水提醒（分钟）", "Water reminder (min)"),
                            options: [(L.t("关", "Off"), 0), ("30", 30), ("45", 45), ("60", 60), ("90", 90)],
                            value: $model.waterMinutes)
                CustomMinutes(value: $model.waterMinutes)
                SegmentedOptions(title: L.t("站立提醒（分钟）", "Stand reminder (min)"),
                            options: [(L.t("关", "Off"), 0), ("20", 20), ("30", 30), ("45", 45), ("60", 60), ("75", 75), ("90", 90)],
                            value: $model.standMinutes)
                CustomMinutes(value: $model.standMinutes)
                SegmentedOptions(title: L.t("重复提醒间隔（分钟）", "Repeat every (min)"),
                            options: [("10", 10), ("15", 15), ("20", 20), ("30", 30)],
                            value: $model.repeatMinutes)
                CustomMinutes(value: $model.repeatMinutes)
                SegmentedOptions(title: L.t("休息判定：无操作多久算休息（分钟）", "Break threshold (idle min)"),
                            options: [("3", 3), ("5", 5), ("8", 8), ("10", 10)],
                            value: $model.breakMinutes)
                SegmentedOptions(title: L.t("锁屏或睡眠多久算休息（分钟）", "Lock or sleep break threshold (min)"),
                            options: [("1", 1), ("3", 3), ("5", 5), ("10", 10)],
                            value: $model.lockMinutes)
                CustomMinutes(value: $model.lockMinutes)
            }

        }
        Section(L.t("免打扰时段（可多选）", "Quiet hours (multi-select)")) {
            ForEach(quietPresets, id: \.start) { p in
                let pair = [p.start, p.end]
                Toggle(L.t(p.zh, p.en), isOn: Binding(
                    get: { model.quietPeriods.contains(pair) },
                    set: { enabled in
                        var periods = model.quietPeriods.filter { $0 != pair }
                        if enabled { periods.append(pair) }
                        model.quietPeriods = periods
                    }))
            }
        }
        Section {
            HStack(spacing: 16) {
                Button(L.t("导出数据…", "Export…")) { model.onExportData() }
                Button(L.t("数据文件夹", "Data folder")) { model.onOpenDataFolder() }
                Spacer()
                Button(L.t("退出", "Quit")) { model.onQuit() }
                    .foregroundStyle(.red.opacity(0.9))
            }

        }
    }

    // MARK: 外观

    var appearancePage: some View {
        let screen = model.capsuleScreen
        let minimum = screen?.capsuleMinimum ?? 240
        let custom = screen.map { model.wellness.screens[$0.preferenceID] != nil } ?? false
        let scope = custom ? (screen?.localizedName ?? "") : L.t("全局", "Global")
        return Section(L.t("灵动岛尺寸", "Island dimensions") + " · " + scope) {
            dimension(L.t("胶囊宽度", "Capsule width"), model.capsuleWidth, minimum...max(minimum + 5, 560), step: 5)
            if minimum > 240 {
                Text(L.t("为避开摄像头，最小宽度为 \(Int(minimum)) pt。窄胶囊会自动减小内容边距。",
                         "Minimum width is \(Int(minimum)) pt to clear the camera. Padding adapts to narrower widths."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            dimension(L.t("展开看板高度", "Expanded height"), $model.expandedHeight, 90...200, step: 2)
            dimension(L.t("内容边距", "Edge padding"), $model.pillPadding, 8...100, step: 2)
            dimension(L.t("刘海高度微调", "Height reduction"), model.capsuleTrim, Config.pillHeightTrimRange, step: 1)
            HStack {
                Text(L.t("高度微调为 0 时与菜单栏齐平。", "Set reduction to 0 to align with the menu bar."))
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button(L.t("恢复默认尺寸", "Reset size")) {
                    model.capsuleWidth.wrappedValue = 320
                    model.expandedHeight = 122
                    model.pillPadding = 20
                    model.capsuleTrim.wrappedValue = Config.defaultPillHeightTrim
                }
            }
        }
    }

    private func dimension(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, step: Double) -> some View {
        LabeledContent(title) {
            Slider(value: Binding(get: { value.wrappedValue }, set: { value.wrappedValue = ($0 / step).rounded() * step }), in: range)
                .frame(maxWidth: 250).accessibilityLabel(title)
            Text("\(Int(value.wrappedValue)) pt").monospacedDigit().foregroundStyle(.secondary)
                .frame(width: 58, alignment: .trailing)
        }
    }

    // MARK: 提醒（方式 + 文案 + 预览）

    @ViewBuilder var reminderPage: some View {
        Section(L.t("提醒方式", "Reminder style")) {
            SegmentedOptions(title: L.t("样式", "Style"),
                        options: [(L.t("灵动岛", "Island"), 0), (L.t("强提醒", "Alert"), 1), (L.t("通知", "Banner"), 2)],
                        value: Binding(
                            get: { model.reminderStyle == .notch ? 0 : (model.reminderStyle == .strong ? 1 : 2) },
                            set: { model.reminderStyle = $0 == 0 ? .notch : ($0 == 1 ? .strong : .gentle)
                                   model.onStylePreview() }))

            Picker(L.t("提醒显示器", "Reminder display"), selection: $model.reminderDisplay) {
                Text(L.t("刘海屏优先", "Prefer notch display")).tag(ReminderDisplay.notch)
                Text(L.t("系统主显示器", "Primary display")).tag(ReminderDisplay.primary)
                Text(L.t("鼠标所在显示器", "Display under pointer")).tag(ReminderDisplay.pointer)
            }
            Text(L.t("适用于灵动岛和强提醒。通知由 macOS 放置。",
                     "Applies to Island and Alert. macOS places notification banners."))
                .font(.caption)
                .foregroundStyle(.primary.opacity(0.55))

        }
        Section(L.t("自定义文案（留空用默认，正文支持 {分钟} 占位符）",
                                   "Custom text (blank = default; {分钟} = minutes)")) {
            customTextEditor(kindTitle: L.t("喝水提醒", "Water"),
                             title: $model.waterTitle, message: $model.waterMessage,
                             defaultTitle: L.t("喝口水吧 💧", "Drink some water 💧"),
                             defaultMessage: L.t("已连续使用 {分钟} 分钟。…", "Active for {分钟} minutes. …"))
            customTextEditor(kindTitle: L.t("站立提醒", "Stand"),
                             title: $model.standTitle, message: $model.standMessage,
                             defaultTitle: L.t("该起来活动了 🧍", "Time to stand up 🧍"),
                             defaultMessage: L.t("已连续使用 {分钟} 分钟。…", "Active for {分钟} minutes. …"))

        }
        Section(L.t("预览提醒", "Preview reminders")) {
            HStack(spacing: 8) {
                previewButton("drop.fill", L.t("喝水", "Water"), "water")
                previewButton("figure.stand", L.t("站立", "Stand"), "stand")
                previewButton("exclamationmark.triangle.fill", L.t("升级版", "Escalated"), "escalated")
            }
            HStack(spacing: 8) {
                previewButton("checkmark.circle.fill", L.t("休息打卡", "Break"), "celebration")
                previewButton("chart.bar.doc.horizontal", L.t("周报", "Weekly"), "weekly")
            }
        }
    }

    func customTextEditor(kindTitle: String, title: Binding<String>, message: Binding<String>,
                          defaultTitle: String, defaultMessage: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(kindTitle)
                .font(.system(size: 12))
                .foregroundStyle(.primary.opacity(0.55))
            TextField(defaultTitle, text: title)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12))
            TextField(defaultMessage, text: message)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12))
        }
    }

    func previewButton(_ icon: String, _ label: String, _ kind: String) -> some View {
        Button { model.onPreview(kind) } label: { Label(label, systemImage: icon) }
            .buttonStyle(.bordered)
    }

    // MARK: 统计

    var statsPage: some View {
        VStack(alignment: .leading, spacing: 12) {
            reportCard
            StatsView(days: model.bars, today: model.todayStats,
                      currentContinuous: model.currentContinuous, weekTotal: model.weekTotal)
                .panelStyle()
        }
    }
}

// MARK: - 窗口控制器

class ControlCenterController {
    let model = ControlCenterModel()
    private var window: NSWindow?

    var isVisible: Bool { window?.isVisible ?? false }

    func toggle(actions wire: (ControlCenterModel) -> Void) {
        isVisible ? close() : show(actions: wire)
    }

    func show(actions wire: (ControlCenterModel) -> Void, tab: ControlTab? = nil) {
        model.isRefreshing = true
        wire(model)
        if let tab = tab { model.tab = tab }
        model.isRefreshing = false
        model.onRefreshStats()

        if window == nil {
            let view = ControlCenterView(model: model)
            let hosting = NSHostingController(rootView: view)
            let size = NSSize(width: 1000, height: 720)
            hosting.view.frame = NSRect(origin: .zero, size: size)
            let win = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                               styleMask: [.titled, .closable, .miniaturizable, .resizable],
                               backing: .buffered, defer: false)
            win.contentViewController = hosting
            win.title = model.tab.title
            win.toolbarStyle = .unified
            win.backgroundColor = .windowBackgroundColor
            win.contentMinSize = NSSize(width: 860, height: 530)

            win.isReleasedWhenClosed = false
            win.setFrameAutosaveName("UsageReminderControlCenter")
            if !win.setFrameUsingName("UsageReminderControlCenter") { win.center() }
            self.window = win
        }
        appearance()
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
    }

    func appearance() {
        let style = model.wellness.appearance
        window?.appearance = style == "system" ? nil : NSAppearance(named: style == "dark" ? .darkAqua : .aqua)
    }
    func close() { window?.close() }
}

extension ControlCenterView {
    @ViewBuilder var rhythmPage: some View {
        Section(L.t("专注与休息", "Focus and breaks")) {
            Text(model.rhythmStatus).foregroundStyle(.secondary)
            HStack {
                Button(L.t("开始专注", "Focus")) { model.command("focus") }
                Button(L.t("站立休息", "Stand break")) { model.command("rest") }
                Button(L.t("结束计时", "Cancel timer")) { model.command("stop") }
            }
            Stepper(L.t("专注 \(model.rhythm.focusMinutes) 分钟", "Focus · \(model.rhythm.focusMinutes) min"),
                    value: $model.rhythm.focusMinutes, in: 5...120, step: 5)
            Stepper(L.t("站立休息 \(model.rhythm.restMinutes) 分钟", "Stand break · \(model.rhythm.restMinutes) min"),
                    value: $model.rhythm.restMinutes, in: 1...15)
            HStack {
                Text(L.t("专注 / 休息预设", "Focus / break presets"))
                ForEach([15, 25, 50], id: \.self) { minutes in
                    let rest = minutes == 50 ? 10 : (minutes == 25 ? 5 : 2)
                    Button("\(minutes) + \(rest) min") {
                        var settings = model.rhythm
                        settings.focusMinutes = minutes
                        settings.restMinutes = rest
                        model.rhythm = settings
                    }
                }
            }
            Toggle(L.t("护眼开启时，将无操作 20 秒视为眼睛休息", "With eye reminders on, count 20 s of inactivity as an eye break"), isOn: $model.rhythm.smartEyes)
            Picker(L.t("灵动岛", "Island"), selection: $model.rhythm.style) {
                Text(L.t("标准", "Standard")).tag(CapsuleStyle.standard)
                Text(L.t("极简", "Minimal")).tag(CapsuleStyle.minimal)
                Text(L.t("进度环", "Ring")).tag(CapsuleStyle.ring)
                Text(L.t("数字", "Digits")).tag(CapsuleStyle.digits)
            }.pickerStyle(.segmented)
        }
        Section(L.t("免打扰", "Quiet mode")) {
            Toggle(L.t("指定应用在前台时静音", "Silence when these apps are frontmost"), isOn: $model.rhythm.meeting)
            if model.rhythm.meeting {
                TextField(L.t("应用标识，用逗号分隔", "Comma-separated bundle IDs"), text: $model.rhythm.apps)
                Button(L.t("添加应用…", "Add application…")) { model.command("add") }
            }
            Toggle(L.t("根据日历忙碌时间静音，在会间建议休息", "Silence during busy events and suggest breaks between them"), isOn: $model.rhythm.calendar)
            Toggle(L.t("以上免打扰或全屏免打扰时隐藏灵动岛", "Hide island during app, calendar or fullscreen quiet mode"), isOn: $model.rhythm.hide)
            Toggle(L.t("深夜关怀 · 22–07 点静音并降低提醒强度", "Quiet, gentle reminders from 10 pm to 7 am"), isOn: $model.rhythm.night)
        }
        Section(L.t("快捷键与更新", "Shortcuts and updates")) {
            Toggle(L.t("全局快捷键 · ⌃⌥⌘ B 休息 / P 暂停或恢复 / S 统计", "Global ⌃⌥⌘ B rest / P pause or resume / S stats"), isOn: $model.rhythm.shortcuts)
            Toggle(L.t("自动检查 GitHub 更新", "Check GitHub for updates automatically"), isOn: $model.rhythm.updates)
            Button(L.t("检查更新…", "Check for updates…")) { model.command("update") }
        }
    }

    var reportCard: some View {
        let report = model.report
        return VStack(alignment: .leading, spacing: 8) {
            Label(L.t("最近 7 天", "Last 7 days"), systemImage: "chart.line.uptrend.xyaxis").font(.headline)
            if let score = report.timely {
                ProgressView(value: Double(score), total: 100) {
                    Text(L.t("休息按时分 · \(score) / 100", "On-time score · \(score) / 100"))
                }.tint(.teal)
            }
            Text(report.detail).monospacedDigit()
            if let rate = report.timely, let old = model.previous.timely {
                Text(L.t("比前 7 天变化 \(rate - old) 个百分点", "Change vs previous week: \(rate - old) percentage points"))
            }
            if let hour = report.peak {
                Text(L.t("最常错过站立休息的时段：\(hour) 点", "Most missed stand breaks around \(hour):00"))
            }
            if report.streak > 0 {
                Label(L.t("最佳连续按时休息 \(report.streak) 次", "Best on-time streak · \(report.streak)"), systemImage: "medal.fill").foregroundStyle(.teal)
            }
            if report.eyes >= 5 { Label(L.t("护眼达人 · 完成 5 次", "Eye care · 5 breaks"), systemImage: "eye.fill").foregroundStyle(.teal) }
            Text(L.t("按时率仅统计有站立目标且已结束的时段，允许延后 5 分钟。", "Based on completed sessions with a stand target and a 5-minute grace period.")).font(.caption).foregroundStyle(.secondary)
        }
        .panelStyle()
    }
}
