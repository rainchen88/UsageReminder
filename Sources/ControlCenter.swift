import Cocoa
import SwiftUI

// MARK: - 控制台（右键灵动岛打开）
// 独立黑色管理窗口：设置 + 外观 + 提醒预览 + 数据统计 四页合一。
// 左侧导航栏，右侧内容区；窗口位置自动记忆。

enum ControlTab: Int, CaseIterable {
    case general, appearance, reminder, stats, rhythm

    var title: String {
        switch self {
        case .general:    return L.t("通用", "General")
        case .appearance: return L.t("外观", "Appearance")
        case .reminder:   return L.t("提醒", "Reminders")
        case .rhythm:     return L.t("工作节奏", "Rhythm")
        case .stats:      return L.t("统计", "Stats")
        }
    }
    var icon: String {
        switch self {
        case .general:    return "gearshape"
        case .appearance: return "rectangle.expand.vertical"
        case .reminder:   return "bell.badge"
        case .rhythm:     return "timer"
        case .stats:      return "chart.bar"
        }
    }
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

    @Published var tab: ControlTab = .general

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

// 胶囊选项行（单选）
struct OptionPills: View {
    let title: String
    let options: [(label: String, value: Int)]
    @Binding var value: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.55))
            HStack(spacing: 6) {
                ForEach(options, id: \.value) { opt in
                    Button(action: { value = opt.value }) {
                        Text(opt.label)
                            .font(.system(size: 12, weight: value == opt.value ? .semibold : .regular))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5)
                            .background(value == opt.value ? Color.white.opacity(0.22) : Color.white.opacity(0.07))
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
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

// 分区标题
struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white.opacity(0.45))
            .textCase(nil)
    }
}

struct ControlCenterView: View {
    @ObservedObject var model: ControlCenterModel

