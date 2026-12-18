import SwiftUI

enum Tab: String, CaseIterable {
    case reminders = "Reminders", birthdays = "Birthdays", calendar = "Calendar", more = "More"
    var icon: String {
        switch self {
        case .reminders: return "bell.fill"
        case .birthdays: return "gift.fill"
        case .calendar: return "calendar"
        case .more: return "ellipsis"
        }
    }
}
struct Home: View {
    @EnvironmentObject var vm: ReminderManager
    @State private var tab = Tab.reminders
    @State private var date = Date()
    @State private var search = false
    @State private var query = ""
    @State private var folder: UUID?
    @State private var filter = 0
    @State private var bulk = false
    @State private var selection = Set<UUID>()
    var s: SettingsManager { vm.data.settings }
    var body: some View {
        ZStack(alignment:.bottom) {
            VStack(spacing:0) {
                if !vm.ready {
                    Spacer()
                    Text(L("Could not read the database"))
                    Button(L("Restore previous save")) { vm.recover() }
                    BackupPanel()
                    Spacer()
                } else if tab == .more {
                    NavigationStack { MoreView() }
                } else {
                    header
                    if vm.diagnostics.full || vm.diagnostics.auth == .denied || !vm.diagnostics.errors.isEmpty {
                        Button { tab = .more } label: {
                            Label(L("Check notification diagnostics"),systemImage:"exclamationmark.triangle")
                                .font(.footnote).padding(6).frame(maxWidth:.infinity)
                        }.background(accent.opacity(0.08))
                    }
                    if tab == .calendar {
                        CalendarView(date:$date)
                    } else {
                        if search {
                            HStack {
                                Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                                TextField(L("Search"),text:$query)
                                Button(L("Cancel")) { search = false; query = "" }
                            }.padding(10)
                        }
                        TimelineView(.periodic(from:.now,by:60)) { context in
                            TaskList(birthdays:tab == .birthdays,query:query,folder:folder,filter:filter,
                                     now:context.date,bulk:bulk,selection:$selection)
                        }
                    }
                }
                if vm.ready { bar }
            }
            if let draft = vm.quick {
                Color.black.opacity(0.18).ignoresSafeArea().onTapGesture { vm.quick = nil }
                QuickEntry(r:draft).transition(.move(edge:.bottom))
            }
        }
        .animation(.easeOut(duration:0.2),value:vm.quick?.id)
        .sheet(item:$vm.edit) { r in TaskEditor(r:r).modifier(ErrorNote()) }
        .modifier(ErrorNote())
        .onChange(of:s.birthdays) { _, value in if !value && tab == .birthdays { tab = .reminders } }
    }
    private var header: some View {
        ZStack {
            Text(L(tab.rawValue)).font(.headline)
            HStack {
                if tab == .calendar { Button(L("Today")) { date = Date() } }
                else if bulk { Button(L("Cancel")) { bulk = false; selection.removeAll() } }
                else { menu }
                Spacer()
                Button {
                    if tab == .birthdays { vm.edit = s.make(Date().addingTimeInterval(3600),birthday:true) }
                    else {
                        var d = Date().addingTimeInterval(3600)
                        if tab == .calendar && !s.calendar.isDateInToday(date) {
                            d = s.calendar.date(bySettingHour:9,minute:0,second:0,of:date) ?? date
                        }
                        var r = s.make(d)
                        r.folder = folder
                        vm.quick = r
                    }
                } label: { Image(systemName:"plus").font(.system(size:24,weight:.regular)).frame(width:40,height:44) }
                .accessibilityLabel(L("Add")).accessibilityIdentifier("add")
            }.padding(.horizontal,12)
        }.frame(height:44).background(Color(uiColor:.secondarySystemBackground).ignoresSafeArea(edges:.top))
        .overlay(alignment:.bottom) { Divider() }
    }
    private var menu: some View {
        Menu {
            Button(L("Search"),systemImage:"magnifyingglass") { search = true }
            Button(L("Select"),systemImage:"checkmark.circle") { bulk = true }
            if tab == .birthdays {
                Button(L("Import contacts")) { Task { await vm.importBirthdays() } }
            }
            Picker(L("Show"),selection:$filter) {
                ForEach(Array(["All","Overdue","Today","Tomorrow","Upcoming","Completed","Paused"].enumerated()),id:\.offset) { i,k in Text(L(k)).tag(i) }
            }
            Menu(L("Categories")) {
                Button(L("All")) { folder = nil }
                ForEach(vm.data.folders) { f in Button(f.label) { folder = f.id } }
            }
            SortPicker()
        } label: {
            Image(systemName:filter != 0 || folder != nil ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                .font(.title3).frame(width:40,height:44)
        }
    }
    @ViewBuilder private var bar: some View {
        Divider()
        HStack(spacing:0) {
            if bulk {
                Text("\(selection.count)").padding(.horizontal)
                Spacer()
                Menu(L("Categories")) {
                    Button(L("None")) { vm.update(selection) { $0.folder = nil } }
                    ForEach(vm.data.folders) { f in Button(f.label) { vm.update(selection) { $0.folder = f.id } } }
                }
                Spacer()
                Button(L("Delete"),role:.destructive) {
                    vm.update(selection) { $0.moveToTrash() }
                    bulk = false
                    selection.removeAll()
                }.padding(.trailing)
            } else {
                ForEach(Tab.allCases.filter { $0 != .birthdays || s.birthdays },id:\.self) { t in
                    Button {
                        tab = t
                        filter = 0
                        folder = nil
                        query = ""
                        search = false
                    } label: {
                        VStack(spacing:3) {
                            Image(systemName:t.icon).font(.system(size:22)).frame(height:25)
                            Text(L(t.rawValue)).font(.system(size:10)).lineLimit(1).minimumScaleFactor(0.75)
                        }.foregroundStyle(tab == t ? accent : Color.gray).frame(maxWidth:.infinity).contentShape(Rectangle())
                    }.accessibilityIdentifier(t.rawValue)
                }
            }
        }.frame(height:51).background(Color(uiColor:.secondarySystemBackground).ignoresSafeArea(edges:.bottom))
    }
}
struct QuickEntry: View {
    @State var r: Reminder
    @FocusState private var focus: Bool
    @EnvironmentObject var vm: ReminderManager
    var body: some View {
        VStack(spacing:0) {
            DatePicker("",selection:$r.due).labelsHidden().datePickerStyle(.wheel)
                .frame(maxWidth:.infinity).frame(height:176).clipped()
            Divider()
            HStack {
                Button { vm.quick = nil; vm.edit = r } label: { Image(systemName:"ellipsis.circle").font(.title2) }
                    .accessibilityLabel(L("Details")).accessibilityIdentifier("details")
                TextField(L("Reminder text"),text:$r.title).focused($focus).onSubmit(save).submitLabel(.done)
                Button(action:save) { Image(systemName:"checkmark").font(.title2.bold()).frame(width:38,height:44) }
                    .disabled(r.title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel(L("Save"))
            }.padding(.horizontal,14).background(Color(uiColor:.systemBackground))
        }.background(.regularMaterial).onAppear { focus = true }
    }
    func save() { if vm.save(r) { vm.quick = nil } }
}
struct SortPicker: View {
    @EnvironmentObject var vm: ReminderManager
    var body: some View {
        Picker(L("Sort"),selection:Binding(get:{vm.data.settings.sort},set:{ n in vm.commit { $0.settings.sort = n } })) {
            Text(L("Date")).tag(0)
            Text(L("Priority")).tag(1)
            Text(L("Title")).tag(2)
        }
    }
}
