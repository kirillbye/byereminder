import AppIntents
import Foundation

struct CreateReminderIntent: AppIntent {
    static var title: LocalizedStringResource = "Create reminder"
    static var openAppWhenRun: Bool = true

    @Parameter(title:"Title") var text: String
    @Parameter(title:"Date") var date: Date

    @MainActor func perform() async throws -> some IntentResult {
        let vm = ReminderManager.shared
        var item = vm.data.settings.make(date)
        item.title = text
        guard vm.save(item) else { throw CocoaError(.fileWriteUnknown) }
        await vm.notifications.refresh().value
        return .result()
    }
}
