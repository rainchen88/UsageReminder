import Foundation

// MARK: - 本地化（跟随系统语言）

enum L {
    // 语言判定：优先 AppleLanguages（支持 -AppleLanguages 启动参数覆盖），回退系统首选语言
    static var language = "system"
    static var isZh: Bool { language == "system" ? systemChinese : language == "zh" }
    static let systemChinese: Bool = {
        let langs = UserDefaults.standard.stringArray(forKey: "AppleLanguages") ?? Locale.preferredLanguages
        guard let first = langs.first else {
            return Locale.current.language.languageCode?.identifier == "zh"
        }
        return first.hasPrefix("zh")
    }()
    static func t(_ zh: String, _ en: String) -> String { isZh ? zh : en }
}

// MARK: - 配置

// 提醒方式：notch（灵动岛胶囊）/ strong（弹窗强提醒）/ gentle（普通通知）
enum ReminderDisplay: String, Codable, CaseIterable {
    case notch, primary, pointer
}

enum ReminderStyle: String, Codable {
    case notch, strong, gentle
}

struct Config: Codable {
    var waterReminderMinutes: Int = 45   // 喝水提醒阈值（0 = 关闭）
    var standReminderMinutes: Int = 60   // 站立提醒阈值（0 = 关闭）
    var lockResetMinutes: Int = 3
    var reminderDisplay: ReminderDisplay = .notch
    var breakResetMinutes: Int = 5       // 无操作多久算「已休息」
    var repeatReminderMinutes: Int = 15  // 未休息时每隔多久重复提醒
    var quietPeriods: [[Int]] = []       // 免打扰时段列表，如 [[12,14],[22,8]]，支持多选
    var reminderStyle: ReminderStyle = .notch
    var islandEnabled: Bool = true       // 灵动岛胶囊常驻显示
    var paused: Bool = false
    var escalateReminders: Bool = true   // 提醒被忽略后逐渐加强
    var breakPraiseEnabled: Bool = true  // 休息打卡鼓励
    var fullscreenPause: Bool = true     // 全屏（会议/视频）时自动免打扰
    var eyeReminderEnabled = false
    var weeklyReportEnabled: Bool = true // 每周一健康报告
    var islandWidth: Double = 320        // 灵动岛胶囊宽度（pt）
    var expandedHeight: Double = 122     // 展开看板的内容高度（pt，不含刘海区）
    static let defaultPillHeightTrim: Double = 0
    static let pillHeightTrimRange: ClosedRange<Double> = 0...10
    var pillHeightTrim = Self.defaultPillHeightTrim
    var pillPadding: Double = 20         // 胶囊「耳朵」内容离左右边缘的距离（pt）
    // 自定义提醒文案：空字符串 = 用默认文案；正文支持 {分钟} 占位符
    var waterTitle: String = ""
    var waterMessage: String = ""
    var standTitle: String = ""
    var standMessage: String = ""

    var wellness = Wellness()
    var rhythm = RhythmSettings()
    init() {}

    // 向后兼容：旧字段 gentleMode / quietHoursStart/End 自动迁移，缺失字段用默认值
    enum CodingKeys: String, CodingKey {
        case wellness, rhythm
        case waterReminderMinutes, standReminderMinutes, breakResetMinutes
        case lockResetMinutes, reminderDisplay
        case repeatReminderMinutes, quietPeriods, reminderStyle, islandEnabled, paused
        case escalateReminders, breakPraiseEnabled, fullscreenPause, weeklyReportEnabled, eyeReminderEnabled
        case islandWidth, expandedHeight, pillPadding, pillHeightTrim
        case waterTitle, waterMessage, standTitle, standMessage
        case gentleMode, quietHoursStart, quietHoursEnd   // 仅用于读取旧配置
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        wellness = (try? c.decode(Wellness.self, forKey: .wellness)) ?? Wellness()
        rhythm = (try? c.decode(RhythmSettings.self, forKey: .rhythm)) ?? RhythmSettings()
        waterReminderMinutes = try c.decodeIfPresent(Int.self, forKey: .waterReminderMinutes) ?? 45
        standReminderMinutes = try c.decodeIfPresent(Int.self, forKey: .standReminderMinutes) ?? 60
        breakResetMinutes = try c.decodeIfPresent(Int.self, forKey: .breakResetMinutes) ?? 5
        repeatReminderMinutes = try c.decodeIfPresent(Int.self, forKey: .repeatReminderMinutes) ?? 15
        lockResetMinutes = max(1, try c.decodeIfPresent(Int.self, forKey: .lockResetMinutes) ?? 3)
        reminderDisplay = (try? c.decode(ReminderDisplay.self, forKey: .reminderDisplay)) ?? .notch
        paused = try c.decodeIfPresent(Bool.self, forKey: .paused) ?? false
        islandEnabled = try c.decodeIfPresent(Bool.self, forKey: .islandEnabled) ?? true
        escalateReminders = try c.decodeIfPresent(Bool.self, forKey: .escalateReminders) ?? true
        breakPraiseEnabled = try c.decodeIfPresent(Bool.self, forKey: .breakPraiseEnabled) ?? true
        fullscreenPause = try c.decodeIfPresent(Bool.self, forKey: .fullscreenPause) ?? true
        eyeReminderEnabled = try c.decodeIfPresent(Bool.self, forKey: .eyeReminderEnabled) ?? false
        weeklyReportEnabled = try c.decodeIfPresent(Bool.self, forKey: .weeklyReportEnabled) ?? true
        islandWidth = try c.decodeIfPresent(Double.self, forKey: .islandWidth) ?? 320
        expandedHeight = try c.decodeIfPresent(Double.self, forKey: .expandedHeight) ?? 122
        let trim = try c.decodeIfPresent(Double.self, forKey: .pillHeightTrim) ?? Self.defaultPillHeightTrim
        pillHeightTrim = min(Self.pillHeightTrimRange.upperBound, max(Self.pillHeightTrimRange.lowerBound, trim))
        pillPadding = try c.decodeIfPresent(Double.self, forKey: .pillPadding) ?? 20
        waterTitle = try c.decodeIfPresent(String.self, forKey: .waterTitle) ?? ""
        waterMessage = try c.decodeIfPresent(String.self, forKey: .waterMessage) ?? ""
        standTitle = try c.decodeIfPresent(String.self, forKey: .standTitle) ?? ""
        standMessage = try c.decodeIfPresent(String.self, forKey: .standMessage) ?? ""

