import Foundation

struct AlertPlan {
    let reminder: Reminder
    let fire: Date
    let type: String
    let recurring: Bool
    var id: String {
        let key = recurring ? "cycle" : String(Int(reminder.due.timeIntervalSince1970))
        return "bye.\(reminder.id.uuidString).\(key).\(type)"
    }
}

struct QueuePlan {
    var items: [AlertPlan] = []
    var full = false
    static func make(_ a: Archive, now: Date, limit: Int = 60) -> QueuePlan {
        let calendar = a.settings.calendar
        var pool: [AlertPlan] = []
        var full = false
        for original in a.reminders where original.enabled {
            var r = original
            let lookback = Double(r.attempts*r.nag*60)
            RecurrenceEngine.seek(&r,from:now.addingTimeInterval(-lookback),calendar:calendar)
            var produced = 0
            while r.status == .active && produced <= limit {
                let t = r.effective
                let next = RecurrenceEngine.next(r,calendar)
                func add(_ date: Date, _ type: String, cycle: Bool = false) {
                    if date > now {
                        pool.append(AlertPlan(reminder:r,fire:date,type:type,recurring:cycle))
                        produced += 1
                    }
                }
                if r.advance > 0 && r.postponed == nil {
                    add(t.addingTimeInterval(-Double(r.advance*60)),"early")
                }
                let cycle = canRepeat(r, now:now, c:calendar)
                add(t,"main",cycle:cycle)
                if cycle { break }
                for i in 0..<r.attempts {
                    let nag = t.addingTimeInterval(Double((i+1)*r.nag*60))
                    if let next, nag >= next { break }
                    add(nag,"nag\(i)")
                }
                r.advanceOccurrence(calendar)
                if r.status == .active && r.effective <= t {
                    RecurrenceEngine.seek(&r,from:t.addingTimeInterval(1),calendar:calendar)
                }
            }
            if pool.count > max(256,limit*3) {
                pool.sort(by:earlier)
                pool = Array(pool.prefix(limit))
                full = true
            }
        }
        pool.sort(by:earlier)
        return QueuePlan(items:Array(pool.prefix(limit)),full:full || pool.count > limit)
    }

    private static func earlier(_ a: AlertPlan, _ b: AlertPlan) -> Bool {
        if a.fire != b.fire { return a.fire < b.fire }
        if a.type != b.type { return a.type == "main" || (b.type != "main" && a.type < b.type) }
        if a.reminder.priority != b.reminder.priority { return a.reminder.priority > b.reminder.priority }
        return a.id < b.id
    }

    static func components(_ r: Reminder, cycle: Bool, c: Calendar) -> DateComponents {
        var fields: Set<Calendar.Component> = [.hour,.minute,.second]
        if !cycle { fields.formUnion([.year,.month,.day]) }
        else {
            switch r.rule.kind {
            case .weeks: fields.insert(.weekday)
            case .months: fields.insert(.day)
            case .years: fields.formUnion([.month,.day])
            default: break
            }
        }
        var result = c.dateComponents(fields,from:r.effective)
        // A floating calendar trigger follows the device when travelling.
        // Duration-based alarms keep the exact elapsed time across a DST fold.
        if !cycle && [.minutes,.hours].contains(r.rule.kind) {
            var utc = Calendar(identifier:.gregorian)
            utc.timeZone = TimeZone(secondsFromGMT:0)!
            result = utc.dateComponents(fields,from:r.effective)
            result.timeZone = utc.timeZone
        }
        return result
    }

    static func canRepeat(_ r: Reminder, now: Date, c: Calendar) -> Bool {
        let rule = r.rule
        guard rule.step == 1, rule.through == nil, rule.count == nil,
              [.days,.weeks,.months,.years].contains(rule.kind),
              r.postponed == nil, r.attempts == 0, r.advance == 0, r.due > now else { return false }
        if [.months,.years].contains(rule.kind) && c.component(.day,from:r.anchor) > 28 { return false }
        let match = components(r,cycle:true,c:c)
        guard let date = c.nextDate(after:now,matching:match,matchingPolicy:.nextTime) else { return false }
        return abs(date.timeIntervalSince(r.due)) < 1
    }
}