    let quietPresets: [(start: Int, end: Int, zh: String, en: String)] = [
        (12, 14, "午休 12–14 点", "Lunch 12–14"),
        (18, 22, "晚间 18–22 点", "Evening 18–22"),
        (22, 8,  "夜间 22–08 点", "Night 22–08")
    ]

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle().fill(Color.white.opacity(0.1)).frame(width: 1)
            content
        }
        .background(Color(white: 0.07))
    }

    // MARK: 左侧导航

    var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: "figure.seated.side")
                    .foregroundStyle(.teal)
                Text(L.t("久坐提醒", "UsageReminder"))
                    .font(.system(size: 13, weight: .bold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.top, 16)
            .padding(.bottom, 12)

            ForEach(ControlTab.allCases, id: \.rawValue) { t in
                Button(action: {
                    model.tab = t
                    if t == .stats { model.onRefreshStats() }
                }) {
                    HStack(spacing: 8) {
                        Image(systemName: t.icon)
                            .frame(width: 16)
                        Text(t.title)
                            .font(.system(size: 13, weight: model.tab == t ? .semibold : .regular))
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(model.tab == t ? Color.white.opacity(0.14) : Color.clear)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .contentShape(Rectangle())   // 整行都可点击，不必精准点中文字
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 8)
            }
            Spacer()
        }
        .frame(width: 168)
        .background(Color(white: 0.1))
    }

    // MARK: 右侧内容

    var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                switch model.tab {
                case .general:    generalPage
                case .appearance: appearancePage
                case .reminder:   reminderPage
                case .stats:      statsPage
                case .rhythm:     rhythmPage
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: 通用

    var generalPage: some View {
        Group {
            SectionTitle(text: L.t("开关", "Switches"))
            Toggle(L.t("暂停提醒", "Pause reminders"), isOn: $model.paused)
            Toggle(L.t("开机自动启动", "Launch at login"), isOn: $model.launchAtLogin)
            Toggle(L.t("灵动岛常驻显示", "Always-on island"), isOn: $model.islandEnabled)

            Divider().background(.white.opacity(0.15))

            SectionTitle(text: L.t("智能行为", "Smart behavior"))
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
                    .foregroundStyle(.white.opacity(0.55))
            }

            Divider().background(.white.opacity(0.15))

            SectionTitle(text: L.t("提醒阈值", "Thresholds"))
            Group {
                OptionPills(title: L.t("喝水提醒（分钟）", "Water reminder (min)"),
                            options: [(L.t("关", "Off"), 0), ("30", 30), ("45", 45), ("60", 60), ("90", 90)],
                            value: $model.waterMinutes)
                CustomMinutes(value: $model.waterMinutes)
                OptionPills(title: L.t("站立提醒（分钟）", "Stand reminder (min)"),
                            options: [(L.t("关", "Off"), 0), ("20", 20), ("30", 30), ("45", 45), ("60", 60), ("75", 75), ("90", 90)],
                            value: $model.standMinutes)
                CustomMinutes(value: $model.standMinutes)
                OptionPills(title: L.t("重复提醒间隔（分钟）", "Repeat every (min)"),
                            options: [("10", 10), ("15", 15), ("20", 20), ("30", 30)],
                            value: $model.repeatMinutes)
                CustomMinutes(value: $model.repeatMinutes)
                OptionPills(title: L.t("休息判定：无操作多久算休息（分钟）", "Break threshold (idle min)"),
                            options: [("3", 3), ("5", 5), ("8", 8), ("10", 10)],
                            value: $model.breakMinutes)
                OptionPills(title: L.t("锁屏或睡眠多久算休息（分钟）", "Lock or sleep break threshold (min)"),
                            options: [("1", 1), ("3", 3), ("5", 5), ("10", 10)],
                            value: $model.lockMinutes)
                CustomMinutes(value: $model.lockMinutes)
            }

            Divider().background(.white.opacity(0.15))

            SectionTitle(text: L.t("免打扰时段（可多选）", "Quiet hours (multi-select)"))
            HStack(spacing: 6) {
                ForEach(quietPresets, id: \.start) { p in
                    let on = model.quietPeriods.contains([p.start, p.end])
                    Button(action: {
                        if let idx = model.quietPeriods.firstIndex(of: [p.start, p.end]) {
                            model.quietPeriods.remove(at: idx)
                        } else {
                            model.quietPeriods.append([p.start, p.end])
                        }
                    }) {
                        Text(L.t(p.zh, p.en))
                            .font(.system(size: 12, weight: on ? .semibold : .regular))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5)
                            .background(on ? Color.white.opacity(0.22) : Color.white.opacity(0.07))
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider().background(.white.opacity(0.15))

            HStack(spacing: 16) {
                Button(L.t("导出数据…", "Export…")) { model.onExportData() }
                Button(L.t("数据文件夹", "Data folder")) { model.onOpenDataFolder() }
                Spacer()
                Button(L.t("退出", "Quit")) { model.onQuit() }
                    .foregroundStyle(.red.opacity(0.9))
            }
            .font(.system(size: 12))
            .foregroundStyle(.white.opacity(0.85))
            .buttonStyle(.plain)
        }
        .foregroundStyle(.white)
    }

    // MARK: 外观

    var appearancePage: some View {
        Group {
            SectionTitle(text: L.t("灵动岛尺寸（拖动实时预览）", "Island size (live preview)"))

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(L.t("胶囊宽度", "Capsule width"))
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.55))
                    Spacer()
                    Text("\(Int(model.islandWidth)) pt")
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundStyle(.white)
                }
                Slider(value: $model.islandWidth, in: 240...560, step: 5)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(L.t("展开看板高度", "Expanded height"))
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.55))
                    Spacer()
                    Text("\(Int(model.expandedHeight)) pt")
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundStyle(.white)
                }
                Slider(value: $model.expandedHeight, in: 90...200, step: 2)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(L.t("文字离左右边缘距离", "Edge padding"))
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.55))
                    Spacer()
                    Text("\(Int(model.pillPadding)) pt")
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundStyle(.white)
                }
                Slider(value: $model.pillPadding, in: 8...100, step: 2)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(L.t("刘海胶囊高度微调", "Notch capsule height adjustment"))
                        .foregroundStyle(.white.opacity(0.55))
                    Spacer()
                    Text(model.pillHeightTrim == 0
                         ? L.t("齐平", "Flush") : "−\(Int(model.pillHeightTrim)) pt")
                        .monospacedDigit()
                }
                .font(.system(size: 12))
                Slider(value: $model.pillHeightTrim, in: Config.pillHeightTrimRange, step: 1)
                    .accessibilityLabel(L.t("缩短刘海胶囊的点数", "Notch capsule height reduction in points"))
            }

            HStack {
                Button(L.t("恢复默认尺寸", "Reset size")) {
                    model.islandWidth = 320
                    model.expandedHeight = 122
                    model.pillPadding = 20
                    model.pillHeightTrim = Config.defaultPillHeightTrim
                }
                .buttonStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.85))
                Spacer()
            }

            Text(L.t("缩短高度可让刘海两侧的胶囊更薄。宽度越宽，两侧内容越宽松。",
                     "Reduce the height for a slimmer capsule beside the notch. A wider capsule gives the side content more room."))
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.4))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: 提醒（方式 + 文案 + 预览）

    var reminderPage: some View {
        Group {
            SectionTitle(text: L.t("提醒方式", "Reminder style"))
            OptionPills(title: "",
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
                .foregroundStyle(.white.opacity(0.55))

            Divider().background(.white.opacity(0.15))

            SectionTitle(text: L.t("自定义文案（留空用默认，正文支持 {分钟} 占位符）",
                                   "Custom text (blank = default; {分钟} = minutes)"))
            customTextEditor(kindTitle: L.t("喝水提醒", "Water"),
                             title: $model.waterTitle, message: $model.waterMessage,
                             defaultTitle: L.t("喝口水吧 💧", "Drink some water 💧"),
                             defaultMessage: L.t("已连续使用 {分钟} 分钟。…", "Active for {分钟} minutes. …"))
            customTextEditor(kindTitle: L.t("站立提醒", "Stand"),
                             title: $model.standTitle, message: $model.standMessage,
                             defaultTitle: L.t("该起来活动了 🧍", "Time to stand up 🧍"),
                             defaultMessage: L.t("已连续使用 {分钟} 分钟。…", "Active for {分钟} minutes. …"))

            Divider().background(.white.opacity(0.15))

            SectionTitle(text: L.t("效果预览（点一下，真实弹一次）", "Preview (fires a real one)"))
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
        .foregroundStyle(.white)
    }

    func customTextEditor(kindTitle: String, title: Binding<String>, message: Binding<String>,
                          defaultTitle: String, defaultMessage: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(kindTitle)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.55))
            TextField(defaultTitle, text: title)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12))
            TextField(defaultMessage, text: message)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12))
        }
    }

    func previewButton(_ icon: String, _ label: String, _ kind: String) -> some View {
        Button(action: { model.onPreview(kind) }) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                Text(label)
                    .font(.system(size: 12, weight: .medium))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color.white.opacity(0.08))
            .foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: 统计

    var statsPage: some View {
        VStack(alignment: .leading, spacing: 12) {
            reportCard
            StatsView(days: model.bars, today: model.todayStats,
                      currentContinuous: model.currentContinuous, weekTotal: model.weekTotal)
            HStack {
                Button(action: { model.onRefreshStats() }) {
                    Label(L.t("刷新", "Refresh"), systemImage: "arrow.clockwise")
                        .font(.system(size: 12))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(0.85))
                Spacer()
            }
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
            let hosting = NSHostingView(rootView: view)
            let size = NSSize(width: 780, height: 560)
            hosting.frame = NSRect(origin: .zero, size: size)
            let win = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                               styleMask: [.titled, .closable, .miniaturizable],
                               backing: .buffered, defer: false)
            win.contentView = hosting
            win.title = L.t("久坐提醒 · 控制台", "UsageReminder · Control Center")
            win.titlebarAppearsTransparent = true
            win.backgroundColor = NSColor(white: 0.07, alpha: 1)
            win.appearance = NSAppearance(named: .darkAqua)
            win.isReleasedWhenClosed = false
            win.setFrameAutosaveName("UsageReminderControlCenter")
            if !win.setFrameUsingName("UsageReminderControlCenter") { win.center() }
            self.window = win
        }
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
    }

    func close() { window?.close() }
}

