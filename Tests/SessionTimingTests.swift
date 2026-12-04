import Foundation

@main
enum SessionTimingTests {
    static func main() throws {
        let now: TimeInterval = 10_000
        var stats = StatsStore(ongoingSessionStart: 5_000, lastActiveAt: now - 10)
        stats.sessionBootID = "boot-A"
        stats.sessionAwakeTime = 490
        stats.sessionStandAlert = Date(timeIntervalSince1970: 9_800)

        func canRestore(bootID: String = "boot-A", bootTime: TimeInterval = 1_000,
                        awake: TimeInterval = 500, idle: TimeInterval = 1) -> Bool {
            SessionTiming.canRestore(stats, now: now, bootID: bootID, bootTime: bootTime,
                                     awakeTime: awake, idle: idle, breakSeconds: 300)
        }

        precondition(canRestore(), "A quick App restart should resume")
        precondition(!canRestore(bootID: "boot-B"), "A reboot should reset even after recent input")
        precondition(!canRestore(awake: 491), "Sleep while the App was absent should reset")
        precondition(!canRestore(idle: 300), "A completed idle break should reset")
        stats.lastActiveAt = now + 1
        precondition(!canRestore(), "A future checkpoint is invalid")
        stats.lastActiveAt = now - 300
        precondition(!canRestore(), "Stale checkpoints should finish at the saved time")

        stats.sessionSuspendedAt = now - 290
        precondition(canRestore(), "A known suspension is handled by the resume policy")
        precondition(!canRestore(bootID: "boot-B"), "A persisted lock cannot cross a reboot")
        stats.sessionSuspendedAt = nil
        stats.sessionBootID = nil
        stats.sessionAwakeTime = nil
        stats.lastActiveAt = now - 10
        precondition(canRestore(), "Recent legacy stats from the current boot can resume")
        precondition(!canRestore(bootTime: now - 5), "Legacy stats from a prior boot should reset")

        var availability = SessionAvailability()
        availability.set(.lock, active: true)
        availability.set(.sleep, active: true)
        availability.set(.sleep, active: false)
        precondition(!availability.isAvailable, "Wake must not override a pending unlock")
        availability.set(.lock, active: false)
        precondition(availability.isAvailable)

        precondition(!SessionTiming.isRest(suspension: 179, lockMinutes: 3))
        precondition(SessionTiming.isRest(suspension: 180, lockMinutes: 3))
        precondition(!SessionTiming.isRest(suspension: 180, lockMinutes: 5))
        let start = Date(timeIntervalSince1970: 0)
        precondition(SessionTiming.continuous(start: start, until: start + 200, excluded: 45) == 155)
        precondition(SessionTiming.overdue(1_199, standMinutes: 20) == nil)
        precondition(SessionTiming.overdue(1_200, standMinutes: 20) == 0)
        precondition(SessionTiming.overdue(1_260, standMinutes: 20) == 60)
        precondition(SessionTiming.overdue(10_000, standMinutes: 0) == nil)

        precondition(!SessionTiming.eyeReminderDue(continuous: 1_199, since: nil))
        precondition(SessionTiming.eyeReminderDue(continuous: 1_200, since: nil))
        precondition(!SessionTiming.eyeReminderDue(continuous: 2_499, since: 1_300))
        precondition(SessionTiming.eyeReminderDue(continuous: 2_500, since: 1_300))

        let legacy = Data(#"{"gentleMode":true,"quietHoursStart":22,"quietHoursEnd":8,"standReminderMinutes":23,"waterReminderMinutes":0}"#.utf8)
        let decoder = JSONDecoder()
        var config = try decoder.decode(Config.self, from: legacy)
        precondition(config.reminderStyle == .gentle && config.quietPeriods == [[22, 8]])
        precondition(config.standReminderMinutes == 23 && config.waterReminderMinutes == 0)
        precondition(config.lockResetMinutes == 3 && config.reminderDisplay == .notch)
        precondition(config.pillHeightTrim == Config.defaultPillHeightTrim)
        precondition(!config.eyeReminderEnabled)
        config.eyeReminderEnabled = true
        config.pillHeightTrim = 4
        config.reminderDisplay = .pointer
        config.lockResetMinutes = 7
        config.repeatReminderMinutes = 11
        let encoded = try JSONEncoder().encode(config)
        config = try decoder.decode(Config.self, from: encoded)
        precondition(config.reminderDisplay == .pointer && config.lockResetMinutes == 7)
        precondition(config.pillHeightTrim == 4 && config.eyeReminderEnabled)
        precondition(config.repeatReminderMinutes == 11 && config.standReminderMinutes == 23)

        let legacyStats = try decoder.decode(StatsStore.self, from: Data(#"{"days":{},"ongoingSessionStart":100,"lastActiveAt":200}"#.utf8))
        precondition(legacyStats.lastActiveAt == 200 && legacyStats.sessionBootID == nil)
        print("Session timing and configuration tests passed")
    }
}
