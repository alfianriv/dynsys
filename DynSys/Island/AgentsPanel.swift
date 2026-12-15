import EventKit
import SwiftUI

extension Color {
    static let claude = Color(red: 0.85, green: 0.47, blue: 0.34)
}

struct AgentsPanel: View {
    private var store: AgentStore { .shared }

    var body: some View {
        if store.sessions.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "sparkles").font(.system(size: 22, weight: .semibold))
                Text("No agent sessions").font(.system(size: 12, weight: .medium))
                Text("Hook up Claude Code or Codex in Settings › Coding agents")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.4))
            }
            .foregroundStyle(.white.opacity(0.6))
        } else {
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(store.sessions) { AgentRow(session: $0) }
                }
            }
            .scrollIndicators(.never)
        }
    }
}

private struct AgentRow: View {
    let session: AgentStore.Session

    var body: some View {
        HStack(spacing: 10) {
            AgentStatusIcon(status: session.status)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(session.project).font(.system(size: 12, weight: .semibold))
                    Text(session.agent.rawValue).font(.system(size: 10)).foregroundStyle(.white.opacity(0.4))
                }
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
                    .contentTransition(.opacity)
            }
            Spacer(minLength: 0)
            Text(session.updated, style: .relative)
                .font(.system(size: 10).monospacedDigit())
                .foregroundStyle(.white.opacity(0.35))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(.white.opacity(session.status.needsInput ? 0.1 : 0.05),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var detail: String {
        switch session.status {
        case .working(let tool): tool ?? "Thinking…"
        case .needsInput(let msg): msg
        case .done(let msg): msg.map { $0.replacingOccurrences(of: "\n", with: " ") } ?? "Done"
        }
    }
}

struct AgentStatusIcon: View {
    let status: AgentStore.Status

    var body: some View {
        switch status {
        case .working:
            ProgressView().controlSize(.small).tint(.claude)
        case .needsInput:
            Image(systemName: "exclamationmark.bubble.fill")
                .foregroundStyle(.orange)
                .symbolEffect(.pulse)
        case .done:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
        }
    }
}

/// Clock + weather on the left; next events + world clocks on the right.
struct HomePanel: View {
    @AppStorage(Prefs.accentKey) private var accent: Accent = .blue

    var body: some View {
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 6) {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(ctx.date, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute())
                                .font(.system(size: 48, weight: .semibold, design: .rounded))
                                .contentTransition(.numericText())
                            Text(ctx.date, format: .dateTime.second(.twoDigits))
                                .font(.system(size: 17, weight: .semibold, design: .rounded))
                                .foregroundStyle(accent.color)
                                .contentTransition(.numericText())
                        }
                        .monospacedDigit()
                        Text(ctx.date, format: .dateTime.weekday(.wide).day().month(.wide))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    .animation(.snappy, value: ctx.date)
                }
                .stagger(0)

                WeatherLine().stagger(1)
            }

            VStack(alignment: .leading, spacing: 10) {
                UpcomingEvents().stagger(1)
                WorldClocks().stagger(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.top, 4)
    }
}

private struct WeatherLine: View {
    var body: some View {
        if let w = WeatherStore.shared.now {
            HStack(spacing: 6) {
                Image(systemName: WeatherStore.symbol(w.code, day: w.isDay))
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: 16))
                    .symbolEffect(.pulse, options: .repeating.speed(0.3))
                Text(WeatherStore.temp(w.temperature))
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                Text("↑\(WeatherStore.temp(w.high)) ↓\(WeatherStore.temp(w.low))")
                    .font(.system(size: 10, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.5))
                if let place = w.place {
                    Text(place)
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.4))
                        .lineLimit(1)
                }
            }
            .transition(.blurReplace)
        }
    }
}

private struct WorldClocks: View {
    @AppStorage(Prefs.worldClocksKey) private var zones = ""

    var body: some View {
        let cities = WorldClock.selected(zones).prefix(3)
        if !cities.isEmpty {
            TimelineView(.everyMinute) { ctx in
                HStack(spacing: 14) {
                    ForEach(Array(cities)) { city in
                        VStack(alignment: .leading, spacing: 0) {
                            Text(city.name.uppercased())
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.white.opacity(0.4))
                                .lineLimit(1)
                            Text(ctx.date.formatted(Date.FormatStyle(timeZone: city.zone).hour(.twoDigits(amPM: .omitted)).minute()))
                                .font(.system(size: 15, weight: .semibold, design: .rounded).monospacedDigit())
                            Text(offset(city.zone, at: ctx.date))
                                .font(.system(size: 9))
                                .foregroundStyle(.white.opacity(0.4))
                        }
                    }
                }
            }
        }
    }

    private func offset(_ tz: TimeZone, at date: Date) -> String {
        let hours = Double(tz.secondsFromGMT(for: date) - TimeZone.current.secondsFromGMT(for: date)) / 3600
        if hours == 0 { return "Same time" }
        let h = hours.rounded() == hours ? String(Int(hours)) : String(format: "%.1f", hours)
        return (hours > 0 ? "+" : "") + h + "h"
    }
}

private struct UpcomingEvents: View {
    private var store: CalendarStore { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("UP NEXT")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white.opacity(0.4))
            if store.events.isEmpty {
                Text(store.authorized ? "Nothing scheduled" : "Allow Calendar access in System Settings")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.5))
            } else {
                ForEach(store.events.prefix(2), id: \.eventIdentifier) { e in
                    HStack(spacing: 8) {
                        Capsule()
                            .fill(Color(cgColor: e.calendar.cgColor))
                            .frame(width: 3, height: 26)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(e.title ?? "Event")
                                .font(.system(size: 12, weight: .semibold))
                                .lineLimit(1)
                            Text(e.startDate, format: .dateTime.weekday(.abbreviated).hour().minute())
                                .font(.system(size: 10))
                                .foregroundStyle(.white.opacity(0.5))
                        }
                    }
                }
            }
        }
    }
}
