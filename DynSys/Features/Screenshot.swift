import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Hotkey → native crosshair, drag a rectangle → shown on the island, copied, parked on the shelf.
@MainActor
final class Screenshot {
    static let shared = Screenshot()

    enum Shortcut: String, CaseIterable, Identifiable {
        case cmdShift2, optShiftS, ctrlShiftS, off
        var id: Self { self }

        var title: String {
            switch self {
            case .cmdShift2: "⌘⇧2"
            case .optShiftS: "⌥⇧S"
            case .ctrlShiftS: "⌃⇧S"
            case .off: "Off"
            }
        }

        var key: (code: Int, mods: Int)? {
            switch self {
            case .cmdShift2: (kVK_ANSI_2, cmdKey | shiftKey)
            case .optShiftS: (kVK_ANSI_S, optionKey | shiftKey)
            case .ctrlShiftS: (kVK_ANSI_S, controlKey | shiftKey)
            case .off: nil
            }
        }
    }

    private var hotKey: EventHotKeyRef?
    private var handlerInstalled = false
    private var busy = false

    /// Carbon hotkeys: global, no Accessibility needed.
    func registerHotkey() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
        let pref = Shortcut(rawValue: UserDefaults.standard.string(forKey: Prefs.screenshotKey) ?? "") ?? .cmdShift2
        guard let key = pref.key else { return }

        if !handlerInstalled {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                MainActor.assumeIsolated { Screenshot.shared.capture() }
                return noErr
            }, 1, &spec, nil, nil)
            handlerInstalled = true
        }
        RegisterEventHotKey(UInt32(key.code), UInt32(key.mods),
                            EventHotKeyID(signature: OSType(0x4459_4E53), id: 1), // 'DYNS'
                            GetApplicationEventTarget(), 0, &hotKey)
    }

    func capture() {
        guard !busy else { return }
        busy = true

        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let stamp = f.string(from: .now)
        let url = Self.folder.appending(path: "Screenshot \(stamp).png")

        // Native region picker: drag a rectangle, Space toggles window mode, Esc cancels.
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-i", url.path]
        p.terminationHandler = { _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { Screenshot.shared.finished(url) } }
        }
        do { try p.run() } catch { busy = false }
    }

    private func finished(_ url: URL) {
        busy = false
        guard let image = NSImage(contentsOf: url) else { return } // cancelled with Esc

        if UserDefaults.standard.bool(forKey: Prefs.screenshotCopyKey) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([image])
        }
        ShelfStore.shared.add([url])
        SystemEvents.shared.show(.init(icon: "camera.viewfinder",
                                       text: UserDefaults.standard.bool(forKey: Prefs.screenshotCopyKey) ? "Copied" : "Saved",
                                       color: .white,
                                       image: image))
    }

    /// Same folder macOS uses for its own screenshots (Screenshot app › Options › Save to).
    private static var folder: URL {
        if let path = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location") {
            let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return FileManager.default.homeDirectoryForCurrentUser.appending(path: "Desktop")
    }
}
