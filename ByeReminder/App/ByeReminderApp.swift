import SwiftUI
import UIKit

@MainActor final class Launch: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey:Any]? = nil) -> Bool {
        ReminderManager.shared.activate()
        return true
    }
}
@main
struct ByeReminderApp: App {
    @UIApplicationDelegateAdaptor(Launch.self) private var launch
    @StateObject private var vm = ReminderManager.shared
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            Home()
                .environmentObject(vm)
                .environment(\.locale,vm.data.settings.locale)
                .environment(\.calendar,vm.data.settings.calendar)
                .preferredColorScheme(vm.data.settings.appearance == 0 ? nil : (vm.data.settings.appearance == 1 ? .light : .dark))
                .tint(accent)
                .onChange(of:phase) { _, p in if p == .active { vm.activate() } }
                .onReceive(NotificationCenter.default.publisher(for:UIApplication.significantTimeChangeNotification)) { _ in vm.activate() }
        }
    }
}
