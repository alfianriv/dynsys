import SwiftUI
import UniformTypeIdentifiers

// MARK: - Timer

struct TimerPanel: View {
    @AppStorage(Prefs.accentKey) private var accent: Accent = .blue
    private var store: TimerStore { .shared }

    var body: some View {
        HStack(spacing: 24) {
            TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
                ZStack {
                    Circle().stroke(.white.opacity(0.1), lineWidth: 8)
                    Circle()
                        .trim(from: 0, to: store.progress(at: ctx.date))
                        .stroke(accent.color.gradient, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 0.5), value: ctx.date)
                    Text(store.finished ? "Done" : TimerStore.format(store.value(at: ctx.date)))
                        .font(.system(size: 24, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText(countsDown: store.mode == .timer))
                        .animation(.snappy, value: ctx.date)
                }
            }
            .frame(width: 118, height: 118)

            VStack(alignment: .leading, spacing: 14) {
                Picker("", selection: Binding(get: { store.mode }, set: { store.setMode($0) })) {
                    ForEach(TimerStore.Mode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 210)

                if store.mode == .timer {
                    HStack(spacing: 6) {
                        ForEach([1, 5, 10, 25, 50], id: \.self) { m in
                            Button("\(m)m") { store.start(minutes: m) }
                                .buttonStyle(ChipStyle())
                        }
                    }
                    .transition(.blurReplace)
                }

                HStack(spacing: 10) {
                    Button(action: store.toggle) {
                        Image(systemName: store.isRunning ? "pause.fill" : "play.fill")
                            .contentTransition(.symbolEffect(.replace))
                            .frame(width: 44, height: 32)
                            .background(accent.color.gradient, in: Capsule())
                    }
                    Button(action: store.reset) {
                        Image(systemName: "arrow.counterclockwise")
                            .frame(width: 44, height: 32)
                            .background(.white.opacity(0.12), in: Capsule())
                    }
                }
                .font(.system(size: 14, weight: .bold))
                .buttonStyle(PressStyle())
            }
            .animation(.spring(duration: 0.35, bounce: 0.2), value: store.mode)
        }
    }
}

// MARK: - Clipboard

struct ClipboardPanel: View {
    @State private var query = ""
    @State private var copied: UUID?
    private var store: ClipboardStore { .shared }

    var body: some View {
        let items = query.isEmpty ? store.items : store.items.filter { $0.matches(query) }
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.5))
                TextField("Search clipboard", text: $query)
                    .textFieldStyle(.plain)
                if !store.items.isEmpty {
                    Button("Clear", action: store.clearUnpinned)
                        .buttonStyle(.plain)
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
            .font(.system(size: 12))
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(.white.opacity(0.08), in: Capsule())

            if items.isEmpty {
                Placeholder(icon: "doc.on.clipboard", title: query.isEmpty ? "Copy something" : "No matches")
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(items) { item in
                            ClipRow(item: item, copied: copied == item.id)
                                .onTapGesture { copy(item) }
                        }
                    }
                }
                .scrollIndicators(.never)
            }
        }
    }

    private func copy(_ item: ClipboardStore.Item) {
        store.copy(item)
        withAnimation(.snappy) { copied = item.id }
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            withAnimation(.snappy) { if copied == item.id { copied = nil } }
        }
    }
}

private struct ClipRow: View {
    let item: ClipboardStore.Item
    let copied: Bool
    @State private var hover = false

    var body: some View {
        HStack(spacing: 8) {
            switch item.content {
            case .text(let s):
                Text(s.trimmingCharacters(in: .whitespacesAndNewlines))
                    .font(.system(size: 12))
                    .lineLimit(1)
            case .image(let img):
                Image(nsImage: img).resizable().scaledToFit()
                    .frame(height: 34)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            Spacer(minLength: 0)
            if copied {
                Label("Copied", systemImage: "checkmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.green)
                    .transition(.blurReplace)
            } else if hover || item.pinned {
                Button { ClipboardStore.shared.togglePin(item.id) } label: {
                    Image(systemName: item.pinned ? "pin.fill" : "pin")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(item.pinned ? 0.9 : 0.5))
                }
                .buttonStyle(PressStyle())
            }
        }
        .padding(.horizontal, 10)
        .frame(minHeight: 28)
        .background(.white.opacity(hover ? 0.1 : 0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
    }
}

// MARK: - Shelf

struct ShelfPanel: View {
    let targeted: Bool
    private var store: ShelfStore { .shared }

    var body: some View {
        if store.files.isEmpty {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                .foregroundStyle(.white.opacity(targeted ? 0.8 : 0.25))
                .background(.white.opacity(targeted ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay { Placeholder(icon: "tray.and.arrow.down.fill", title: "Drop files here") }
                .scaleEffect(targeted ? 1.02 : 1)
                .animation(.spring(duration: 0.3, bounce: 0.4), value: targeted)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(store.files, id: \.self) { FileTile(url: $0) }
                    }
                    .padding(.vertical, 2)
                }
                .scrollIndicators(.never)

                HStack {
                    Text("\(store.files.count) item\(store.files.count == 1 ? "" : "s")")
                        .foregroundStyle(.white.opacity(0.5))
                    Spacer()
                    Button { store.airDrop(store.files) } label: { Label("AirDrop", systemImage: "airplayaudio") }
                    Button(action: store.clear) { Label("Clear", systemImage: "xmark") }
                }
                .font(.system(size: 11, weight: .semibold))
                .buttonStyle(PressStyle())
            }
        }
    }
}

private struct FileTile: View {
    let url: URL
    @State private var hover = false

    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .frame(width: 48, height: 48)
                .scaleEffect(hover ? 1.08 : 1)
            Text(url.lastPathComponent)
                .font(.system(size: 10))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(width: 72)
        }
        .padding(6)
        .background(.white.opacity(hover ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .animation(.spring(duration: 0.25, bounce: 0.4), value: hover)
        .onHover { hover = $0 }
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        .onTapGesture(count: 2) { NSWorkspace.shared.open(url) }
        .contextMenu {
            Button("Open") { NSWorkspace.shared.open(url) }
            Button("Show in Finder") { ShelfStore.shared.reveal(url) }
            Button("AirDrop") { ShelfStore.shared.airDrop([url]) }
            Divider()
            Button("Remove") { ShelfStore.shared.remove(url) }
        }
    }
}

// MARK: - Shared bits

struct Placeholder: View {
    let icon: String
    let title: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 22, weight: .semibold))
            Text(title).font(.system(size: 12, weight: .medium))
        }
        .foregroundStyle(.white.opacity(0.5))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct ChipStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .padding(.horizontal, 10)
            .frame(height: 24)
            .background(.white.opacity(configuration.isPressed ? 0.25 : 0.12), in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.5), value: configuration.isPressed)
    }
}
