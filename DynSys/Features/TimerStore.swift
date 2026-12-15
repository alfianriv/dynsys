import AppKit
import SwiftUI

/// Countdown timer + stopwatch. Times are derived from dates, so nothing ticks while idle.
@MainActor @Observable
final class TimerStore {
    static let shared = TimerStore()

    enum Mode: String, CaseIterable, Identifiable {
        case timer, stopwatch
        var id: Self { self }
        var title: String { self == .timer ? "Timer" : "Stopwatch" }
    }

    private(set) var mode: Mode = .timer
    private(set) var duration: TimeInterval = 300
    private(set) var finished = false
    private var endDate: Date?                       // running countdown
    private var pausedRemaining: TimeInterval = 300  // countdown while paused
    private var stopwatchStart: Date?
    private var stopwatchAccum: TimeInterval = 0
    @ObservationIgnored private var finishTask: Task<Void, Never>?

    var isRunning: Bool { endDate != nil || stopwatchStart != nil }

    /// Shown as a live activity: running, paused mid-way, or just finished.
    var isActive: Bool {
        isRunning || finished || stopwatchAccum > 0 || (mode == .timer && pausedRemaining < duration)
    }

    func value(at date: Date) -> TimeInterval {
        switch mode {
        case .timer: endDate.map { max(0, $0.timeIntervalSince(date)) } ?? pausedRemaining
        case .stopwatch: stopwatchAccum + (stopwatchStart.map { date.timeIntervalSince($0) } ?? 0)
        }
    }

    /// Ring fill: countdown fraction left, stopwatch sweeps once a minute.
    func progress(at date: Date) -> Double {
        switch mode {
        case .timer: duration > 0 ? value(at: date) / duration : 0
        case .stopwatch: value(at: date).truncatingRemainder(dividingBy: 60) / 60
        }
    }

    func setMode(_ m: Mode) {
        guard m != mode else { return }
        reset()
        mode = m
    }

    func start(minutes: Int) {
        mode = .timer
        reset()
        duration = TimeInterval(minutes * 60)
        pausedRemaining = duration
        start()
    }

    func toggle() { isRunning ? pause() : start() }

    func start() {
        finished = false
        switch mode {
        case .timer:
            guard pausedRemaining > 0 else { return }
            endDate = Date(timeIntervalSinceNow: pausedRemaining)
            let wait = pausedRemaining
            finishTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(wait))
                guard !Task.isCancelled else { return }
                self?.finish()
            }
        case .stopwatch:
            stopwatchStart = .now
        }
    }

    func pause() {
        switch mode {
        case .timer:
            pausedRemaining = value(at: .now)
            endDate = nil
            finishTask?.cancel()
        case .stopwatch:
            stopwatchAccum = value(at: .now)
            stopwatchStart = nil
        }
    }

    func reset() {
        finishTask?.cancel()
        endDate = nil
        pausedRemaining = duration
        stopwatchStart = nil
        stopwatchAccum = 0
        withAnimation(.islandClose) { finished = false }
    }

    private func finish() {
        endDate = nil
        pausedRemaining = 0
        withAnimation(.islandOpen) { finished = true }
        NSSound(named: "Glass")?.play()
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        // Clear the "done" activity after a while.
        finishTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            self?.reset()
        }
    }

    static func format(_ t: TimeInterval) -> String {
        let s = Int(t.rounded(.up))
        return s >= 3600
            ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
            : String(format: "%d:%02d", s / 60, s % 60)
    }
}
