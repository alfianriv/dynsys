import AppKit
import AudioToolbox
import CoreAudio

/// Output volume/mute on the default device.
enum SystemAudio {
    private static func address(_ selector: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static var device: AudioDeviceID {
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        return id
    }

    /// nil when the device has no software volume (HDMI, some interfaces): leave the key to macOS.
    static var volume: Float? {
        var v = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        var addr = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        return AudioHardwareServiceGetPropertyData(device, &addr, 0, nil, &size, &v) == noErr ? v : nil
    }

    static func setVolume(_ value: Float) {
        var v = Float32(value)
        var addr = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        AudioHardwareServiceSetPropertyData(device, &addr, 0, nil, UInt32(MemoryLayout<Float32>.size), &v)
    }

    static var muted: Bool {
        get {
            var m = UInt32(0)
            var size = UInt32(MemoryLayout<UInt32>.size)
            var addr = address(kAudioDevicePropertyMute)
            AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &m)
            return m != 0
        }
        set {
            var m = UInt32(newValue ? 1 : 0)
            var addr = address(kAudioDevicePropertyMute)
            AudioObjectSetPropertyData(device, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &m)
        }
    }
}

/// Built-in (and Apple-made external) display brightness via private DisplayServices.
@MainActor
enum Brightness {
    private typealias GetFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFn = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static let lib = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
    private static let getFn = dlsym(lib, "DisplayServicesGetBrightness").map { unsafeBitCast($0, to: GetFn.self) }
    private static let setFn = dlsym(lib, "DisplayServicesSetBrightness").map { unsafeBitCast($0, to: SetFn.self) }

    private static var display: CGDirectDisplayID {
        NSScreen.screens.first(where: \.isBuiltIn)?.displayID ?? CGMainDisplayID()
    }

    /// nil when unsupported (most third-party monitors): leave the key to macOS.
    static var level: Float? {
        var v: Float = 0
        guard let getFn, getFn(display, &v) == 0 else { return nil }
        return v
    }

    static func set(_ value: Float) { _ = setFn?(display, value) }
}
