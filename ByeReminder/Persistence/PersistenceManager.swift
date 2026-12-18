import Foundation
import SwiftData

@Model
final class LocalRecord {
    @Attribute(.unique) var key: String
    var payload: Data
    init(key: String, payload: Data) { self.key = key; self.payload = payload }
}

@MainActor
final class PersistenceManager {
    let container: ModelContainer
    private var context: ModelContext { container.mainContext }

    init(memory: Bool = false) throws {
        container = try ModelContainer(for:LocalRecord.self, configurations:ModelConfiguration(isStoredInMemoryOnly:memory))
        context.autosaveEnabled = false
    }

    private func record(_ key: String) throws -> LocalRecord? {
        let request = FetchDescriptor<LocalRecord>(predicate:#Predicate { $0.key == key })
        return try context.fetch(request).first
    }

    func load(previous: Bool = false) throws -> Archive {
        guard let row = try record(previous ? "previous" : "current") else {
            if previous { throw BackupManager.Invalid.format }
            return Archive()
        }
        return try BackupManager.decode(row.payload)
    }

    func save(_ value: Archive, rotate: Bool = true) throws {
        let data = try BackupManager.encode(value)
        do {
            if let row = try record("current") {
                if rotate {
                    if let previous = try record("previous") { previous.payload = row.payload }
                    else { context.insert(LocalRecord(key:"previous",payload:row.payload)) }
                }
                row.payload = data
            } else { context.insert(LocalRecord(key:"current",payload:data)) }
            try context.save()
        } catch { context.rollback(); throw error }
    }
}

enum BackupManager {
    enum Invalid: LocalizedError {
        case format
        var errorDescription: String? { L("Invalid or incompatible backup") }
    }
    static func encode(_ a: Archive) throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return try e.encode(a)
    }
    static func valid(_ r: Reminder) -> Bool {
        let k = r.rule
        let dayLimit = k.kind == .selected ? 7 : 31
        return !r.title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty &&
            (1...9999).contains(k.step) && (1...1000000000).contains(r.ordinal) &&
            (1...1000000).contains(k.count ?? 1) &&
            (0...60).contains(r.attempts) && (1...1440).contains(r.nag) &&
            (0...525600).contains(r.advance) && (1...1440).contains(r.snooze) &&
            (0...2).contains(r.priority) && SoundManager.safe(r.sound) &&
            (k.kind != .times || !k.times.isEmpty) &&
            (![Frequency.monthDays,.selected].contains(k.kind) || !k.days.isEmpty) &&
            k.times.allSatisfy { (0..<1440).contains($0) } &&
            k.days.allSatisfy { (1...dayLimit).contains($0) } &&
            Set(r.checks.map(\.id)).count == r.checks.count &&
            [r.anchor,r.due,r.postponed,k.through].compactMap({$0}).allSatisfy {
                (-2208988800.0...253402300799.0).contains($0.timeIntervalSince1970)
            }
    }
    static func decode(_ data: Data) throws -> Archive {
        guard data.count <= 64*1024*1024 else { throw Invalid.format }
        let a = try JSONDecoder().decode(Archive.self,from:data)
        let folders = Set(a.folders.map(\.id))
        guard a.version == 1, TimeZone(identifier:a.zone) != nil,
              folders.count == a.folders.count,
              Set(a.reminders.map(\.id)).count == a.reminders.count,
              Set(a.history.map(\.id)).count == a.history.count,
              a.reminders.allSatisfy({ valid($0) && ($0.folder.map(folders.contains) ?? true) }),
              SoundManager.safe(a.settings.sound),
              ["en","ru","system"].contains(a.settings.lang),
              (0...7).contains(a.settings.firstDay),
              (0...2).contains(a.settings.sort),
              (0...2).contains(a.settings.clock),
              (0...2).contains(a.settings.dateStyle),
              (0...2).contains(a.settings.appearance),
              [5,10,15,30,60].contains(a.settings.shortcut),
              [5,10,15,30,60].contains(a.settings.otherShortcut),
              (1...1440).contains(a.settings.snooze),
              (1...1440).contains(a.settings.nag),
              (0...60).contains(a.settings.attempts),
              (0...525600).contains(a.settings.advance)
        else { throw Invalid.format }
        return a
    }
}