        if let style = try c.decodeIfPresent(ReminderStyle.self, forKey: .reminderStyle) {
            reminderStyle = style
        } else if try c.decodeIfPresent(Bool.self, forKey: .gentleMode) ?? false {
            reminderStyle = .gentle   // 旧版温和模式迁移
        }

        if let periods = try c.decodeIfPresent([[Int]].self, forKey: .quietPeriods) {
            quietPeriods = periods
        } else if let s = try c.decodeIfPresent(Int.self, forKey: .quietHoursStart),
                  let e = try c.decodeIfPresent(Int.self, forKey: .quietHoursEnd),
                  s >= 0, e >= 0 {
            quietPeriods = [[s, e]]   // 旧版单区间迁移
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(wellness, forKey: .wellness)
        try c.encode(rhythm, forKey: .rhythm)
        try c.encode(waterReminderMinutes, forKey: .waterReminderMinutes)
        try c.encode(standReminderMinutes, forKey: .standReminderMinutes)
        try c.encode(breakResetMinutes, forKey: .breakResetMinutes)
        try c.encode(lockResetMinutes, forKey: .lockResetMinutes)
        try c.encode(reminderDisplay, forKey: .reminderDisplay)
        try c.encode(repeatReminderMinutes, forKey: .repeatReminderMinutes)
        try c.encode(quietPeriods, forKey: .quietPeriods)
        try c.encode(reminderStyle, forKey: .reminderStyle)
        try c.encode(islandEnabled, forKey: .islandEnabled)
        try c.encode(paused, forKey: .paused)
        try c.encode(escalateReminders, forKey: .escalateReminders)
        try c.encode(breakPraiseEnabled, forKey: .breakPraiseEnabled)
        try c.encode(fullscreenPause, forKey: .fullscreenPause)
        try c.encode(eyeReminderEnabled, forKey: .eyeReminderEnabled)
        try c.encode(weeklyReportEnabled, forKey: .weeklyReportEnabled)
        try c.encode(islandWidth, forKey: .islandWidth)
        try c.encode(expandedHeight, forKey: .expandedHeight)
        try c.encode(pillPadding, forKey: .pillPadding)
        try c.encode(pillHeightTrim, forKey: .pillHeightTrim)
        try c.encode(waterTitle, forKey: .waterTitle)
        try c.encode(waterMessage, forKey: .waterMessage)
        try c.encode(standTitle, forKey: .standTitle)
        try c.encode(standMessage, forKey: .standMessage)
    }
}

// MARK: - 统计数据

struct Session: Codable {
    var start: TimeInterval
    var end: TimeInterval
    var mistake: Bool?
    var targetMinutes: Int? = nil
    var seconds: TimeInterval
}

struct DayStats: Codable {
    var totalActiveSeconds: TimeInterval = 0
    var sessions: [Session] = []
    var waterReminders: Int = 0
    var standReminders: Int = 0
    var drinks: [Drink]?
    var work: [FocusRecord]?
    var goals: Goals?
    var eyes: Int?
    var focus: Int?
    var breaks: Int = 0
    var longestSessionSeconds: TimeInterval = 0
}

struct StatsStore: Codable {
    var days: [String: DayStats] = [:]
    var lastRecap: String?
    var lastWeeklyReportWeek: String?   // 上次已弹出周报的周（避免重复弹）
    var ongoingSessionStart: TimeInterval?  // 进行中会话的起点（重启/更新后接着算）
    var lastActiveAt: TimeInterval?         // 最后一次检测到活跃的时间（崩溃/退出后收尾用）
    var sessionBootID: String?
    var sessionAwakeTime: TimeInterval?
    var sessionSuspendedAt: TimeInterval?
    var sessionExcludedSeconds: TimeInterval?
    var sessionWaterAlert: Date?
    var sessionStandAlert: Date?
    var deferred: [String: Date]?
    var sessionEyeReminderAt: TimeInterval?
}

// MARK: - 工具

func fmtDuration(_ seconds: TimeInterval) -> String {
    let s = Int(seconds)
    let h = s / 3600, m = (s % 3600) / 60
    if L.isZh {
        return h > 0 ? "\(h) 小时 \(m) 分" : "\(m) 分钟"
    }
    return h > 0 ? "\(h)h \(m)m" : "\(m)m"
}

func esc(_ s: String) -> String {
    s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
}
