import SwiftUI
import Charts

extension View {
    func panelStyle() -> some View {
        self.padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .background { RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)).overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(0.045)) } }
            .shadow(color: .black.opacity(0.055), radius: 5, y: 2)
    }

    func secondaryAction() -> some View { buttonStyle(.bordered).buttonBorderShape(.capsule) }
}

struct Rings: View {
    let values: [Double]
    @Environment(\.accessibilityReduceMotion) var reduce
    var body: some View {
        ZStack {
            ForEach(0..<3, id: \.self) { i in
                let color = [Color.teal, .blue, .orange][i]
                ZStack {
                    Circle().stroke(color.opacity(0.14), lineWidth: 12)
                    Circle().trim(from: 0, to: values[i])
                        .stroke(color.gradient, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }.padding(CGFloat(7 + 17 * i))
            }
            Image(systemName: values.allSatisfy { $0 == 1 } ? "checkmark" : "leaf.fill").font(.title2).foregroundStyle(.teal)
        }.frame(width: 160, height: 160).animation(reduce ? nil : .smooth, value: values)
        .accessibilityHidden(true)
    }
}

extension ControlCenterView {
    var filteredTabs: [ControlTab] {
        let terms: [(ControlTab,String)] = [
            (.overview,"首页 今日 结束 总结 recap today"),(.history,"历史 时间 休息 纠正 session"),
            (.goals,"喝水 饮水 杯子 目标 活动 water cup"),(.rhythm,"专注 番茄 白噪音 深夜 日历 快捷键 更新 会议 focus noise calendar shortcuts updates"),
            (.stats,"分享 洞察 年度 热力图 统计 trend share report"),
            (.scenes,"工作日 场景 应用 游戏 演示 weekday game apps"),
            (.appearance,"灵动岛 显示器 外观 主题 高度 宽度 悬停 hover display island theme"),
            (.reminder,"文案 预览 显示器 提醒方式 display preview"),
            (.general,"偏好 声音 语言 颜色 菜单栏 护眼 间隔 自启动 合并 通用 sound menu language interval eye"),
            (.privacy,"备份 恢复 同步 隐私 删除 性能 iCloud delete backup")]
        return terms.filter { model.search.isEmpty || ($0.0.title + $0.1).localizedCaseInsensitiveContains(model.search) }.map(\.0)
    }
    var overview: some View {
        let d = model.todayStats
        let g = model.wellness.goals
        return VStack(alignment: .leading, spacing: 16) {
            if model.onboarding {
                VStack(alignment: .leading, spacing: 10) {
                    Text(L.t("欢迎使用久坐提醒","Welcome to UsageReminder")).font(.title2.bold())
                    Text(L.t("计时已开始。左键点灵动岛查看进度，右键暂停提醒。你想先设置什么？","Tracking has started. Click the island for progress, right-click to pause. Where would you like to start?"))
                    HStack {
                        Button(L.t("设置每日目标","Set goals")) { model.tab = .goals }
                        Button(L.t("调整提醒频率","Reminder intervals")) { model.tab = .general }
                        Button(L.t("设定专注偏好","Focus preferences")) { model.tab = .rhythm }
                        Spacer()
                        Button(L.t("跳过","Skip")) { model.onboarding = false }
                    }
                }.panelStyle()
            }
            HStack(alignment: .firstTextBaseline) {
                Text(Date.now, format: .dateTime.month(.wide).day().weekday(.wide))
                    .font(.title2.weight(.semibold))
                Spacer()
                Button { model.tab = .goals } label: {
                    Label(L.t("编辑目标", "Edit goals"), systemImage: "slider.horizontal.3")
                }.buttonStyle(.link)
            }
            HStack(spacing: 32) {
                Rings(values: g.fractions(d))
                VStack(alignment: .leading, spacing: 9) {
                    Text(L.t("累计使用", "Active today")).font(.subheadline).foregroundStyle(.secondary)
                    Text(fmtDuration(d.totalActiveSeconds))
                        .font(.system(size: 32, weight: .semibold, design: .rounded))
                        .monospacedDigit().contentTransition(.numericText())
                    Divider().padding(.vertical, 2)
                    goalLine("figure.walk", .teal, L.t("活动休息", "Movement"), d.breaks, g.moves)
                    goalLine("eye.fill", .blue, L.t("护眼", "Eye breaks"), d.eyes ?? 0, g.eyes)
                    goalLine("drop.fill", .orange, L.t("饮水", "Water"), d.ml, g.water, unit: " ml")
                }
            }.padding(.horizontal, 6).panelStyle()
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    Label(L.t("接下来", "Up next"), systemImage: "bell.badge")
                        .font(.headline).symbolRenderingMode(.hierarchical)
                    if model.next.isEmpty {
                        Text(model.rhythmStatus).font(.callout).foregroundStyle(.secondary).lineLimit(3)
                    }
                    ForEach(model.next, id: \.self) { item in
                        HStack {
                            Text(item.title)
                            Spacer()
                            Text(L.t("\(item.minutes) 分钟后", "In \(item.minutes) min"))
                                .foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                    Spacer(minLength: 0)
                }.frame(height: 105, alignment: .topLeading).panelStyle()
                VStack(alignment: .leading, spacing: 8) {
                    Label(L.t("专注", "Focus"), systemImage: "timer").font(.headline)
                    Text(model.running.isEmpty ? fmtDuration(d.focused) : model.running)
                        .font(.system(.title, design: .rounded).weight(.semibold))
                        .lineLimit(1).minimumScaleFactor(0.78).monospacedDigit()
                    Spacer(minLength: 0)
                    HStack {
                        if model.running.isEmpty {
                            Button { model.command("focus") } label: {
                                Label(L.t("开始专注", "Focus"), systemImage: "play.fill")
                            }.buttonStyle(.borderedProminent)
                        } else {
                            Button(L.t("结束计时", "Cancel timer")) { model.command("stop") }
                        }
                        Button(L.t("站立休息", "Stand")) { model.command("rest") }.secondaryAction()
                    }
                }.frame(height: 105, alignment: .topLeading).panelStyle()
            }
            drinkButtons
            TimelineChart(day: d, date: Date(), start: model.currentStart) {
                model.selectedDate = Date()
                model.tab = .history
            }.panelStyle()
        }
    }

