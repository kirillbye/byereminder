import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject var vm: ReminderManager
    @State private var importing = false
    func setting<T>(_ key: WritableKeyPath<SettingsManager,T>) -> Binding<T> {
        Binding(get:{ vm.data.settings[keyPath:key] },set:{ value in vm.commit { $0.settings[keyPath:key] = value } })
    }
    func options(_ title: String, _ key: WritableKeyPath<SettingsManager,Int>, _ names: [String]) -> some View {
        Picker(L(title),selection:setting(key)) {
            ForEach(names.indices,id:\.self) { i in Text(L(names[i])).tag(i) }
        }
    }
    var body: some View {
        Form {
            Section {
                Picker(L("Language"),selection:setting(\.lang)) {
                    Text(L("System")).tag("system")
                    Text("Русский").tag("ru")
                    Text("English").tag("en")
                }
                options("Theme",\.appearance,["System","Light","Dark"])
                Toggle(L("Birthdays"),isOn:setting(\.birthdays))
                SortPicker()
                options("First weekday",\.firstDay,["System","Sunday","Monday","Tuesday","Wednesday","Thursday","Friday","Saturday"])
                options("Time",\.clock,["System","24 h","12 h"])
                options("Date",\.dateStyle,["System","DD.MM.YYYY","MM/DD/YYYY"])
            }
            Section(L("New reminders")) {
                SoundPicker(choice:setting(\.sound))
                Button(L("Import WAV")) { importing = true }
                Text(L("PCM WAV under 30 seconds")).font(.footnote).foregroundStyle(.secondary)
                AlertsEditor(snooze:setting(\.snooze),advance:setting(\.advance),nag:setting(\.nag),attempts:setting(\.attempts))
            }
            Section(L("Notifications")) {
                Toggle(L("Badge"),isOn:setting(\.badge))
                MinutePicker(title:"Shortcut 1",value:setting(\.shortcut),options:delays)
                MinutePicker(title:"Shortcut 2",value:setting(\.otherShortcut),options:delays)
                NavigationLink(L("Diagnostics")) { DiagnosticsView() }
            }
            BackupPanel()
            Section(L("About")) {
                let info = Bundle.main.infoDictionary
                LabeledContent("Bye Reminder",value:(info?["CFBundleShortVersionString"] as? String ?? "") + " (" + (info?["CFBundleVersion"] as? String ?? "") + ")")
                Text(L("Original sounds and icon. Code under MIT. Apple SF Symbols.")).font(.footnote)
            }
        }.navigationTitle(L("Settings")).navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented:$importing,allowedContentTypes:[.wav]) { result in
            do {
                let name = try SoundManager.install(result.get())
                vm.commit { $0.settings.sound = name }
            } catch { vm.message = L("PCM WAV under 30 seconds") + "\n" + error.localizedDescription }
        }
    }
}
struct DiagnosticsView: View {
    @EnvironmentObject var vm: ReminderManager
    var d: NotificationDiagnostics { vm.diagnostics }
    var body: some View {
        Form {
            Section {
                LabeledContent(L("Notifications"),value:L(d.auth == .notDetermined ? "Not requested" : (d.allowed ? "Allowed" : "Denied")))
                LabeledContent(L("Sound"),value:L(d.sound ? "On" : "Off"))
                LabeledContent(L("Lock screen"),value:L(d.lock ? "On" : "Off"))
                LabeledContent(L("Scheduled"),value:"\(d.pending)")
                LabeledContent(L("Delivered"),value:"\(d.delivered)")
                LabeledContent(L("Next"),value:d.next?.formatted() ?? "—")
                LabeledContent(L("Queue"),value:L(!d.allowed ? "Off" : (!d.errors.isEmpty ? "Error" : (d.full ? "Limited" : "Ready"))))
                if d.full { Text(L("Only the nearest alerts fit. Open the app regularly to refill the queue.")).foregroundStyle(.orange) }
                ForEach(d.errors.indices,id:\.self) { i in Text(d.errors[i]).foregroundStyle(.red) }
            }
            Section(L("Test notification")) {
                ForEach([5,30,60],id:\.self) { n in
                    Button("\(n) " + L("sec")) { Task { await vm.notifications.test(n) } }
                }
            }
            Section {
                Button(L("Reschedule")) { vm.notifications.refresh(prompt:true) }
                Button(L("System settings")) {
                    if let url = URL(string:UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
                }
            }
        }.navigationTitle(L("Diagnostics")).navigationBarTitleDisplayMode(.inline)
        .task { await vm.notifications.refresh().value }
        .refreshable { await vm.notifications.refresh().value }
    }
}
