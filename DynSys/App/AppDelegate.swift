import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controllers: [IslandController] = []
    private var lastDisplayPref: String?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Prefs.register()
        #if DEBUG
        Lyrics.selfCheck()
        HTTPServer.selfCheck()
        Converter.selfCheck()
        #endif
        // Things that never prompt start right away.
        ClipboardStore.shared.start()
        AgentStore.shared.start()
        Screenshot.shared.registerHotkey()
        PhoneStore.shared.start()
        rebuild()

        // Anything that may show a permission prompt waits until onboarding explained it.
        if UserDefaults.standard.bool(forKey: Prefs.onboardedKey) {
            startServices()
        } else {
            Onboarding.show { [weak self] in self?.startServices() }
        }

        let nc = NotificationCenter.default
        nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.rebuild() }
        }
        // Rebuild only when the display preference actually changes; this fires for every defaults write.
        nc.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, Prefs.display != self.lastDisplayPref else { return }
                self.rebuild()
            }
        }
    }

    /// Idempotent: each store guards against starting twice.
    private func startServices() {
        NowPlaying.shared.start()
        CalendarStore.shared.start()
        WeatherStore.shared.start()
        SystemEvents.shared.start()
        DownloadStore.shared.start()
        HUDController.shared.start(prompt: false)
        MacNotifications.shared.start()
    }

    private func rebuild() {
        controllers.forEach { $0.tearDown() }
        lastDisplayPref = Prefs.display
        controllers = targetScreens().map(IslandController.init)
    }

    private func targetScreens() -> [NSScreen] {
        let screens = NSScreen.screens
        switch Prefs.display {
        case "all": return screens
        case "primary": return Array(screens.prefix(1))
        default: // auto: built-in display if lid is open, else primary
            return [screens.first(where: \.isBuiltIn) ?? screens.first].compactMap { $0 }
        }
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
    }
    var isBuiltIn: Bool { CGDisplayIsBuiltin(displayID) != 0 }
}
