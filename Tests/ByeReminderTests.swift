import XCTest
import UserNotifications
@testable import ByeReminder

final class ByeReminderTests: XCTestCase {
    var c: Calendar { SettingsManager().calendar }
    func date(_ year:Int, _ month:Int, _ day:Int, _ hour:Int = 9) -> Date {
        c.date(from:DateComponents(year:year,month:month,day:day,hour:hour))!
    }
    func task(_ kind: Frequency, at start: Date) -> Reminder {
        var r = SettingsManager().make(start)
        r.title = "Test"
        r.rule.kind = kind
        return r
    }
    func plan(_ items:[Reminder], _ now: Date) -> QueuePlan {
        var a = Archive()
        a.reminders = items
        return QueuePlan.make(a,now:now)
    }
    func testMonthRestoresAnchor() {
        var r = task(.months,at:date(2024,1,31))
        r.advanceOccurrence(c)
        XCTAssertEqual(r.due,date(2024,2,29))
        r.advanceOccurrence(c)
        XCTAssertEqual(r.due,date(2024,3,31))
    }
    func testLeap() {
        var r = task(.years,at:date(2024,2,29))
        r.advanceOccurrence(c)
        XCTAssertEqual(r.due,date(2025,2,28))
        for _ in 1...3 { r.advanceOccurrence(c) }
        XCTAssertEqual(r.due,date(2028,2,29))
    }
    func testWeekAndMonthSelection() {
        var r = task(.selected,at:date(2024,1,1))
        r.rule.days = [3,5]
        r.restart(calendar:c)
        XCTAssertEqual(r.due,date(2024,1,2))
        XCTAssertEqual(RecurrenceEngine.next(r,c),date(2024,1,4))
        r.rule.kind = .monthDays
        r.rule.days = [31]
        r.restart(calendar:c)
        XCTAssertEqual(RecurrenceEngine.next(r,c),date(2024,3,31))
    }
    func testDailySlotsAndLimit() {
        var r = task(.times,at:date(2025,1,1))
        r.rule.times = [540,900]
        r.rule.count = 3
        let p = plan([r],date(2025,1,1,8))
        XCTAssertEqual(p.items.map(\.fire),[date(2025,1,1),date(2025,1,1,15),date(2025,1,2)])
    }
    func testDST() {
        var cal = c
        cal.timeZone = TimeZone(identifier:"America/New_York")!
        for (m,d,h) in [(3,9,23),(11,2,25)] {
            let start = cal.date(from:DateComponents(year:2024,month:m,day:d,hour:9))!
            var r = task(.days,at:start)
            r.anchor = start
            r.due = start
            let next = RecurrenceEngine.next(r,cal)!
            XCTAssertEqual(next.timeIntervalSince(start),Double(h*3600))
            XCTAssertEqual(cal.component(.hour,from:next),9)
        }
    }
    func testTimeZone() {
        var a = Archive()
        a.zone = "Europe/Moscow"
        let original = date(2025,2,3)
        a.reminders = [task(.days,at:original)]
        a.changeZone(to:TimeZone(identifier:"Asia/Tokyo")!)
        XCTAssertEqual(a.reminders[0].due.timeIntervalSince(original),-21600)
    }
    func testCapacityAndStableIDs() {
        let start = date(2026,1,1)
        let rows = (1...2000).map { task(.once,at:start.addingTimeInterval(Double($0*60))) }
        let p = plan(Array(rows.reversed()),start)
        XCTAssertTrue(p.full)
        XCTAssertEqual(p.items.count,60)
        XCTAssertEqual(Set(p.items.map(\.id)).count,60)
        XCTAssertEqual(p.items.last?.fire,start.addingTimeInterval(3600))
        XCTAssertEqual(plan(rows,start).items.map(\.id),p.items.map(\.id))
    }
    func testSnoozeAndNags() {
        let start = date(2025,1,1)
        var r = task(.once,at:start)
        r.advance = 5
        r.attempts = 2
        r.nag = 1
        XCTAssertEqual(plan([r],start.addingTimeInterval(-3600)).items.count,4)
        r.postponed = start.addingTimeInterval(600)
        XCTAssertEqual(plan([r],start).items.map(\.fire),[600,660,720].map { start.addingTimeInterval($0) })
        r.advanceOccurrence()
        XCTAssertTrue(plan([r],start).items.isEmpty)
    }
    func testSkipPauseAndDelete() {
        let start = date(2025,2,3)
        var r = task(.days,at:start)
        let before = start.addingTimeInterval(-3600)
        XCTAssertTrue(plan([r],before).items.first?.recurring == true)
        r.advanceOccurrence()
        XCTAssertEqual(plan([r],before).items.first?.fire,date(2025,2,4))
        r.paused = true
        XCTAssertTrue(plan([r],before).items.isEmpty)
        r.paused = false
        r.moveToTrash()
        XCTAssertTrue(plan([r],before).items.isEmpty)
    }
    func testEditedAndOverdue() {
        let now = date(2025,2,3)
        var r = task(.once,at:now.addingTimeInterval(600))
        let old = plan([r],now).items[0].id
        r.due.addTimeInterval(600)
        XCTAssertNotEqual(plan([r],now).items[0].id,old)
        XCTAssertTrue(plan([r],now.addingTimeInterval(1500)).items.isEmpty)
        XCTAssertFalse(plan([r],now.addingTimeInterval(-1500)).items.isEmpty)
    }
    func testExpiredMinuteSeriesAndClockRollback() {
        let start = date(2026,1,1)
        var r = task(.minutes,at:start)
        r.rule.step = 5
        r.rule.count = 3
        XCTAssertTrue(plan([r],date(2026,9,1)).items.isEmpty)
        XCTAssertEqual(plan([r],start.addingTimeInterval(-1)).items.count,3)
        r.rule.count = nil
        let queue = plan([r],date(2026,9,1))
        XCTAssertEqual(queue.items.first?.fire,date(2026,9,1).addingTimeInterval(300))
        XCTAssertTrue(queue.full)
    }
    func testInclusiveEndAndNoTime() {
        var r = task(.days,at:date(2026,6,1))
        r.rule.through = date(2026,6,2,0)
        let start = date(2026,5,31)
        XCTAssertEqual(plan([r],start).items.count,2)
        r.timing = .noTime
        XCTAssertTrue(plan([r],start).items.isEmpty)
    }
    func testInvalidIntervals() throws {
        var a = Archive()
        a.settings.shortcut = Int.max
        XCTAssertThrowsError(try BackupManager.decode(BackupManager.encode(a)))
    }
    func testDenied() {
        var report = NotificationDiagnostics()
        report.auth = .denied
        XCTAssertFalse(report.allowed)
    }
    func testJSON() throws {
        var a = Archive()
        a.reminders = [task(.days,at:date(2026,1,2))]
        XCTAssertEqual(try BackupManager.decode(BackupManager.encode(a)),a)
        a.reminders.append(a.reminders[0])
        XCTAssertThrowsError(try BackupManager.decode(BackupManager.encode(a)))
        XCTAssertThrowsError(try BackupManager.decode(Data("{}".utf8)))
    }
    @MainActor func testDatabase() throws {
        let db = try PersistenceManager(memory:true)
        var a = Archive()
        a.reminders = [task(.once,at:date(2025,1,1))]
        try db.save(a)
        let b = try db.load()
        XCTAssertEqual(b,a)
        a.reminders[0].title = "Edited"
        try db.save(a)
        XCTAssertEqual(try db.load(),a)
        XCTAssertEqual(try db.load(previous:true),b)
    }
}
