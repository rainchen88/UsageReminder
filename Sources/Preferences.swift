import SwiftUI
import UniformTypeIdentifiers

extension ControlCenterView {
    @ViewBuilder var preferences: some View {
        Section(L.t("外观与语言", "Appearance & language")) {
            Picker(L.t("界面","Appearance"),selection:$model.wellness.appearance) {
                Text(L.t("跟随系统","System")).tag("system")
                Text(L.t("浅色","Light")).tag("light")
                Text(L.t("深色","Dark")).tag("dark")
            }.pickerStyle(.segmented)
            Picker(L.t("语言","Language"),selection:$model.wellness.language) {
                Text(L.t("跟随系统","System")).tag("system")
                Text("简体中文").tag("zh")
                Text("English").tag("en")
            }
        }
        Section(L.t("提醒与声音", "Alerts & sounds")) {
            Picker(L.t("提示音","Sound"),selection:$model.wellness.sound) {
                Text(L.t("原有提示","Default")).tag("system")
                Text("Glass").tag("Glass")
                Text("Tink").tag("Tink")
                Text(L.t("静音","Mute")).tag("mute")
            }
            Toggle(L.t("在菜单栏显示","Show menu bar icon"),isOn:$model.wellness.statusItem)
            Toggle(L.t("合并 1 分钟内到期的提醒","Combine reminders due within a minute"),isOn:$model.wellness.combined)
            Toggle(L.t("操作时稍等片刻，返回后缓冲 30 秒","Wait for input pauses and allow 30 s after returning"),isOn:$model.wellness.smartTiming)
        }
    }
    var focusOptions: some View {
        Section(L.t("专注设置", "Focus settings")) {
            TextField(L.t("专注任务名称（仅本机）","Task name (local only)"), text:$model.task).textFieldStyle(.roundedBorder)
            HStack {
                Button(L.t("自由专注","Count up")) { model.command("free") }
                Button(L.t("完成自由专注","Finish free focus")) { model.command("finishFree") }
                Text(model.running).monospacedDigit()
            }
            Toggle(L.t("每完成四轮专注安排长休息","Long break after four focus sessions"),isOn:$model.wellness.multiRound)
            Stepper(L.t("长休息","Long break") + " · \(model.wellness.longBreak) min",value:$model.wellness.longBreak,in:5...60,step:5)
            Picker(L.t("专注环境音","Focus ambience"),selection:$model.wellness.ambience) {
                Text(L.t("关闭","Off")).tag("off")
                Text(L.t("雨声","Rain")).tag("rain")
                Text(L.t("咖啡馆","Café")).tag("cafe")
                Text(L.t("森林","Forest")).tag("forest")
            }
        }
    }
    @ViewBuilder var scenesPage: some View {
        Section(L.t("提醒规则", "Reminder rules")) {
            Picker(L.t("默认场景","Default scene"),selection:$model.wellness.mode) {
                ForEach(SceneMode.allCases,id:\.self) { Text($0.title).tag($0) }
            }
            Text(L.t("编程仅弹出护眼提示，阅读时不按键鼠空闲判断休息。游戏和观影静音，演示还会隐藏灵动岛。","Coding keeps eye prompts only. Reading ignores input inactivity. Games and cinema silence alerts. Presentation also hides the island.")).foregroundStyle(.secondary)
            Text(L.t("提醒工作日","Active weekdays")).font(.headline)
            HStack {
                ForEach([2,3,4,5,6,7,1],id:\.self) { i in
                    let on = model.wellness.weekdays.contains(i)
                    Button((L.isZh ? ["日","一","二","三","四","五","六"] : ["Su","Mo","Tu","We","Th","Fr","Sa"])[i-1]) {
                        if on { model.wellness.weekdays.removeAll { $0 == i } }
                        else { model.wellness.weekdays.append(i) }
                    }.buttonStyle(.borderedProminent).tint(on ? Color.teal : Color.gray)
                }
            }
        }
        Section(L.t("应用", "Applications")) {
            Button(L.t("关联前台应用…","Assign app…")) {
                let panel = NSOpenPanel()
                panel.allowedContentTypes = [.applicationBundle]
                panel.directoryURL = URL(fileURLWithPath:"/Applications")
                if panel.runModal() == .OK, let url = panel.url, let id = Bundle(url:url)?.bundleIdentifier {
                    model.wellness.scenes[id] = .regular
                }
            }
            ForEach(model.wellness.scenes.keys.sorted(),id:\.self) { id in
                HStack {
                    Text(id).lineLimit(1)
                    Spacer()
                    Picker("", selection:Binding(get:{model.wellness.scenes[id] ?? .regular},set:{model.wellness.scenes[id] = $0})) {
                        ForEach(SceneMode.allCases,id:\.self) { Text($0.title).tag($0) }
                    }.frame(width:154)
                    Button(role:.destructive) { model.wellness.scenes[id] = nil } label: { Image(systemName:"trash") }
                }
            }
        }
    }
    var themePage: some View {
        Section(L.t("灵动岛", "Island")) {
            HStack {
                Image(systemName:"figure.walk")
                Spacer()
                Text("32m").monospacedDigit()
            }.padding(.horizontal,24).foregroundStyle(model.capsuleTheme.wrappedValue.tint)
                .frame(width:model.capsuleWidth.wrappedValue,height:38-model.capsuleTrim.wrappedValue)
                .background(.black,in:RoundedRectangle(cornerRadius:14))
                .frame(maxWidth:.infinity)
            Picker(L.t("主题","Theme"),selection:model.capsuleTheme) {
                ForEach(IslandTheme.allCases,id:\.self) { Text($0.title).tag($0) }
            }.pickerStyle(.segmented)
            Toggle(L.t("指针悬停时预览下次提醒","Preview upcoming reminders on hover"),isOn:$model.wellness.hover)
            Text(L.t("已单独配置的屏幕优先使用自己的尺寸和主题。清除后跟随全局设置。","Saved styles take priority. Clear a display to use global settings.")).font(.caption)
            ForEach(NSScreen.screens,id:\.displayID) { screen in
                let id = screen.preferenceID
                HStack {
                    Text(screen.localizedName)
                    Spacer()
                    if let style = model.wellness.screens[id] {
                        Text("\(Int(max(style.width, screen.capsuleMinimum))) pt · \(style.theme.title)").foregroundStyle(.secondary)
                        Button(L.t("清除","Clear")) { model.wellness.screens[id] = nil }
                    }
                    if model.wellness.screens[id] == nil || id != model.capsuleScreen?.preferenceID {
                        Button(L.t("应用配置","Apply style")) {
                            model.wellness.screens[id] = ScreenStyle(width:model.capsuleWidth.wrappedValue,
                                trim:model.capsuleTrim.wrappedValue,theme:model.capsuleTheme.wrappedValue)
                        }
                    }
                }
            }
        }
    }
    @ViewBuilder var dataPage: some View {
        Section(L.t("本机数据","Local data")) {
            Text(L.t("备份包含设置、每日统计和任务名称。恢复将替换本地记录，权限与同步开关保留本机选择。","Backups contain preferences, daily records and task names. Restoring replaces local records while keeping local access and sync choices."))
            HStack {
                Button(L.t("备份…","Back up…")) { model.command("backup") }
                Button(L.t("恢复…","Restore…")) { model.command("restore") }
                Button(L.t("删除本地记录…","Delete local history…"),role:.destructive) { model.command("delete") }
            }
        }
        Section("iCloud") {
            Toggle(L.t("iCloud 同步目标、提醒间隔与每日汇总","Sync goals, reminder intervals and daily totals via iCloud"),isOn:$model.wellness.cloud)
                .disabled(!CloudBridge.available)
            Text(model.syncStatus).font(.caption).foregroundStyle(.secondary)
            if model.wellness.cloud {
                ForEach(model.remoteDays.keys.sorted(),id:\.self) { id in
                    if let d = model.remoteDays[id] {
                        Text("\(id) · \(fmtDuration(d.active)) · \(d.breaks) / \(d.eyes) · \(d.ml) ml")
                    }
                }
                Button(L.t("清除本机上传的汇总…","Remove this Mac’s cloud data…")) { model.command("clearCloud") }
            }
        }
        Section(L.t("资源使用","Resource usage")) {
            Label(model.resource, systemImage:"cpu").monospacedDigit()
            Text(L.t("CPU 为本次运行的平均占用，内存为当前驻留大小。","CPU is the process average. Memory shows current resident size.")).foregroundStyle(.secondary).font(.caption)
        }
    }
}
extension IslandTheme {
    var tint: Color {
        switch self {
        case .classic: return .white
        case .mint: return .mint
        case .midnight: return .cyan
        case .minimal: return .gray
        case .sunrise: return .orange
        case .automatic: return Calendar.current.component(.hour,from:Date()) >= 18 ? .indigo : .mint
        }
    }
}
extension NSScreen {
    var capsuleCutout: Double {
        guard safeAreaInsets.top > 0 else { return 0 }
        guard let left = auxiliaryTopLeftArea, let right = auxiliaryTopRightArea else { return 220 }
        return 2 * max(0, frame.midX - left.maxX, right.minX - frame.midX)
    }
    var capsuleMinimum: Double {
        CapsuleLayout(cutout:capsuleCutout, requestedWidth:0, requestedPadding:0).minimum
    }
    var preferenceID: String {
        guard let id = displayID, let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return localizedName }
        return CFUUIDCreateString(nil,uuid) as String
    }
}

