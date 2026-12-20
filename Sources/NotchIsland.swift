import Cocoa
import SwiftUI

// MARK: - 常驻灵动岛（刘海胶囊）
// 与物理刘海融为一体的设计：
//   · 顶边贴屏幕顶，顶部两侧是向外展开的弧形「肩膀」，与刘海肩部曲线一致
//   · 胶囊高度可随刘海深度微调，内容放在刘海两侧的耳朵上
//   · 纯黑背景，仅底部圆角，带柔和投影
// 三种形态：
//   pill      常驻胶囊：左耳图标 + 右耳分钟数
//   dashboard 左键点击展开：连续时长 / 今日累计 / 下次提醒倒计时，8 秒自动收起
//   reminder  提醒时展开，点 × 或点按确认后收起
// 右键点击：打开设置面板

enum IslandMode {
    case pill, dashboard, reminder
}

class IslandModel: ObservableObject {
    @Published var mode: IslandMode = .pill
    @Published var visibleMode: IslandMode = .pill
    @Published var contentOpacity = 1.0
    // 胶囊态
    @Published var pillIcon = "cup.and.saucer"
    @Published var pillText = ""
    @Published var pillTint = Color.white
    @Published var overdue = false
    // 展开态（看板 / 提醒共用）
    @Published var bigIcon = "cup.and.saucer"
    @Published var line1 = ""
    @Published var line2 = ""
    @Published var line3 = ""

    @Published var style = CapsuleStyle.standard
    @Published var preview = false
    @Published var next = [String]()
    @Published var accent = Color.white
    var sound = "system"
    var onHoverPill: (Bool) -> Void = { _ in }
    var action: (String) -> Void = { _ in }
    @Published var progress = 0.0
    var silent = false
    var pendingKind: String?
    @Published var later: (() -> Void)?
    @Published var startRest: (() -> Void)?
    @Published var marked: (() -> Void)?
    @Published var standEnd: Date?
    @Published var eyeAction: (() -> Void)?
    @Published var eyeCountdownEnd: Date?
    @Published var eyeActionsEnabled = false
    @Published var eyeAlreadyRested: (() -> Void)?
    var onStartEyeBreak: () -> Void = {}
    var onMarkEyeBreak: () -> Void = {}
    var onAcknowledge: (() -> Void)?
    var onIgnored: (() -> Void)?
    var onTapPill: () -> Void = {}
    var onDismissReminder: () -> Void = {}

    // 提醒级别：0 = 普通；≥1 = 升级（上次被忽略，更大且必须手动关闭）
    var reminderLevel = 0

    // 刘海下沿深度（胶囊高度与刘海齐平，不往下凸）
    @Published var notchDepth: CGFloat = 38
    @Published var hasNotch = false
    @Published var menuBarDepth: CGFloat = 0
    @Published var pillHeightTrim = CGFloat(Config.defaultPillHeightTrim)

    // 可调外观（设置里拉动条实时预览）
    @Published var pillWidth: CGFloat = 320        // 胶囊宽度
    @Published var expandedHeight: CGFloat = 122   // 展开看板内容高度
    @Published var labelWidth: CGFloat = 58
    @Published var earPadding: CGFloat = 20        // 耳朵内容离左右边缘距离

    var pillHeight: CGFloat {
        guard hasNotch else { return notchDepth }
        let flushHeight = max(notchDepth, menuBarDepth)
        return max(min(22, flushHeight), flushHeight - pillHeightTrim)
    }

