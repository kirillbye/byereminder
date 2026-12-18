import SwiftUI

struct TaskEditor: View {
    @State var r: Reminder
    @EnvironmentObject var vm: ReminderManager
    @Environment(\.dismiss) var dismiss
    @State private var single = false
    @State private var newCheck = ""
    var original: Reminder? { vm.data.reminders.first { $0.id == r.id } }
    var s: SettingsManager { vm.data.settings }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(L(r.birthday ? "Name" : "Reminder text"),text:$r.title,axis:.vertical)
                    TextField(L("Description"),text:$r.notes,axis:.vertical)
                    HStack {
                        TextField(L("Phone"),text:$r.phone).keyboardType(.phonePad)
                        let number = r.phone.filter { $0.isNumber || $0 == "+" }
                        if !number.isEmpty, let url = URL(string:"tel:"+number) { Link(destination:url) { Image(systemName:"phone.fill") } }
                    }
                    if original?.rule.repeating == true {
                        Picker(L("Edit"),selection:$single) {
                            Text(L("Series")).tag(false)
                            Text(L("This occurrence")).tag(true)
                        }
                    }
                }
                schedule
                Section {
                    Picker(L("Category"),selection:$r.folder) {
                        Text(L("None")).tag(nil as UUID?)
                        ForEach(vm.data.folders) { f in Label(f.label,systemImage:f.icon).tag(Optional(f.id)) }
                    }
                    Picker(L("Priority"),selection:$r.priority) {
                        Text(L("Normal")).tag(0)
                        Text(L("Important")).tag(1)
                        Text(L("Urgent")).tag(2)
                    }
                    Toggle(L("Pin"),isOn:$r.pinned)
                    DisclosureGroup(L("Color and icon")) { AppearanceGrid(color:$r.color,icon:$r.icon) }
                }
                if r.timing != .noTime {
                    Section(L("Notifications")) {
                        SoundPicker(choice:$r.sound)
                        AlertsEditor(snooze:$r.snooze,advance:$r.advance,nag:$r.nag,attempts:$r.attempts)
                    }
                }
                Section(L("Checklist")) {
                    ForEach($r.checks) { $item in
                        HStack {
                            Button { item.done.toggle() } label: { Image(systemName:item.done ? "checkmark.circle.fill" : "circle") }.buttonStyle(.borderless)
                            TextField(L("Item"),text:$item.title)
                        }
                    }.onDelete { r.checks.remove(atOffsets:$0) }
                    HStack {
                        TextField(L("Item"),text:$newCheck).onSubmit(appendCheck)
                        Button(action:appendCheck) { Image(systemName:"plus") }.disabled(newCheck.isEmpty)
                    }
                }
                if let original {
                    Section {
                        if original.status == .active {
                            Button(L("Complete")) { vm.finish(original); dismiss() }
                            if original.rule.repeating {
                                Button(L("Skip next")) { vm.finish(original,skip:true); dismiss() }
                                Button(L("Delete occurrence"),role:.destructive) { vm.finish(original,skip:true); dismiss() }
                            }
                        } else if original.status == .completed {
                            Button(L("Restore")) { vm.update([r.id]) { $0.status = .active }; dismiss() }
                        }
                        Button(L(original.rule.repeating ? "Delete series" : "Delete"),role:.destructive) {
                            vm.update([r.id]) { $0.moveToTrash() }
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(L(original == nil ? "Add" : "Edit")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button(L("Cancel")) { dismiss() } }
                ToolbarItem(placement:.confirmationAction) {
                    Button(L("Save")) {
                        appendCheck()
                        if vm.save(r,single:single) { dismiss() }
                    }.disabled(r.title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
    func appendCheck() {
        if !newCheck.isEmpty { r.checks.append(Check(title:newCheck)); newCheck = "" }
    }
    var schedule: some View {
        Section {
            Picker(L("Time"),selection:$r.timing) {
                ForEach(Timing.allCases,id:\.self) { t in Text(L(t.rawValue)).tag(t) }
            }
            DatePicker(L("Date"),selection:$r.due,displayedComponents:r.timing == .timed ? [.date,.hourAndMinute] : [.date])
            if r.timing == .allDay { Text(L("Alert at 09:00")).font(.footnote).foregroundStyle(.secondary) }
            if r.timing == .noTime { Text(L("No alert")).font(.footnote).foregroundStyle(.secondary) }
            HStack {
                Button(L("Today")) { setDay(0) }
                Spacer()
                Button(L("Tomorrow")) { setDay(1) }
                Spacer()
                Menu(L("Later")) {
                    ForEach(delays,id:\.self) { n in
                        Button("\(n) " + L("min")) { r.timing = .timed; r.due = Date().addingTimeInterval(Double(n*60)) }
                    }
                }
            }.buttonStyle(.borderless)
            if let date = r.postponed {
                Button(L("Cancel snooze") + " · " + s.format(date,time:true)) { r.postponed = nil }
            }
            if !single {
                NavigationLink { RepeatEditor(rule:$r.rule,start:r.due) } label: {
                    LabeledContent(L("Repeat"),value:L(r.rule.kind.rawValue))
                }.accessibilityIdentifier("repeatRule")
                if r.rule.repeating { Toggle(L("Pause"),isOn:$r.paused) }
            }
        }
    }
    func setDay(_ offset: Int) {
        let c = s.calendar
        let date = c.date(byAdding:.day,value:offset,to:Date()) ?? Date()
        r.due = c.date(bySettingHour:c.component(.hour,from:r.due),minute:c.component(.minute,from:r.due),second:0,of:date) ?? date
    }
}

struct RepeatEditor: View {
    @Binding var rule: Rule
    let start: Date
    @Environment(\.calendar) private var c
    @State private var time = Date()
    var body: some View {
        Form {
            Picker(L("Repeat"),selection:$rule.kind) {
                ForEach(Frequency.allCases,id:\.self) { f in Text(L(f.rawValue)).tag(f) }
            }.pickerStyle(.inline)
            .onChange(of:rule.kind) { _, value in
                rule.step = 1
                rule.days = []
                rule.times = []
                if value == .selected { rule.days = [c.component(.weekday,from:start)] }
                if value == .monthDays { rule.days = [c.component(.day,from:start)] }
                if value == .times { rule.times = [minutes(start)] }
                if value == .once { rule = Rule() }
            }
            if [.minutes,.hours,.days,.weeks,.months,.years].contains(rule.kind) {
                Stepper(L("Every") + " \(rule.step)",value:$rule.step,in:1...9999)
            }
            if rule.kind == .monthDays || rule.kind == .selected {
                let week = rule.kind == .selected
                LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:7)) {
                    ForEach(0..<(week ? 7 : 31),id:\.self) { i in
                        let d = week ? ((i+c.firstWeekday-1)%7)+1 : i+1
                        Button {
                            if rule.days.contains(d) { rule.days.remove(d) } else { rule.days.insert(d) }
                        } label: {
                            Text(week ? c.shortWeekdaySymbols[d-1] : "\(d)").font(.footnote)
                                .frame(width:33,height:33).background(rule.days.contains(d) ? accent : Color.clear,in:Circle())
                                .foregroundStyle(rule.days.contains(d) ? Color.white : Color.primary)
                        }.buttonStyle(.plain)
                    }
                }
            }
            if rule.kind == .times {
                ForEach(rule.times.sorted(),id:\.self) { m in
                    Button(String(format:"%02d:%02d  −",m/60,m%60)) { rule.times.remove(m) }
                }
                HStack {
                    DatePicker(L("Time"),selection:$time,displayedComponents:.hourAndMinute)
                    Button(L("Add")) { rule.times.insert(minutes(time)) }
                }
            }
            if rule.repeating {
                Section(L("End")) {
                    Picker(L("End"),selection:Binding(get:{ rule.count != nil ? 1 : (rule.through != nil ? 2 : 0) },set:{ n in
                        rule.count = n == 1 ? 10 : nil
                        rule.through = n == 2 ? c.date(byAdding:.month,value:1,to:start) : nil
                    })) {
                        Text(L("Never")).tag(0)
                        Text(L("Count")).tag(1)
                        Text(L("Date")).tag(2)
                    }
                    if rule.count != nil {
                        Stepper(L("Occurrences") + " \(rule.count ?? 1)",value:Binding(get:{rule.count ?? 1},set:{rule.count = $0}),in:1...9999)
                    }
                    if rule.through != nil {
                        DatePicker(L("Through"),selection:Binding(get:{rule.through ?? start},set:{rule.through = $0}),in:start...,displayedComponents:.date)
                    }
                }
            }
        }.navigationTitle(L("Repeat")).navigationBarTitleDisplayMode(.inline)
    }
    func minutes(_ date: Date) -> Int { c.component(.hour,from:date)*60 + c.component(.minute,from:date) }
}
