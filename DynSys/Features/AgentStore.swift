import AppKit
import SwiftUI

/// Coding-agent sessions (Claude Code, Codex) fed by their hooks over localhost HTTP.
@MainActor @Observable
final class AgentStore {
    static let shared = AgentStore()
    static let port: UInt16 = 47823

    enum Agent: String {
        case claude = "Claude Code", codex = "Codex"
    }

    enum Status: Equatable {
        case working(String?)   // current tool, if known
        case needsInput(String)
        case done(String?)

        var isWorking: Bool { if case .working = self { return true }; return false }
        var needsInput: Bool { if case .needsInput = self { return true }; return false }
    }

    struct Session: Identifiable {
        let id: String
        let agent: Agent
        var project: String
        var status: Status
        var updated = Date()
    }

    private(set) var sessions: [Session] = []
    /// True for a few seconds after a session finishes, so the island can flash it.
    private(set) var justFinished = false
    @ObservationIgnored private var server: HTTPServer?
    @ObservationIgnored private var flashTask: Task<Void, Never>?

    var needsAttention: Bool {
        justFinished || sessions.contains(where: \.status.needsInput)
    }
    var workingCount: Int {
        sessions.filter(\.status.isWorking).count
    }

    func start() {
        server = HTTPServer(port: Self.port, localOnly: true) { [weak self] req in
            guard req.method == "POST", let json = req.json else { return 400 }
            self?.handle(path: req.path, json: json)
            return 204
        }

        // Drop finished/stale sessions.
        Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.sessions.removeAll {
                    let age = Date().timeIntervalSince($0.updated)
                    return $0.status.isWorking || $0.status.needsInput ? age > 1800 : age > 300
                }
            }
        }
    }

    // MARK: Events

    private func handle(path: String, json: [String: Any]) {
        switch path {
        case "/claude": handleClaude(json)
        case "/codex": handleCodex(json)
        default: break
        }
    }

    private func handleClaude(_ j: [String: Any]) {
        guard let id = j["session_id"] as? String, let event = j["hook_event_name"] as? String else { return }
        let project = (j["cwd"] as? String).map { URL(fileURLWithPath: $0).lastPathComponent } ?? "Claude"
        switch event {
        case "SessionEnd":
            withAnimation(.islandClose) { sessions.removeAll { $0.id == id } }
        case "UserPromptSubmit":
            upsert(id, .claude, project, .working(nil))
        case "PreToolUse":
            upsert(id, .claude, project, .working(Self.describe(j["tool_name"] as? String, j["tool_input"] as? [String: Any])))
        case "Notification":
            upsert(id, .claude, project, .needsInput(j["message"] as? String ?? "Needs your input"))
            chime("Glass")
        case "Stop":
            upsert(id, .claude, project, .done(nil))
            finished()
        default:
            break
        }
    }

    /// Codex `notify` sends one JSON per finished turn.
    private func handleCodex(_ j: [String: Any]) {
        guard j["type"] as? String == "agent-turn-complete" else { return }
        let cwd = j["cwd"] as? String
        let id = j["thread-id"] as? String ?? cwd ?? "codex"
        let project = cwd.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "Codex"
        upsert(id, .codex, project, .done(j["last-assistant-message"] as? String))
        finished()
    }

    private func upsert(_ id: String, _ agent: Agent, _ project: String, _ status: Status) {
        withAnimation(.islandOpen) {
            if let i = sessions.firstIndex(where: { $0.id == id }) {
                sessions[i].status = status
                sessions[i].project = project
                sessions[i].updated = .now
            } else {
                sessions.insert(Session(id: id, agent: agent, project: project, status: status), at: 0)
            }
        }
    }

    private func finished() {
        chime("Tink")
        withAnimation(.islandOpen) { justFinished = true }
        flashTask?.cancel()
        flashTask = Task {
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled else { return }
            withAnimation(.islandClose) { justFinished = false }
        }
    }

    private func chime(_ name: String) {
        if UserDefaults.standard.bool(forKey: Prefs.agentSoundsKey) { NSSound(named: name)?.play() }
    }

    private static func describe(_ tool: String?, _ input: [String: Any]?) -> String? {
        guard let tool else { return nil }
        if let path = input?["file_path"] as? String { return "\(tool) \(URL(fileURLWithPath: path).lastPathComponent)" }
        if let cmd = input?["command"] as? String { return "$ " + cmd.prefix(40) }
        return tool
    }

    // MARK: Setup helpers

    static let claudeHookCommand =
        "curl -s -m 1 -H 'Expect:' -X POST --data-binary @- http://127.0.0.1:\(port)/claude >/dev/null 2>&1 || true"

    static let codexSnippet = """
        notify = ["curl", "-s", "-m", "1", "-X", "POST", "http://127.0.0.1:\(port)/codex", "-d"]
        """

    /// Merges our hook into ~/.claude/settings.json, keeping everything else. Backs up first.
    static func installClaudeHooks() throws {
        let fm = FileManager.default
        let url = fm.homeDirectoryForCurrentUser.appending(path: ".claude/settings.json")
        var root: [String: Any] = [:]
        if fm.fileExists(atPath: url.path) {
            let data = try Data(contentsOf: url)
            guard let parsed = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw CocoaError(.fileReadCorruptFile)
            }
            root = parsed
            let backup = url.appendingPathExtension("dynsys-backup")
            try? fm.removeItem(at: backup)
            try fm.copyItem(at: url, to: backup)
        }

        var hooks = root["hooks"] as? [String: Any] ?? [:]
        for event in ["UserPromptSubmit", "PreToolUse", "Notification", "Stop", "SessionEnd"] {
            var groups = hooks[event] as? [[String: Any]] ?? []
            let installed = groups.contains { group in
                (group["hooks"] as? [[String: Any]] ?? []).contains { ($0["command"] as? String)?.contains("\(port)/claude") == true }
            }
            guard !installed else { continue }
            var group: [String: Any] = ["hooks": [["type": "command", "command": claudeHookCommand]]]
            if event == "PreToolUse" { group["matcher"] = "*" }
            groups.append(group)
            hooks[event] = groups
        }
        root["hooks"] = hooks

        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .withoutEscapingSlashes])
            .write(to: url, options: .atomic)
    }
}
