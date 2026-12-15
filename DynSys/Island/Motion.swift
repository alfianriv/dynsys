import SwiftUI

// One place for every curve, so the whole island moves with the same "physics".
extension Animation {
    /// Opening: quick, lively overshoot.
    static let islandOpen = Animation.spring(response: 0.46, dampingFraction: 0.72, blendDuration: 0.1)
    /// Closing: snappier, barely any overshoot so it tucks into the notch cleanly.
    static let islandClose = Animation.spring(response: 0.38, dampingFraction: 0.88)
    /// Hover/size nudges.
    static let islandHover = Animation.spring(response: 0.32, dampingFraction: 0.62)
    /// Cursor-follow: tight and interactive (keeps velocity when interrupted).
    static let islandPull = Animation.interactiveSpring(response: 0.28, dampingFraction: 0.7)
    /// Content pieces settling in.
    static let islandContent = Animation.spring(response: 0.5, dampingFraction: 0.78)
}

// MARK: - Staggered entrance

/// Fades a piece in from blur, slightly above, with a per-index delay: content "pours" out of the notch.
private struct Stagger: ViewModifier {
    let index: Int
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .blur(radius: shown ? 0 : 2) // tiny: large blurs re-render every frame
            .offset(y: shown ? 0 : -10)
            .scaleEffect(shown ? 1 : 0.94, anchor: .top)
            .onAppear {
                withAnimation(.islandContent.delay(0.05 + Double(index) * 0.045)) { shown = true }
            }
    }
}

extension View {
    func stagger(_ index: Int) -> some View { modifier(Stagger(index: index)) }
}

// MARK: - Directional blur slide (tab switches)

private struct SlideBlur: ViewModifier {
    let x: CGFloat
    let blur: CGFloat
    let opacity: Double

    func body(content: Content) -> some View {
        content.offset(x: x).blur(radius: blur).opacity(opacity)
    }
}

extension AnyTransition {
    /// Slides toward `direction` (+1 = next tab) with blur.
    static func tabSlide(_ direction: Int) -> AnyTransition {
        let d = CGFloat(direction == 0 ? 1 : direction)
        return .asymmetric(
            insertion: .modifier(active: SlideBlur(x: 28 * d, blur: 3, opacity: 0),
                                 identity: SlideBlur(x: 0, blur: 0, opacity: 1)),
            removal: .modifier(active: SlideBlur(x: -28 * d, blur: 3, opacity: 0),
                               identity: SlideBlur(x: 0, blur: 0, opacity: 1))
        )
    }

    /// Expanded content: pops in (pieces stagger themselves), vanishes fast on close.
    static let islandContent = AnyTransition.asymmetric(
        insertion: .opacity,
        removal: .opacity.combined(with: .scale(scale: 0.92, anchor: .top)).animation(.easeOut(duration: 0.14))
    )

    /// Compact live activities grow out of the notch.
    static let compact = AnyTransition.modifier(
        active: SlideBlur(x: 0, blur: 2, opacity: 0),
        identity: SlideBlur(x: 0, blur: 0, opacity: 1)
    ).combined(with: .scale(scale: 0.6))
}

// MARK: - Living glow

/// Slowly drifting mesh of the accent/artwork color behind the glass (macOS 15+), radial fallback.
/// Animated by a single repeating animation, so the view body doesn't re-run every frame.
struct Glow: View {
    let color: Color
    var intensity: Double = 1
    @State private var drift = false

    var body: some View {
        if #available(macOS 15.0, *) {
            MeshGradient(
                width: 3, height: 3,
                points: drift
                    ? [[0, 0], [0.5, 0], [1, 0], [0, 0.35], [0.68, 0.45], [1, 0.62], [0, 1], [0.3, 1], [1, 1]]
                    : [[0, 0], [0.5, 0], [1, 0], [0, 0.57], [0.32, 0.67], [1, 0.38], [0, 1], [0.72, 1], [1, 1]],
                colors: [
                    .clear, .clear, .clear,
                    color.opacity(0.18), color.opacity(0.38), color.opacity(0.12),
                    color.opacity(0.5), color.opacity(0.22), color.opacity(0.42),
                ]
            )
            .opacity(intensity)
            .onAppear {
                withAnimation(.easeInOut(duration: 6).repeatForever(autoreverses: true)) { drift = true }
            }
        } else {
            RadialGradient(colors: [color.opacity(0.35 * intensity), .clear], center: .bottom, startRadius: 0, endRadius: 260)
        }
    }
}
