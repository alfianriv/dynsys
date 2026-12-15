import SwiftUI

/// Live activity content on both sides of the notch while collapsed.
struct CompactView: View {
    let activity: IslandModel.Activity
    let height: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            leading.frame(width: activity.sideWidth)
            Spacer(minLength: 0)
            trailing.frame(width: activity.sideWidth)
        }
        .frame(height: height)
        .foregroundStyle(.white)
    }

    @ViewBuilder private var leading: some View {
        switch activity {
        case .music:
            ArtworkView(image: NowPlaying.shared.artwork, size: 20, corner: 5)
        case .toast:
            if let t = SystemEvents.shared.toast, let shot = t.image {
                // Screenshot thumbnail that "lands" with a little bounce.
                Image(nsImage: shot)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 34, height: 22)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).stroke(.white.opacity(0.3), lineWidth: 0.5))
                    .transition(.scale(scale: 1.8).combined(with: .opacity))
            } else if let t = SystemEvents.shared.toast {
                Image(systemName: t.icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(t.color)
                    .symbolEffect(.bounce, value: t)
            }
        case .agent:
            Image(systemName: "sparkle")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Color.claude)
                .symbolEffect(.pulse, isActive: AgentStore.shared.workingCount > 0)
        case .event:
            if let e = CalendarStore.shared.soon {
                Image(systemName: "calendar")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(cgColor: e.calendar.cgColor))
            }
        case .download:
            ZStack {
                Circle().stroke(.white.opacity(0.15), lineWidth: 2.5)
                Circle()
                    .trim(from: 0, to: DownloadStore.shared.fraction)
                    .stroke(Color.blue, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: "arrow.down")
                    .font(.system(size: 8, weight: .heavy))
                    .foregroundStyle(.blue)
                    .symbolEffect(.pulse)
            }
            .frame(width: 16, height: 16)
        case .privacy:
            EmptyView()
        case .timer:
            Image(systemName: TimerStore.shared.finished ? "checkmark.circle.fill" : "timer")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(TimerStore.shared.finished ? .green : .orange)
                .symbolEffect(.bounce, value: TimerStore.shared.finished)
        case .hud:
            Image(systemName: HUDState.shared.symbol)
                .font(.system(size: 13, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
        case .none, .banner:
            EmptyView()
        }
    }

    @ViewBuilder private var trailing: some View {
        switch activity {
        case .music:
            Equalizer(color: NowPlaying.shared.tint, active: NowPlaying.shared.isPlaying)
        case .toast:
            if let t = SystemEvents.shared.toast {
                Text(t.text)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .foregroundStyle(t.color)
            }
        case .agent:
            let agents = AgentStore.shared
            if agents.sessions.contains(where: \.status.needsInput) {
                AgentStatusIcon(status: .needsInput(""))
            } else if agents.justFinished {
                AgentStatusIcon(status: .done(nil))
            } else {
                HStack(spacing: 4) {
                    ProgressView().controlSize(.mini).tint(.claude)
                    if agents.workingCount > 1 {
                        Text("\(agents.workingCount)").font(.system(size: 11, weight: .bold).monospacedDigit())
                    }
                }
            }
        case .event:
            if let e = CalendarStore.shared.soon {
                TimelineView(.periodic(from: .now, by: 15)) { _ in
                    Text(CalendarStore.relative(e.startDate))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(cgColor: e.calendar.cgColor))
                }
            }
        case .download:
            let d = DownloadStore.shared
            Text(d.count > 1 ? "\(d.count) · \(Int(d.fraction * 100))%" : "\(Int(d.fraction * 100))%")
                .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(.blue)
                .contentTransition(.numericText())
        case .privacy:
            HStack(spacing: 3) {
                if SystemEvents.shared.cameraInUse { Circle().fill(.green).frame(width: 6, height: 6) }
                if SystemEvents.shared.micInUse { Circle().fill(.orange).frame(width: 6, height: 6) }
            }
        case .timer:
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                let store = TimerStore.shared
                Text(store.finished ? "Done" : TimerStore.format(store.value(at: ctx.date)))
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(store.finished ? .green : .orange)
                    .contentTransition(.numericText(countsDown: store.mode == .timer))
                    .animation(.snappy, value: ctx.date)
            }
        case .hud:
            LevelBar(level: HUDState.shared.level, color: .white)
                .frame(width: 64, height: 5)
        case .none, .banner:
            EmptyView()
        }
    }
}

struct LevelBar: View {
    let level: Float
    let color: Color

    var body: some View {
        GeometryReader { g in
            Capsule().fill(.white.opacity(0.18))
                .overlay(alignment: .leading) {
                    Capsule().fill(color).frame(width: g.size.width * CGFloat(level))
                }
        }
    }
}

struct Equalizer: View {
    let color: Color
    let active: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.18, paused: !active)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(spacing: 2) {
                ForEach(0..<4, id: \.self) { i in
                    Capsule()
                        .fill(color.gradient)
                        .frame(width: 3, height: active ? 4 + 10 * abs(sin(t * (2.1 + Double(i) * 0.7) + Double(i))) : 3)
                }
            }
            .animation(.easeInOut(duration: 0.18), value: t)
        }
        .frame(height: 14)
    }
}

struct ArtworkView: View {
    let image: NSImage?
    let size: CGFloat
    let corner: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: corner, style: .continuous)
            .fill(.white.opacity(0.1))
            .overlay {
                if let image {
                    Image(nsImage: image).resizable().scaledToFill().transition(.opacity)
                } else {
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.4, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.4))
                }
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }
}
