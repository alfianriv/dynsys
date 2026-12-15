import AppKit

/// Now Playing for every app (browsers included) via ungive/mediaremote-adapter (BSD-3).
/// It reaches the private MediaRemote framework through /usr/bin/perl, which still has the
/// entitlement Apple locked down in macOS 15.4.
///
/// Backends, in order: adapter bundled in the app (scripts/vendor-mediaremote.sh), then the
/// Homebrew `media-control` CLI for dev machines.
final class MediaRemoteStream: @unchecked Sendable {
    enum Backend {
        case bundled(script: String, framework: String)
        case cli(String)

        static let current: Backend? = {
            let b = Bundle.main
            if let script = b.path(forResource: "mediaremote-adapter", ofType: "pl"),
               let fw = b.privateFrameworksPath.map({ $0 + "/MediaRemoteAdapter.framework" }),
               FileManager.default.fileExists(atPath: fw) {
                return .bundled(script: script, framework: fw)
            }
            return ["/opt/homebrew/bin/media-control", "/usr/local/bin/media-control"]
                .first(where: FileManager.default.isExecutableFile(atPath:))
                .map(Backend.cli)
        }()

        var isBundled: Bool { if case .bundled = self { return true }; return false }

        fileprivate func process(_ args: [String]) -> Process {
            let p = Process()
            switch self {
            case .bundled(let script, let fw):
                p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
                p.arguments = [script, fw] + args
            case .cli(let path):
                p.executableURL = URL(fileURLWithPath: path)
                p.arguments = args
            }
            return p
        }
    }

    struct State: Sendable {
        var bundleID: String
        var playing: Bool
        var title: String
        var artist: String
        var album: String
        var duration: Double
        var elapsed: Double
        var timestamp: Date
        var artwork: Data?
    }

    let backend: Backend
    private let onUpdate: @Sendable (State?) -> Void
    private var process: Process?
    private var buffer = Data() // touched only from the pipe's handler queue

    init(backend: Backend, onUpdate: @escaping @Sendable (State?) -> Void) {
        self.backend = backend
        self.onUpdate = onUpdate
    }

    func start() {
        let p = backend.process(["stream", "--no-diff"])
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            self?.consume(handle.availableData)
        }
        // Restart if it dies (sleep/wake...), but not after a fatal error: the adapter docs say don't retry those.
        p.terminationHandler = { [weak self] proc in
            guard proc.terminationReason == .uncaughtSignal || proc.terminationStatus == 0 else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self?.start() }
        }
        try? p.run()
        process = p
    }

    // MRMediaRemoteCommand ids
    private enum Command: Int { case togglePlayPause = 2, next = 4, previous = 5 }

    var canSeek: Bool { backend.isBundled }

    func togglePlayPause() {
        backend.isBundled ? send(.togglePlayPause) : run(["toggle-play-pause"])
    }

    // ponytail: the Homebrew CLI has no documented next/prev, so it falls back to media keys.
    func next() { backend.isBundled ? send(.next) : MediaKeys.post(MediaKeys.next) }
    func previous() { backend.isBundled ? send(.previous) : MediaKeys.post(MediaKeys.previous) }

    func seek(to seconds: Double) {
        guard canSeek else { return }
        run(["seek", String(Int(seconds * 1_000_000))])
    }

    private func send(_ c: Command) { run(["send", String(c.rawValue)]) }

    private func run(_ args: [String]) { try? backend.process(args).run() }

    private func consume(_ data: Data) {
        guard !data.isEmpty else { return }
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<newline]
            buffer.removeSubrange(buffer.startIndex...newline)
            guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  let payload = obj["payload"] as? [String: Any] else { continue }
            onUpdate(Self.state(payload))
        }
    }

    /// Accepts both plain (seconds / ISO date) and `--micros` field variants.
    static func state(_ p: [String: Any]) -> State? {
        guard let bundle = p["bundleIdentifier"] as? String,
              let title = p["title"] as? String, !title.isEmpty else { return nil }

        func seconds(_ key: String) -> Double {
            if let micros = (p[key + "Micros"] as? NSNumber)?.doubleValue { return micros / 1_000_000 }
            return (p[key] as? NSNumber)?.doubleValue ?? 0
        }

        var timestamp = Date()
        if let micros = (p["timestampEpochMicros"] as? NSNumber)?.doubleValue {
            timestamp = Date(timeIntervalSince1970: micros / 1_000_000)
        } else if let n = (p["timestamp"] as? NSNumber)?.doubleValue {
            timestamp = Date(timeIntervalSince1970: n)
        } else if let s = p["timestamp"] as? String {
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            timestamp = f.date(from: s) ?? ISO8601DateFormatter().date(from: s) ?? Date()
        }

        return State(bundleID: bundle,
                     playing: p["playing"] as? Bool ?? false,
                     title: title,
                     artist: p["artist"] as? String ?? "",
                     album: p["album"] as? String ?? "",
                     duration: seconds("duration"),
                     elapsed: seconds("elapsedTime"),
                     timestamp: timestamp,
                     artwork: (p["artworkData"] as? String).flatMap { Data(base64Encoded: $0) })
    }
}

/// Posts hardware media keys; macOS routes them to the current Now Playing app.
enum MediaKeys {
    static let play: Int32 = 16, next: Int32 = 17, previous: Int32 = 18 // NX_KEYTYPE_*

    static func post(_ key: Int32) {
        for down in [true, false] {
            let flags = NSEvent.ModifierFlags(rawValue: down ? 0xA00 : 0xB00)
            let data1 = Int((key << 16) | ((down ? 0xA : 0xB) << 8))
            NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: flags, timestamp: 0,
                               windowNumber: 0, context: nil, subtype: 8, data1: data1, data2: -1)?
                .cgEvent?.post(tap: .cghidEventTap)
        }
    }
}
