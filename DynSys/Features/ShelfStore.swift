import AppKit

/// Files parked on the island. Paths persist across launches.
@MainActor @Observable
final class ShelfStore {
    static let shared = ShelfStore()
    private static let key = "shelf"

    private(set) var files: [URL]

    init() {
        files = (UserDefaults.standard.stringArray(forKey: Self.key) ?? [])
            .map(URL.init(fileURLWithPath:))
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    func add(_ urls: [URL]) {
        files += urls.filter { !files.contains($0) }
        save()
    }

    func remove(_ url: URL) {
        files.removeAll { $0 == url }
        save()
    }

    func clear() {
        files.removeAll()
        save()
    }

    func airDrop(_ urls: [URL]) {
        NSSharingService(named: .sendViaAirDrop)?.perform(withItems: urls)
    }

    func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private func save() {
        UserDefaults.standard.set(files.map(\.path), forKey: Self.key)
    }
}
