import SwiftUI

struct MusicPanel: View {
    private var np: NowPlaying { .shared }

    var body: some View {
        if let track = np.track {
            HStack(spacing: 16) {
                ArtworkView(image: np.artwork, size: 104, corner: 18)
                    .id(track.title) // new song: artwork flips in fresh
                    .transition(.blurReplace.combined(with: .scale(0.8)))
                    .overlay(alignment: .bottomTrailing) { SourceBadge(bundleID: track.bundleID) }
                    .shadow(color: np.tint.opacity(np.isPlaying ? 0.6 : 0.2), radius: np.isPlaying ? 22 : 10, y: 4)
                    .scaleEffect(np.isPlaying ? 1 : 0.88)
                    .animation(.islandOpen, value: np.isPlaying)
                    .animation(.islandOpen, value: track.title)
                    .stagger(0)

                VStack(alignment: .leading, spacing: 0) {
                    Group {
                        Text(track.title)
                            .font(.system(size: 15, weight: .semibold))
                        Text(track.artist)
                            .font(.system(size: 13))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    .lineLimit(1)
                    .contentTransition(.interpolate)
                    .animation(.islandContent, value: track.title)
                    .stagger(1)

                    TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
                        let position = np.position(at: ctx.date)
                        VStack(alignment: .leading, spacing: 8) {
                            LyricLine(index: np.lyricIndex(at: position + 0.3), tint: np.tint)
                            Scrubber(position: position, duration: track.duration, tint: np.tint, seekable: np.canSeek)
                        }
                    }
                    .padding(.top, 6)
                    .stagger(2)

                    Controls()
                        .padding(.top, 4)
                        .stagger(3)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            VStack(spacing: 6) {
                Image(systemName: "music.note")
                    .font(.system(size: 26, weight: .semibold))
                Text("Nothing playing")
                    .font(.system(size: 13, weight: .medium))
                Text("Play something in Spotify or Music")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.5))
            }
            .foregroundStyle(.white.opacity(0.7))
        }
    }
}

private struct LyricLine: View {
    let index: Int?
    let tint: Color

    var body: some View {
        let lyrics = NowPlaying.shared.lyrics
        ZStack(alignment: .leading) {
            if let index, lyrics.indices.contains(index) {
                Text(lyrics[index].text)
                    .id(index)
                    .transition(.push(from: .bottom).combined(with: .opacity))
            } else {
                Text(lyrics.isEmpty ? " " : "♪").id(-1)
            }
        }
        .font(.system(size: 13, weight: .semibold, design: .rounded))
        .foregroundStyle(tint)
        .lineLimit(1)
        .frame(height: 18, alignment: .leading)
        .clipped()
        .animation(.snappy, value: index)
    }
}

private struct Scrubber: View {
    let position: Double
    let duration: Double
    let tint: Color
    let seekable: Bool
    @State private var hover = false

    var body: some View {
        HStack(spacing: 8) {
            Text(format(position))
            GeometryReader { g in
                LevelBar(level: Float(duration > 0 ? position / duration : 0), color: tint)
                    .frame(height: hover && seekable ? 8 : 5) // fattens under the cursor, like iOS
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onHover { h in withAnimation(.islandHover) { hover = h } }
                    .gesture(DragGesture(minimumDistance: 0).onEnded { v in
                        let fraction = min(max(v.location.x / g.size.width, 0), 1)
                        NowPlaying.shared.seek(to: duration * fraction)
                    }, including: seekable ? .all : .none)
            }
            .frame(height: 10)
            Text("-" + format(max(duration - position, 0)))
        }
        .font(.system(size: 10, weight: .medium).monospacedDigit())
        .foregroundStyle(.white.opacity(0.5))
    }

    private func format(_ t: Double) -> String {
        let s = Int(t)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

private struct Controls: View {
    var body: some View {
        let np = NowPlaying.shared
        HStack(spacing: 22) {
            button("backward.fill", size: 15, action: np.previous)
            button(np.isPlaying ? "pause.fill" : "play.fill", size: 22, action: np.playPause)
            button("forward.fill", size: 15, action: np.next)
        }
        .frame(maxWidth: .infinity)
    }

    private func button(_ symbol: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 34, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }
}

/// Apple-style press: quick shrink and dim.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.82 : 1)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.5), value: configuration.isPressed)
    }
}

/// Tiny icon of the app that's playing (Spotify, Chrome, Safari...).
private struct SourceBadge: View {
    let bundleID: String?

    var body: some View {
        if let bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .frame(width: 26, height: 26)
                .shadow(color: .black.opacity(0.5), radius: 3, y: 1)
                .offset(x: 6, y: 6)
        }
    }
}
