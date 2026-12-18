import SwiftUI

struct CalendarView: View {
    @EnvironmentObject var vm: ReminderManager
    @Binding var date: Date
    @State private var mode = 0
    var c: Calendar { vm.data.settings.calendar }
    var unit: Calendar.Component { mode == 0 ? .month : (mode == 1 ? .weekOfYear : .day) }
    var days: [Date] {
        let start = c.dateInterval(of:unit,for:date)?.start ?? date
        let first = mode == 0 ? (c.dateInterval(of:.weekOfYear,for:start)?.start ?? start) : start
        return (0..<(mode == 0 ? 42 : (mode == 1 ? 7 : 1))).compactMap { c.date(byAdding:.day,value:$0,to:first) }
    }
    func shift(_ delta: Int) { date = c.date(byAdding:unit,value:delta,to:date) ?? date }
    struct Occurrence: Identifiable {
        let r: Reminder
        let time: Date
        var id: String { r.id.uuidString + String(time.timeIntervalSince1970) }
    }
    func entries(_ range: [Date]) -> [Date:[Occurrence]] {
        guard let start = range.first, let last = range.last, let end = c.date(byAdding:.day,value:1,to:last) else { return [:] }
        var result: [Date:[Occurrence]] = [:]
        for item in vm.data.reminders where item.status == .active && !item.paused {
            var r = item
            RecurrenceEngine.seek(&r,from:start,calendar:c)
            while r.status == .active && r.effective < end {
                let t = r.effective
                result[c.startOfDay(for:t),default:[]].append(Occurrence(r:item,time:t))
                if [.minutes,.hours].contains(r.rule.kind) {
                    let tomorrow = c.date(byAdding:.day,value:1,to:c.startOfDay(for:t)) ?? end
                    r.advanceOccurrence(c)
                    RecurrenceEngine.seek(&r,from:tomorrow,calendar:c)
                } else {
                    r.advanceOccurrence(c)
                    if r.effective <= t { RecurrenceEngine.seek(&r,from:t.addingTimeInterval(1),calendar:c) }
                }
            }
        }
        for log in vm.data.history where log.kind == .done && log.due >= start && log.due < end {
            var row = Reminder()
            row.id = log.id
            row.title = log.title
            row.status = .completed
            result[c.startOfDay(for:log.due),default:[]].append(Occurrence(r:row,time:log.due))
        }
        return result
    }
    var body: some View {
        let dates = days
        let map = entries(dates)
        VStack(spacing:5) {
            HStack {
                Button { shift(-1) } label: { Image(systemName:"chevron.left").frame(width:44,height:36) }
                Spacer()
                Text(date,format:.dateTime.month(.wide).year()).font(.headline)
                Spacer()
                Button { shift(1) } label: { Image(systemName:"chevron.right").frame(width:44,height:36) }
            }
            if mode != 2 {
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:0),count:7),spacing:3) {
                    ForEach(Array(dates.prefix(7)),id:\.self) { d in
                        Text(d,format:.dateTime.weekday(.short)).font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(dates,id:\.self) { day in
                        cell(day,map[day] ?? [])
                    }
                }.gesture(DragGesture(minimumDistance:40).onEnded { v in
                    if abs(v.translation.width) > abs(v.translation.height) { shift(v.translation.width < 0 ? 1 : -1) }
                })
            }
            Picker("",selection:$mode) {
                Text(L("Month")).tag(0)
                Text(L("Week")).tag(1)
                Text(L("Day")).tag(2)
            }.pickerStyle(.segmented).padding(.horizontal)
            let rows = map[c.startOfDay(for:date)] ?? []
            List {
                Section(vm.data.settings.format(date) + " · \(rows.count)") {
                    ForEach(rows.sorted { $0.time < $1.time }) { entry in
                        if entry.r.status == .completed { Label(entry.r.title,systemImage:"checkmark").strikethrough() }
                        else if entry.time == entry.r.effective { TaskRow(r:entry.r,showDate:false) }
                        else {
                            Button { vm.edit = entry.r } label: {
                                Label(vm.data.settings.format(entry.time,time:true) + "   " + entry.r.title,systemImage:"repeat")
                            }
                        }
                    }
                }
            }.listStyle(.plain)
        }
    }
    func cell(_ day: Date, _ items: [Occurrence]) -> some View {
        let selected = c.isDate(day,inSameDayAs:date)
        return Button { date = day } label: {
            VStack(spacing:1) {
                Text(String(c.component(.day,from:day))).font(.system(size:17))
                    .foregroundStyle(selected ? Color.white : (c.isDateInToday(day) ? accent : Color.primary))
                    .frame(width:29,height:29).background(selected ? accent : Color.clear,in:Circle())
                HStack(spacing:2) {
                    ForEach(Array(items.prefix(3))) { e in
                        Circle().fill(tone(e.r.color ?? vm.data.folders.first(where:{$0.id == e.r.folder})?.color)).frame(width:5,height:5)
                    }
                    if items.count > 1 { Text("\(items.count)").font(.system(size:9)) }
                }.frame(height:10)
            }.opacity(mode == 0 && !c.isDate(day,equalTo:date,toGranularity:.month) ? 0.3 : 1)
        }.buttonStyle(.plain)
    }
}
