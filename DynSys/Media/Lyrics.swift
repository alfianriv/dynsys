import Foundation

/// Synced lyrics from LRCLIB (free, no key).
enum Lyrics {
    struct Line: Equatable, Sendable {
        let time: Double
        let text: String
    }

    private struct Hit: Decodable {
        let duration: Double?
        let syncedLyrics: String?
    }

    static func fetch(_ track: Track) async -> [Line] {
        // Exact title/artist first; browsers give "Artist - Song (Official Video)" with the channel as
        // artist, so retry with a cleaned free-text query.
        let exact = await search([.init(name: "track_name", value: track.title),
                                  .init(name: "artist_name", value: track.artist)], track)
        if !exact.isEmpty { return exact }
        return await search([.init(name: "q", value: clean(track.title))], track)
    }

    private static func search(_ query: [URLQueryItem], _ track: Track) async -> [Line] {
        var c = URLComponents(string: "https://lrclib.net/api/search")!
        c.queryItems = query
        var req = URLRequest(url: c.url!)
        req.setValue("DynSys/0.5", forHTTPHeaderField: "User-Agent")

        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let hits = try? JSONDecoder().decode([Hit].self, from: data) else { return [] }

        // Closest duration among synced hits (duration unknown → first synced hit).
        let best = hits.filter { $0.syncedLyrics != nil }
            .min { abs(($0.duration ?? 0) - track.duration) < abs(($1.duration ?? 0) - track.duration) }
        return best?.syncedLyrics.map(parse) ?? []
    }

    /// Strips "(Official Video)", "[Lyrics]", "- Remastered 2011", "| Topic" style noise.
    static func clean(_ title: String) -> String {
        var t = title.replacingOccurrences(of: #"\s*[\(\[][^\)\]]*[\)\]]"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: #"(?i)\s*[-|]\s*(remaster(ed)?|official|lyrics?|audio|video|topic).*$"#,
                                   with: "", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespaces)
    }

    /// Parses `[mm:ss.xx] text` lines; anything else is skipped.
    static func parse(_ lrc: String) -> [Line] {
        lrc.split(separator: "\n").compactMap { raw in
            guard raw.hasPrefix("["), let close = raw.firstIndex(of: "]") else { return nil }
            let parts = raw[raw.index(after: raw.startIndex)..<close].split(separator: ":")
            guard parts.count == 2, let m = Double(parts[0]), let s = Double(parts[1]) else { return nil }
            let text = raw[raw.index(after: close)...].trimmingCharacters(in: .whitespaces)
            return Line(time: m * 60 + s, text: text.isEmpty ? "♪" : text)
        }
    }

    #if DEBUG
    static func selfCheck() {
        let lines = parse("[ti:Song]\n[00:01.50] Hello\n[01:02.00]\n[bad] x")
        assert(lines == [Line(time: 1.5, text: "Hello"), Line(time: 62, text: "♪")], "LRC parser broke")
        assert(clean("Hindia - Evaluasi (Official Music Video)") == "Hindia - Evaluasi", "title cleanup broke")
        assert(clean("Yellow - Remastered 2011") == "Yellow", "title cleanup broke")
    }
    #endif
}
