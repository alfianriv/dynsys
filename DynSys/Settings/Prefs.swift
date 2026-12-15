import SwiftUI

enum Prefs {
    static let styleKey = "style"
    static let accentKey = "accent"
    static let expandOnHoverKey = "expandOnHover"
    static let hapticsKey = "haptics"
    static let displayKey = "display"
    static let replaceHUDKey = "replaceHUD"
    static let agentSoundsKey = "agentSounds"
    static let screenshotKey = "screenshotShortcut"
    static let screenshotCopyKey = "screenshotCopy"
    static let worldClocksKey = "worldClocks"
    static let hideInFullscreenKey = "hideInFullscreen"
    static let phoneEnabledKey = "phoneEnabled"
    static let phoneTokenKey = "phoneToken"
    static let onboardedKey = "onboarded"
    static let glassTintKey = "glassTint"
    static let glassGlowKey = "glassGlow"
    static let macNotificationsKey = "macNotifications"
    static let dismissSystemBannerKey = "dismissSystemBanner"
    static let bannerSecondsKey = "bannerSeconds"

    static func register() {
        UserDefaults.standard.register(defaults: [
            styleKey: IslandStyle.glass.rawValue,
            accentKey: Accent.blue.rawValue,
            expandOnHoverKey: true,
            hapticsKey: true,
            displayKey: "auto",
            replaceHUDKey: true,
            agentSoundsKey: true,
            screenshotKey: "cmdShift2",
            screenshotCopyKey: true,
            worldClocksKey: "Europe/London,America/New_York,Asia/Tokyo",
            hideInFullscreenKey: true,
            phoneEnabledKey: false,
            glassTintKey: 0.2,
            glassGlowKey: true,
            macNotificationsKey: true,
            dismissSystemBannerKey: false,
            bannerSecondsKey: 5.0,
        ])
    }

    static var expandOnHover: Bool { UserDefaults.standard.bool(forKey: expandOnHoverKey) }
    static var haptics: Bool { UserDefaults.standard.bool(forKey: hapticsKey) }
    static var display: String? { UserDefaults.standard.string(forKey: displayKey) }
}

enum IslandStyle: String, CaseIterable, Identifiable {
    case classic, glass
    var id: Self { self }
    var title: String { self == .classic ? "Classic" : "Glass" }
}

/// Apple system accent palette, same set as System Settings › Appearance.
enum Accent: String, CaseIterable, Identifiable {
    case blue, purple, pink, red, orange, yellow, green, graphite
    var id: Self { self }
    var color: Color {
        switch self {
        case .blue: .blue
        case .purple: .purple
        case .pink: .pink
        case .red: .red
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .graphite: .gray
        }
    }
}
