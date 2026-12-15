import AppKit
import AudioToolbox
import CoreAudio
import IOKit.pwr_mgt

/// One-tap system toggles.
@MainActor @Observable
final class Toggles {
    static let shared = Toggles()

    private(set) var keepAwake = false
    private(set) var darkMode = false
    private(set) var desktopIcons = true
    private(set) var micMuted = false
    @ObservationIgnored private var assertion: IOPMAssertionID = 0
    @ObservationIgnored private let scripts = AppleScriptRunner()

    /// Reads current system state; call when the panel appears.
    func refresh() {
        darkMode = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
        desktopIcons = UserDefaults(suiteName: "com.apple.finder")?.object(forKey: "CreateDesktop") as? Bool ?? true
        micMuted = SystemAudio.inputMuted
    }

    func toggleKeepAwake() {
        if keepAwake {
            IOPMAssertionRelease(assertion)
        } else {
            IOPMAssertionCreateWithName("PreventUserIdleDisplaySleep" as CFString,
                                        IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                        "DynSys keep awake" as CFString, &assertion)
        }
        keepAwake.toggle()
    }

    func toggleDarkMode() {
        darkMode.toggle() // optimistic
        Task {
            _ = await scripts.run("""
                tell application "System Events" to tell appearance preferences to set dark mode to not dark mode
                """) { _ in true }
        }
    }

    func toggleDesktopIcons() {
        desktopIcons.toggle()
        shell("defaults write com.apple.finder CreateDesktop -bool \(desktopIcons) && killall Finder")
    }

    func toggleMic() {
        SystemAudio.inputMuted.toggle()
        micMuted = SystemAudio.inputMuted
    }

    /// macOS has no public Focus API; runs a user Shortcut named "DynSys Focus" (toggle DND inside it).
    func toggleFocus() { shell("shortcuts run 'DynSys Focus'") }

    func lockScreen() { shell("pmset displaysleepnow") }

    private func shell(_ command: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", command]
        try? p.run()
    }
}

extension SystemAudio {
    private static var inputDevice: AudioDeviceID {
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        return id
    }

    // ponytail: mute property only; a few USB mics lack it and will just ignore the toggle.
    static var inputMuted: Bool {
        get {
            var m = UInt32(0)
            var size = UInt32(MemoryLayout<UInt32>.size)
            var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute,
                                                  mScope: kAudioDevicePropertyScopeInput,
                                                  mElement: kAudioObjectPropertyElementMain)
            AudioObjectGetPropertyData(inputDevice, &addr, 0, nil, &size, &m)
            return m != 0
        }
        set {
            var m = UInt32(newValue ? 1 : 0)
            var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute,
                                                  mScope: kAudioDevicePropertyScopeInput,
                                                  mElement: kAudioObjectPropertyElementMain)
            AudioObjectSetPropertyData(inputDevice, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &m)
        }
    }
}

// MARK: - Converter

/// "100 usd to idr", "5 km in mi", "72 f c", "1,5 kg ke lb".
enum Converter {
    static let units: [String: Dimension] = [
        "m": UnitLength.meters, "km": UnitLength.kilometers, "cm": UnitLength.centimeters,
        "mm": UnitLength.millimeters, "mi": UnitLength.miles, "ft": UnitLength.feet,
        "in": UnitLength.inches, "yd": UnitLength.yards,
        "kg": UnitMass.kilograms, "g": UnitMass.grams, "lb": UnitMass.pounds, "lbs": UnitMass.pounds,
        "oz": UnitMass.ounces,
        "c": UnitTemperature.celsius, "f": UnitTemperature.fahrenheit, "k": UnitTemperature.kelvin,
        "l": UnitVolume.liters, "ml": UnitVolume.milliliters, "gal": UnitVolume.gallons, "cup": UnitVolume.cups,
        "kmh": UnitSpeed.kilometersPerHour, "mph": UnitSpeed.milesPerHour, "ms": UnitSpeed.metersPerSecond,
        "kn": UnitSpeed.knots,
        "kb": UnitInformationStorage.kilobytes, "mb": UnitInformationStorage.megabytes,
        "gb": UnitInformationStorage.gigabytes, "tb": UnitInformationStorage.terabytes,
    ]

    static func parse(_ q: String) -> (value: Double, from: String, to: String)? {
        let pattern = #"^\s*(-?[\d.,]+)\s*([a-zA-Z/]+)\s*(?:to|in|ke|->|=)?\s*([a-zA-Z/]+)\s*$"#
        guard let re = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let m = re.firstMatch(in: q, range: NSRange(q.startIndex..., in: q)), m.numberOfRanges == 4,
              let r1 = Range(m.range(at: 1), in: q), let r2 = Range(m.range(at: 2), in: q), let r3 = Range(m.range(at: 3), in: q),
              // ponytail: comma = decimal (Indonesian style); "1,000" reads as 1.0.
              let value = Double(q[r1].replacingOccurrences(of: ",", with: "."))
        else { return nil }
        return (value, q[r2].lowercased(), q[r3].lowercased())
    }

    /// `rates`: units per 1 USD, uppercase ISO codes.
    static func convert(_ q: String, rates: [String: Double]) -> String? {
        guard let p = parse(q) else { return nil }

        if let a = units[p.from], let b = units[p.to], type(of: a) == type(of: b) {
            let result = Measurement(value: p.value, unit: a).converted(to: b).value
            return format(result, digits: 4) + " " + p.to
        }
        if let a = rates[p.from.uppercased()], let b = rates[p.to.uppercased()] {
            return format(p.value / a * b, digits: 2) + " " + p.to.uppercased()
        }
        return nil
    }

    static func isCurrency(_ q: String) -> Bool {
        guard let p = parse(q) else { return false }
        return p.from.count == 3 && p.to.count == 3 && units[p.from] == nil
    }

    private static func format(_ v: Double, digits: Int) -> String {
        v.formatted(.number.precision(.fractionLength(0...digits)))
    }

    #if DEBUG
    static func selfCheck() {
        let p = parse("100 usd to idr")
        assert(p?.value == 100 && p?.from == "usd" && p?.to == "idr", "converter parse broke")
        assert(parse("1,5 kg ke lb")!.value == 1.5, "comma decimal broke")
        assert(convert("1 km to m", rates: [:])?.hasPrefix("1") == true, "unit convert broke")
        assert(convert("2 usd to idr", rates: ["USD": 1, "IDR": 16000])?.contains("32") == true, "currency broke")
        assert(convert("1 kg to km", rates: [:]) == nil, "mixed dimensions accepted")
    }
    #endif
}

/// USD-based rates from open.er-api.com (free, no key), cached for an hour.
@MainActor @Observable
final class Rates {
    static let shared = Rates()
    private(set) var usd: [String: Double] = [:]
    @ObservationIgnored private var fetched = Date.distantPast

    func load() {
        guard Date().timeIntervalSince(fetched) > 3600 else { return }
        fetched = .now
        Task {
            struct Response: Decodable { let rates: [String: Double] }
            guard let url = URL(string: "https://open.er-api.com/v6/latest/USD"),
                  let (data, _) = try? await URLSession.shared.data(from: url),
                  let r = try? JSONDecoder().decode(Response.self, from: data) else {
                fetched = .distantPast
                return
            }
            usd = r.rates
        }
    }
}
