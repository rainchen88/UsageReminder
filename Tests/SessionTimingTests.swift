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
        let defaults = Config().rhythm
        precondition(!defaults.meeting && !defaults.calendar && !defaults.night && !defaults.shortcuts && !defaults.updates)
        precondition(config.rhythm == defaults)
        config.rhythm.meeting = true
        config.rhythm.night = true
        config.rhythm.style = .ring
        config.rhythm.apps = " com.example.First , com.example.Other"
        let copy = try decoder.decode(Config.self, from: JSONEncoder().encode(config))
        precondition(copy.rhythm == config.rhythm)
        precondition(copy.rhythm.matches("com.example.first") && !copy.rhythm.matches("com.example"))
        precondition(!copy.rhythm.matches(nil) && !defaults.matches("us.zoom.xos"))
        for hour in 0..<24 { precondition(copy.rhythm.gentle(at: hour) == (hour < 7 || hour >= 22)) }

        let t = Date(timeIntervalSince1970: now)
        let deferred = ["eye": t]
        precondition(!Rhythm.due("eye", at: t.addingTimeInterval(-1), deferred: deferred, normal: true))
        precondition(Rhythm.due("eye", at: t, deferred: deferred, normal: false))
        precondition(!Rhythm.due("stand", at: t, deferred: deferred, normal: false))
        let prior = DateInterval(start: t.addingTimeInterval(-600), end: t)
        let next = DateInterval(start: t.addingTimeInterval(120), duration: 600)
        let overlapping = DateInterval(start: t, duration: 30)
        precondition(!Rhythm.busy(at: t, intervals: [prior, next]))
        precondition(Rhythm.gap(at: t, intervals: [prior, next], duration: 120))
        precondition(!Rhythm.gap(at: t, intervals: [prior, next], duration: 121))
        precondition(!Rhythm.gap(at: t, intervals: [prior, overlapping, next], duration: 60))
        precondition(!Rhythm.gap(at: t.addingTimeInterval(60), intervals: [prior, next], duration: 60))
        var rhythm = Rhythm(pauseUntil: t)
        precondition(rhythm.paused(t.addingTimeInterval(-1)) && !rhythm.paused(t))
        rhythm.phase = .rest(t)
        precondition(rhythm.resting)
        rhythm.phase = .focus(t)
        precondition(!rhythm.resting)

        let oldDay = try decoder.decode(DayStats.self, from: Data(#"{"totalActiveSeconds":100,"sessions":[{"start":0,"end":100,"seconds":100}],"waterReminders":0,"standReminders":0,"breaks":1,"longestSessionSeconds":100}"#.utf8))
        precondition(WeekSummary(days: [oldDay]).timely == nil)
        var day = DayStats()
        day.eyes = 5
        day.focus = 2
        day.sessions = [
            Session(start: 0, end: 3900, targetMinutes: 60, seconds: 3900),
            Session(start: 4000, end: 7600, targetMinutes: 60, seconds: 3600),
            Session(start: 8000, end: 11901, targetMinutes: 60, seconds: 3901),
            Session(start: 12000, end: 12500, targetMinutes: 0, seconds: 500)
        ]
        let report = WeekSummary(days: [oldDay, day])
        precondition(report.timely == 66 && report.streak == 2 && report.peak != nil)
        precondition(report.eyes == 5 && report.focus == 2)
        var health = Wellness()
        precondition(!health.hover && !health.cloud && !health.smartTiming && !health.combined)
        precondition(health.goals.progress(day) == nil)
        health.goals = Goals(moves: 4,eyes: 10,water: 1000)
        day.breaks = 2
        day.drinks = [Drink(at:t,ml:500)]
        precondition(health.goals.progress(day) == 0.5)
        day.correct(0)
        precondition(day.breaks == 1 && WeekSummary(days:[day]).sessions.count == 2)
        day.correct(0)
        precondition(day.breaks == 2)
        health.adaptive = true
        precondition(health.waterMinutes(45,day:day,remainingMinutes:60) == 30)
        precondition(health.waterMinutes(0,day:day,remainingMinutes:30) == 0)
        day.drinks?.append(Drink(at:t,ml:500))
        precondition(health.waterMinutes(45,day:day,remainingMinutes:60) == 0)
        var gate = TimingGate()
        precondition(!gate.allow(now:t,due:true,idle:0))
        precondition(gate.allow(now:t.addingTimeInterval(45),due:true,idle:0))
        gate.returned = t
        precondition(!gate.allow(now:t.addingTimeInterval(5),due:true,idle:5))
        precondition(gate.allow(now:t.addingTimeInterval(31),due:true,idle:5))
        config.wellness = health
        let backup = Backup(config:config,days:["2026-12-20":day])
        let decoded = try decoder.decode(Backup.self,from:JSONEncoder().encode(backup))
        precondition(decoded.valid && decoded.config.wellness == health)
        precondition(decoded.days["2026-12-20"]?.ml == 1000)
        for rawWidth in stride(from: 240, through: 560, by: 5) {
            for padding in [8.0, 20, 100] {
                let width = Double(rawWidth)
                let layout = CapsuleLayout(cutout:220, requestedWidth:width, requestedPadding:padding)
                precondition(layout.width == max(300,width))
                precondition(layout.labelWidth >= 30 && layout.padding >= 8)
                precondition(layout.labelWidth + layout.padding + 2 <= (layout.width - 220) / 2)
                precondition(CapsuleLayout(cutout:0,requestedWidth:width,requestedPadding:padding).width == width)
            }
        }
        print("Capsule width and camera clearance passed")
        print("Goals, activity corrections, timing gates and backup round trip passed")
        print("Rhythm, scheduling, statistics and migration tests passed")
        print("Session timing and configuration tests passed")
    }
}
