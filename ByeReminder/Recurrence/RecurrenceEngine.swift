import Foundation

enum RecurrenceEngine {
    static func matches(_ r: Reminder, _ c: Calendar) -> Bool {
        let w = c.component(.weekday, from:r.due)
        switch r.rule.kind {
        case .weekdays: return (2...6).contains(w)
        case .weekends: return w == 1 || w == 7
        case .selected: return r.rule.days.contains(w)
        case .monthDays: return r.rule.days.contains(c.component(.day, from:r.due))
        case .times: return r.rule.times.contains(c.component(.hour,from:r.due)*60 + c.component(.minute,from:r.due))
        default: return true
        }
    }

    static func following(_ r: Reminder, _ c: Calendar) -> Date? {
        let k = r.rule, d = r.due, n = max(1,k.step)
        let h = c.component(.hour,from:r.anchor), m = c.component(.minute,from:r.anchor)
        func at(_ day: Date, _ hour: Int, _ minute: Int) -> Date? {
            c.date(bySettingHour:hour, minute:minute, second:0, of:day,
                   matchingPolicy:.nextTimePreservingSmallerComponents, repeatedTimePolicy:.first, direction:.forward)
        }
        switch k.kind {
        case .once: return nil
        case .minutes, .hours: return d.addingTimeInterval(Double(n) * (k.kind == .minutes ? 60 : 3600))
        case .days, .weeks:
            guard let day = c.date(byAdding:.day,value:n * (k.kind == .weeks ? 7 : 1), to:d) else { return nil }
            return at(day,h,m)
        case .months, .years:
            guard let base = c.dateInterval(of:.month,for:d)?.start,
                  let first = c.date(byAdding:.month,value:n * (k.kind == .years ? 12 : 1),to:base),
                  let length = c.range(of:.day,in:.month,for:first)?.count,
                  let day = c.date(byAdding:.day,value:min(length,c.component(.day,from:r.anchor))-1,to:first)
            else { return nil }
            return at(day,h,m)
        case .times:
            let slots = k.times.sorted()
            for offset in 0...2 {
                guard let day = c.date(byAdding:.day,value:offset,to:d) else { break }
                for slot in slots {
                    if let t = at(day,slot/60,slot%60), t > d { return t }
                }
            }
        default:
            var test = r
            for i in 1...65 {
                guard let day = c.date(byAdding:.day,value:i,to:d) else { return nil }
                test.due = day
                if matches(test,c) { return at(day,h,m) }
            }
        }
        return nil
    }

    static func next(_ r: Reminder, _ c: Calendar = .current) -> Date? {
        if let count = r.rule.count, r.ordinal >= count { return nil }
        guard let t = following(r,c), t > r.due else { return nil }
        if let end = r.rule.through, c.compare(t,to:end,toGranularity:.day) == .orderedDescending { return nil }
        return t
    }

    // Seek straight to the relevant interval even after months of missed minute alerts.
    static func seek(_ r: inout Reminder, from start: Date, calendar c: Calendar) {
        let k = r.rule
        if r.status == .active && r.postponed != nil && r.effective < start { r.advanceOccurrence(c) }
        guard r.status == .active else { return }
        if r.postponed == nil && (k.kind == .minutes || k.kind == .hours) {
            let span = Double(k.step) * (k.kind == .minutes ? 60 : 3600)
            let jumps = max(0,Int(ceil(start.timeIntervalSince(r.due) / span)))
            if jumps > 0 {
                r.due.addTimeInterval(Double(jumps)*span)
                r.ordinal += jumps
                if r.ordinal > (k.count ?? Int.max) || (k.through.map { c.compare(r.due,to:$0,toGranularity:.day) == .orderedDescending } ?? false) {
                    r.status = .completed
                }
            }
        }
        while r.status == .active && r.effective < start {
            r.advanceOccurrence(c)
        }
    }
}
