import AppKit
import SwiftUI

/// Android notifications pushed over the LAN by an automation app (MacroDroid, Tasker,
/// "HTTP Request Shortcuts"...): POST http://<mac>:47824/notify, Bearer token, JSON {app, title, text}.
@MainActor @Observable
final class PhoneStore {
    static let shared = PhoneStore()
    static let port: UInt16 = 47824

    struct Note: Equatable {
        let app: String
        let title: String
        let text: String
        var icon: NSImage? = nil // real app icon (macOS notifications)
        let id = UUID()
    }

    /// Fluid-drop choreography: a narrow drip falls out of the notch, then spreads into the banner.
    enum Phase { case hidden, drop, open }

    private(set) var banner: Note?
    private(set) var phase = Phase.hidden
    @ObservationIgnored private var server: HTTPServer?
    @ObservationIgnored private var hideTask: Task<Void, Never>?

    /// Shared secret the phone must send. Generated once.
    static var token: String {
        if let t = UserDefaults.standard.string(forKey: Prefs.phoneTokenKey) { return t }
        return regenerateToken()
    }

    @discardableResult
    static func regenerateToken() -> String {
        let t = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(24)
        UserDefaults.standard.set(String(t), forKey: Prefs.phoneTokenKey)
        return String(t)
    }

    /// Opt-in: opens a LAN port only when enabled in Settings.
    func start() {
        guard UserDefaults.standard.bool(forKey: Prefs.phoneEnabledKey), server == nil else { return }
        server = HTTPServer(port: Self.port, localOnly: false) { [weak self] req in
            guard req.method == "POST", req.path == "/notify" else { return 404 }
            guard req.headers["authorization"] == "Bearer \(Self.token)" else { return 401 }
            guard let j = req.json else { return 400 }
            let note = Note(app: j["app"] as? String ?? "Phone",
                            title: j["title"] as? String ?? "",
                            text: j["text"] as? String ?? "")
            guard !note.title.isEmpty || !note.text.isEmpty else { return 400 }
            self?.show(note)
            return 204
        }
    }

    func stop() {
        server?.stop()
        server = nil
    }

    func show(_ note: Note) {
        hideTask?.cancel()
        if phase == .open {
            // Already open: swap the content in place.
            withAnimation(.islandContent) { banner = note }
        } else {
            banner = note
            // 1. drip: tall + narrow, falls with a little wobble
            withAnimation(.spring(response: 0.3, dampingFraction: 0.55)) { phase = .drop }
            Task {
                try? await Task.sleep(for: .milliseconds(150))
                guard phase == .drop else { return }
                // 2. spread: the drop widens into the banner with a bounce
                withAnimation(.spring(response: 0.45, dampingFraction: 0.62)) { phase = .open }
            }
        }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)

        hideTask = Task {
            let seconds = UserDefaults.standard.double(forKey: Prefs.bannerSecondsKey)
            try? await Task.sleep(for: .seconds(seconds > 0 ? seconds : 5))
            guard !Task.isCancelled else { return }
            dismiss()
        }
    }

    /// Reverse: banner pinches back into a drop, then gets sucked up into the notch.
    func dismiss() {
        hideTask?.cancel()
        guard phase != .hidden else { return }
        withAnimation(.spring(response: 0.26, dampingFraction: 0.85)) { phase = .drop }
        Task {
            try? await Task.sleep(for: .milliseconds(170))
            guard phase == .drop else { return }
            withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) { phase = .hidden }
            try? await Task.sleep(for: .milliseconds(350))
            if phase == .hidden { banner = nil }
        }
    }

    /// Icon + color for well-known apps, bell otherwise.
    static func style(_ app: String) -> (icon: String, color: Color) {
        switch app.lowercased() {
        case let a where a.contains("whatsapp"): ("phone.bubble.fill", .green)
        case let a where a.contains("telegram"): ("paperplane.fill", .blue)
        case let a where a.contains("gmail") || a.contains("mail"): ("envelope.fill", .red)
        case let a where a.contains("instagram"): ("camera.fill", .pink)
        case let a where a.contains("line") || a.contains("discord") || a.contains("slack"): ("bubble.left.and.bubble.right.fill", .purple)
        case let a where a.contains("phone") || a.contains("dialer") || a.contains("call"): ("phone.fill", .green)
        default: ("bell.fill", .orange)
        }
    }

    /// First IPv4 address on Wi-Fi/Ethernet, for the setup instructions.
    static var localIP: String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let i = ptr.pointee
            guard let addr = i.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET),
                  String(cString: i.ifa_name).hasPrefix("en") else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                return String(cString: host)
            }
        }
        return nil
    }
}

/// Drops down from the notch like an iPhone notification.
struct PhoneBanner: View {
    let note: PhoneStore.Note
    let notchHeight: CGFloat

    var body: some View {
        let style = PhoneStore.style(note.app)
        VStack(spacing: 0) {
            Color.clear.frame(height: notchHeight)
            HStack(spacing: 10) {
                Group {
                    if let icon = note.icon {
                        Image(nsImage: icon).resizable()
                    } else {
                        Image(systemName: style.icon)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(style.color.gradient, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .symbolEffect(.bounce, value: note.id)
                    }
                }
                .frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(note.title.isEmpty ? note.app : note.title)
                            .font(.system(size: 13, weight: .semibold))
                        if !note.title.isEmpty {
                            Text(note.app)
                                .font(.system(size: 10))
                                .foregroundStyle(.white.opacity(0.4))
                        }
                    }
                    .lineLimit(1)
                    Text(note.text)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.75))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .frame(maxHeight: .infinity)
            .stagger(0)
        }
        .foregroundStyle(.white)
    }
}
