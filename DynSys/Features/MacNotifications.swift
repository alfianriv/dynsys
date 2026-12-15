import AppKit
import ApplicationServices

/// Mirrors macOS notification banners onto the island.
/// No public API exists for other apps' notifications, so this reads the banners Notification Center
/// puts on screen through Accessibility (the same permission the HUD uses).
@MainActor
final class MacNotifications {
    static let shared = MacNotifications()

    private var timer: Timer?
    private var seen: [String] = [] // recent banner keys, newest last
    private var primed = false

    func start() {
        guard UserDefaults.standard.bool(forKey: Prefs.macNotificationsKey), timer == nil else { return }
        primed = false
        // ponytail: 0.5s poll of a small AX tree; AXObserver events from NotificationCenter differ per macOS version.
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
            MainActor.assumeIsolated { MacNotifications.shared.scan() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func scan() {
        guard AXIsProcessTrusted(),
              let nc = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first
        else { return }
        let root = AXUIElementCreateApplication(nc.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.2)

        var banners: [AXUIElement] = []
        collect(root, depth: 0, into: &banners)
        let fresh = banners.compactMap(Self.read).filter { !seen.contains($0.key) }
        fresh.forEach { remember($0.key) }

        // First pass after start only learns what's already on screen.
        guard primed else { primed = true; return }
        // Several "new" at once = the user opened Notification Center history, not a new banner.
        guard fresh.count <= 2, let note = fresh.last else { return }

        PhoneStore.shared.show(.init(app: note.app, title: note.title, text: note.body, icon: Self.icon(for: note.app)))
        if UserDefaults.standard.bool(forKey: Prefs.dismissSystemBannerKey), let banner = note.element {
            Self.dismiss(banner)
        }
    }

    private func remember(_ key: String) {
        seen.append(key)
        if seen.count > 100 { seen.removeFirst(seen.count - 100) }
    }

    private func collect(_ e: AXUIElement, depth: Int, into out: inout [AXUIElement]) {
        guard depth < 12 else { return }
        if let sub = Self.attr(e, kAXSubroleAttribute) as? String,
           sub.hasPrefix("AXNotificationCenterBanner") || sub == "AXNotificationCenterAlert" {
            out.append(e)
            return
        }
        for child in Self.children(e) { collect(child, depth: depth + 1, into: &out) }
    }

    // MARK: Reading a banner

    private struct Banner {
        let key: String
        let app: String
        let title: String
        let body: String
        let element: AXUIElement?
    }

    private static func read(_ banner: AXUIElement) -> Banner? {
        var texts: [String] = []
        func walk(_ e: AXUIElement, _ depth: Int) {
            guard depth < 6 else { return }
            if attr(e, kAXRoleAttribute) as? String == kAXStaticTextRole as String,
               let v = attr(e, kAXValueAttribute) as? String, !v.isEmpty {
                texts.append(v)
            }
            children(e).forEach { walk($0, depth + 1) }
        }
        walk(banner, 0)
        guard !texts.isEmpty else { return nil }

        // The banner's description usually starts with the app name: "Slack, Dana, Lunch?"
        let desc = attr(banner, kAXDescriptionAttribute) as? String ?? ""
        let first = desc.components(separatedBy: ", ").first ?? ""
        let app = !first.isEmpty && !texts.contains(first) ? first : "Notification"

        return Banner(key: ([app] + texts).joined(separator: "|"),
                      app: app,
                      title: texts[0],
                      body: texts.dropFirst().joined(separator: " "),
                      element: banner)
    }

    /// Presses the banner's own "Close" action, if it has one.
    private static func dismiss(_ banner: AXUIElement) {
        var names: CFArray?
        guard AXUIElementCopyActionNames(banner, &names) == .success,
              let actions = names as? [String],
              let close = actions.first(where: { $0.localizedCaseInsensitiveContains("close") }) else { return }
        AXUIElementPerformAction(banner, close as CFString)
    }

    private static func icon(for appName: String) -> NSImage? {
        let dirs = ["/Applications", "/System/Applications", "/System/Applications/Utilities",
                    NSHomeDirectory() + "/Applications"]
        for dir in dirs {
            let path = "\(dir)/\(appName).app"
            if FileManager.default.fileExists(atPath: path) { return NSWorkspace.shared.icon(forFile: path) }
        }
        return nil
    }

    private static func attr(_ e: AXUIElement, _ name: String) -> AnyObject? {
        var value: AnyObject?
        return AXUIElementCopyAttributeValue(e, name as CFString, &value) == .success ? value : nil
    }

    private static func children(_ e: AXUIElement) -> [AXUIElement] {
        attr(e, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }
}