    var size: NSSize {
        switch mode {
        case .pill:      return NSSize(width: pillWidth, height: pillHeight)
        case .dashboard: return NSSize(width: max(320, pillWidth) + 60, height: notchDepth + dashboardHeight)
        case .reminder:
            if isEyeCard { return NSSize(width: max(320, pillWidth) + 60, height: notchDepth + eyeCardHeight) }
            return NSSize(width: max(320, pillWidth) + 60, height: notchDepth + reminderHeight)
        }
    }
    var reminderHeight: CGFloat {
        if startRest != nil || later != nil || standEnd != nil { return max(166, eyeCardHeight) }
        return reminderLevel == 0 ? 122 : 138
    }
    var isEyeCard: Bool { eyeAction != nil || eyeCountdownEnd != nil }
    var eyeCardHeight: CGFloat { max(154, expandedHeight + 32) }
    var dashboardHeight: CGFloat { preview ? 54 : max(eyeActionsEnabled ? 234 : 184,expandedHeight) }
    var bottomRadius: CGFloat { mode == .pill ? 13 : 20 }
}

// 带右键支持的 hosting view
class IslandHostingView: NSHostingView<IslandView> {
    var onRightClick: (() -> Void)?
    override func rightMouseUp(with event: NSEvent) { onRightClick?() }
}