extension ControlCenterModel {
    var capsuleScreen: NSScreen? {
        // The pointer option moves alerts only. Edit the resting capsule's screen.
        (reminderDisplay == .primary ? ReminderDisplay.primary : .notch).screen()
    }

    private func styleBinding<Value>(_ key: WritableKeyPath<ScreenStyle, Value>,
                                     fallback: Binding<Value>) -> Binding<Value> {
        guard let id = capsuleScreen?.preferenceID, wellness.screens[id] != nil else { return fallback }
        return Binding(get: { self.wellness.screens[id]?[keyPath:key] ?? fallback.wrappedValue },
                       set: { value in self.wellness.screens[id]?[keyPath:key] = value })
    }

    var capsuleWidth: Binding<Double> {
        let width = styleBinding(\.width, fallback: Binding(get:{ self.islandWidth },set:{ self.islandWidth = $0 }))
        let minimum = capsuleScreen?.capsuleMinimum ?? 240
        return Binding(get:{ max(minimum,width.wrappedValue) },set:{ width.wrappedValue = max(minimum,$0) })
    }
    var capsuleTrim: Binding<Double> {
        styleBinding(\.trim, fallback: Binding(get:{ self.pillHeightTrim },set:{ self.pillHeightTrim = $0 }))
    }
    var capsuleTheme: Binding<IslandTheme> {
        styleBinding(\.theme, fallback: Binding(get:{ self.wellness.theme },set:{ self.wellness.theme = $0 }))
    }
}
