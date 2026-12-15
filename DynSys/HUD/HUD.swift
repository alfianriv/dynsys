import AppKit
import SwiftUI

@MainActor @Observable
final class HUDState {
    static let shared = HUDState()

    enum Kind { case volume, brightness }

    private(set) var kind = Kind.volume
    private(set) var level: Float = 0
    private(set) var muted = false
    private(set) var visible = false
    @ObservationIgnored private var hide: Task<Void, Never>?

    var symbol: String {
        if kind == .brightness { return "sun.max.fill" }
        if muted || level == 0 { return "speaker.slash.fill" }
        return level < 0.33 ? "speaker.wave.1.fill" : level < 0.66 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
    }

    func show(_ kind: Kind, level: Float, muted: Bool = false) {
        self.kind = kind
        self.muted = muted
        withAnimation(.snappy) { self.level = level }
        if !visible { withAnimation(.islandOpen) { visible = true } }

        hide?.cancel()
        hide = Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            withAnimation(.islandClose) { self.visible = false }
        }
    }
}

/// Swallows volume/brightness keys and shows our HUD instead of the system one.
/// Needs Accessibility; keys we can't handle (unsupported device) pass through to macOS.
@MainActor
final class HUDController {
    static let shared = HUDController()

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var retry: Timer?

    func start(prompt: Bool) {
        guard UserDefaults.standard.bool(forKey: Prefs.replaceHUDKey), tap == nil else { return }
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue(): prompt] as CFDictionary
        if AXIsProcessTrustedWithOptions(options) { install(); return }

        // Wait for the user to grant access in System Settings.
        retry?.invalidate()
        retry = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard AXIsProcessTrusted() else { return }
                timer.invalidate()
                self?.install()
            }
        }
    }

    func stop() {
        retry?.invalidate()
        retry = nil
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
    }

    private func install() {
        guard tap == nil else { return }
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let me = Unmanaged<HUDController>.fromOpaque(refcon).takeUnretainedValue()
            return MainActor.assumeIsolated { me.process(type, event) }
        }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                           options: .defaultTap,
                                           eventsOfInterest: CGEventMask(1 << 14), // NX_SYSDEFINED
                                           callback: callback,
                                           userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return }
        let src = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        tap = port
        source = src
    }

    private func process(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return pass
        }
        guard type.rawValue == 14, let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == 8 else { return pass }
        let key = (ns.data1 & 0xFFFF_0000) >> 16
        let down = (ns.data1 & 0xFF00) >> 8 == 0xA
        return handle(key: key, down: down, flags: ns.modifierFlags) ? nil : pass
    }

    /// Returns true when the key was consumed.
    private func handle(key: Int, down: Bool, flags: NSEvent.ModifierFlags) -> Bool {
        guard IslandController.hiddenScreens == 0 else { return false }
        let step: Float = flags.contains([.shift, .option]) ? 1 / 64 : 1 / 16
        switch key {
        case 0, 1, 7: // NX_KEYTYPE_SOUND_UP, SOUND_DOWN, MUTE
            guard let volume = SystemAudio.volume else { return false }
            guard down else { return true }
            if key == 7 {
                SystemAudio.muted.toggle()
            } else {
                let v = stepped(volume, by: key == 0 ? step : -step, grid: step)
                SystemAudio.setVolume(v)
                SystemAudio.muted = v == 0
            }
            HUDState.shared.show(.volume, level: SystemAudio.volume ?? 0, muted: SystemAudio.muted)
            return true

        case 2, 3: // NX_KEYTYPE_BRIGHTNESS_UP, BRIGHTNESS_DOWN
            guard let level = Brightness.level else { return false }
            guard down else { return true }
            let v = stepped(level, by: key == 2 ? step : -step, grid: step)
            Brightness.set(v)
            HUDState.shared.show(.brightness, level: v)
            return true

        default:
            // ponytail: keyboard backlight (21/22) needs private CoreBrightness; passes through for now.
            return false
        }
    }

    private func stepped(_ value: Float, by delta: Float, grid: Float) -> Float {
        min(1, max(0, (value / grid).rounded() * grid + delta))
    }
}