struct IslandView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var model: IslandModel

    var body: some View {
        // 黑色背景与圆角由窗口图层负责（动画期间也始终铺满、不闪烁）；
        // 这里只放内容，贴底部（刘海下沿以下），随窗口下边缘移动
        ZStack(alignment: .bottom) {
            Group {
                switch model.visibleMode {
                case .pill:      pillContent
                case .dashboard: dashboardContent
                case .reminder:  if model.isEyeCard { eyeCardContent } else { reminderContent }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .clipped()
        .padding(.top, model.visibleMode == .pill ? 0 : model.notchDepth)
        .opacity(model.contentOpacity)
        .allowsHitTesting(model.visibleMode == model.mode)
        .onHover { model.onHoverPill($0) }
    }

    // 胶囊：左耳图标 + 右耳分钟数（中间被物理刘海挡住，正好空着）
    var pillContent: some View {
        HStack(spacing: 0) {
            if model.style != .digits || model.overdue || model.pillText.isEmpty {
                Image(systemName: model.pillIcon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(model.pillTint)
                .frame(width: 24, height: min(24, model.pillHeight - 4))
                .background(.white.opacity(0.10), in: Circle())
                .overlay {
                    if model.style == .ring {
                        Circle().trim(from: 0, to: model.progress)
                            .stroke(model.pillTint, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                }
                .shadow(color:model.pillTint == .orange ? .orange.opacity(0.6) : .clear,radius:5)
                // 超时靠红色图标和分钟数持续提示，避免常驻胶囊逐帧重绘。
                .symbolEffect(.pulse, options: .nonRepeating, isActive: model.overdue && !reduceMotion)
                .accessibilityHidden(true)
            }
            Spacer(minLength: 0)
            if !model.pillText.isEmpty && (model.style != .minimal || model.overdue) {
                Text(model.pillText.trimmingCharacters(in: .whitespaces))
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .contentTransition(.numericText())
                    .animation(reduceMotion ? nil : .smooth(duration:0.25),value:model.pillText)
                    .foregroundStyle(model.overdue ? Color.red : model.accent)
                    .minimumScaleFactor(0.65)
                    .padding(.horizontal, model.labelWidth < 48 ? 2 : 6)
                    .frame(maxWidth: min(58, model.labelWidth))
                    .frame(height: min(24, model.pillHeight - 4))
                    .background(model.overdue ? Color.red.opacity(0.16) : Color.white.opacity(0.10),
                                in: Capsule())
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, model.earPadding)
        .frame(maxWidth: .infinity)
        .frame(height: model.pillHeight)
        .contentShape(Rectangle())
        .onTapGesture { model.onTapPill() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L.t("使用情况看板", "Usage dashboard"))
        .accessibilityValue(model.pillText.trimmingCharacters(in: .whitespaces))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.onTapPill() }
    }

    // 看板：连续时长 / 今日累计 / 下次提醒
    @ViewBuilder var dashboardContent: some View {
        if model.preview {
            Text(model.next.isEmpty ? model.line3 : model.next.joined(separator:"  ·  "))
                .foregroundStyle(.white).font(.system(size:12,weight:.medium)).lineLimit(1).minimumScaleFactor(0.75)
                .frame(maxWidth:.infinity).frame(height:54).padding(.horizontal,22)
                .contentShape(Rectangle()).onTapGesture { model.onTapPill() }
        } else { dashboardDetails }
    }
    var dashboardDetails: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                cardHeader(icon: model.bigIcon, dismissible: false)
                Text(model.line2)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.62))
                Text(model.line3)
                    .lineLimit(1).minimumScaleFactor(0.72)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(model.overdue ? Color.red : Color.white.opacity(0.84))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { model.onTapPill() }

            ProgressView(value:model.progress).tint(model.overdue ? .red : .mint).padding(.vertical,8)
            HStack(spacing:6) {
                eyeBreakButton(L.t("喝一杯","Drink"),primary:false) { model.action("cup") }
                eyeBreakButton(L.t("站立","Stand"),primary:false) { model.action("rest") }
                eyeBreakButton(L.t("专注","Focus"),primary:false) { model.action("focus") }
            }
            if model.eyeActionsEnabled {
                Spacer(minLength: 8)
                eyeBreakButtons(start: model.onStartEyeBreak, mark: model.onMarkEyeBreak)
            }
        }
        .padding(.horizontal, 30)
        .padding(.vertical, model.eyeActionsEnabled ? 14 : 8)
        .frame(maxWidth: .infinity)
        .frame(height: model.dashboardHeight)
    }

    private func eyeBreakButton(_ title: String, primary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 30)
                .foregroundStyle(primary ? Color.black : Color.white.opacity(0.9))
                .background(primary ? Color.white : Color.white.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func eyeBreakButtons(start: @escaping () -> Void, mark: (() -> Void)?) -> some View {
        VStack(spacing: 10) {
            Rectangle()
                .fill(.white.opacity(0.14))
                .frame(height: 1)
                .accessibilityHidden(true)
            HStack(spacing: 8) {
                eyeBreakButton(L.t("现在休息", "Rest now"), primary: true, action: start)
                if let later = model.later {
                    eyeBreakButton(L.t("5 分钟后", "In 5 min"), primary: false, action: later)
                }
                if let mark = mark {
                    eyeBreakButton(L.t("我刚休息过", "I just rested"), primary: false, action: mark)
                }
            }
        }
    }

    private var eyeCardContent: some View {
        VStack(alignment: .leading, spacing: 6) {
            cardHeader(icon: "eye", dismissible: true)
            Text(model.line2)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.62))
                .lineLimit(2)
            Spacer(minLength: 8)
            if let action = model.eyeAction {
                eyeBreakButtons(start: action, mark: model.eyeAlreadyRested)
            } else if let end = model.eyeCountdownEnd {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let seconds = max(0, Int(ceil(end.timeIntervalSince(context.date))))
                    Text(L.t("\(seconds) 秒", "\(seconds) s"))
                        .font(.title2.monospacedDigit())
                        .foregroundStyle(.green)
                        .frame(maxWidth: .infinity, minHeight: 30)
                }
            }
        }
        .padding(.horizontal, 30)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity)
        .frame(height: model.eyeCardHeight)
    }

    private func cardHeader(icon: String, dismissible: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .symbolEffect(.bounce, value: reduceMotion ? "" : model.line1)
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 22)
                .accessibilityHidden(true)
            Text(model.line1)
                .font(.system(size: 17, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 8)
            if dismissible {
                Button(action: model.onDismissReminder) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(.white.opacity(0.55))
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L.t("关闭提醒", "Dismiss reminder"))
            }
        }
        .foregroundStyle(.white)
    }

    private var reminderContent: some View {
        VStack(alignment: .leading, spacing: 6) {
            cardHeader(icon: model.bigIcon, dismissible: true)
            Text(model.line2)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.62))
                .lineLimit(model.startRest != nil || model.later != nil ? 3 : 4)
                .contentShape(Rectangle())
                .onTapGesture { model.onDismissReminder() }
            Spacer(minLength: 0)
            if let end = model.standEnd {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let seconds = max(0, Int(ceil(end.timeIntervalSince(context.date))))
                    Text(String(format: "%d:%02d", seconds / 60, seconds % 60))
                        .font(.title2.monospacedDigit()).foregroundStyle(.green)
                        .frame(maxWidth: .infinity, minHeight: 30)
                }
            } else if let start = model.startRest {
                eyeBreakButtons(start: start, mark: model.marked)
            } else if let later = model.later {
                eyeBreakButton(L.t("5 分钟后提醒", "Remind in 5 min"), primary: false, action: later)
            }
        }
        .padding(.horizontal, 30)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity)
        .frame(height: model.reminderHeight)
    }
}