    func goalLine(_ icon: String, _ color: Color, _ label: String, _ number: Int, _ goal: Int, unit: String = "") -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).frame(width: 18).foregroundStyle(color)
            Text(label)
            Spacer()
            HStack(spacing: 4) {
                Text(number, format: .number).fontWeight(.semibold)
                if goal > 0 { Text("/ \(goal.formatted())\(unit)").foregroundStyle(.secondary) }
                else if !unit.isEmpty { Text(unit).foregroundStyle(.secondary) }
            }.monospacedDigit()
        }
    }

    var drinkButtons: some View {
        HStack(spacing: 10) {
            Label { Text(L.t("记一杯", "Log water")) } icon: { Image(systemName:"drop.fill").foregroundStyle(.orange) }
                .font(.headline)
            Spacer()
            ForEach(Array(Set([150,250,500,model.wellness.cup])).sorted(), id:\.self) { ml in
                Button("+\(ml) ml") { model.command("drink:\(ml)") }.secondaryAction()
            }
            Divider().frame(height: 16)
            Button { model.command("undo") } label: {
                Label(L.t("撤销上次记录", "Undo last drink"), systemImage: "arrow.uturn.backward")
            }.labelStyle(.iconOnly).buttonStyle(.borderless)
                .help(L.t("撤销上次记录", "Undo last drink"))
                .disabled(model.todayStats.drinks?.isEmpty != false)
        }.panelStyle()
    }
    @ViewBuilder var goalsPage: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L.t("按自己的节奏设目标，0 表示不设目标。","Choose personal targets. Zero disables a target.")).foregroundStyle(.secondary)
            Stepper(L.t("活动休息 \(model.wellness.goals.moves) 次","Movement · \(model.wellness.goals.moves)"),value:$model.wellness.goals.moves,in:0...100)
            Stepper(L.t("护眼 \(model.wellness.goals.eyes) 次","Eye breaks · \(model.wellness.goals.eyes)"),value:$model.wellness.goals.eyes,in:0...100)
            Stepper(L.t("饮水目标","Water goal") + " · \(model.wellness.goals.water) ml",value:$model.wellness.goals.water,in:0...10000,step:50)
            Stepper(L.t("常用杯容量","Cup size") + " · \(model.wellness.cup) ml",value:$model.wellness.cup,in:25...2000,step:25)
            Toggle(L.t("根据剩余目标与下班时间调整饮水间隔","Adjust water reminders to remaining goal and end time"),isOn:$model.wellness.adaptive)
            Stepper(L.t("下班时间","End of day") + " · \(model.wellness.endHour):00",value:$model.wellness.endHour,in:0...23)
            Toggle(L.t("下班时显示今日总结","Show end-of-day summary"),isOn:$model.wellness.recap)
        }.panelStyle()
        drinkButtons
        Chart((0..<7).map { $0 }, id: \.self) { i in
            let date = Calendar.current.date(byAdding:.day,value:i-6,to:Date()) ?? Date()
            let amount = model.history[model.key(date)]?.ml ?? 0
            BarMark(x: .value("Day",date,unit:.day), y: .value("ml",amount)).foregroundStyle(.orange.gradient)
        }.frame(height: 128).chartYAxisLabel("ml").panelStyle()
        ForEach(Array((model.todayStats.drinks ?? []).reversed()), id:\.at) { entry in
            HStack { Text(entry.at, style:.time); Spacer(); Text("\(entry.ml) ml") }
        }
    }
    var timelinePage: some View {
        let key = model.key(model.selectedDate)
        let day = model.history[key] ?? DayStats()
        let start = Calendar.current.isDateInToday(model.selectedDate) ? model.currentStart : nil
        return VStack(alignment:.leading,spacing:14) {
            DatePicker(L.t("查看日期","Date"), selection:$model.selectedDate, in: ...Date(), displayedComponents:.date)
            TimelineChart(day:day,date:model.selectedDate,start:start).panelStyle()
            if let start { Text(start.formatted(date:.omitted,time:.shortened) + L.t(" 至今 · 使用中"," – now · Active")) }
            if day.sessions.isEmpty && start == nil { Text(L.t("这天没有使用记录","No sessions on this day")).foregroundStyle(.secondary) }
            ForEach(day.sessions.indices, id:\.self) { i in
                let s = day.sessions[i]
                let from = Date(timeIntervalSince1970:s.start)
                let to = Date(timeIntervalSince1970:s.end)
                DisclosureGroup {
                    Text(fmtDuration(s.seconds))
                    if s.targetMinutes != nil {
                        Button(s.mistake == true ? L.t("恢复这次休息","Restore break") : L.t("标记为误判休息","Exclude false break")) { model.correct(key,i) }
                    }
                } label: {
                    HStack {
                        Text(from,style:.time); Text("–"); Text(to,style:.time)
                        Spacer()
                        Text(s.mistake == true ? L.t("已纠正","Corrected") : fmtDuration(s.seconds))
                    }
                }
                if i + 1 < day.sessions.count {
                    let gap = day.sessions[i+1].start - s.end
                    if gap >= 60 { Text(L.t("间隔 ","Gap ") + fmtDuration(gap)).foregroundStyle(.secondary) }
                }
            }
            ForEach(day.work ?? [], id:\.ended) { record in
                Label((record.task.isEmpty ? L.t("专注","Focus") : record.task) + " · " + fmtDuration(record.seconds),systemImage:"timer")
            }
        }
    }
    var summarySheet: some View {
        VStack(spacing:18) {
            Text(L.t("今天辛苦了","Your day in review")).font(.title.bold())
            Rings(values:model.wellness.goals.fractions(model.todayStats))
            Text(Report(days:[model.todayStats]).summary)
            Text(L.t("专注 ","Focus ") + fmtDuration(model.todayStats.focused) + " · " + L.t("护眼 ","Eye breaks ") + "\(model.todayStats.eyes ?? 0)")
            HStack {
                Button(L.t("查看报告","Report")) { model.showSummary = false; model.tab = .stats }
                Button(L.t("完成","Done")) { model.showSummary = false }.keyboardShortcut(.defaultAction)
            }
        }.padding(32)
    }
}

