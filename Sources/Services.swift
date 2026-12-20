import Cocoa
import Security
import AVFoundation
import WidgetKit

struct RemoteDay: Codable, Equatable {
    let active: Double
    let ml, breaks, eyes, focus: Int
    init(_ d: DayStats) {
        active = d.totalActiveSeconds
        ml = d.ml
        breaks = d.breaks
        eyes = d.eyes ?? 0
        focus = d.focus ?? 0
    }
}
struct CloudPreferences: Codable, Equatable {
    let water, stand, repeatMinutes, cup: Int
    let goals: Goals
    init(_ c: Config) {
        water = c.waterReminderMinutes
        stand = c.standReminderMinutes
        repeatMinutes = c.repeatReminderMinutes
        cup = c.wellness.cup
        goals = c.wellness.goals
    }
    func apply(to c: inout Config) {
        guard water >= 0, stand >= 0, repeatMinutes > 0, (1...2000).contains(cup) else { return }
        c.waterReminderMinutes = water
        c.standReminderMinutes = stand
        c.repeatReminderMinutes = repeatMinutes
        c.wellness.cup = cup
        c.wellness.goals = goals
    }
}
func entitlement(_ name: String) -> Any? {
    guard let task = SecTaskCreateFromSelf(nil) else { return nil }
    return SecTaskCopyValueForEntitlement(task,name as CFString,nil)
}
final class CloudBridge {
    static let available = entitlement("com.apple.developer.ubiquity-kvstore-identifier") != nil
    private var observer: NSObjectProtocol?
    private var enabled = false
    private var last: CloudPreferences?
    private var lastUpload = Date.distantPast
    private lazy var device: String = {
        let id = UserDefaults.standard.string(forKey:"localDevice") ?? UUID().uuidString
        UserDefaults.standard.set(id,forKey:"localDevice")
        return "days-" + id
    }()
    var receive: (CloudPreferences?,[String:RemoteDay]) -> Void = { _,_ in }
    func configure(_ active: Bool) {
        guard enabled != active, Self.available else { return }
        enabled = active
        if let observer { NotificationCenter.default.removeObserver(observer); self.observer = nil }
        guard enabled else { last = nil; return }
        let store = NSUbiquitousKeyValueStore.default
        observer = NotificationCenter.default.addObserver(forName:NSUbiquitousKeyValueStore.didChangeExternallyNotification,object:store,queue:.main) { [weak self] _ in self?.pull() }
        store.synchronize()
        pull()
    }
    private func pull() {
        guard enabled else { return }
        let store = NSUbiquitousKeyValueStore.default
        let decoded = store.data(forKey:"preferences").flatMap { try? JSONDecoder().decode(CloudPreferences.self,from:$0) }
        var remote = [String:RemoteDay]()
        for (key,value) in store.dictionaryRepresentation where key.hasPrefix("days-") && key != device {
            guard let data = value as? Data, let days = try? JSONDecoder().decode([String:RemoteDay].self,from:data) else { continue }
            for (date,day) in days { remote[date + " · " + key.suffix(4)] = day }
        }
        last = decoded
        receive(decoded,remote)
    }
    func push(_ c: Config,_ days: [String:DayStats], force: Bool = false) {
        guard enabled, c.wellness.cloud else { return }
        let store = NSUbiquitousKeyValueStore.default
        let prefs = CloudPreferences(c)
        if prefs != last, let data = try? JSONEncoder().encode(prefs) {
            store.set(data,forKey:"preferences")
            last = prefs
        }
        guard force || Date().timeIntervalSince(lastUpload) > 300 else { return }
        lastUpload = Date()
        let recent = Dictionary(uniqueKeysWithValues:days.keys.sorted().suffix(365).map { ($0,RemoteDay(days[$0]!)) })
        if let data = try? JSONEncoder().encode(recent) { store.set(data,forKey:device) }
    }
    func clear() {
        guard enabled else { return }
        NSUbiquitousKeyValueStore.default.removeObject(forKey:device)
        configure(false)
    }
}

final class Soundscape {
    private var player: AVAudioPlayer?
    func stop() { player?.stop(); player = nil }
    func play(_ name: String) {
        stop()
        guard ["rain","cafe","forest"].contains(name),
              let url = Bundle.main.url(forResource:name,withExtension:"wav"),
              let sound = try? AVAudioPlayer(contentsOf:url) else { return }
        player = sound
        sound.volume = 0.25
        sound.numberOfLoops = -1
        sound.play()
    }
}

func playChime(_ value: String) {
    if value == "system" { NSSound.beep() }
    else if value != "mute" { NSSound(named:NSSound.Name(value))?.play() }
}

func usageText(since start: Double) -> String {
    var info = mach_task_basic_info()
    var count = mach_msg_type_number_t(MemoryLayout.size(ofValue:info)/4)
    let status = withUnsafeMutablePointer(to:&info) { pointer in
        pointer.withMemoryRebound(to:integer_t.self,capacity:Int(count)) {
            task_info(mach_task_self_,task_flavor_t(MACH_TASK_BASIC_INFO),$0,&count)
        }
    }
    guard status == KERN_SUCCESS else { return "—" }
    let cpu = Double(clock()) / Double(CLOCKS_PER_SEC) / max(1,ProcessInfo.processInfo.systemUptime - start)
    return String(format:"CPU %.1f%%  ·  %.1f MB",cpu * 100,Double(info.resident_size)/1048576)
}

final class WidgetBridge {
    private var last = Date.distantPast
    private let groups = entitlement("com.apple.security.application-groups") as? [String]
    func ready(force: Bool) -> Bool { groups != nil && (force || Date().timeIntervalSince(last) >= 300) }
    func write(_ d: DayStats, goals: Goals, end: Date?, week: [Int], force: Bool = false) {
        guard let groups,
              let group = groups.first(where: { $0.hasSuffix(".UsageReminder") }),
              let defaults = UserDefaults(suiteName:group),
              force || Date().timeIntervalSince(last) >= 300 else { return }
        last = Date()
        let midnight = Calendar.current.startOfDay(for:Date()).timeIntervalSince1970
        let spans = d.sessions.suffix(96).map { [max(0,($0.start-midnight)/86400),min(1,($0.end-midnight)/86400)] }
        defaults.set(["spans":spans,"values":goals.fractions(d),"ml":d.ml,"breaks":d.breaks,"eyes":d.eyes ?? 0,
                      "seconds":d.totalActiveSeconds,"week":week,"date":last,"end":end ?? Date.distantPast] as [String:Any],forKey:"snapshot")
        WidgetCenter.shared.reloadAllTimelines()
    }
}
