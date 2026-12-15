import AVFoundation
import CoreBluetooth
import CoreLocation
import EventKit
import SwiftUI

/// First-run window: what DynSys is, then every permission with a live status.
@MainActor
enum Onboarding {
    private static var window: NSWindow?

    static func show(onDone: @escaping () -> Void) {
        if let window { window.makeKeyAndOrderFront(nil); return }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 560),
                         styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isMovableByWindowBackground = true
        w.isReleasedWhenClosed = false
        w.appearance = NSAppearance(named: .darkAqua)
        w.contentView = NSHostingView(rootView: OnboardingView {
            UserDefaults.standard.set(true, forKey: Prefs.onboardedKey)
            window?.close()
            window = nil
            onDone()
        })
        w.center()
        NSApp.activate()
        w.makeKeyAndOrderFront(nil)
        window = w
    }
}

private struct OnboardingView: View {
    let onDone: () -> Void
    @State private var page = 0
    @AppStorage(Prefs.accentKey) private var accent: Accent = .blue

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            Glow(color: accent.color).ignoresSafeArea().opacity(0.8)

            Group {
                switch page {
                case 0: welcome
                case 1: PermissionsPage()
                default: finish
                }
            }
            .id(page)
            .transition(.tabSlide(1))
            .padding(32)

            VStack {
                Spacer()
                HStack {
                    HStack(spacing: 6) {
                        ForEach(0..<3) { i in
                            Capsule().fill(.white.opacity(i == page ? 0.9 : 0.25))
                                .frame(width: i == page ? 18 : 6, height: 6)
                        }
                    }
                    Spacer()
                    Button(page == 2 ? "Start" : "Continue") {
                        if page == 2 { onDone() } else { withAnimation(.islandOpen) { page += 1 } }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .tint(accent.color)
                }
                .padding(24)
            }
            .animation(.islandOpen, value: page)
        }
        .foregroundStyle(.white)
        .frame(width: 560, height: 560)
    }

    private var welcome: some View {
        VStack(spacing: 22) {
            Spacer()
            DemoIsland()
            Text("DynSys").font(.system(size: 40, weight: .bold, design: .rounded)).stagger(1)
            Text("Dynamic Island for your Mac. Music, timers, clipboard, files, coding agents and more, living in the notch.")
                .font(.system(size: 14))
                .foregroundStyle(.white.opacity(0.7))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
                .stagger(2)
            Spacer()
            Spacer()
        }
    }

    private var finish: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 56))
                .foregroundStyle(.green)
                .symbolEffect(.bounce, value: page)
                .stagger(0)
            Text("You're set").font(.system(size: 30, weight: .bold, design: .rounded)).stagger(1)
            VStack(alignment: .leading, spacing: 8) {
                Label("Hover or click the notch to open", systemImage: "cursorarrow.rays")
                Label("Drag files onto it to park them", systemImage: "tray.and.arrow.down.fill")
                Label("⌘⇧2 for a screenshot", systemImage: "camera.viewfinder")
                Label("Everything else lives in Settings", systemImage: "gearshape.fill")
            }
            .font(.system(size: 13))
            .foregroundStyle(.white.opacity(0.8))
            .stagger(2)
            Spacer()
            Spacer()
        }
    }
}

/// A looping mini island that morphs between states.
private struct DemoIsland: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.6)) { ctx in
            let step = Int(ctx.date.timeIntervalSinceReferenceDate / 1.6) % 3
            let size: CGSize = [CGSize(width: 120, height: 34), CGSize(width: 210, height: 34), CGSize(width: 260, height: 96)][step]
            RoundedRectangle(cornerRadius: step == 2 ? 30 : 17, style: .continuous)
                .fill(.black)
                .overlay(RoundedRectangle(cornerRadius: step == 2 ? 30 : 17, style: .continuous).stroke(.white.opacity(0.15)))
                .frame(width: size.width, height: size.height)
                .shadow(color: .black.opacity(0.6), radius: 20, y: 10)
                .animation(.islandOpen, value: step)
        }
        .frame(height: 100)
    }
}

// MARK: - Permissions

private struct PermissionsPage: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Permissions").font(.system(size: 28, weight: .bold, design: .rounded)).stagger(0)
            Text("Turn on what you want. Everything works without the rest; you can change this later in System Settings.")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.6))
                .stagger(1)

            // Re-check once a second so rows flip to ✓ as soon as access is granted.
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                VStack(spacing: 6) {
                    ForEach(Array(Permission.allCases.enumerated()), id: \.element) { i, p in
                        PermissionRow(permission: p).stagger(i + 2)
                    }
                }
            }
            Spacer()
        }
        .padding(.top, 12)
    }
}

private enum Permission: CaseIterable {
    case accessibility, screen, calendar, location, camera, bluetooth

    var title: String {
        switch self {
        case .accessibility: "Accessibility"
        case .screen: "Screen Recording"
        case .calendar: "Calendar"
        case .location: "Location"
        case .camera: "Camera"
        case .bluetooth: "Bluetooth"
        }
    }

    var detail: String {
        switch self {
        case .accessibility: "Volume & brightness HUD, media keys"
        case .screen: "Screenshots"
        case .calendar: "Upcoming events and meeting countdown"
        case .location: "Local weather"
        case .camera: "Mirror"
        case .bluetooth: "AirPods & device connect alerts"
        }
    }

    var icon: (String, Color) {
        switch self {
        case .accessibility: ("accessibility", .blue)
        case .screen: ("rectangle.dashed.badge.record", .red)
        case .calendar: ("calendar", .orange)
        case .location: ("location.fill", .cyan)
        case .camera: ("camera.fill", .green)
        case .bluetooth: ("dot.radiowaves.left.and.right", .indigo)
        }
    }

    @MainActor var granted: Bool {
        switch self {
        case .accessibility: AXIsProcessTrusted()
        case .screen: CGPreflightScreenCaptureAccess()
        case .calendar: EKEventStore.authorizationStatus(for: .event) == .fullAccess
        case .location: [.authorizedAlways, .authorized].contains(CLLocationManager().authorizationStatus)
        case .camera: AVCaptureDevice.authorizationStatus(for: .video) == .authorized
        case .bluetooth: CBManager.authorization == .allowedAlways
        }
    }

    @MainActor func request() {
        switch self {
        case .accessibility:
            UserDefaults.standard.set(true, forKey: Prefs.replaceHUDKey)
            HUDController.shared.start(prompt: true)
        case .screen: CGRequestScreenCaptureAccess()
        case .calendar: CalendarStore.shared.start()
        case .location: WeatherStore.shared.start()
        case .camera: AVCaptureDevice.requestAccess(for: .video) { _ in }
        case .bluetooth: SystemEvents.shared.start()
        }
    }
}

private struct PermissionRow: View {
    let permission: Permission

    var body: some View {
        let (icon, color) = permission.icon
        let granted = permission.granted
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 32, height: 32)
                .background(color.gradient, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(permission.title).font(.system(size: 13, weight: .semibold))
                Text(permission.detail).font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
            }
            Spacer()
            if granted {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(.green)
                    .transition(.scale.combined(with: .opacity))
            } else {
                Button("Allow") { permission.request() }
                    .buttonStyle(.bordered)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .animation(.islandOpen, value: granted)
    }
}
