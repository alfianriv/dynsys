import CoreLocation
import SwiftUI

/// Current weather from Open-Meteo (free, no key) at the Mac's location.
@MainActor @Observable
final class WeatherStore {
    static let shared = WeatherStore()

    struct Now {
        let temperature: Double
        let code: Int
        let isDay: Bool
        let high: Double
        let low: Double
        var place: String?
    }

    private(set) var now: Now?
    @ObservationIgnored private let locator = Locator()

    @ObservationIgnored private var started = false

    func start() {
        guard !started else { return }
        started = true
        locator.onLocation = { [weak self] loc in self?.fetch(loc) }
        locator.request()
        Timer.scheduledTimer(withTimeInterval: 1800, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.locator.request() }
        }
    }

    private func fetch(_ loc: CLLocation) {
        Task {
            struct Response: Decodable {
                struct Current: Decodable { let temperature_2m: Double; let weather_code: Int; let is_day: Int }
                struct Daily: Decodable { let temperature_2m_max: [Double]; let temperature_2m_min: [Double] }
                let current: Current
                let daily: Daily
            }
            let c = loc.coordinate
            let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(c.latitude)&longitude=\(c.longitude)"
                          + "&current=temperature_2m,weather_code,is_day&daily=temperature_2m_max,temperature_2m_min"
                          + "&timezone=auto&forecast_days=1")!
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let r = try? JSONDecoder().decode(Response.self, from: data) else { return }

            let place = try? await CLGeocoder().reverseGeocodeLocation(loc).first?.locality
            withAnimation(.islandContent) {
                now = Now(temperature: r.current.temperature_2m, code: r.current.weather_code, isDay: r.current.is_day == 1,
                          high: r.daily.temperature_2m_max.first ?? r.current.temperature_2m,
                          low: r.daily.temperature_2m_min.first ?? r.current.temperature_2m,
                          place: place)
            }
        }
    }

    /// WMO weather code → SF Symbol.
    static func symbol(_ code: Int, day: Bool) -> String {
        switch code {
        case 0: day ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: day ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: "cloud.fill"
        case 45, 48: "cloud.fog.fill"
        case 51...57: "cloud.drizzle.fill"
        case 65, 82: "cloud.heavyrain.fill"
        case 61...67, 80...82: "cloud.rain.fill"
        case 71...77, 85, 86: "cloud.snow.fill"
        case 95...99: "cloud.bolt.rain.fill"
        default: "cloud.fill"
        }
    }

    /// Locale-aware: °C in Indonesia, °F in the US.
    static func temp(_ c: Double) -> String {
        Measurement(value: c, unit: UnitTemperature.celsius)
            .formatted(.measurement(width: .narrow, usage: .weather, numberFormatStyle: .number.precision(.fractionLength(0))))
    }
}

private final class Locator: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    var onLocation: ((CLLocation) -> Void)?

    func request() {
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else {
            manager.requestLocation()
        }
    }

    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        if ![.notDetermined, .denied, .restricted].contains(m.authorizationStatus) { m.requestLocation() }
    }

    func locationManager(_ m: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        DispatchQueue.main.async { self.onLocation?(loc) }
    }

    func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {}
}

/// Cities offered in Settings › World clock.
enum WorldClock {
    static let presets: [(name: String, zone: String)] = [
        ("Jakarta", "Asia/Jakarta"), ("Singapore", "Asia/Singapore"), ("Tokyo", "Asia/Tokyo"),
        ("Seoul", "Asia/Seoul"), ("Sydney", "Australia/Sydney"), ("Dubai", "Asia/Dubai"),
        ("London", "Europe/London"), ("Berlin", "Europe/Berlin"), ("New York", "America/New_York"),
        ("San Francisco", "America/Los_Angeles"),
    ]

    struct City: Identifiable {
        let name: String
        let zone: TimeZone
        var id: String { zone.identifier }
    }

    static func selected(_ pref: String) -> [City] {
        pref.split(separator: ",").compactMap { id in
            guard let tz = TimeZone(identifier: String(id)) else { return nil }
            return City(name: presets.first { $0.zone == id }?.name ?? String(id), zone: tz)
        }
    }
}
