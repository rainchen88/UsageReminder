import Foundation

enum SessionTiming {
    static func canRestore(_ stats: StatsStore, now: TimeInterval, bootID: String?,
                           bootTime: TimeInterval?, awakeTime: TimeInterval,
                           idle: TimeInterval, breakSeconds: TimeInterval) -> Bool {
        guard let start = stats.ongoingSessionStart, let last = stats.lastActiveAt,
              start <= last, last <= now else { return false }
        if let savedBootID = stats.sessionBootID {
            guard savedBootID == bootID else { return false }
        } else {
            // Older stats have no boot ID. Require proof that the checkpoint is from this boot.
            guard let bootTime = bootTime, bootTime <= last else { return false }
        }
        // A persisted suspension is accounted for separately when the session becomes available.
        if let suspendedAt = stats.sessionSuspendedAt {
            return last <= suspendedAt && suspendedAt <= now
        }
        let gap = now - last
        guard gap < breakSeconds, idle < breakSeconds else { return false }
        if let lastAwake = stats.sessionAwakeTime {
            let awakeGap = awakeTime - lastAwake
            guard awakeGap >= 0, abs(gap - awakeGap) < 2 else { return false }
        }
        return true
    }

    static func isRest(suspension: TimeInterval, lockMinutes: Int) -> Bool {
        suspension < 0 || suspension >= Double(lockMinutes) * 60
    }

    static func continuous(start: Date, until end: Date, excluded: TimeInterval) -> TimeInterval {
        max(0, end.timeIntervalSince(start) - excluded)
    }

    static func eyeReminderDue(continuous: TimeInterval, since lastReminder: TimeInterval?) -> Bool {
        continuous - (lastReminder ?? 0) >= 20 * 60
    }

    static func overdue(_ continuous: TimeInterval, standMinutes: Int) -> TimeInterval? {
        let threshold = Double(standMinutes) * 60
        guard standMinutes > 0, continuous >= threshold else { return nil }
        return continuous - threshold
    }
}

// Track overlapping causes so a wake event cannot resume a still-locked session.
struct SessionAvailability {
    enum Cause: Hashable { case lock, sleep, inactiveUser, shutdown }
    private var causes: Set<Cause> = []
    var isAvailable: Bool { causes.isEmpty }

    mutating func set(_ cause: Cause, active: Bool) {
        if active { causes.insert(cause) } else { causes.remove(cause) }
    }
}
