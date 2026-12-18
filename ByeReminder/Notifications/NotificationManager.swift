import UIKit
import UserNotifications

struct NotificationDiagnostics {
    var auth = UNAuthorizationStatus.notDetermined
    var sound = false
    var lock = false
    var pending = 0
    var delivered = 0
    var next: Date?
    var full = false
    var errors: [String] = []
    var allowed: Bool { [.authorized,.provisional,.ephemeral].contains(auth) }
}

@MainActor
final class NotificationManager: NSObject, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()
    weak var owner: ReminderManager?
    private var running: Task<Void,Never>?
    private var dirty = false
    private var ask = false
    private var testError: String?
    func attach(_ owner: ReminderManager) {
        self.owner = owner
        center.delegate = self
        register(owner.data.settings)
    }
    private func register(_ s: SettingsManager) {
        var actions = [
            UNNotificationAction(identifier:"done",title:L("Complete")),
            UNNotificationAction(identifier:"later",title:L("Snooze"))
        ]
        for n in [s.shortcut,s.otherShortcut] where !actions.contains(where:{$0.identifier == "m\(n)"}) {
            actions.append(UNNotificationAction(identifier:"m\(n)", title:"\(n) " + L("min")))
        }
        center.setNotificationCategories([UNNotificationCategory(identifier:"REMINDER", actions:actions,
                                                                 intentIdentifiers:[], options:[])])
    }

    @discardableResult func refresh(prompt: Bool = false) -> Task<Void,Never> {
        dirty = true
        ask = ask || prompt
        if let running { return running }
        let job = Task { @MainActor in
            while self.dirty {
                self.dirty = false
                let prompt = self.ask
                self.ask = false
                await self.reconcile(prompt:prompt)
            }
            self.running = nil
        }
        running = job
        return job
    }

    private func reconcile(prompt: Bool) async {
        guard let owner, owner.ready else { return }
        var report = NotificationDiagnostics()
        if prompt, await center.notificationSettings().authorizationStatus == .notDetermined {
            do { _ = try await center.requestAuthorization(options:[.alert,.sound,.badge]) }
            catch { report.errors.append(error.localizedDescription) }
        }
        let options = await center.notificationSettings()
        report.auth = options.authorizationStatus
        report.sound = options.soundSetting == .enabled
        report.lock = options.lockScreenSetting == .enabled
        let current = await center.pendingNotificationRequests()
        let shown = await center.deliveredNotifications()
        let a = owner.data
        register(a.settings)
        let active = Dictionary(uniqueKeysWithValues:a.reminders.filter(\.enabled).map{ ($0.id.uuidString,$0.revision.uuidString) })
        let expired = shown.filter { entry in
            let info = entry.request.content.userInfo
            guard let id = info["task"] as? String else { return false }
            return active[id] != (info["revision"] as? String)
        }
        center.removeDeliveredNotifications(withIdentifiers:expired.map { $0.request.identifier })
        let now = Date()
        var plan = QueuePlan()
        if report.allowed {
            plan = await Task.detached(priority:.userInitiated) {
                QueuePlan.make(a,now:now)
            }.value
        }
        if dirty { return }
        report.full = plan.full
        let expected = Set(plan.items.map(\.id))
        let removed = current.map(\.identifier).filter { $0.hasPrefix("bye.") && !expected.contains($0) }
        if !removed.isEmpty { center.removePendingNotificationRequests(withIdentifiers:removed) }
        let existing = Dictionary(uniqueKeysWithValues:current.map { ($0.identifier,$0) })
        let overdue = a.reminders.filter { $0.enabled && $0.effective <= now }.count
        if options.badgeSetting == .enabled {
            do { try await center.setBadgeCount(a.settings.badge ? overdue : 0) }
            catch { report.errors.append(error.localizedDescription) }
        }
        var ids = Set(a.reminders.filter { $0.enabled && $0.effective <= now }.map(\.id))
        for p in plan.items {
            if dirty { return }
            if p.type != "early" { ids.insert(p.reminder.id) }
            let r = p.reminder
            let content = UNMutableNotificationContent()
            content.title = r.title
            content.body = (p.type == "early" ? L("In advance") + " · " + a.settings.format(r.due,time:true) + "\n" : "") + r.notes
            content.categoryIdentifier = "REMINDER"
            content.threadIdentifier = r.id.uuidString
            content.sound = SoundManager.notification(r.sound)
            if a.settings.badge { content.badge = NSNumber(value:ids.count) }
            let signature = "\(r.revision)|\(a.zone)|\(a.settings.lang)|\(content.badge?.intValue ?? -1)"
            content.userInfo = ["task":r.id.uuidString,"revision":r.revision.uuidString,
                                "due":r.due.timeIntervalSince1970,"ordinal":r.ordinal,
                                "cycle":p.recurring,"signature":signature]
            let trigger: UNNotificationTrigger
            if !p.recurring {
                if p.fire <= Date() { continue }
                if r.postponed != nil && p.type == "main" {
                    trigger = UNTimeIntervalNotificationTrigger(timeInterval:max(1,p.fire.timeIntervalSinceNow),repeats:false)
                } else {
                    var copy = r
                    copy.postponed = p.fire
                    let parts = QueuePlan.components(copy,cycle:false,c:a.settings.calendar)
                    trigger = UNCalendarNotificationTrigger(dateMatching:parts,repeats:false)
                }
            } else {
                trigger = UNCalendarNotificationTrigger(dateMatching:QueuePlan.components(r,cycle:true,c:a.settings.calendar), repeats:true)
            }
            if let old = existing[p.id], old.content.userInfo["signature"] as? String == signature,
               let date = Self.date(old), abs(date.timeIntervalSince(p.fire)) < 1 { continue }
            do { try await center.add(UNNotificationRequest(identifier:p.id,content:content,trigger:trigger)) }
            catch { report.errors.append(r.title + " · " + error.localizedDescription) }
        }
        let actual = await center.pendingNotificationRequests()
        report.pending = actual.count
        report.delivered = await center.deliveredNotifications().count
        report.next = actual.compactMap { Self.date($0) }.min()
        let saved = actual.map(\.identifier).filter { $0.hasPrefix("bye.") }.sorted()
        let missing = plan.items.filter { $0.fire > Date() && !saved.contains($0.id) }
        if !missing.isEmpty { report.errors.append(L("Missing requests") + " \(missing.count)") }
        if let testError { report.errors.append(testError) }
        if !dirty { owner.record(report,saved) }
    }
    static func date(_ request: UNNotificationRequest) -> Date? {
        (request.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() ??
        (request.trigger as? UNTimeIntervalNotificationTrigger)?.nextTriggerDate()
    }
    func test(_ seconds: Int) async {
        testError = nil
        await refresh(prompt:true).value
        guard let owner, owner.diagnostics.allowed else { return }
        let content = UNMutableNotificationContent()
        content.title = "Bye Reminder"
        content.body = L("Test notification") + " · \(seconds) " + L("sec")
        content.sound = SoundManager.notification(owner.data.settings.sound)
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval:Double(seconds),repeats:false)
        do { try await center.add(UNNotificationRequest(identifier:"test.\(seconds)",content:content,trigger:trigger)) }
        catch { testError = error.localizedDescription }
        await refresh().value
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner,.list,.sound,.badge]
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        await handle(response)
    }
    private func handle(_ response: UNNotificationResponse) async {
        let n = response.notification
        let info = n.request.content.userInfo
        guard let owner, let key = info["task"] as? String,
              let r = owner.data.reminders.first(where:{ $0.id.uuidString == key && $0.enabled }),
              r.revision.uuidString == (info["revision"] as? String) else { return }
        let action = response.actionIdentifier
        if action == UNNotificationDefaultActionIdentifier {
            owner.edit = r
        } else if action == "done" || action == "later" || action.hasPrefix("m") {
            var target = r
            if info["cycle"] as? Bool == true {
                let c = owner.data.settings.calendar
                while let date = RecurrenceEngine.next(target,c), date <= n.date.addingTimeInterval(1) { target.advanceOccurrence(c) }
            } else if let stamp = info["due"] as? Double, let ordinal = info["ordinal"] as? Int {
                target.due = Date(timeIntervalSince1970:stamp)
                target.ordinal = ordinal
            }
            if action == "done" { owner.finish(target) }
            else { owner.deferTask(target,Int(action.dropFirst()) ?? r.snooze) }
        }
        await refresh().value
    }
}
