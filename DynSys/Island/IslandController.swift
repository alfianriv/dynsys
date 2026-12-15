import AppKit
import SwiftUI

/// One island on one screen: owns the panel and routes the mouse.
@MainActor
final class IslandController {
    private let panel = IslandPanel()
    private let model: IslandModel
    private var monitor: Any?
    private var poll: Timer?
    private var fullscreenCheck: Timer?
    private var observers: [Any] = []
    private let screen: NSScreen
    private var hidden = false
    /// While any island hides for fullscreen, volume/brightness keys go back to the system HUD.
    static var hiddenScreens = 0

    init(screen: NSScreen) {
        self.screen = screen
        let geometry = IslandGeometry(screen: screen)
        model = IslandModel(geometry: geometry)

        let host = FirstMouseHostingView(rootView: IslandView().environment(model))
        host.sizingOptions = []
        panel.contentView = host

        let size = IslandGeometry.window
        panel.setFrame(NSRect(x: geometry.centerX - size.width / 2,
                              y: screen.frame.maxY - size.height,
                              width: size.width, height: size.height),
                       display: true)
        panel.orderFrontRegardless()
        model.onCollapse = { [weak panel] in
            // A clicked text field made the panel key; give focus back to the app the user was in.
            if panel?.isKeyWindow == true { NSWorkspace.shared.frontmostApplication?.activate() }
        }

        // The panel ignores the mouse except over the island itself, so clicks
        // on the transparent area fall through to whatever is below.
        // Global monitor catches entry (events go to other apps then); once inside,
        // events go to our inactive app and may not arrive, so poll until we're idle again.
        // Hide while an app is fullscreen on this display (video, games, presentations).
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            observers.append(ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.checkFullscreen() }
            })
        }
        // ponytail: 2s safety poll for fullscreen toggles inside the same app (no notification for those).
        fullscreenCheck = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkFullscreen() }
        }

        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
            MainActor.assumeIsolated { self?.trackMouse() }
        }
    }

    func tearDown() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        poll?.invalidate()
        fullscreenCheck?.invalidate()
        if hidden { Self.hiddenScreens -= 1 }
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        panel.orderOut(nil)
    }

    private func checkFullscreen() {
        let hide = UserDefaults.standard.bool(forKey: Prefs.hideInFullscreenKey)
            && Self.isFullscreen(on: screen)
        guard hide != hidden else { return }
        hidden = hide
        Self.hiddenScreens += hide ? 1 : -1
        if hide { model.collapse() }
        panel.ignoresMouseEvents = hide
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.25
            panel.animator().alphaValue = hide ? 0 : 1
        }
    }

    /// Fullscreen = a normal window covers the display and the menu bar is gone.
    /// Window bounds/layers don't need Screen Recording permission (titles would).
    private static func isFullscreen(on screen: NSScreen) -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return false }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let f = screen.frame
        let display = CGRect(x: f.minX, y: primaryHeight - f.maxY, width: f.width, height: f.height) // CG: top-left origin
        let menuLevel = Int(CGWindowLevelForKey(.mainMenuWindow))

        var covered = false
        for w in list {
            guard let dict = w[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: dict as CFDictionary),
                  let layer = w[kCGWindowLayer as String] as? Int,
                  rect.intersects(display) else { continue }
            if layer == menuLevel { return false } // menu bar showing → not fullscreen
            if layer == 0, rect.width >= display.width, rect.height >= display.height - screen.safeAreaInsets.top - 1 {
                covered = true
            }
        }
        return covered
    }

    private func trackMouse() {
        guard !hidden else { return }
        let mouse = NSEvent.mouseLocation
        let inside = model.hitRect(in: panel.frame).contains(mouse)
        panel.ignoresMouseEvents = !inside
        model.setHovering(inside)
        model.setPull(inside && !model.isExpanded ? mouse.x - panel.frame.midX : nil)

        let active = inside || model.isExpanded
        if active, poll == nil {
            // ponytail: 60 Hz poll only while hovered/expanded; zero cost when idle.
            poll = Timer.scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.trackMouse() }
            }
        } else if !active {
            poll?.invalidate()
            poll = nil
        }
    }
}

final class IslandPanel: NSPanel {
    init() {
        super.init(contentRect: .zero,
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        becomesKeyOnlyIfNeeded = true // only text fields take keyboard focus
        isReleasedWhenClosed = false
        ignoresMouseEvents = true
        acceptsMouseMovedEvents = true
        appearance = NSAppearance(named: .darkAqua)
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    // Keep AppKit from pushing the panel below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