class NotchIslandController {
    let model = IslandModel()
    var onRightClick: (() -> Void)?
    var display: ReminderDisplay = .notch {
        didSet {
            guard oldValue != display else { return }
            reminderDisplayID = nil
            reposition(animated: false)
        }
    }
    private var reminderDisplayID: CGDirectDisplayID?
    private var suspended = false
    var isPresentingReminder: Bool { model.mode == .reminder }
    var isEyeCountdownRunning: Bool { model.eyeCountdownEnd != nil }

    func setEyeActionsEnabled(_ enabled: Bool) {
        guard model.eyeActionsEnabled != enabled else { return }
        model.eyeActionsEnabled = enabled
        if model.mode == .dashboard { reposition(animated: true) }
    }

    func showEyeReminder(later: (() -> Void)? = nil, onCompleted: (() -> Void)? = nil, onAlreadyRested: (() -> Void)? = nil) {
        showReminder(icon: "eye", title: L.t("该让眼睛休息一下了", "Time for an eye break"),
                     message: L.t("看向约 6 米外，保持 20 秒。", "Look about 20 feet away for 20 seconds."),
                     kind: later == nil ? nil : "eye", later: later, eyeAction: { [weak self] in self?.startEyeCountdown(onCompleted: onCompleted) },
                     eyeAlreadyRested: onAlreadyRested.map { mark in
                         { [weak self] in
                             self?.dismissReminder()
                             mark()
                         }
                     }, onAcknowledge: {})
    }

    func beginEyeBreak(onCompleted: @escaping () -> Void) {
        guard !suspended, !isEyeCountdownRunning else { return }
        showEyeReminder(onCompleted: onCompleted)
        model.eyeAction?()
    }

    func cancelEyeReminder() {
        guard model.eyeAction != nil || isEyeCountdownRunning else { return }
        collapseFromReminder(ack: false)
    }

    private func clearActions() {
        model.pendingKind = nil
        model.later = nil
        model.startRest = nil
        model.marked = nil
        model.standEnd = nil
        model.eyeAction = nil
        model.eyeAlreadyRested = nil
    }

