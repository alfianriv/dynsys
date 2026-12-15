import AppKit

/// Sizes for one screen. Notch Macs use the hardware notch; everything else gets a virtual one.
struct IslandGeometry {
    let hasNotch: Bool
    let centerX: CGFloat      // screen-space x of notch center
    let collapsed: CGSize     // body size without the top flares

    let expanded = CGSize(width: 640, height: 200)
    static let window = CGSize(width: 720, height: 300)

    var hovered: CGSize { CGSize(width: collapsed.width + 14, height: collapsed.height + 3) }

    init(screen: NSScreen) {
        let f = screen.frame
        let top = screen.safeAreaInsets.top
        if top > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            hasNotch = true
            let width = f.width - left.width - right.width
            collapsed = CGSize(width: width, height: top)
            centerX = f.minX + left.width + width / 2
        } else {
            hasNotch = false
            // ponytail: menu bar height from visibleFrame; 0 when auto-hidden, so floor at 24.
            collapsed = CGSize(width: 190, height: max(f.maxY - screen.visibleFrame.maxY, 24))
            centerX = f.midX
        }
    }
}
