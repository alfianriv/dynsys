import AppKit
import SwiftUI

/// Browser downloads via the same file-progress API Finder uses for its progress bars
/// (Safari, Chrome, Firefox, Arc publish it for files in ~/Downloads).
@MainActor @Observable
final class DownloadStore {
    static let shared = DownloadStore()

    private(set) var fraction: Double = 0
    private(set) var name = ""
    private(set) var count = 0
    @ObservationIgnored private var active: [Progress] = []
    @ObservationIgnored private var subscriber: Any?
    @ObservationIgnored private var tick: Timer?

    var isActive: Bool { count > 0 }

    @ObservationIgnored private var started = false

    func start() {
        guard !started else { return }
        started = true
        guard let dir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else { return }
        subscriber = Progress.addSubscriber(forFileURL: dir) { progress in
            DispatchQueue.main.async { MainActor.assumeIsolated { DownloadStore.shared.add(progress) } }
            return {
                DispatchQueue.main.async { MainActor.assumeIsolated { DownloadStore.shared.remove(progress) } }
            }
        }
    }

    private func add(_ p: Progress) {
        guard !active.contains(where: { $0 === p }) else { return }
        active.append(p)
        update()
        // Progress is KVO-only; sample it at 4 Hz while something is downloading.
        if tick == nil {
            tick = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in
                MainActor.assumeIsolated { DownloadStore.shared.update() }
            }
        }
    }

    private func remove(_ p: Progress) {
        active.removeAll { $0 === p }
        if !p.isCancelled, p.fractionCompleted > 0.98 || p.totalUnitCount <= 0 {
            SystemEvents.shared.show(.init(icon: "arrow.down.circle.fill", text: "Downloaded", color: .blue))
        }
        update()
        if active.isEmpty {
            tick?.invalidate()
            tick = nil
        }
    }

    private func update() {
        let f = active.isEmpty ? 0 : active.map(\.fractionCompleted).reduce(0, +) / Double(active.count)
        let n = active.first.flatMap(\.fileURL).map(Self.displayName) ?? ""
        if active.count != count { withAnimation(.islandOpen) { count = active.count } }
        if n != name { name = n }
        if abs(f - fraction) > 0.002 { withAnimation(.linear(duration: 0.25)) { fraction = f } }
    }

    /// "movie.mp4.crdownload" → "movie.mp4"
    static func displayName(_ url: URL) -> String {
        let partial: Set<String> = ["crdownload", "download", "part", "partial"]
        return partial.contains(url.pathExtension.lowercased())
            ? url.deletingPathExtension().lastPathComponent
            : url.lastPathComponent
    }
}
