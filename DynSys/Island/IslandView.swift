import SwiftUI
import UniformTypeIdentifiers

struct IslandView: View {
    @Environment(IslandModel.self) private var model
    @AppStorage(Prefs.styleKey) private var style: IslandStyle = .glass
    @AppStorage(Prefs.accentKey) private var accent: Accent = .blue
    @State private var dropTargeted = false
    @State private var pressed = false

    var body: some View {
        let shape = IslandShape(topRadius: model.topRadius, bottomRadius: model.bottomRadius)
        let size = model.size

        ZStack(alignment: .top) {
            if model.isExpanded {
                ExpandedView(dropTargeted: dropTargeted)
                    .padding(.horizontal, model.topRadius)
                    .transition(.islandContent)
            } else if model.activity == .banner, PhoneStore.shared.phase == .open, let note = PhoneStore.shared.banner {
                PhoneBanner(note: note, notchHeight: model.geometry.collapsed.height)
                    .padding(.horizontal, model.topRadius)
                    .id(note.id)
                    .transition(.asymmetric(insertion: .opacity, // pieces stagger in after the drop spreads
                                            removal: .opacity.animation(.easeOut(duration: 0.12))))
            } else if model.activity != .none {
                CompactView(activity: model.activity, height: size.height)
                    .padding(.horizontal, model.topRadius + 4)
                    .id(model.activity) // swapping activities morphs instead of cross-fading in place
                    .transition(.compact)
            }
        }
        .frame(width: size.width + model.topRadius * 2, height: size.height)
        .background {
            IslandBackground(glass: style == .glass && model.isExpanded,
                             accent: model.isExpanded && model.tab == .music ? NowPlaying.shared.tint : accent.color,
                             notchHeight: model.geometry.collapsed.height,
                             height: size.height)
        }
        .clipShape(shape)
        .overlay {
            // Thin rim light along the bottom edge only, the top sits against the bezel.
            // Glass: bright rim on every edge, strongest at the bottom where light exits. Classic: faint bottom line.
            let rim = style == .glass ? 0.45 : 0.14
            shape.stroke(LinearGradient(colors: [.white.opacity(model.isExpanded ? rim : 0),
                                                 .white.opacity(model.isExpanded && style == .glass ? 0.12 : 0)],
                                        startPoint: .bottom, endPoint: .top),
                         lineWidth: style == .glass ? 1.2 : 1)
        }
        .shadow(color: .black.opacity(model.isExpanded ? 0.55 : 0), radius: model.isExpanded ? 24 : 0, y: model.isExpanded ? 12 : 0)
        .contentShape(shape)
        // Squish on press, spring open on release. Disabled while expanded so buttons inside win.
        .scaleEffect(pressed ? 0.94 : 1, anchor: .top)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in if !pressed { withAnimation(.islandHover) { pressed = true } } }
                .onEnded { _ in
                    withAnimation(.islandOpen) { pressed = false }
                    model.expand()
                },
            including: model.isExpanded ? .subviews : .all
        )
        .offset(x: model.pull)
        // Dragging files onto the island opens the shelf.
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
            for p in providers {
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    Task { @MainActor in ShelfStore.shared.add([url]) }
                }
            }
            return true
        }
        .onChange(of: dropTargeted) { _, on in if on { model.expand(to: .shelf) } }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// Notch silhouette: concave flares into the screen edge, rounded bottom.
struct IslandShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set { topRadius = newValue.first; bottomRadius = newValue.second }
    }

    func path(in r: CGRect) -> Path {
        let t = topRadius
        let b = min(bottomRadius, (r.height - t) , (r.width - 2 * t) / 2)
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX + t, y: r.minY + t), control: CGPoint(x: r.minX + t, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + t, y: r.maxY - b))
        p.addQuadCurve(to: CGPoint(x: r.minX + t + b, y: r.maxY), control: CGPoint(x: r.minX + t, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - t - b, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - t, y: r.maxY - b), control: CGPoint(x: r.maxX - t, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - t, y: r.minY + t))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.maxX - t, y: r.minY))
        p.closeSubpath()
        return p
    }
}

/// Classic = pure black. Glass = see-through frosted glass with a bright rim: Liquid Glass
/// (NSGlassEffectView) on macOS 26+, HUD vibrancy before that. No black band: over a hardware notch
/// the cutout is black anyway, so the glass simply wraps around it.
private struct IslandBackground: View {
    let glass: Bool
    let accent: Color
    let notchHeight: CGFloat
    let height: CGFloat
    @AppStorage(Prefs.glassTintKey) private var tint = 0.2
    @AppStorage(Prefs.glassGlowKey) private var glow = true

    var body: some View {
        ZStack {
            if glass {
                Group {
                    GlassView()
                    // User-tunable darkness: 0 = clear glass, 1 = smoked.
                    Color.black.opacity(tint * 0.7)
                    if glow { Glow(color: accent, intensity: 0.3) }
                    // Light catching the glass from above.
                    LinearGradient(colors: [.white.opacity(0.14), .white.opacity(0.02), .clear],
                                   startPoint: .top, endPoint: .bottom)
                }
                .transition(.opacity)
            } else {
                Color.black.transition(.opacity)
            }
        }
    }
}

/// NSGlassEffectView (macOS 26 Liquid Glass) when the system has it, else HUD vibrancy.
/// Looked up at runtime so it builds with any SDK.
private struct GlassView: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        if let cls = NSClassFromString("NSGlassEffectView") as? NSObject.Type, let glass = cls.init() as? NSView {
            return glass
        }
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        v.appearance = NSAppearance(named: .vibrantDark)
        return v
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
