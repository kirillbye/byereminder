import SwiftUI
import Contacts

@MainActor
final class ReminderManager: ObservableObject {
    static let shared = ReminderManager()
    @Published private(set) var data = Archive()
    @Published var diagnostics = NotificationDiagnostics()
    @Published var message: String?
    @Published var edit: Reminder?
    @Published var quick: Reminder?
    @Published var ready = false
    let notifications = NotificationManager()
    private var db: PersistenceManager?
    init() {
        do {
            db = try PersistenceManager()
            data = try db!.load()
            ready = true
        } catch { message = error.localizedDescription }
        languageCode = data.settings.lang
        notifications.attach(self)
    }
    func recover() {
        do {
            guard let db else { throw BackupManager.Invalid.format }
            try replace(db.load(previous:true),rotate:false)
        } catch { message = error.localizedDescription }
    }
    func replace(_ value: Archive, rotate: Bool = true) throws {
        guard let db else { throw BackupManager.Invalid.format }
        var result = value
        result.changeZone(to:.current)
        result.requests = []
        for i in result.reminders.indices { result.reminders[i].revision = UUID() }
        try db.save(result,rotate:rotate && ready)
        ready = true
        data = result
        languageCode = data.settings.lang
        notifications.refresh(prompt:true)
    }
    func activate() {
        guard ready else { return }
        if data.zone != TimeZone.current.identifier { commit { $0.changeZone(to:.current) } }
        notifications.refresh()
    }
    func record(_ report: NotificationDiagnostics, _ ids: [String]) {
        diagnostics = report
        guard data.requests != ids else { return }
        var copy = data
        copy.requests = ids
        do { try db?.save(copy,rotate:false); data = copy }
        catch { message = error.localizedDescription }
    }

    @discardableResult func commit(prompt: Bool = false, _ change: (inout Archive) -> Void) -> Bool {
        guard ready, let db else { return false }
        var next = data
        change(&next)
        do {
            try db.save(next)
            languageCode = next.settings.lang
            data = next
            notifications.refresh(prompt:prompt)
            return true
        } catch { message = error.localizedDescription; return false }
    }
    @discardableResult func save(_ source: Reminder, single: Bool = false) -> Bool {
        var r = source
        r.title = r.title.trimmingCharacters(in:.whitespacesAndNewlines)
        let old = data.reminders.first { $0.id == r.id }
        if let old, old.revision != r.revision { message = L("Task changed. Reopen it."); return false }
        if single { r.id = UUID(); r.rule = Rule() }
        if single || old?.due != r.due || old?.rule != r.rule || old?.timing != r.timing {
            r.restart(calendar:data.settings.calendar)
        }
        guard BackupManager.valid(r), r.rule.through.map({ data.settings.calendar.compare(r.due,to:$0,toGranularity:.day) != .orderedDescending }) ?? true
        else { message = L("Check title, dates and repeat choices"); return false }
        r.revision = UUID()
        return commit(prompt:r.enabled) { a in
            if single, let i = a.reminders.firstIndex(where:{ $0.id == source.id }) {
                a.reminders[i].advanceOccurrence(a.settings.calendar)
                a.reminders[i].revision = UUID()
            }
            if let i = a.reminders.firstIndex(where:{ $0.id == r.id }) { a.reminders[i] = r }
            else { a.reminders.append(r) }
        }
    }
    func update(_ ids: Set<UUID>, _ action: (inout Reminder) -> Void) {
        commit { a in
            for i in a.reminders.indices where ids.contains(a.reminders[i].id) {
                action(&a.reminders[i])
                a.reminders[i].revision = UUID()
            }
        }
    }
    func finish(_ r: Reminder, skip: Bool = false) {
        commit { a in
            guard let i = a.reminders.firstIndex(where:{$0.id == r.id && $0.revision == r.revision}) else { return }
            a.history.append(Event(task:r.id,title:r.title,due:r.due,kind:skip ? .skipped : .done))
            var next = r
            next.advanceOccurrence(a.settings.calendar)
            next.revision = UUID()
            a.reminders[i] = next
        }
    }
    func deferTask(_ r: Reminder, _ minutes: Int) {
        commit(prompt:true) { a in
            guard let i = a.reminders.firstIndex(where:{$0.id == r.id && $0.revision == r.revision}) else { return }
            let date = Date(timeIntervalSince1970:ceil(Date().timeIntervalSince1970) + Double(minutes*60))
            a.history.append(Event(task:r.id,title:r.title,due:r.due,kind:.deferred,until:date))
            a.reminders[i] = r
            a.reminders[i].postponed = date
            a.reminders[i].revision = UUID()
        }
    }
    func copy(_ source: Reminder, template: Bool = false) -> Reminder {
        var r = source
        r.id = UUID()
        r.status = template ? .template : .active
        r.contact = nil
        r.paused = false
        r.due = max(Date().addingTimeInterval(3600),source.due)
        r.restart(calendar:data.settings.calendar)
        return r
    }
    func importBirthdays() async {
        do {
            let store = CNContactStore()
            guard try await store.requestAccess(for:.contacts) else { message = L("Contacts access denied"); return }
            let list = try await Task.detached {
                let req = CNContactFetchRequest(keysToFetch:[CNContactIdentifierKey,CNContactBirthdayKey,CNContactGivenNameKey,CNContactFamilyNameKey,CNContactPhoneNumbersKey] as [CNKeyDescriptor])
                var items: [(String,String,Int,Int,String)] = []
                try store.enumerateContacts(with:req) { contact,_ in
                    guard let b = contact.birthday, let m = b.month, let d = b.day else { return }
                    let name = (contact.givenName + " " + contact.familyName).trimmingCharacters(in:.whitespaces)
                    if !name.isEmpty { items.append((contact.identifier,name,m,d,contact.phoneNumbers.first?.value.stringValue ?? "")) }
                }
                return items
            }.value
            commit(prompt:true) { a in
                let c = a.settings.calendar
                for (id,name,m,d,phone) in list {
                    let i = a.reminders.firstIndex { $0.contact == id }
                    if let i, a.reminders[i].status != .active { continue }
                    guard let base = c.date(from:DateComponents(year:2000,month:m,day:d,hour:9)) else { continue }
                    var r = i.map { a.reminders[$0] } ?? a.settings.make(base,birthday:true)
                    r.contact = id
                    r.phone = phone
                    r.title = name
                    r.rule = Rule(kind:.years)
                    r.due = base
                    r.restart(calendar:c)
                    RecurrenceEngine.seek(&r,from:c.startOfDay(for:Date()),calendar:c)
                    r.revision = UUID()
                    if let i { a.reminders[i] = r } else { a.reminders.append(r) }
                }
            }
            message = L("Birthdays found") + " \(list.count)"
        } catch { message = error.localizedDescription }
    }
}
