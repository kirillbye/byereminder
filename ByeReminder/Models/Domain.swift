import Foundation

enum Frequency: String, Codable, CaseIterable {
    case once, minutes, hours, days, weeks, months, years, weekdays, weekends, selected, monthDays, times
}
struct Rule: Codable, Equatable {
    var kind = Frequency.once
    var step = 1
    var days = Set<Int>()
    var times = Set<Int>()
    var through: Date?
    var count: Int? // Includes the first occurrence
    var repeating: Bool { kind != .once }
}
struct Folder: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var icon: String
    var color: Int
    var builtin = false
    static var defaults: [Folder] {
        let icons = ["book.fill","briefcase.fill","person.fill","cart.fill","heart.fill","gift.fill","tag.fill"]
        return ["Study","Work","Personal","Shopping","Health","Birthdays","Other"].enumerated().map {
            Folder(name:$0.element, icon:icons[$0.offset], color:$0.offset, builtin:true)
        }
    }
}
struct Check: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var done = false
}
enum Timing: String, Codable, CaseIterable { case timed, allDay, noTime }
enum Status: String, Codable { case active, completed, trash, template }
struct Reminder: Identifiable, Codable, Equatable {
    var id = UUID()
    var title = ""
    var notes = ""
    var phone = ""
    var due = Date()
    var anchor = Date()
    var ordinal = 1
    var rule = Rule()
    var timing = Timing.timed
    var folder: UUID?
    var color: Int?
    var icon = ""
    var priority = 0
    var pinned = false
    var birthday = false
    var contact: String?
    var sound = "Default"
    var advance = 0
    var snooze = 10
    var postponed: Date?
    var nag = 5
    var attempts = 0
    var paused = false
    var status = Status.active
    var beforeTrash: Status?
    var checks: [Check] = []
    var revision = UUID()
    var effective: Date { postponed ?? due }
    var enabled: Bool { status == .active && !paused && timing != .noTime }

    mutating func restart(calendar: Calendar = .current) {
        postponed = nil
        ordinal = 1
        if timing != .timed { due = calendar.date(bySettingHour:9, minute:0, second:0, of:due) ?? due }
        due = Date(timeIntervalSince1970:floor(due.timeIntervalSince1970 / 60) * 60)
        anchor = due
        if !RecurrenceEngine.matches(self, calendar) {
            due = RecurrenceEngine.following(self, calendar) ?? due
        }
    }
    mutating func advanceOccurrence(_ calendar: Calendar = .current) {
        postponed = nil
        if let n = RecurrenceEngine.next(self, calendar) {
            due = n
            ordinal += 1
            for i in checks.indices { checks[i].done = false }
        } else { status = .completed }
    }
    mutating func moveToTrash() {
        if status != .trash { beforeTrash = status; status = .trash }
    }
}
struct Event: Identifiable, Codable, Equatable {
    enum Kind: String, Codable { case done, deferred, skipped }
    var id = UUID()
    var task: UUID
    var title: String
    var due: Date
    var at = Date()
    var kind: Kind
    var until: Date?
}
struct SettingsManager: Codable, Equatable {
    var lang = "system"
    var appearance = 0
    var sound = "Default"
    var snooze = 10
    var shortcut = 5
    var otherShortcut = 30
    var attempts = 0
    var nag = 5
    var advance = 0
    var firstDay = 0
    var clock = 0
    var dateStyle = 0
    var sort = 0
    var badge = true
    var birthdays = true
    var locale: Locale { lang == "system" ? .current : Locale(identifier:lang) }
    var calendar: Calendar {
        var c = Calendar(identifier:.gregorian)
        c.locale = locale
        c.timeZone = .current
        if firstDay != 0 { c.firstWeekday = firstDay }
        return c
    }
    func format(_ d: Date, time: Bool = false) -> String {
        let f = DateFormatter()
        f.locale = locale
        if time {
            if clock == 0 { f.timeStyle = .short }
            else { f.dateFormat = clock == 1 ? "HH:mm" : "h:mm a" }
        } else if dateStyle == 0 { f.dateStyle = .medium }
        else { f.dateFormat = dateStyle == 1 ? "dd.MM.yyyy" : "MM/dd/yyyy" }
        return f.string(from:d)
    }
    func make(_ date: Date, birthday: Bool = false) -> Reminder {
        var r = Reminder()
        r.due = date
        r.birthday = birthday
        if birthday { r.rule.kind = .years }
        r.sound = sound
        r.snooze = snooze
        r.nag = nag
        r.attempts = attempts
        r.advance = advance
        r.restart(calendar:calendar)
        return r
    }
}
struct Archive: Codable, Equatable {
    var version = 1
    var zone = TimeZone.current.identifier
    var settings = SettingsManager()
    var folders = Folder.defaults
    var reminders: [Reminder] = []
    var history: [Event] = []
    var requests: [String] = []

    mutating func changeZone(to target: TimeZone) {
        guard zone != target.identifier, let old = TimeZone(identifier:zone) else { return }
        var a = Calendar(identifier:.gregorian), b = a
        a.timeZone = old
        b.timeZone = target
        func local(_ d: Date) -> Date {
            b.date(from:a.dateComponents([.year,.month,.day,.hour,.minute,.second], from:d)) ?? d
        }
        for i in reminders.indices where reminders[i].status == .active &&
            ![Frequency.minutes,.hours].contains(reminders[i].rule.kind) {
            reminders[i].due = local(reminders[i].due)
            reminders[i].anchor = local(reminders[i].anchor)
            reminders[i].rule.through = reminders[i].rule.through.map(local)
        }
        zone = target.identifier
    }
}