    private func startEyeCountdown(onCompleted: (() -> Void)?) {
        clearActions()
        model.eyeCountdownEnd = Date().addingTimeInterval(20)
        model.line1 = L.t("看向远处", "Look into the distance")
        model.line2 = L.t("放松双眼，轻轻眨眼。", "Relax your eyes and blink gently.")
        reminderWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.isEyeCountdownRunning else { return }
            if !self.model.silent { playChime(self.model.sound) }
            self.collapseFromReminder(ack: true)
            onCompleted?()
            if !self.model.silent {
                self.showCelebration(title: L.t("护眼完成", "Eye break complete"), message: L.t("已休息 20 秒", "20 seconds of rest"))
            }
        }
        reminderWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: work)
    }
    private let silhouetteMask = CAShapeLayer()
    private var drawnRadius: CGFloat = 13
    private var drawnShoulder: CGFloat = 0
    private var motionTimer: Timer?
    private var positionedDisplayID: CGDirectDisplayID?
    private var panel: NSPanel?
    private var hosting: IslandHostingView?
    private var collapseWork: DispatchWorkItem?    // 看板自动收起
    private var reminderWork: DispatchWorkItem?    // 提醒自动消失
    private(set) var islandEnabled = true          // 胶囊是否常驻（提醒不受此开关影响）

    init() {
        model.onHoverPill = { [weak self] in self?.hover($0) }
        model.onTapPill = { [weak self] in self?.toggleDashboard() }
        model.onDismissReminder = { [weak self] in self?.dismissReminder() }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.reposition(animated: false)
        }
    }

    // MARK: 生命周期

    func start(enabled: Bool) {
        suspended = false
        islandEnabled = enabled
        ensurePanel()
        if enabled {
            panel?.orderFrontRegardless()
        } else if model.mode == .pill {
            panel?.close()
        }
    }

    private func ensurePanel() {
        if panel != nil { return }
        let size = model.size
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered,
                            defer: false)
        // 关键：hosting 钉在容器【顶部】（minYMargin 弹性底边）。
        // 黑色背景通过形状遮罩裁出顶部肩线与底部圆角——图层随窗口动画同步拉伸，
        // 不走 SwiftUI 渲染管线，展开/收起期间顶部始终实心黑色，不闪不露底
        let container = NSView(frame: NSRect(origin: .zero, size: size))
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.black.cgColor
        container.layer?.mask = silhouetteMask
        let hosting = IslandHostingView(rootView: IslandView(model: model))
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.autoresizingMask = [.width, .minYMargin]   // 宽度跟随，顶部钉住
        hosting.onRightClick = { [weak self] in self?.onRightClick?() }
        container.addSubview(hosting)
        panel.contentView = container
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = false
        self.panel = panel
        self.hosting = hosting
        reposition(animated: false)
    }

    // MARK: 位置与尺寸（顶边永远贴屏幕顶部）

    private func targetScreen() -> NSScreen? {
        if model.mode == .reminder || model.overdue {
            if let id = reminderDisplayID,
               let screen = NSScreen.screens.first(where: { $0.displayID == id }) { return screen }
            let screen = display.screen()
            reminderDisplayID = screen?.displayID
            return screen
        }
        return (display == .primary ? ReminderDisplay.primary : .notch).screen()
    }

    func setOverdue(_ overdue: Bool) {
        guard model.overdue != overdue else { return }
        model.overdue = overdue
        if !overdue, model.mode != .reminder { reminderDisplayID = nil }
        if model.mode == .pill { reposition(animated: false) }
    }

    func clearPresentation() {
        collapseWork?.cancel()
        reminderWork?.cancel()
        clearActions()
        model.eyeCountdownEnd = nil
        model.onAcknowledge = nil
        model.onIgnored = nil
        model.reminderLevel = 0
        model.overdue = false
        reminderDisplayID = nil
        setMode(.pill, animated: false)
        if !islandEnabled { panel?.orderOut(nil) }
    }

    func suspend() {
        suspended = true
        clearPresentation()
        panel?.orderOut(nil)
    }

    private func reposition(animated: Bool) {
        motionTimer?.invalidate()
        motionTimer = nil
        let targetMode = model.mode
        guard let panel = panel, let hosting = hosting, let screen = targetScreen() else {
            model.visibleMode = targetMode
            model.contentOpacity = 1
            return
        }
        let sameScreen = positionedDisplayID == screen.displayID
        positionedDisplayID = screen.displayID
        let inset = screen.safeAreaInsets.top
        let menuBarDepth = screen.frame.maxY - screen.visibleFrame.maxY
        if model.menuBarDepth != menuBarDepth { model.menuBarDepth = menuBarDepth }
        if model.hasNotch != (inset > 0) { model.hasNotch = inset > 0 }
        let depth = inset > 0 ? inset : 38
        if model.notchDepth != depth { model.notchDepth = depth }

        let style = screenStyles[screen.preferenceID]
        let selected = style?.theme ?? theme
        model.accent = selected.tint
        model.pillHeightTrim = style?.trim ?? defaultTrim
        let layout = CapsuleLayout(cutout:screen.capsuleCutout, requestedWidth:style?.width ?? defaultWidth,
                                   requestedPadding:preferredPadding)
        model.pillWidth = layout.width
        model.earPadding = layout.padding
        model.labelWidth = layout.labelWidth
        let size = model.size
        let destination = NSRect(x: screen.frame.midX - size.width / 2,
                                 y: screen.frame.maxY - size.height,
                                 width: size.width, height: size.height)
        let finalRadius = model.bottomRadius
        let start = panel.frame
        let startRadius = drawnRadius
        let startShoulder = drawnShoulder
        let finalShoulder: CGFloat = model.hasNotch ? (targetMode == .pill ? 10 : 16) : 0
        let startOpacity = model.contentOpacity
        let changesContent = model.visibleMode != targetMode

        let scale = screen.backingScaleFactor
        let top = destination.maxY
        func pixelAligned(_ value: CGFloat) -> CGFloat { (value * scale).rounded() / scale }
        func draw(_ frame: NSRect, radius: CGFloat, shoulder: CGFloat) {
            let left = pixelAligned(frame.minX)
            let right = pixelAligned(frame.maxX)
            let bottom = pixelAligned(frame.minY)
            let aligned = NSRect(x: left, y: bottom, width: right - left, height: top - bottom)

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if panel.frame != aligned { panel.setFrame(aligned, display: false) }
            // Use the committed window geometry so the mask and the backing store cannot round differently.
            let bounds = panel.contentView?.bounds ?? NSRect(origin: .zero, size: aligned.size)
            hosting.frame = bounds
            self.drawnRadius = radius
            self.drawnShoulder = shoulder
            self.silhouetteMask.contentsScale = scale
            self.silhouetteMask.frame = bounds
            self.silhouetteMask.path = Self.silhouette(size: bounds.size, radius: radius,
                                                       shoulder: shoulder, topBleed: 2 / scale)
            CATransaction.commit()
        }

        guard animated, sameScreen, panel.isVisible,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              start != destination || changesContent || startOpacity < 1 else {
            model.visibleMode = targetMode
            model.contentOpacity = 1
            draw(destination, radius: finalRadius, shoulder: finalShoulder)
            return
        }

        // One progress value drives the window, the cutout and the content handoff.
        let started = ProcessInfo.processInfo.systemUptime
        let duration = targetMode == .pill ? 0.24 : 0.32
        let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] timer in
            guard let self = self else { timer.invalidate(); return }
            let progress = min(1, (ProcessInfo.processInfo.systemUptime - started) / duration)
            let remaining = 1 - progress
            let eased = CGFloat(1 - remaining * remaining * remaining)
            let width = start.width + (destination.width - start.width) * eased
            let height = start.height + (destination.height - start.height) * eased
            draw(NSRect(x: destination.midX - width / 2, y: destination.maxY - height,
                        width: width, height: height),
                 radius: startRadius + (finalRadius - startRadius) * eased,
                 shoulder: startShoulder + (finalShoulder - startShoulder) * eased)

            if changesContent, progress < 0.28 {
                self.model.contentOpacity = startOpacity * (1 - progress / 0.28)
            } else {
                if self.model.visibleMode != targetMode { self.model.visibleMode = targetMode }
                let fade = changesContent ? min(1, (progress - 0.28) / 0.58) : progress
                self.model.contentOpacity = (changesContent ? 0 : startOpacity) * (1 - fade) + fade
            }

            if progress == 1 {
                timer.invalidate()
                self.motionTimer = nil
                if targetMode == .pill, !self.islandEnabled { panel.orderOut(nil) }
            }
        }
        motionTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private static func silhouette(size: NSSize, radius: CGFloat, shoulder: CGFloat, topBleed: CGFloat) -> CGPath {
        let width = size.width
        let height = size.height
        let side = min(shoulder, height / 3, width / 8)
        let corner = min(radius, (width - 2 * side) / 2, height - side)
        let path = CGMutablePath()
        // Overscan only the straight top edge, keeping its antialiasing outside the window.
        path.move(to: CGPoint(x: 0, y: height + topBleed))
        path.addLine(to: CGPoint(x: width, y: height + topBleed))
        path.addLine(to: CGPoint(x: width, y: height))
        if side > 0 {
            path.addCurve(to: CGPoint(x: width - side, y: height - side),
                          control1: CGPoint(x: width - side * 0.75, y: height),
                          control2: CGPoint(x: width - side, y: height - side * 0.45))
        }
        path.addLine(to: CGPoint(x: width - side, y: corner))
        path.addQuadCurve(to: CGPoint(x: width - side - corner, y: 0),
                          control: CGPoint(x: width - side, y: 0))
        path.addLine(to: CGPoint(x: side + corner, y: 0))
        path.addQuadCurve(to: CGPoint(x: side, y: corner), control: CGPoint(x: side, y: 0))
        path.addLine(to: CGPoint(x: side, y: height - side))
        if side > 0 {
            path.addCurve(to: CGPoint(x: 0, y: height),
                          control1: CGPoint(x: side, y: height - side * 0.45),
                          control2: CGPoint(x: side * 0.75, y: height))
        }
        path.addLine(to: CGPoint(x: 0, y: height))
        path.closeSubpath()
        return path
    }

    private func setMode(_ mode: IslandMode, animated: Bool = true) {
        if mode != .dashboard { model.preview = false; hoverJob?.cancel() }
        model.mode = mode
        reposition(animated: animated)
    }

    // MARK: 每 5 秒喂一次状态

    // 外观实时预览：滑条拖动时立即改变尺寸（弹簧动画过渡）
    func applyAppearance(width: CGFloat, expandedHeight: CGFloat, earPadding: CGFloat, pillHeightTrim: CGFloat) {
        defaultWidth = width
        defaultTrim = pillHeightTrim
        let sizeChanged = width != model.pillWidth || expandedHeight != model.expandedHeight
            || pillHeightTrim != model.pillHeightTrim
        preferredPadding = earPadding
        model.expandedHeight = expandedHeight
        if panel != nil { reposition(animated:sizeChanged) }
    }

    func update(icon: String, text: String, tint: Color,
                line1: String, line2: String, line3: String) {
        model.pillIcon = icon
        model.pillText = text
        model.pillTint = tint
        // 提醒展开期间不覆盖内容，否则提醒文案会被看板数据冲掉
        guard model.mode != .reminder else { return }
        model.bigIcon = icon
        model.line1 = line1
        model.line2 = line2
        model.line3 = line3
    }

    // MARK: 看板展开 / 收起

    private var hoverJob: DispatchWorkItem?
    var hoverEnabled = false { didSet { if !hoverEnabled && model.preview { setMode(.pill) } } }
    var screenStyles = [String:ScreenStyle]()
    var theme = IslandTheme.classic
    private var preferredPadding: CGFloat = 20
    private var defaultWidth: CGFloat = 320
    private var defaultTrim: CGFloat = 0
    func refreshStyle() { if panel != nil { reposition(animated:false) } }
    private func hover(_ inside: Bool) {
        hoverJob?.cancel()
        guard hoverEnabled && !suspended else { return }
        let job = DispatchWorkItem { [weak self] in
            guard let self, self.hoverEnabled, !self.suspended else { return }
            if inside && self.model.mode == .pill {
                self.model.preview = true
                self.setMode(.dashboard)
            } else if !inside && self.model.preview && self.model.mode == .dashboard {
                self.setMode(.pill)
            }
        }
        hoverJob = job
        DispatchQueue.main.asyncAfter(deadline:.now() + (inside ? 0.28 : 0.45),execute:job)
    }

    func toggleDashboard() {
        hoverJob?.cancel()
        if model.preview && model.mode == .dashboard {
            model.preview = false
            reposition(animated:true)
            scheduleCollapse()
            return
        }
        switch model.mode {
        case .pill:
            setMode(.dashboard)
            scheduleCollapse()
        case .dashboard:
            setMode(.pill)
            collapseWork?.cancel()
        case .reminder:
            break
        }
    }

    func dismissDashboard() {
        if model.mode == .dashboard { toggleDashboard() }
    }

    private func scheduleCollapse() {
        collapseWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.model.mode == .dashboard else { return }
            self.setMode(.pill)
        }
        collapseWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: work)
    }

    // MARK: 提醒

    // level 0 = 普通提醒（25 秒自动收起）；level ≥1 = 升级提醒（更大、必须手动点掉）
    func showReminder(icon: String, title: String, message: String, level: Int = 0,
                      kind: String? = nil, later: (() -> Void)? = nil, startRest: (() -> Void)? = nil,
                      marked: (() -> Void)? = nil, standEnd: Date? = nil,
                      eyeAction: (() -> Void)? = nil, eyeAlreadyRested: (() -> Void)? = nil,
                      onAcknowledge: @escaping () -> Void, onIgnored: (() -> Void)? = nil) {
        guard !suspended else { return }
        ensurePanel()
        reminderDisplayID = display.screen()?.displayID
        collapseWork?.cancel()
        reminderWork?.cancel()
        model.bigIcon = icon
        model.line1 = title
        model.line2 = message
        model.reminderLevel = level
        model.pendingKind = kind
        model.later = later
        model.startRest = startRest
        model.marked = marked
        model.standEnd = standEnd
        model.eyeAction = eyeAction
        model.eyeAlreadyRested = eyeAlreadyRested
        model.eyeCountdownEnd = nil
        model.onAcknowledge = onAcknowledge
        model.onIgnored = onIgnored
        let sameScreen = panel?.screen?.displayID == reminderDisplayID
        setMode(.reminder, animated: sameScreen)
        panel?.orderFrontRegardless()

        if level == 0 && standEnd == nil {
            // 25 秒未确认自动收起（不算确认，触发升级逻辑）
            let work = DispatchWorkItem { [weak self] in self?.collapseFromReminder(ack: false) }
            reminderWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 25, execute: work)
        }
    }

    // 休息打卡 / 周报：短暂展开的卡片，默认 4 秒自动收起
    func showCelebration(title: String, message: String, duration: TimeInterval = 4) {
        guard !suspended else { return }
        ensurePanel()
        reminderDisplayID = display.screen()?.displayID
        collapseWork?.cancel()
        reminderWork?.cancel()
        model.bigIcon = "checkmark.circle.fill"
        model.line1 = title
        model.line2 = message
        model.reminderLevel = 0
        clearActions()
        model.eyeCountdownEnd = nil
        model.onAcknowledge = nil
        model.onIgnored = nil
        let sameScreen = panel?.screen?.displayID == reminderDisplayID
        setMode(.reminder, animated: sameScreen)
        panel?.orderFrontRegardless()

        let work = DispatchWorkItem { [weak self] in self?.collapseFromReminder(ack: false) }
        reminderWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    func showStandCountdown(until end: Date, cancel: @escaping () -> Void) {
        showReminder(icon: "figure.stand", title: L.t("站立休息", "Stand break"),
                     message: L.t("放松肩膀，轻轻向后转肩，走动几步。", "Relax your shoulders, roll them gently back and walk a few steps."),
                     standEnd: end, onAcknowledge: cancel)
    }

    func dismissReminder() { collapseFromReminder(ack: true) }

    private func collapseFromReminder(ack: Bool) {
        guard model.mode == .reminder else { return }
        reminderWork?.cancel()
        if ack { model.onAcknowledge?() } else { model.onIgnored?() }
        clearActions()
        model.eyeCountdownEnd = nil
        model.onAcknowledge = nil
        model.onIgnored = nil
        model.reminderLevel = 0
        if !model.overdue { reminderDisplayID = nil }
        setMode(.pill)
        if !islandEnabled, motionTimer == nil { panel?.orderOut(nil) }
    }
}
