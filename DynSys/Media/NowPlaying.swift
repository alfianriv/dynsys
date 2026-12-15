import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI

// ponytail: Spotify + Music via AppleScript, works on every macOS. Browser/other players
// need MediaRemote (blocked for third parties since 15.4, needs the perl adapter) — add if wanted.
enum Player: String, CaseIterable, Sendable {
    case spotify = "Spotify", music = "Music"

    var bundleID: String { self == .spotify ? "com.spotify.client" : "com.apple.Music" }
    var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty }

    var statusScript: String {
        switch self {
        case .spotify: """
            tell application "Spotify"
                set s to player state as string
                if s is "stopped" then return {s}
                set t to current track
                return {s, name of t, artist of t, album of t, (duration of t) / 1000, player position, artwork url of t}
            end tell
            """
        case .music: """
            tell application "Music"
                set s to player state as string
                if s is "stopped" then return {s}
                set t to current track
                return {s, name of t, artist of t, album of t, duration of t, player position}
            end tell
            """
        }
    }

    func command(_ cmd: String) -> String { "tell application \"\(rawValue)\" to \(cmd)" }

    init?(bundleID: String?) {
        guard let p = Self.allCases.first(where: { $0.bundleID == bundleID }) else { return nil }
        self = p
    }
}

struct Track: Equatable, Sendable {
    var title: String
    var artist: String
    var album: String
    var duration: Double
    var artworkURL: URL?
    var bundleID: String?

    /// Same song = same title/artist/app; duration and artwork can jitter in browsers.
    static func == (a: Track, b: Track) -> Bool {
        a.title == b.title && a.artist == b.artist && a.bundleID == b.bundleID
    }
}

struct Snapshot: Sendable {
    let player: Player
    let playing: Bool
    let track: Track?
    let position: Double

    init?(player: Player, _ d: NSAppleEventDescriptor) {
        guard let state = d.atIndex(1)?.stringValue else { return nil }
        self.player = player
        playing = state == "playing"
        guard d.numberOfItems >= 6, let title = d.atIndex(2)?.stringValue else {
            track = nil
            position = 0
            return
        }
        track = Track(title: title,
                      artist: d.atIndex(3)?.stringValue ?? "",
                      album: d.atIndex(4)?.stringValue ?? "",
                      duration: d.atIndex(5)?.doubleValue ?? 0,
                      artworkURL: d.atIndex(7)?.stringValue.flatMap(URL.init(string:)),
                      bundleID: player.bundleID)
        position = d.atIndex(6)?.doubleValue ?? 0
    }
}

/// Runs AppleScript off the main thread; a hung player can't freeze the UI.
final class AppleScriptRunner: @unchecked Sendable {
    private let queue = DispatchQueue(label: "dynsys.applescript")
    private var cache: [String: NSAppleScript] = [:] // touched only on `queue`

    func run<T: Sendable>(_ source: String, _ parse: @escaping @Sendable (NSAppleEventDescriptor) -> T?) async -> T? {
        await withCheckedContinuation { cont in
            queue.async {
                let script = self.cache[source] ?? NSAppleScript(source: source)
                self.cache[source] = script
                var error: NSDictionary?
                let result = script?.executeAndReturnError(&error)
                cont.resume(returning: error == nil ? result.flatMap(parse) : nil)
            }
        }
    }
}

@MainActor @Observable
final class NowPlaying {
    static let shared = NowPlaying()

    private(set) var track: Track?
    private(set) var isPlaying = false
    private(set) var artwork: NSImage?
    private(set) var tint: Color = .white
    private(set) var lyrics: [Lyrics.Line] = []
    /// Spotify/Music: controllable over AppleScript (seek works). nil for browsers etc.
    private(set) var player: Player?

    var canSeek: Bool { player != nil || remote?.canSeek == true }

    // Position is extrapolated from the last known value, so no per-frame polling.
    @ObservationIgnored private var anchor = (position: 0.0, date: Date())
    @ObservationIgnored private let runner = AppleScriptRunner()
    @ObservationIgnored private var remote: MediaRemoteStream?

    @ObservationIgnored private var started = false

