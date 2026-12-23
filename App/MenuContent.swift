import DimCore
import Sparkle
import SwiftUI

/// The whole UI: a native menu (MenuBarExtra .menu style). Pickers render
/// as submenus with a checkmark on the current choice.
struct MenuContent: View {
    @ObservedObject var controller: AppController
    let updater: SPUUpdater

    private var text: Localizer { controller.text }

    var body: some View {
        let format = Format(text)

        Text(controller.statusText)

        Divider()

        Toggle(text("Keep Mac Awake"), isOn: binding(\.keepAwake))
        Toggle(text("Dim When Idle"), isOn: binding(\.dimmingEnabled))

        Picker(text("Dim After"), selection: binding(\.dimDelay)) {
            ForEach(DimSettings.dimDelayChoices, id: \.self) { Text(format.duration($0)).tag($0) }
        }
        Picker(text("Dim To"), selection: binding(\.dimLevel)) {
            ForEach(DimSettings.dimLevelChoices, id: \.self) { Text(format.percent($0)).tag($0) }
        }
        Picker(text("Then Black After"), selection: binding(\.blackDelay)) {
            ForEach(DimSettings.blackDelayChoices, id: \.self) { choice in
                Text(choice.map { text("%@ more", format.duration($0)) } ?? text("Never")).tag(choice)
            }
        }
        Picker(text("Fade"), selection: binding(\.fadeDuration)) {
            ForEach(DimSettings.fadeChoices, id: \.self) { Text($0 == 0 ? text("Instant") : format.duration($0)).tag($0) }
        }
        Toggle(text("Stay Dark While Agents Work"), isOn: binding(\.ignoreSyntheticInput))
        if controller.needsInputMonitoringPermission {
            Button(text("Allow Input Monitoring…")) { controller.requestInputMonitoring() }
        }

        Divider()

        Button(text("Dim Now")) { controller.dimNow() }
            .disabled(!controller.settings.dimmingEnabled)
        if controller.isPaused {
            Button(text("Resume Dimming")) { controller.resume() }
        } else {
            Menu(text("Pause Dimming")) {
                Button(text("For 15 Minutes")) { controller.pause(for: 15 * 60) }
                Button(text("For 1 Hour")) { controller.pause(for: 3600) }
                Button(text("For 3 Hours")) { controller.pause(for: 3 * 3600) }
                Button(text("Until Resumed")) { controller.pause(for: nil) }
            }
            .disabled(!controller.settings.dimmingEnabled)
        }

        Divider()

        Toggle(text("Launch at Login"), isOn: Binding(
            get: { controller.launchAtLogin },
            set: { controller.setLaunchAtLogin($0) }))
        Picker(text("Language"), selection: Binding(
            get: { controller.languageCode },
            set: { controller.setLanguage($0) })) {
            Text(text("System Default")).tag(String?.none)
            Divider()
            ForEach(AppLanguage.all) { Text($0.name).tag(Optional($0.code)) }
        }
        Button(text("Check for Updates…")) { updater.checkForUpdates() }
        Button(text("Gloaming %@ on GitHub…", version)) {
            NSWorkspace.shared.open(AppController.repoURL)
        }
        Button(text("Report an Issue…")) { NSWorkspace.shared.open(AppController.issuesURL) }
            .help(text("Gloaming comes with no support. Issues are read on a best-endeavours basis, with no guarantee they'll be fixed."))
        Button(text("Quit Gloaming")) { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    private func binding<T>(_ keyPath: WritableKeyPath<DimSettings, T>) -> Binding<T> {
        Binding(get: { controller.settings[keyPath: keyPath] },
                set: { controller.settings[keyPath: keyPath] = $0 })
    }
}
