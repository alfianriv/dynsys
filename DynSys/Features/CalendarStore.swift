import EventKit
import SwiftUI

/// Upcoming timed events through end of tomorrow.
@MainActor @Observable
final class CalendarStore {
    static let shared = CalendarStore()

    private(set) var events: [EKEvent] = []
    private(set) var authorized = false
    @ObservationIgnored private let store = EKEventStore()

    /// Starting within 10 minutes, or started under 5 minutes ago.
    var soon: EKEvent? {
        events.first {
            let t = $0.startDate.timeIntervalSinceNow
            return t > -300 && t < 600
        }
    }

    @ObservationIgnored private var started = false

    func start() {
        guard !started else { return }
        started = true
        Task {
            authorized = (try? await store.requestFullAccessToEvents()) ?? false
            guard authorized else { return }
            reload()
            NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.reload() }
            }
            // Re-evaluate `soon` and drop ended events once a minute.
            Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.reload() }
            }
        }
    }

    private func reload() {
        let now = Date()
        let cal = Calendar.current
        let end = cal.date(byAdding: .day, value: 2, to: cal.startOfDay(for: now)) ?? now
        let found = store.events(matching: store.predicateForEvents(withStart: now, end: end, calendars: nil))
            .filter { !$0.isAllDay && $0.endDate > now }
            .sorted { $0.startDate < $1.startDate }
        withAnimation(.islandOpen) { events = Array(found.prefix(4)) }
    }

    static func relative(_ date: Date) -> String {
        let m = Int((date.timeIntervalSinceNow / 60).rounded(.up))
        return m <= 0 ? "now" : "in \(m)m"
    }
}
