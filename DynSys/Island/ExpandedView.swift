import SwiftUI

struct ExpandedView: View {
    let dropTargeted: Bool
    @Environment(IslandModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    @Namespace private var tabNS

    var body: some View {
        VStack(spacing: 0) {
            // Header sits beside the notch; center stays empty on notch Macs.
            HStack {
                tabs
                Spacer()
                Button {
                    model.collapse()
                    NSApp.activate()
                    openSettings()
                } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.7))
                        .frame(width: 24, height: 24)
                        .contentShape(Circle())
                }
                .buttonStyle(PressStyle())
                .stagger(1)
            }
            .frame(height: model.geometry.collapsed.height)

            ZStack {
                panel
                    .id(model.tab)
                    .transition(.tabSlide(model.tabDirection))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .stagger(2)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 14)
        .foregroundStyle(.white)
        .geometryGroup() // children ride the island's size spring instead of interpolating on their own
    }

    @ViewBuilder private var panel: some View {
        switch model.tab {
        case .home: HomePanel()
        case .music: MusicPanel()
        case .timer: TimerPanel()
        case .clipboard: ClipboardPanel()
        case .shelf: ShelfPanel(targeted: dropTargeted)
        case .agents: AgentsPanel()
        case .tools: ToolsPanel()
        }
    }

    private var tabs: some View {
        HStack(spacing: 2) {
            ForEach(Array(IslandModel.Tab.allCases.enumerated()), id: \.element) { i, tab in
                Button { model.select(tab) } label: {
                    Image(systemName: tab.icon)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(model.tab == tab ? 1 : 0.45))
                        .scaleEffect(model.tab == tab ? 1.08 : 1)
                        .frame(width: 26, height: 22)
                        .background {
                            if model.tab == tab {
                                Capsule().fill(.white.opacity(0.15))
                                    .matchedGeometryEffect(id: "tab", in: tabNS)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(PressStyle())
                .stagger(i / 2) // icons ripple out left to right
            }
        }
    }
}
