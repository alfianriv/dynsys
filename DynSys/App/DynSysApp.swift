import SwiftUI

@main
struct DynSysApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra("DynSys", systemImage: "capsule.fill") {
            MenuContent()
        }
        Settings {
            SettingsView()
        }
    }
}

private struct MenuContent: View {
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Button("Take Screenshot") { Screenshot.shared.capture() }
        Button("Permissions…") { Onboarding.show {} }
        Divider()
        Button("Settings…") {
            NSApp.activate()
            openSettings()
        }
        .keyboardShortcut(",")
        Divider()
        Button("Quit DynSys") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}
