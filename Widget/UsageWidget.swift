import WidgetKit
import SwiftUI
import Security

struct Snapshot: TimelineEntry {
    var date: Date
    var values = [0.0,0,0]
    var ml = 0, breaks = 0, eyes = 0
    var seconds = 0.0
    var week = [Int]()
    var spans = [[Double]]()
    var end = Date.distantPast
}
struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Snapshot { Snapshot(date: Date()) }
    func getSnapshot(in context: Context, completion: @escaping (Snapshot) -> Void) { completion(read()) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Snapshot>) -> Void) {
        let value = read()
        let refresh = Date().addingTimeInterval(900)
        completion(Timeline(entries:[value],policy:.after(value.end > Date() ? min(refresh,value.end) : refresh)))
    }
    private func read() -> Snapshot {
        var entry = Snapshot(date:Date())
        guard let task = SecTaskCreateFromSelf(nil),
              let groups = SecTaskCopyValueForEntitlement(task,"com.apple.security.application-groups" as CFString,nil) as? [String],
              let group = groups.first(where: { $0.hasSuffix(".UsageReminder") }),
              let data = UserDefaults(suiteName:group)?.dictionary(forKey:"snapshot"),
              let date = data["date"] as? Date, Calendar.current.isDateInToday(date) else { return entry }
        if let values = data["values"] as? [Double], values.count == 3 { entry.values = values }
        entry.ml = data["ml"] as? Int ?? 0
        entry.breaks = data["breaks"] as? Int ?? 0
        entry.eyes = data["eyes"] as? Int ?? 0
        entry.seconds = data["seconds"] as? Double ?? 0
        entry.spans = data["spans"] as? [[Double]] ?? []
        entry.week = data["week"] as? [Int] ?? []
        entry.end = data["end"] as? Date ?? .distantPast
        return entry
    }
}
struct GoalsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind:"goals",provider:Provider()) { entry in
            WidgetContent(entry:entry).containerBackground(.background,for:.widget)
        }.configurationDisplayName("UsageReminder").supportedFamilies([.systemSmall,.systemMedium,.systemLarge])
    }
}
struct WidgetContent: View {
    @Environment(\.widgetFamily) var family
    let entry: Snapshot
    var body: some View {
        VStack(alignment:.leading) {
            HStack {
                ZStack {
                    ForEach(0..<3,id:\.self) { i in
                        Circle().trim(from:0,to:max(0.01,entry.values[i]))
                            .stroke([Color.teal,.blue,.orange][i],style:StrokeStyle(lineWidth:7,lineCap:.round))
                            .rotationEffect(.degrees(-90)).padding(CGFloat(6+i*10))
                    }
                    Text("\(Int(entry.seconds/60))m").font(.caption.bold())
                }.aspectRatio(1,contentMode:.fit).frame(maxWidth:124,maxHeight:124)
                if family != .systemSmall {
                    VStack(alignment:.leading,spacing:8) {
                        Label("\(entry.breaks)",systemImage:"figure.walk")
                        Label("\(entry.eyes)",systemImage:"eye")
                        Label("\(entry.ml) ml",systemImage:"drop.fill")
                    }
                }
            }
            if family == .systemLarge {
                Canvas { context,size in
                    for span in entry.spans where span.count == 2 && span[1] > span[0] {
                        let box = CGRect(x:span[0]*size.width,y:0,width:(span[1]-span[0])*size.width,height:size.height)
                        context.fill(Path(roundedRect:box,cornerRadius:2),with:.color(.teal))
                    }
                }.frame(height:12).background(.secondary.opacity(0.12))
                HStack(alignment:.bottom) {
                    ForEach(entry.week.indices,id:\.self) { i in
                        VStack { Text("\(entry.week[i])m").font(.caption2)
                            RoundedRectangle(cornerRadius:5).fill(.teal.gradient)
                                .frame(height:max(3,80 * CGFloat(entry.week[i]) / CGFloat(max(1,entry.week.max() ?? 1))))
                        }
                    }
                }
            }
        }
    }
}
struct FocusWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind:"focus",provider:Provider()) { entry in
            VStack {
                Image(systemName:"timer").font(.title)
                if entry.end > entry.date {
                    Text(timerInterval:entry.date...entry.end,countsDown:true).monospacedDigit()
                } else { Text("UsageReminder") }
            }.containerBackground(.background,for:.widget)
        }.configurationDisplayName("Focus").supportedFamilies([.systemSmall])
    }
}
@main struct Widgets: WidgetBundle {
    var body: some Widget { GoalsWidget(); FocusWidget() }
}
