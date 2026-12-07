import DimCore
import Sparkle
import SwiftUI

/// The whole UI: a native menu (MenuBarExtra .menu style). Pickers render
/// as submenus with a checkmark on the current choice.
struct MenuContent: View {
    @ObservedObject var controller: AppController
    let updater: SPUUpdater

    var body: some View {
        Text(controller.statusText)

        Divider()

        Toggle("Keep Mac Awake", isOn: binding(\.keepAwake))
        Toggle("Dim When Idle", isOn: binding(\.dimmingEnabled))

        Picker("Dim After", selection: binding(\.dimDelay)) {
            ForEach(DimSettings.dimDelayChoices, id: \.self) { Text(Format.duration($0)).tag($0) }
        }
        Picker("Dim To", selection: binding(\.dimLevel)) {
            ForEach(DimSettings.dimLevelChoices, id: \.self) { Text(Format.percent($0)).tag($0) }
        }
        Picker("Then Black After", selection: binding(\.blackDelay)) {
            ForEach(DimSettings.blackDelayChoices, id: \.self) { choice in
                Text(choice.map { "\(Format.duration($0)) more" } ?? "Never").tag(choice)
            }
        }
        Picker("Fade", selection: binding(\.fadeDuration)) {
            ForEach(DimSettings.fadeChoices, id: \.self) { Text($0 == 0 ? "Instant" : Format.duration($0)).tag($0) }
        }
        Toggle("Stay Dark While Agents Work", isOn: binding(\.ignoreSyntheticInput))
        if controller.needsInputMonitoringPermission {
            Button("Allow Input Monitoring…") { controller.requestInputMonitoring() }
        }

        Divider()

        Button("Dim Now") { controller.dimNow() }
            .disabled(!controller.settings.dimmingEnabled)
        if controller.isPaused {
            Button("Resume Dimming") { controller.resume() }
        } else {
            Menu("Pause Dimming") {
                Button("For 15 Minutes") { controller.pause(for: 15 * 60) }
                Button("For 1 Hour") { controller.pause(for: 3600) }
                Button("For 3 Hours") { controller.pause(for: 3 * 3600) }
                Button("Until Resumed") { controller.pause(for: nil) }
            }
            .disabled(!controller.settings.dimmingEnabled)
        }

        Divider()

        Toggle("Launch at Login", isOn: Binding(
            get: { controller.launchAtLogin },
            set: { controller.setLaunchAtLogin($0) }))
        Button("Check for Updates…") { updater.checkForUpdates() }
        Button("Gloaming \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?") on GitHub…") {
            NSWorkspace.shared.open(AppController.repoURL)
        }
        Button("Report an Issue…") { NSWorkspace.shared.open(AppController.issuesURL) }
            .help("Gloaming comes with no support. Issues are read on a best-endeavours basis, with no guarantee they'll be fixed.")
        Button("Quit Gloaming") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }

    private func binding<T>(_ keyPath: WritableKeyPath<DimSettings, T>) -> Binding<T> {
        Binding(get: { controller.settings[keyPath: keyPath] },
                set: { controller.settings[keyPath: keyPath] = $0 })
    }
}
