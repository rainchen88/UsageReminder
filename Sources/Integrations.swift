import Cocoa
import Carbon.HIToolbox
import EventKit

// Keep only time ranges. Never persist event data or query before explicit consent.
final class CalendarQuiet {
    private let store = EKEventStore()
    private var refreshAt = Date.distantPast
    private var generation = 0
    private(set) var intervals: [DateInterval] = []
    var authorized: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }

    func enable(_ completion: @escaping (Bool) -> Void) {
        store.requestFullAccessToEvents { granted, _ in
            DispatchQueue.main.async { completion(granted) }
        }
    }

    func reset() {
        generation += 1
        intervals = []
        refreshAt = .distantPast
    }

    func refresh(at now: Date) {
        guard authorized else { reset(); return }
        guard now >= refreshAt else { return }
        refreshAt = now.addingTimeInterval(30)
        let token = generation
        DispatchQueue.global(qos: .utility).async { [store] in
            let query = store.predicateForEvents(withStart: now.addingTimeInterval(-120),
                                                end: now.addingTimeInterval(3600), calendars: nil)
            let ranges = store.events(matching: query).compactMap { event -> DateInterval? in
                guard !event.isAllDay, event.status != .canceled, event.availability != .free,
                      event.endDate > event.startDate else { return nil }
                return DateInterval(start: event.startDate, end: event.endDate)
            }
            DispatchQueue.main.async {
                if self.generation == token && self.authorized { self.intervals = ranges }
            }
        }
    }
}

final class HotKeys {
    private var refs: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?
    var action: (UInt32) -> Void = { _ in }

    func configure(_ enabled: Bool) -> Bool {
        for ref in refs { UnregisterEventHotKey(ref) }
        refs.removeAll()
        guard enabled else { return true }
        if handler == nil {
            var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
                guard let context else { return OSStatus(eventNotHandledErr) }
                var key = EventHotKeyID()
                let result = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &key)
                guard result == noErr, key.signature == 0x5553524D else { return OSStatus(eventNotHandledErr) }
                Unmanaged<HotKeys>.fromOpaque(context).takeUnretainedValue().action(key.id)
                return noErr
            }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
            guard status == noErr else { return false }
        }
        for code in [kVK_ANSI_B, kVK_ANSI_P, kVK_ANSI_S] {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: 0x5553524D, id: UInt32(code))
            guard RegisterEventHotKey(UInt32(code), UInt32(controlKey | optionKey | cmdKey), id,
                                       GetApplicationEventTarget(), 0, &ref) == noErr, let ref else {
                _ = configure(false)
                return false
            }
            refs.append(ref)
        }
        return true
    }

    deinit {
        _ = configure(false)
        if let handler { RemoveEventHandler(handler) }
    }
}
