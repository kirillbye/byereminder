import SwiftUI

struct TaskList: View {
    @EnvironmentObject var vm: ReminderManager
    let birthdays: Bool
    let query: String
    let folder: UUID?
    let filter: Int
    let now: Date
    let bulk: Bool
    @Binding var selection: Set<UUID>
    var groups: [Int:[Reminder]] {
        let c = vm.data.settings.calendar
        let sort = vm.data.settings.sort
        var result: [Int:[Reminder]] = [:]
        for r in vm.data.reminders {
            guard r.status == (filter == 5 ? .completed : .active),
                  r.birthday == birthdays || !vm.data.settings.birthdays,
                  folder == nil || r.folder == folder,
                  query.isEmpty || (r.title + " " + r.notes).localizedCaseInsensitiveContains(query) else { continue }
            let t = r.effective
            var g = 4
            if r.status == .completed { g = 5 }
            else if r.paused { g = 6 }
            else if (r.timing == .timed ? t < now : c.startOfDay(for:t) < c.startOfDay(for:now)) { g = 1 }
            else if c.isDateInToday(t) { g = 2 }
            else if c.isDateInTomorrow(t) { g = 3 }
            if filter == 0 || filter == g { result[g,default:[]].append(r) }
        }
        return result.mapValues { items in
            items.sorted { a,b in
                if a.pinned != b.pinned { return a.pinned }
                if sort == 1 && a.priority != b.priority { return a.priority > b.priority }
                if sort == 2 { return a.title.localizedStandardCompare(b.title) == .orderedAscending }
                return a.effective < b.effective
            }
        }
    }
    var body: some View {
        let rows = groups
        List {
            ForEach(rows.keys.sorted(),id:\.self) { i in
                Section {
                    ForEach(rows[i] ?? []) { r in
                        if bulk {
                            Button {
                                if selection.contains(r.id) { selection.remove(r.id) } else { selection.insert(r.id) }
                            } label: {
                                Label(r.title,systemImage:selection.contains(r.id) ? "checkmark.circle.fill" : "circle")
                            }
                        } else { TaskRow(r:r,showDate:i == 1 || i >= 4) }
                    }
                } header: {
                    Text(L(["","Overdue","Today","Tomorrow","Upcoming","Completed","Paused"][i]).uppercased())
                        .font(.system(size:13)).foregroundStyle(i == 1 ? accent : Color.secondary)
                }
            }
        }.listStyle(.plain)
        .overlay {
            if rows.isEmpty { Text(L(birthdays ? "No birthdays" : "No reminders")).foregroundStyle(.secondary) }
        }
    }
}
struct TaskRow: View {
    @EnvironmentObject var vm: ReminderManager
    let r: Reminder
    var showDate = true
    var projection: Date?
    @State private var snoozing = false
    var s: SettingsManager { vm.data.settings }
    var folder: Folder? { vm.data.folders.first { $0.id == r.folder } }
    var date: Date { projection ?? r.effective }
    var active: Bool { r.status == .active }
    var body: some View {
        Button {
            if let original = vm.data.reminders.first(where:{ $0.id == r.id }) { vm.edit = original }
        } label: {
            HStack(spacing:12) {
                VStack(spacing:3) {
                    Text(r.timing == .timed ? s.format(date,time:true) : L(r.timing.rawValue))
                        .font(.system(size:16)).lineLimit(1).minimumScaleFactor(0.65)
                    if showDate { Text(s.format(date)).font(.caption2).foregroundStyle(.secondary) }
                }.frame(width:78)
                VStack(alignment:.leading,spacing:4) {
                    HStack(spacing:5) {
                        if !r.icon.isEmpty || folder != nil {
                            Image(systemName:r.icon.isEmpty ? (folder?.icon ?? "bell") : r.icon)
                                .foregroundStyle(tone(r.color ?? folder?.color))
                        }
                        if r.priority > 0 { Text(r.priority == 1 ? "!" : "!!").foregroundStyle(accent) }
                        Text(r.title).strikethrough(!active).lineLimit(2)
                    }
                    if !r.notes.isEmpty { Text(r.notes).foregroundStyle(.secondary).font(.footnote).lineLimit(1) }
                    HStack(spacing:5) {
                        if let folder { Text(folder.label).foregroundStyle(tone(r.color ?? folder.color)) }
                        if r.rule.repeating { Image(systemName:"repeat") }
                        if r.pinned { Image(systemName:"pin.fill") }
                        if r.paused { Image(systemName:"pause.fill") }
                        if r.postponed != nil { Image(systemName:"moon.zzz") }
                        if !r.checks.isEmpty { Text("\(r.checks.filter(\.done).count)/\(r.checks.count)") }
                        if active && r.timing == .timed { Text(date,style:.relative) }
                    }.lineLimit(1).font(.caption2).foregroundStyle(.secondary)
                }
                Spacer(minLength:0)
            }.foregroundStyle(Color.primary).padding(.vertical,4).contentShape(Rectangle())
        }.buttonStyle(.plain)
        .swipeActions(edge:.leading) {
            if active {
                Button(L("Complete"),systemImage:"checkmark") { vm.finish(r) }.tint(.green)
                Button(L("Snooze"),systemImage:"clock") { snoozing = true }.tint(.orange)
            } else { Button(L("Restore")) { vm.update([r.id]) { $0.status = .active } }.tint(.green) }
        }
        .swipeActions(edge:.trailing,allowsFullSwipe:false) {
            Button(L("Delete"),systemImage:"trash",role:.destructive) { vm.update([r.id]) { $0.moveToTrash() } }
            Button(L("Edit"),systemImage:"pencil") { vm.edit = r }.tint(.blue)
        }
        .contextMenu {
            if active {
                Button(L("Complete")) { vm.finish(r) }
                Button(L("Snooze")) { snoozing = true }
                if r.rule.repeating {
                    Button(L("Skip next")) { vm.finish(r,skip:true) }
                    Button(L(r.paused ? "Resume" : "Pause")) { vm.update([r.id]) { $0.paused.toggle() } }
                }
                Button(L(r.pinned ? "Unpin" : "Pin")) { vm.update([r.id]) { $0.pinned.toggle() } }
            }
            Button(L("Duplicate")) { vm.edit = vm.copy(r) }
            Button(L("Save template")) { vm.save(vm.copy(r,template:true)) }
            ShareLink(item:r.title + "\n" + r.notes + "\n" + s.format(date) + " " + s.format(date,time:true))
        }
        .confirmationDialog(L("Snooze"),isPresented:$snoozing) {
            ForEach(delays,id:\.self) { m in Button("\(m) " + L("min")) { vm.deferTask(r,m) } }
        }
    }
}
