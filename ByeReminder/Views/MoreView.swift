import SwiftUI
import UniformTypeIdentifiers

struct MoreView: View {
    @EnvironmentObject var vm: ReminderManager
    var body: some View {
        List {
            Section {
                NavigationLink { SettingsView() } label: { Label(L("Settings"),systemImage:"gearshape.fill") }
                NavigationLink { Shelf(status:.completed) } label: { Label(L("Completed"),systemImage:"checkmark.circle.fill") }
                NavigationLink { Categories() } label: { Label(L("Categories"),systemImage:"tag.fill") }
                NavigationLink { DiagnosticsView() } label: { Label(L("Diagnostics"),systemImage:"bell.fill") }
            }
            Section {
                NavigationLink { Shelf(status:.template) } label: { Label(L("Templates"),systemImage:"doc.on.doc.fill") }
                NavigationLink { Shelf(status:.trash) } label: { Label(L("Trash"),systemImage:"trash.fill") }
                NavigationLink { HistoryView() } label: { Label(L("History"),systemImage:"chart.bar.fill") }
                NavigationLink { Form { BackupPanel() }.navigationTitle(L("Backup")) } label: {
                    Label(L("Backup"),systemImage:"externaldrive.fill")
                }
                Button(L("Import contacts")) { Task { await vm.importBirthdays() } }
            }
        }.listStyle(.grouped).navigationTitle(L("More")).navigationBarTitleDisplayMode(.inline)
    }
}

struct HistoryView: View {
    @EnvironmentObject var vm: ReminderManager
    var body: some View {
        let log = vm.data.history
        List {
            Section {
                LabeledContent(L("Completed"),value:String(log.filter { $0.kind == .done }.count))
                LabeledContent(L("Today"),value:String(log.filter { $0.kind == .done && Calendar.current.isDateInToday($0.at) }.count))
                LabeledContent(L("Snoozed"),value:String(log.filter { $0.kind == .deferred }.count))
            }
            Section(L("History")) {
                ForEach(Array(log.reversed())) { event in
                    VStack(alignment:.leading,spacing:4) {
                        Text(event.title)
                        Text(L(event.kind.rawValue) + " · " + event.at.formatted()).font(.caption).foregroundStyle(.secondary)
                        if let end = event.until { Text(end,style:.time).font(.caption) }
                    }
                }
            }
        }.navigationTitle(L("History"))
    }
}
struct Shelf: View {
    let status: Status
    @EnvironmentObject var vm: ReminderManager
    @State private var remove: UUID?
    var body: some View {
        List {
            ForEach(vm.data.reminders.filter { $0.status == status }) { r in
                if status == .trash {
                    HStack {
                        Text(r.title)
                        Spacer()
                        Button(L("Restore")) { vm.update([r.id]) { $0.status = $0.beforeTrash ?? .active } }
                        Button(role:.destructive) { remove = r.id } label: { Image(systemName:"trash") }
                    }.buttonStyle(.borderless)
                } else if status == .template {
                    Button(r.title) { vm.edit = vm.copy(r) }
                        .swipeActions {
                            Button(L("Delete"),role:.destructive) { vm.update([r.id]) { $0.moveToTrash() } }
                            Button(L("Edit")) { vm.edit = r }
                        }
                } else { TaskRow(r:r) }
            }
        }.navigationTitle(L(status == .trash ? "Trash" : (status == .template ? "Templates" : "Completed")))
        .confirmationDialog(L("Delete permanently?"),isPresented:Binding(get:{remove != nil},set:{ if !$0 { remove = nil } }),titleVisibility:.visible,presenting:remove) { id in
            Button(L("Delete"),role:.destructive) { vm.commit { a in a.reminders.removeAll { $0.id == id } } }
        }
    }
}

struct Categories: View {
    @EnvironmentObject var vm: ReminderManager
    @State private var edit: Folder?
    @State private var removing: Folder?
    var body: some View {
        List {
            ForEach(vm.data.folders) { f in
                Button { edit = f } label: { Label(f.label,systemImage:f.icon).foregroundStyle(tone(f.color)) }
                    .swipeActions { Button(L("Delete"),role:.destructive) { removing = f } }
            }.onMove { from,to in vm.commit { $0.folders.move(fromOffsets:from,toOffset:to) } }
        }.navigationTitle(L("Categories"))
        .toolbar {
            EditButton()
            Button { edit = Folder(name:"",icon:"tag.fill",color:0) } label: { Image(systemName:"plus") }
        }
        .sheet(item:$edit) { f in FolderEditor(f:f) }
        .confirmationDialog(L("Move reminders to"),isPresented:Binding(get:{removing != nil},set:{ if !$0 { removing = nil } }),titleVisibility:.visible,presenting:removing) { old in
            ForEach(vm.data.folders.filter { $0.id != old.id }) { dest in Button(dest.label) { remove(old.id,to:dest.id) } }
            Button(L("No category"),role:.destructive) { remove(old.id,to:nil) }
        }
    }
    func remove(_ id: UUID, to target: UUID?) {
        vm.commit { a in
            a.folders.removeAll { $0.id == id }
            for i in a.reminders.indices where a.reminders[i].folder == id { a.reminders[i].folder = target }
        }
    }
}
struct FolderEditor: View {
    @State var f: Folder
    @EnvironmentObject var vm: ReminderManager
    @Environment(\.dismiss) var dismiss
    var body: some View {
        NavigationStack {
            Form {
                TextField(L("Name"),text:Binding(get:{ f.label },set:{ f.name = $0; f.builtin = false }))
                AppearanceGrid(color:Binding(get:{f.color},set:{ f.color = $0 ?? 0 }),icon:$f.icon,automatic:false)
            }.navigationTitle(L("Category")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button(L("Save")) {
                    if vm.commit({ a in
                        if let i = a.folders.firstIndex(where:{ $0.id == f.id }) { a.folders[i] = f }
                        else { a.folders.append(f) }
                    }) { dismiss() }
                }.disabled(f.name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
        }
    }
}
struct BackupFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(_ data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw BackupManager.Invalid.format }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents:data) }
}
struct BackupPanel: View {
    @EnvironmentObject var vm: ReminderManager
    @State private var importing = false
    @State private var exporting = false
    @State private var file: BackupFile?
    @State private var candidate: Archive?
    var body: some View {
        Section(L("Backup")) {
            Button(L("Export JSON")) {
                do { file = BackupFile(try BackupManager.encode(vm.data)); exporting = true }
                catch { vm.message = error.localizedDescription }
            }.disabled(!vm.ready)
            Button(L("Import JSON")) { importing = true }
            Text(L("JSON contains private data. Save it securely. Audio files are separate.")).font(.footnote).foregroundStyle(.secondary)
        }
        .fileExporter(isPresented:$exporting,document:file,contentType:.json,defaultFilename:"ByeReminder-\(Int(Date().timeIntervalSince1970))") { result in
            if case .failure(let error) = result { vm.message = error.localizedDescription }
        }
        .fileImporter(isPresented:$importing,allowedContentTypes:[.json]) { result in
            do {
                let url = try result.get()
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                candidate = try BackupManager.decode(Data(contentsOf:url))
            } catch { vm.message = error.localizedDescription }
        }
        .confirmationDialog(L("Replace all data?") + " \(candidate?.reminders.count ?? 0)",isPresented:Binding(get:{candidate != nil},set:{if !$0 { candidate = nil }}),titleVisibility:.visible,presenting:candidate) { value in
            Button(L("Restore"),role:.destructive) {
                do { try vm.replace(value) } catch { vm.message = error.localizedDescription }
            }
        }
    }
}
