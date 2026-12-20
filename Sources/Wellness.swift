import Foundation

enum SceneMode: String, CaseIterable, Codable {
    case regular, coding, reading, game, movie, presentation, night
    var title: String {
        switch self {
        case .regular: return L.t("办公", "Office")
        case .coding: return L.t("编程", "Coding")
        case .reading: return L.t("阅读", "Reading")
        case .game: return L.t("游戏", "Gaming")
        case .movie: return L.t("观影", "Cinema")
        case .presentation: return L.t("演示", "Presentation")
        case .night: return L.t("深夜", "Night")
        }
    }
    var quiet: Bool { self == .game || self == .movie || self == .presentation }
}

enum IslandTheme: String, CaseIterable, Codable {
    case classic, mint, midnight, minimal, sunrise, automatic
    var title: String {
        L.isZh ? ["经典黑","翡翠绿","午夜蓝","极简","活力橙","自动"][Self.allCases.firstIndex(of: self)!] : rawValue.capitalized
    }
}

struct Goals: Codable, Equatable {
    var moves = 0, eyes = 0, water = 0
    func fractions(_ day: DayStats) -> [Double] {
        zip([day.breaks, day.eyes ?? 0, day.ml], [moves, eyes, water]).map {
            $1 > 0 ? min(1, max(0, Double($0) / Double($1))) : 0
        }
    }
    func progress(_ day: DayStats) -> Double? {
        let count = [moves, eyes, water].filter { $0 > 0 }.count
        return count == 0 ? nil : fractions(day).reduce(0,+) / Double(count)
    }
}

struct Wellness: Codable, Equatable {
    var goals = Goals()
    var cup = 250
    var adaptive = false, combined = false, smartTiming = false
    var hover = false, statusItem = false, recap = false, cloud = false
    var endHour = 18, longBreak = 15
    var theme = IslandTheme.classic
    var weekdays = Array(1...7)
    var scenes: [String:SceneMode] = [:]
    var screens: [String:ScreenStyle] = [:]
    var language = "system", sound = "system", ambience = "off"
    var appearance = "system"
    var mode = SceneMode.regular
    var multiRound = false
    func waterMinutes(_ original: Int, day: DayStats, remainingMinutes: Double) -> Int {
        guard adaptive, goals.water > 0, original > 0 else { return original }
        let remaining = goals.water - day.ml
        guard remaining > 0 else { return 0 }
        guard remainingMinutes > 0 else { return original }
        let cups = ceil(Double(remaining) / Double(max(1,cup)))
        return max(min(original,15), min(original, Int(remainingMinutes / cups)))
    }
}

struct ScreenStyle: Codable, Equatable {
    var width: Double
    var trim: Double
    var theme: IslandTheme
}
struct Drink: Codable {
    let at: Date
    let ml: Int
}
struct FocusRecord: Codable {
    let ended: Date
    let seconds: Double
    let task: String
}
extension DayStats {
    var ml: Int { (drinks ?? []).reduce(0) { $0 + $1.ml } }
    var focused: Double { (work ?? []).reduce(0) { $0 + $1.seconds } }
    mutating func correct(_ index: Int) {
        guard sessions.indices.contains(index), sessions[index].targetMinutes != nil else { return }
        let undo = sessions[index].mistake == true
        sessions[index].mistake = !undo
        breaks = max(0, breaks + (undo ? 1 : -1))
    }
}
struct Report {
    let days: [DayStats]
    var active: Double { days.reduce(0) { $0 + $1.totalActiveSeconds } }
    var focused: Double { days.reduce(0) { $0 + $1.focused } }
    var breaks: Int { days.reduce(0) { $0 + $1.breaks } }
    var water: Int { days.reduce(0) { $0 + $1.ml } }
    var eyes: Int { days.reduce(0) { $0 + ($1.eyes ?? 0) } }
    var summary: String { L.t("使用 \(fmtDuration(active)) · 休息 \(breaks) 次 · 饮水 \(water) ml",
                               "\(fmtDuration(active)) active · \(breaks) breaks · \(water) ml") }
    func insights(previous: Report) -> [String] {
        var result = [String]()
        let week = WeekSummary(days: days)
        if let hour = week.peak {
            result.append(L.t("站立休息最容易错过的时间是 \(hour) 点。","Most missed breaks were around \(hour):00."))
        }
        let late = days.filter { day in day.sessions.contains { Calendar.current.component(.hour, from: Date(timeIntervalSince1970: $0.end)) == 23 } }.count
        if late > 0 { result.append(L.t("有 \(late) 天在 23 点后结束过使用时段。","Sessions ended after 11 pm on \(late) days.")) }
        if previous.active > 0, active > 0 {
            let delta = Int((active / previous.active - 1) * 100)
            result.append(L.t("与前一周期相比，使用时长变化 \(delta)%。","Active time changed \(delta)% from the prior period."))
        }
        return result
    }
}
struct TimingGate {
    var waitingSince: Date?
    var returned: Date?
    mutating func allow(now: Date, due: Bool, idle: Double) -> Bool {
        guard due else { waitingSince = nil; return false }
        if let returned, now.timeIntervalSince(returned) < 30 { return false }
        if waitingSince == nil { waitingSince = now }
        if idle >= 2 || now.timeIntervalSince(waitingSince ?? now) >= 45 {
            waitingSince = nil
            return true
        }
        return false
    }
}
struct Backup: Codable {
    let config: Config
    let days: [String:DayStats]
    var valid: Bool {
        let w = config.wellness
        return (1...2000).contains(w.cup) && (0...23).contains(w.endHour)
            && (1...120).contains(config.rhythm.focusMinutes)
            && (1...60).contains(config.rhythm.restMinutes)
            && (200...1000).contains(config.islandWidth)
            && days.values.allSatisfy { d in
                (0...172800).contains(d.totalActiveSeconds) && d.breaks >= 0 &&
                (d.drinks ?? []).allSatisfy { (1...2000).contains($0.ml) } &&
                d.sessions.allSatisfy { $0.end >= $0.start && $0.seconds >= 0 && $0.seconds < 31536000 }
            }
    }
}

// The panel is centered. Keep each side outside the camera, even at minimum width.
struct CapsuleLayout {
    let cutout: Double
    let requestedWidth: Double
    let requestedPadding: Double

    var minimum: Double { max(240, ceil((cutout + 2 * (8 + 32)) / 5) * 5) }
    var width: Double { max(minimum, requestedWidth) }
    var padding: Double { min(max(8, requestedPadding), (width - cutout) / 2 - 32) }
    var labelWidth: Double { (width - cutout) / 2 - padding - 2 }
}