extension ControlCenterView {
    var rhythmPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            if model.onboarding {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L.t("欢迎使用久坐提醒", "Welcome to UsageReminder")).font(.title2.bold())
                    Text(L.t("计时已自动开始。左键查看今日数据，右键暂停或打开控制台。在「通用」调整提醒间隔、开启护眼。", "Tracking has started. Click the island for today's stats, right-click to pause or open Control Center. Adjust intervals and enable eye breaks in General."))
                    Button(L.t("知道了", "Got it")) { model.onboarding = false }
                }.padding().background(.teal.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
            }
            Label(L.t("安排一次专注，或随时开始休息", "Start a focus session or take a break"),
                  systemImage: "timer").font(.headline)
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
            Divider()
            Text(L.t("免打扰", "Quiet mode")).font(.headline)
            Toggle(L.t("指定应用在前台时静音", "Silence when these apps are frontmost"), isOn: $model.rhythm.meeting)
            if model.rhythm.meeting {
                TextField(L.t("应用标识，用逗号分隔", "Comma-separated bundle IDs"), text: $model.rhythm.apps)
                Button(L.t("添加应用…", "Add application…")) { model.command("add") }
            }
            Toggle(L.t("根据日历忙碌时间静音，在会间建议休息", "Silence during busy events and suggest breaks between them"), isOn: $model.rhythm.calendar)
            Toggle(L.t("以上免打扰或全屏免打扰时隐藏灵动岛", "Hide island during app, calendar or fullscreen quiet mode"), isOn: $model.rhythm.hide)
            Toggle(L.t("深夜关怀 · 22–07 点静音并降低提醒强度", "Quiet, gentle reminders from 10 pm to 7 am"), isOn: $model.rhythm.night)
            Divider()
            Toggle(L.t("全局快捷键 · ⌃⌥⌘ B 休息 / P 暂停或恢复 / S 统计", "Global ⌃⌥⌘ B rest / P pause or resume / S stats"), isOn: $model.rhythm.shortcuts)
            Toggle(L.t("自动检查 GitHub 更新", "Check GitHub for updates automatically"), isOn: $model.rhythm.updates)
            Button(L.t("检查更新…", "Check for updates…")) { model.command("update") }
            if !model.warning.isEmpty { Text(model.warning).foregroundStyle(.orange) }
        }.toggleStyle(.switch)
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
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
    }
}
