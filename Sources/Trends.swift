import SwiftUI
import UniformTypeIdentifiers

struct Trends: View {
    @ObservedObject var model: ControlCenterModel
    @State private var count = 7
    @State private var palette = 0
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            Text(L.t("过去 52 周 · 目标进度","Last 52 weeks · goal progress")).font(.headline)
            LazyHGrid(rows:Array(repeating:GridItem(.fixed(10),spacing:3),count:7),spacing:3) {
                ForEach(0..<364,id:\.self) { i in
                    let date = Calendar.current.date(byAdding:.day,value:i-363,to:Date()) ?? Date()
                    let key = model.key(date)
                    let value = model.history[key].flatMap { $0.goals?.progress($0) }
                    Button {
                        model.selectedDate = date
                        model.tab = .history
                    } label: {
                        RoundedRectangle(cornerRadius:2)
                            .fill(value.map { Color.teal.opacity(0.2 + $0 * 0.8) } ?? Color.secondary.opacity(0.12))
                            .frame(width:9,height:10)
                    }.buttonStyle(.plain).help(key + " · " + (value.map { "\(Int($0 * 100))%" } ?? "—"))
                }
            }.frame(height:92)
            Picker("", selection:$count) {
                ForEach([1,7,30],id:\.self) { i in Text(L.t("\(i) 天","\(i) days")).tag(i) }
            }.pickerStyle(.segmented)
            let period = model.period(count)
            Text(period.summary).bold()
            ForEach(period.insights(previous:model.period(count,before:count)),id:\.self) { Text($0) }
            HStack {
                Picker(L.t("报告样式","Report style"),selection:$palette) {
                    Text(L.t("深海","Ocean")).tag(0)
                    Text(L.t("日落","Sunset")).tag(1)
                    Text(L.t("薄荷","Mint")).tag(2)
                }
                Button(L.t("导出分享卡片…","Save PNG…")) { model.onExport(count,palette) }
            }
        }.panelStyle()
    }
}

struct ShareCard: View {
    let report: Report
    let count: Int
    let palette: Int
    var body: some View {
        let accent = [Color.cyan,.orange,.mint][palette]
        return VStack(alignment:.leading,spacing:28) {
            Label("UsageReminder",systemImage:"leaf.fill").foregroundStyle(accent)
            Text(L.t("我的 \(count) 天工作节奏","My last \(count) days")).font(.title.bold())
            Text(fmtDuration(report.active)).font(.system(size:52,weight:.bold,design:.rounded))
            Divider().overlay(.white.opacity(0.3))
            Grid(horizontalSpacing:42,verticalSpacing:20) {
                GridRow {
                    metric(L.t("活动休息","Movement"),"\(report.breaks)")
                    metric(L.t("护眼休息","Eye breaks"),"\(report.eyes)")
                }
                GridRow {
                    metric(L.t("饮水","Hydration"),"\(report.water) ml")
                    metric(L.t("专注","Focus"),fmtDuration(report.focused))
                }
            }
            Text(Date.now,style:.date).font(.caption)
        }.foregroundStyle(.white).padding(42).frame(width:520,alignment:.leading)
            .background(LinearGradient(colors:[accent.opacity(0.36),.clear],startPoint:.topLeading,endPoint:.bottomTrailing))
            .background(Color(red:0.04,green:0.08,blue:0.13))
    }
    func metric(_ title:String,_ value:String) -> some View {
        VStack(alignment:.leading) { Text(title).opacity(0.7); Text(value).font(.title2.bold()) }
            .frame(maxWidth:.infinity,alignment:.leading)
    }
    @MainActor func save() throws {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "UsageReminder-\(count).png"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let renderer = ImageRenderer(content:self)
        renderer.scale = 2
        guard let image = renderer.cgImage, let data = NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:])
        else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to:url,options:.atomic)
    }
}
