import IOKit
import Foundation
import Darwin

// 系统空闲时间（无操作秒数，无需任何权限）
func systemIdleSeconds() -> Double {
    var iterator: io_iterator_t = 0
    guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOHIDSystem"), &iterator) == KERN_SUCCESS else { return 0 }
    defer { IOObjectRelease(iterator) }
    let entry = IOIteratorNext(iterator)
    guard entry != 0 else { return 0 }
    defer { IOObjectRelease(entry) }
    var props: Unmanaged<CFMutableDictionary>?
    guard IORegistryEntryCreateCFProperties(entry, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
          let dict = props?.takeRetainedValue() as? [String: Any],
          let idleNs = dict["HIDIdleTime"] as? Int64 else { return 0 }
    return Double(idleNs) / 1_000_000_000
}

func systemBootTime() -> TimeInterval? {
    var boot = timeval()
    var size = MemoryLayout<timeval>.size
    guard sysctlbyname("kern.boottime", &boot, &size, nil, 0) == 0 else { return nil }
    return Double(boot.tv_sec) + Double(boot.tv_usec) / 1_000_000
}

func systemBootID(bootTime: TimeInterval?) -> String? {
    var buffer = [CChar](repeating: 0, count: 64)
    var size = buffer.count
    let result = buffer.withUnsafeMutableBufferPointer {
        sysctlbyname("kern.bootsessionuuid", $0.baseAddress, &size, nil, 0)
    }
    if result == 0 { return String(cString: buffer) }
    return bootTime.map { String($0) }
}

func systemAwakeSeconds() -> TimeInterval {
    Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1_000_000_000
}
