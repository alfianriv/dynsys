import SwiftUI

@MainActor @Observable
final class IslandModel {
    enum State { case collapsed, expanded }

    enum Tab: String, CaseIterable, Identifiable {
        case home, music, timer, clipboard, shelf, agents, tools
        var id: Self { self }
        var icon: String {
            switch self {
            case .home: "house.fill"
            case .music: "music.note"
            case .timer: "timer"
            case .clipboard: "doc.on.clipboard.fill"
            case .shelf: "tray.fill"
            case .agents: "sparkles"
            case .tools: "square.grid.2x2.fill"
            }
        }
    }

    /// What the collapsed island shows beside the notch.
    enum Activity {
        case none, privacy, music, agent, event, download, timer, toast, banner, hud
        var sideWidth: CGFloat {
            switch self {
            case .none: 0
            case .privacy: 22
            case .music: 40
            case .agent, .timer, .download: 56
            case .event: 64
            case .toast: 100
            case .banner: 120
            case .hud: 100
            }
        }
    }

    let geometry: IslandGeometry
    private(set) var state: State = .collapsed
    private(set) var isHovering = false
    private(set) var tab: Tab = .home
    /// +1 / -1: which way the last tab switch went, for the slide direction.
    private(set) var tabDirection = 1
    /// Magnetic horizontal pull toward the cursor while hovering collapsed.
    private(set) var pull: CGFloat = 0
    @ObservationIgnored private var pending: Task<Void, Never>?
    /// Set by the controller to hand keyboard focus back after a search field took it.
    @ObservationIgnored var onCollapse: (() -> Void)?

    init(geometry: IslandGeometry) { self.geometry = geometry }

    var isExpanded: Bool { state == .expanded }
    var topRadius: CGFloat {
        if isExpanded { return 14 }
        guard activity == .banner else { return 6 }
        return PhoneStore.shared.phase == .drop ? 9 : 10 // wider flare = liquid neck at the notch
    }
    var bottomRadius: CGFloat {
        if isExpanded { return 30 }
        guard activity == .banner else { return 10 }
        return PhoneStore.shared.phase == .drop ? 200 : 24 // drop: fully round bottom (shape clamps it)
    }

    var activity: Activity {
        // Highest priority first.
        let agents = AgentStore.shared
        let system = SystemEvents.shared
        if HUDState.shared.visible { return .hud }
        if PhoneStore.shared.phase != .hidden { return .banner }
        if system.toast != nil { return .toast }
        if agents.needsAttention { return .agent }
        if TimerStore.shared.isActive { return .timer }
        if DownloadStore.shared.isActive { return .download }
        if CalendarStore.shared.soon != nil { return .event }
        if agents.workingCount > 0 { return .agent }
        if NowPlaying.shared.isPlaying { return .music }
        if system.micInUse || system.cameraInUse { return .privacy }
        return .none
    }

    /// Body size (flares excluded).
    var size: CGSize {
        if isExpanded { return geometry.expanded }
        if activity == .banner, PhoneStore.shared.phase == .drop {
            // The drip: narrower than the notch, hanging below it.
            return CGSize(width: geometry.collapsed.width * 0.55, height: geometry.collapsed.height + 30)
        }
        var s = isHovering ? geometry.hovered : geometry.collapsed
        s.width += activity.sideWidth * 2
        if activity == .banner { s.height += 52 } // banner hangs below the notch
        return s
    }

    /// Screen-space rect that should catch the mouse, given the panel frame.
    func hitRect(in panel: NSRect) -> NSRect {
        let w = size.width + topRadius * 2 + 8
        let h = size.height + 4
        return NSRect(x: panel.midX - w / 2, y: panel.maxY - h, width: w, height: h)
    }

    func setHovering(_ hovering: Bool) {
        guard hovering != isHovering else { return }
        withAnimation(.islandHover) { isHovering = hovering }

        pending?.cancel()
        if hovering, Prefs.expandOnHover, !isExpanded {
            schedule(after: .milliseconds(120)) { $0.expand() }
        } else if !hovering, isExpanded {
            schedule(after: .milliseconds(350)) { $0.collapse() }
        }
    }

    func select(_ new: Tab) {
        guard new != tab else { return }
        let all = Tab.allCases
        tabDirection = all.firstIndex(of: new)! > all.firstIndex(of: tab)! ? 1 : -1
        withAnimation(.islandOpen) { tab = new }
    }

    /// `dx`: cursor x minus island center, in points.
    func setPull(_ dx: CGFloat?) {
        let target = dx.map { max(-7, min(7, $0 * 0.05)) } ?? 0
        guard abs(target - pull) > 0.1 else { return }
        withAnimation(.islandPull) { pull = target }
    }

    func expand(to target: Tab? = nil) {
        // Clicking a phone banner dismisses it.
        if target == nil, !isExpanded, activity == .banner { return PhoneStore.shared.dismiss() }
        if let target { select(target) }
        guard !isExpanded else { return }
        pull = 0
        tab = target ?? defaultTab
        withAnimation(.islandOpen) { state = .expanded }
        if Prefs.haptics {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
    }

    /// Open on whatever the compact island was showing.
    private var defaultTab: Tab {
        switch activity {
        case .agent: .agents
        case .toast: SystemEvents.shared.toast?.image != nil ? .shelf : .home
        case .timer: .timer
        case .download: .shelf
        case .music: .music
        default: .home
        }
    }

    func collapse() {
        guard isExpanded else { return }
        withAnimation(.islandClose) { state = .collapsed }
        onCollapse?()
    }

    private func schedule(after delay: Duration, _ action: @escaping (IslandModel) -> Void) {
        pending = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            action(self)
        }
    }
}
