import AppKit
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @AppStorage(Prefs.styleKey) private var style: IslandStyle = .glass
    @AppStorage(Prefs.accentKey) private var accent: Accent = .blue
    @AppStorage(Prefs.expandOnHoverKey) private var expandOnHover = true
    @AppStorage(Prefs.hapticsKey) private var haptics = true
    @AppStorage(Prefs.displayKey) private var display = "auto"
    @AppStorage(Prefs.replaceHUDKey) private var replaceHUD = true
    @AppStorage(Prefs.agentSoundsKey) private var agentSounds = true
    @AppStorage(Prefs.screenshotKey) private var shotKey: Screenshot.Shortcut = .cmdShift2
    @AppStorage(Prefs.screenshotCopyKey) private var shotCopy = true
    @AppStorage(Prefs.hideInFullscreenKey) private var hideInFullscreen = true
    @AppStorage(Prefs.glassTintKey) private var glassTint = 0.2
    @AppStorage(Prefs.glassGlowKey) private var glassGlow = true
    @AppStorage(Prefs.macNotificationsKey) private var macNotifications = true
    @AppStorage(Prefs.dismissSystemBannerKey) private var dismissSystemBanner = false
    @AppStorage(Prefs.bannerSecondsKey) private var bannerSeconds = 5.0
    @State private var debugCopied = false
    @AppStorage(Prefs.worldClocksKey) private var worldClocks = ""
    @AppStorage(Prefs.phoneEnabledKey) private var phoneEnabled = false
    @State private var phoneToken = PhoneStore.token
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var hookResult: String?

    var body: some View {
        Form {
            Section("Appearance") {
                Picker("Style", selection: $style) {
                    ForEach(IslandStyle.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)

                if style == .glass {
                    LabeledContent("Glass") {
                        HStack {
                            Text("Clear").font(.caption)
                            Slider(value: $glassTint, in: 0...1)
                            Text("Smoked").font(.caption)
                        }
                    }
                    Toggle("Accent glow behind glass", isOn: $glassGlow)
                }

                LabeledContent("Accent") {
                    HStack(spacing: 8) {
                        ForEach(Accent.allCases) { a in
                            Circle()
                                .fill(a.color.gradient)
                                .frame(width: 18, height: 18)
                                .overlay(Circle().stroke(.white, lineWidth: accent == a ? 2 : 0).padding(-3))
                                .onTapGesture { accent = a }
                                .help(a.rawValue.capitalized)
                        }
                    }
                }
            }

            Section("Behavior") {
                Toggle("Expand on hover", isOn: $expandOnHover)
                Toggle("Haptic feedback", isOn: $haptics)
                Toggle("Hide when an app is fullscreen", isOn: $hideInFullscreen)
                Toggle(isOn: $replaceHUD) {
                    Text("Replace volume & brightness HUD")
                    Text("Needs Accessibility permission")
                }
                .onChange(of: replaceHUD) { _, on in
                    on ? HUDController.shared.start(prompt: true) : HUDController.shared.stop()
                }
            }

            Section("Display") {
                Picker("Show island on", selection: $display) {
                    Text("Built-in display (auto)").tag("auto")
                    Text("Primary display").tag("primary")
                    Text("All displays").tag("all")
                }
            }

            Section("World clock") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), alignment: .leading)], alignment: .leading) {
                    ForEach(WorldClock.presets, id: \.zone) { city in
                        Toggle(city.name, isOn: Binding(
                            get: { worldClocks.split(separator: ",").contains { $0 == city.zone } },
                            set: { on in
                                var zones = worldClocks.split(separator: ",").map(String.init).filter { $0 != city.zone }
                                if on { zones.append(city.zone) }
                                worldClocks = zones.joined(separator: ",")
                            }))
                        .toggleStyle(.checkbox)
                    }
                }
                Text("Home shows the first three.").font(.caption).foregroundStyle(.secondary)
            }

            Section("Notifications") {
                Toggle(isOn: $macNotifications) {
                    Text("Show macOS notifications on the island")
                    Text("Reads banners via Accessibility")
                }
                .onChange(of: macNotifications) { _, on in on ? MacNotifications.shared.start() : MacNotifications.shared.stop() }
                Toggle("Close the macOS banner when the island shows it", isOn: $dismissSystemBanner)
                    .disabled(!macNotifications)
                LabeledContent("Hide after") {
                    HStack {
                        Slider(value: $bannerSeconds, in: 2...15, step: 1)
                        Text("\(Int(bannerSeconds))s").monospacedDigit().frame(width: 30)
                    }
                }
                Button("Preview") {
                    PhoneStore.shared.show(.init(app: "Messages", title: "DynSys", text: "Notifications land here, then slide away."))
                }
                TimelineView(.periodic(from: .now, by: 1)) { _ in // re-checks while Settings is open
                    if !AXIsProcessTrusted() {
                        Label("Accessibility is off for DynSys: System Settings › Privacy & Security › Accessibility",
                              systemImage: "exclamationmark.triangle.fill")
                            .font(.caption).foregroundStyle(.orange)
                    }
                }
                Button(debugCopied ? "Copied, paste it to the developer" : "Copy debug info (trigger a notification within 5s)") {
                    Task {
                        try? await Task.sleep(for: .seconds(5))
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(MacNotifications.debugDump(), forType: .string)
                        debugCopied = true
                    }
                }
            }

            Section("Android notifications") {
                Toggle("Receive phone notifications", isOn: $phoneEnabled)
                    .onChange(of: phoneEnabled) { _, on in on ? PhoneStore.shared.start() : PhoneStore.shared.stop() }
                if phoneEnabled {
                    LabeledContent("URL") {
                        Text("http://\(PhoneStore.localIP ?? "<mac-ip>"):\(String(PhoneStore.port))/notify")
                            .textSelection(.enabled)
                    }
                    LabeledContent("Header") {
                        HStack {
                            Text("Authorization: Bearer \(phoneToken)").textSelection(.enabled).lineLimit(1)
                            Button("New") { phoneToken = PhoneStore.regenerateToken() }
                        }
                    }
                    Text(#"In MacroDroid/Tasker: on "Notification received", HTTP POST that URL with the header and body {"app": "...", "title": "...", "text": "..."} using the notification's app name, title and text. Phone and Mac must be on the same Wi-Fi."#)
                        .font(.caption).foregroundStyle(.secondary)
                    Button("Send test banner") {
                        PhoneStore.shared.show(.init(app: "WhatsApp", title: "DynSys", text: "Notifications from your phone land here."))
                    }
                }
            }

            Section("Screenshot") {
                Picker("Shortcut", selection: $shotKey) {
                    ForEach(Screenshot.Shortcut.allCases) { Text($0.title).tag($0) }
                }
                .onChange(of: shotKey) { Screenshot.shared.registerHotkey() }
                Toggle("Copy to clipboard", isOn: $shotCopy)
                Text("Press the shortcut, drag a rectangle. Space = window, Esc = cancel. Saved where macOS saves screenshots and added to the Shelf.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Music") {
                if let backend = MediaRemoteStream.Backend.current {
                    Label(backend.isBundled ? "All apps, browsers included" : "All apps, browsers included (Homebrew media-control)",
                          systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    Label("Spotify & Apple Music only", systemImage: "exclamationmark.circle")
                    Text("For browsers (YouTube, SoundCloud…): `brew install ungive/media-control/media-control`, then relaunch DynSys.")
                        .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }

            Section("Coding agents") {
                LabeledContent("Claude Code") {
                    Button("Install hooks") {
                        do {
                            try AgentStore.installClaudeHooks()
                            hookResult = "Installed in ~/.claude/settings.json (backup saved)"
                        } catch {
                            hookResult = "Failed: \(error.localizedDescription)"
                        }
                    }
                }
                if let hookResult {
                    Text(hookResult).font(.caption).foregroundStyle(.secondary)
                }
                LabeledContent("Codex") {
                    Button("Copy config line") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(AgentStore.codexSnippet, forType: .string)
                    }
                }
                Text("Paste into ~/.codex/config.toml (top level).")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Sounds when an agent finishes or needs input", isOn: $agentSounds)
            }

            Section {
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in
                        do {
                            try on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                        } catch {
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 680) // Form scrolls inside
    }
}