struct TimelineChart: View {
    let day: DayStats
    let date: Date
    let start: Date?
    var openTimeline: (() -> Void)? = nil
    var body: some View {
        let base = Calendar.current.startOfDay(for: date)
        let end = Calendar.current.date(byAdding:.day,value:1,to:base) ?? date
        let items = day.sessions + (start.map { [Session(start:$0.timeIntervalSince1970,end:Date().timeIntervalSince1970,seconds:0)] } ?? [])
        return VStack(alignment:.leading) {
            HStack {
                Text(L.t("使用时段","Activity")).font(.headline)
                Spacer()
                if let openTimeline {
                    Button(action: openTimeline) {
                        HStack(spacing: 4) {
                            Text(L.t("查看时间轴", "View timeline"))
                            Image(systemName: "chevron.right").font(.caption.bold())
                        }
                    }.buttonStyle(.link)
                }
            }
            Chart(items.indices,id:\.self) { i in
                BarMark(xStart:.value("From",Date(timeIntervalSince1970:items[i].start)),
                        xEnd:.value("To",Date(timeIntervalSince1970:items[i].end)),y:.value("",""))
                    .foregroundStyle(.teal.gradient).cornerRadius(4)
            }.chartXScale(domain:base...end).chartYAxis(.hidden).frame(height:48).clipped()
        }
    }
}