    func start() {
        guard !started else { return }
        started = true
        // Preferred: MediaRemote stream, sees every app including browsers.
        if let backend = MediaRemoteStream.Backend.current {
            let stream = MediaRemoteStream(backend: backend) { state in
                DispatchQueue.main.async { MainActor.assumeIsolated { NowPlaying.shared.applyRemote(state) } }
            }
            stream.start()
            remote = stream
            return
        }

        // Fallback: Spotify + Music over AppleScript.
        let dnc = DistributedNotificationCenter.default()
        for name in ["com.spotify.client.PlaybackStateChanged", "com.apple.Music.playerInfo"] {
            dnc.addObserver(forName: .init(name), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
        // ponytail: 2s poll catches seeks and quits the notifications miss.
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        refresh()
    }

    func position(at date: Date) -> Double {
        let p = anchor.position + (isPlaying ? date.timeIntervalSince(anchor.date) : 0)
        guard let d = track?.duration, d > 0 else { return max(p, 0) }
        return min(max(p, 0), d)
    }

    func lyricIndex(at position: Double) -> Int? {
        lyrics.lastIndex { $0.time <= position }
    }

    // MARK: Controls

    func playPause() {
        anchor = (position(at: .now), .now)
        withAnimation(.islandOpen) { isPlaying.toggle() } // optimistic, the next update corrects it
        if let remote { remote.togglePlayPause() } else { send("playpause") }
    }

    func next() { if let remote { remote.next() } else { send("next track") } }
    func previous() { if let remote { remote.previous() } else { send("previous track") } }

    func seek(to seconds: Double) {
        guard canSeek else { return }
        anchor = (seconds, .now)
        if let remote, remote.canSeek {
            remote.seek(to: seconds)
        } else {
            send("set player position to " + String(format: "%.2f", seconds))
        }
    }

    // MARK: Sources

    private func applyRemote(_ s: MediaRemoteStream.State?) {
        guard let s else { return update(nil, playing: false, position: 0) }
        let track = Track(title: s.title, artist: s.artist, album: s.album, duration: s.duration, bundleID: s.bundleID)
        let isNew = track != self.track
        update(track, playing: s.playing,
               position: s.elapsed + (s.playing ? Date().timeIntervalSince(s.timestamp) : 0))
        self.track?.duration = s.duration // may arrive late for browser media
        if let data = s.artwork, isNew || artwork == nil, let image = NSImage(data: data) {
            setArtwork(image)
        }
    }

    private func refresh() {
        guard remote == nil else { return }
        Task {
            var snaps: [Snapshot] = []
            for p in Player.allCases where p.isRunning {
                if let s = await runner.run(p.statusScript, { Snapshot(player: p, $0) }) { snaps.append(s) }
            }
            let s = snaps.first(where: \.playing)
                ?? snaps.first { $0.player == player && $0.track != nil }
                ?? snaps.first { $0.track != nil }
            update(s?.track, playing: s?.playing ?? false, position: s?.position ?? 0)
        }
    }

    private func update(_ new: Track?, playing: Bool, position: Double) {
        if new != track { trackChanged(new) }
        player = Player(bundleID: new?.bundleID)
        anchor = (position, .now)
        if playing != isPlaying { withAnimation(.islandOpen) { isPlaying = playing } }
    }

    private func send(_ cmd: String) {
        guard let player else { return }
        Task {
            _ = await runner.run(player.command(cmd)) { _ in true }
            try? await Task.sleep(for: .milliseconds(300))
            refresh()
        }
    }

    private func trackChanged(_ new: Track?) {
        withAnimation(.islandOpen) { track = new }
        artwork = nil
        lyrics = []
        guard let new else { return }

        if remote == nil, let player = Player(bundleID: new.bundleID) {
            Task {
                guard let image = await loadArtwork(new, player), track == new else { return }
                setArtwork(image)
            }
        }
        Task {
            let lines = await Lyrics.fetch(new)
            guard track == new else { return }
            lyrics = lines
        }
    }

    private func setArtwork(_ image: NSImage) {
        withAnimation(.smooth(duration: 0.6)) {
            artwork = image
            tint = image.vibrantAverage ?? .white
        }
    }

    private func loadArtwork(_ t: Track, _ p: Player) async -> NSImage? {
        if let url = t.artworkURL {
            return try? await NSImage(data: URLSession.shared.data(from: url).0)
        }
        guard p == .music else { return nil }
        let data = await runner.run("tell application \"Music\" to get data of artwork 1 of current track") { $0.data }
        return data.flatMap(NSImage.init(data:))
    }
}

extension NSImage {
    /// Average color, pushed brighter so it reads as a glow on black.
    var vibrantAverage: Color? {
        guard let cg = cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let input = CIImage(cgImage: cg)
        let filter = CIFilter.areaAverage()
        filter.inputImage = input
        filter.extent = input.extent
        guard let output = filter.outputImage else { return nil }

        var px = [UInt8](repeating: 0, count: 4)
        CIContext(options: [.workingColorSpace: NSNull()])
            .render(output, toBitmap: &px, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                    format: .RGBA8, colorSpace: nil)

        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0
        NSColor(srgbRed: CGFloat(px[0]) / 255, green: CGFloat(px[1]) / 255, blue: CGFloat(px[2]) / 255, alpha: 1)
            .getHue(&h, saturation: &s, brightness: &b, alpha: nil)
        return Color(hue: h, saturation: min(1, s * 1.3), brightness: max(b, 0.7))
    }
}
