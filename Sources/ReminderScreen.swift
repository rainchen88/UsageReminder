import Cocoa
import SwiftUI

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}

extension ReminderDisplay {
    func screen(screens: [NSScreen] = NSScreen.screens, pointer: CGPoint = NSEvent.mouseLocation) -> NSScreen? {
        let primary = screens.first { $0.displayID == CGMainDisplayID() } ?? screens.first
        switch self {
        case .notch:
            return screens.first { $0.safeAreaInsets.top > 0 } ?? primary
        case .primary:
            return primary
        case .pointer:
            return screens.first { $0.frame.contains(pointer) } ?? primary
        }
    }
}

final class StrongReminderController {
    private var panel: NSPanel?
    var isShowing: Bool { panel?.isVisible == true }

    func show(title: String, message: String, display: ReminderDisplay, onDisable: (() -> Void)?, later: (() -> Void)?, rest: (() -> Void)?) {
        guard panel == nil, let screen = display.screen() else { return }
        let size = NSSize(width: 520, height: 210)
        let frame = NSRect(x: screen.visibleFrame.midX - size.width / 2,
                           y: screen.visibleFrame.midY - size.height / 2,
                           width: size.width, height: size.height)
        let panel = NSPanel(contentRect: frame, styleMask: [.titled, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        let view = VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            ScrollView { Text(message).frame(maxWidth: .infinity, alignment: .leading) }
            HStack {
                if let onDisable = onDisable {
                    Button(L.t("不再提醒", "Don't remind me")) { [weak self] in
                        self?.close()
                        onDisable()
                    }
                }
                Spacer()
                if let later { Button(L.t("5 分钟后", "In 5 min"), action: later) }
                if let rest { Button(L.t("现在休息", "Rest now"), action: rest) }
                Button(L.t("知道了", "Got it")) { [weak self] in self?.close() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        panel.contentView = NSHostingView(rootView: view)
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.setFrameOrigin(frame.origin)
        self.panel = panel
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
    }

    func close() {
        panel?.close()
        panel = nil
    }
}
