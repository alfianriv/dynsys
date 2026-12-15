import AppKit
import CoreAudio
import CoreMediaIO
import IOBluetooth
import IOKit.ps
import SwiftUI

/// Short system toasts (charger, low battery, Bluetooth) and mic/camera indicators.
@MainActor @Observable
final class SystemEvents {
    static let shared = SystemEvents()

    struct Toast: Equatable {
        let icon: String
        let text: String
        let color: Color
        var image: NSImage? = nil // screenshot thumbnail
    }

    private(set) var toast: Toast?
    private(set) var micInUse = false
    private(set) var cameraInUse = false

    @ObservationIgnored private var hideTask: Task<Void, Never>?
    @ObservationIgnored private var lastPower = Power.read()
    @ObservationIgnored private let bluetooth = BluetoothWatcher()
    @ObservationIgnored private var startedAt = Date()

    @ObservationIgnored private var started = false

    func start() {
        guard !started else { return }
        started = true
        startedAt = .now

        let src = IOPSNotificationCreateRunLoopSource({ _ in
            MainActor.assumeIsolated { SystemEvents.shared.powerChanged() }
        }, nil).takeRetainedValue()
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)

        bluetooth.onChange = { [weak self] name, audio, connected in
            guard let self, Date().timeIntervalSince(self.startedAt) > 3 else { return } // skip devices already connected at launch
            self.show(Toast(icon: audio ? "headphones" : "dot.radiowaves.left.and.right",
                            text: connected ? name : "Disconnected",
                            color: connected ? .blue : .gray))
        }
        bluetooth.start()

        // ponytail: 2s poll for mic/camera; the property listeners need per-device bookkeeping.
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let mic = Privacy.micInUse(), cam = Privacy.cameraInUse()
                if mic != self.micInUse || cam != self.cameraInUse {
                    withAnimation(.islandOpen) {
                        self.micInUse = mic
                        self.cameraInUse = cam
                    }
                }
            }
        }
    }

    func show(_ t: Toast) {
        withAnimation(.islandOpen) { toast = t }
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(t.image == nil ? 3 : 4))
            guard !Task.isCancelled else { return }
            withAnimation(.islandClose) { toast = nil }
        }
    }

    private func powerChanged() {
        guard let now = Power.read() else { return }
        defer { lastPower = now }
        guard let before = lastPower else { return }

        if now.charging, !before.charging {
            show(Toast(icon: "battery.100percent.bolt", text: "\(now.percent)%", color: .green))
        } else if !now.charging, let level = [20, 10].first(where: { now.percent <= $0 && before.percent > $0 }) {
            show(Toast(icon: "battery.25percent", text: "\(level)% left", color: .red))
        }
    }
}

enum Power {
    /// nil on Macs without a battery.
    static func read() -> (charging: Bool, percent: Int)? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in list {
            guard let d = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
            let current = d[kIOPSCurrentCapacityKey] as? Int ?? 0
            let capacity = d[kIOPSMaxCapacityKey] as? Int ?? 100
            return (d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue, current * 100 / Swift.max(capacity, 1))
        }
        return nil
    }
}

enum Privacy {
    static func micInUse() -> Bool {
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &device) == noErr else { return false }

        var running = UInt32(0)
        size = UInt32(MemoryLayout<UInt32>.size)
        addr.mSelector = kAudioDevicePropertyDeviceIsRunningSomewhere
        return AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &running) == noErr && running != 0
    }

    static func cameraInUse() -> Bool {
        var addr = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
                                             mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                             mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        let system = CMIOObjectID(kCMIOObjectSystemObject)
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == noErr else { return false }
        var ids = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(system, &addr, 0, nil, size, &used, &ids) == noErr else { return false }

        addr.mSelector = CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere)
        return ids.contains { id in
            var running: UInt32 = 0
            var got: UInt32 = 0
            return CMIOObjectGetPropertyData(id, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &got, &running) == noErr
                && running != 0
        }
    }
}

/// IOBluetooth wants an Objective-C target for its notifications.
final class BluetoothWatcher: NSObject {
    var onChange: ((_ name: String, _ audio: Bool, _ connected: Bool) -> Void)?

    func start() {
        _ = IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(connected(_:device:)))
    }

    @objc private func connected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        _ = device.register(forDisconnectNotification: self, selector: #selector(disconnected(_:device:)))
        report(device, connected: true)
    }

    @objc private func disconnected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        note.unregister()
        report(device, connected: false)
    }

    private func report(_ device: IOBluetoothDevice, connected: Bool) {
        let audio = device.deviceClassMajor == BluetoothDeviceClassMajor(kBluetoothDeviceClassMajorAudio)
        let name = device.name ?? "Bluetooth device"
        DispatchQueue.main.async { [weak self] in self?.onChange?(name, audio, connected) }
    }
}
