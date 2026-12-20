import Foundation

enum CapsuleStyle: String, Codable, CaseIterable {
    case standard, minimal, ring, digits
}

struct RhythmSettings: Codable, Equatable {
    var meeting = false
    var apps = "us.zoom.xos, com.microsoft.teams2, com.tencent.meeting, com.electron.lark"
    var hide = false
    var calendar = false
    var night = false
    var shortcuts = false
    var updates = false
    var smartEyes = false
    var focusMinutes = 25
    var restMinutes = 2
    var style = CapsuleStyle.standard

    func matches(_ id: String?) -> Bool {
        guard meeting, let id, !id.isEmpty else { return false }
        return apps.split(separator: ",").contains {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == id.lowercased()
        }
    }

    func gentle(at hour: Int) -> Bool { night && (hour >= 22 || hour < 7) }
}

struct Rhythm {
    enum Phase: Equatable { case ready, focus(Date), rest(Date) }
    var phase = Phase.ready
    var pauseUntil: Date?
    var awaySince: Date?
    var resting: Bool {
        if case .rest = phase { return true }
        return false
    }
    func paused(_ now: Date) -> Bool { (pauseUntil ?? .distantPast) > now }

    // Keep expired requests pending during quiet periods. Consume only on presentation.
    static func due(_ key: String, at now: Date, deferred: [String: Date]?, normal: Bool) -> Bool {
        guard let date = deferred?[key] else { return normal }
        return now >= date
    }

    static func busy(at now: Date, intervals: [DateInterval]) -> Bool {
        intervals.contains { $0.start <= now && now < $0.end }
    }

    static func gap(at now: Date, intervals: [DateInterval], duration: TimeInterval) -> Bool {
        guard !busy(at: now, intervals: intervals),
              intervals.contains(where: { $0.end <= now && now.timeIntervalSince($0.end) < 60 }),
              let next = intervals.map({ $0.start }).filter({ $0 > now }).min() else { return false }
        return next.timeIntervalSince(now) >= duration && next.timeIntervalSince(now) <= 1800
    }
}

struct WeekSummary {
    let days: [DayStats]
    var eyes: Int { days.reduce(0) { $0 + ($1.eyes ?? 0) } }
    var focus: Int { days.reduce(0) { $0 + ($1.focus ?? 0) } }
    var sessions: [Session] { days.flatMap(\.sessions).filter { ($0.targetMinutes ?? 0) > 0 && $0.mistake != true } }
    var timely: Int? {
        let sample = sessions
        guard !sample.isEmpty else { return nil }
        return sample.filter { $0.seconds <= Double($0.targetMinutes ?? 0) * 60 + 300 }.count * 100 / sample.count
    }
    var streak: Int {
        var best = 0, run = 0
        for s in sessions.sorted(by: { $0.end < $1.end }) {
            run = s.seconds <= Double(s.targetMinutes ?? 0) * 60 + 300 ? run + 1 : 0
            best = max(best, run)
        }
        return best
    }
    var peak: Int? {
        let late = sessions.filter { $0.seconds > Double($0.targetMinutes ?? 0) * 60 + 300 }
        let grouped = Dictionary(grouping: late) { s in
            Calendar.current.component(.hour, from: Date(timeIntervalSince1970: s.end - s.seconds + Double(s.targetMinutes ?? 0) * 60))
        }
        return grouped.keys.sorted().max { grouped[$0]!.count < grouped[$1]!.count }
    }
    var detail: String {
        let rate = timely.map { "\($0)%" } ?? "—"
        return L.t("按时休息 \(rate) · 护眼 \(eyes) 次 · 专注 \(focus) 次",
                   "On time \(rate) · \(eyes) eye breaks · \(focus) focus sessions")
    }
}
