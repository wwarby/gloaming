import Sparkle
import SwiftUI

@main
struct GloamingApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            MenuContent(controller: delegate.controller, updater: delegate.updater.updater)
        } label: {
            MenuBarIcon(controller: delegate.controller)
        }
        .menuBarExtraStyle(.menu)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let controller = AppController()
    /// Sparkle: checks the appcast in the latest GitHub release daily (and
    /// shortly after launch), downloads updates in the background, verifies
    /// the EdDSA signature and Developer ID, and installs them.
    let updater = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)

    func applicationDidFinishLaunching(_ notification: Notification) {
        if AppController.anotherInstanceIsRunning() {
            NSApp.terminate(nil)
            return
        }
        controller.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller.shutdown(reason: "quit")
    }
}

private struct MenuBarIcon: View {
    @ObservedObject var controller: AppController

    var body: some View {
        Image(systemName: controller.iconName)
            .accessibilityLabel("Gloaming")
    }
}
