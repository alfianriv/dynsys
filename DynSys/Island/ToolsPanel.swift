import AVFoundation
import SwiftUI

struct ToolsPanel: View {
    @AppStorage(Prefs.accentKey) private var accent: Accent = .blue
    @State private var mirror = false
    private var t: Toggles { .shared }

    var body: some View {
        HStack(spacing: 16) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(50), spacing: 6), count: 4), spacing: 8) {
                ToggleButton("Awake", "cup.and.saucer.fill", on: t.keepAwake, action: t.toggleKeepAwake)
                ToggleButton("Dark", "circle.lefthalf.filled", on: t.darkMode, action: t.toggleDarkMode)
                ToggleButton("Icons", "menubar.dock.rectangle", on: !t.desktopIcons, action: t.toggleDesktopIcons)
                ToggleButton("Mic", t.micMuted ? "mic.slash.fill" : "mic.fill", on: t.micMuted, action: t.toggleMic)
                ToggleButton("Focus", "moon.fill", on: false, action: t.toggleFocus)
                ToggleButton("Mirror", "person.crop.square", on: mirror) {
                    withAnimation(.islandOpen) { mirror.toggle() }
                }
                ToggleButton("Shot", "camera.viewfinder", on: false) { Screenshot.shared.capture() }
                ToggleButton("Lock", "lock.fill", on: false, action: t.lockScreen)
            }
            .frame(width: 224)
            .stagger(0)

            ZStack {
                if mirror {
                    CameraMirror()
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .transition(.blurReplace.combined(with: .scale(0.9)))
                } else {
                    ConverterView()
                        .transition(.blurReplace)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .stagger(1)
        }
        .tint(accent.color)
        .onAppear { t.refresh() }
    }
}

private struct ToggleButton: View {
    let title: String
    let icon: String
    let on: Bool
    let action: () -> Void

    init(_ title: String, _ icon: String, on: Bool, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.on = on
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(on ? AnyShapeStyle(TintShapeStyle.tint) : AnyShapeStyle(Color.white.opacity(0.12))))
                    .symbolEffect(.bounce, value: on)
                Text(title)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
        .buttonStyle(PressStyle())
        .animation(.islandHover, value: on)
    }
}

private struct ConverterView: View {
    @State private var query = ""
    @State private var copied = false

    var body: some View {
        let result = Converter.convert(query, rates: Rates.shared.usd)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.left.arrow.right").foregroundStyle(.white.opacity(0.5))
                TextField("100 usd to idr · 5 km to mi", text: $query)
                    .textFieldStyle(.plain)
                    .onChange(of: query) { if Converter.isCurrency(query) { Rates.shared.load() } }
            }
            .font(.system(size: 12))
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(.white.opacity(0.08), in: Capsule())

            Button {
                guard let result else { return }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(result, forType: .string)
                withAnimation(.snappy) { copied = true }
                Task {
                    try? await Task.sleep(for: .seconds(1))
                    withAnimation(.snappy) { copied = false }
                }
            } label: {
                Text(copied ? "Copied" : result ?? (query.isEmpty ? "Units & currency" : "…"))
                    .font(.system(size: 24, weight: .semibold, design: .rounded))
                    .foregroundStyle(result == nil ? .white.opacity(0.3) : .white)
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .animation(.snappy, value: result)
            }
            .buttonStyle(.plain)
            .padding(.leading, 4)

            Text("Click the result to copy")
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.35))
                .padding(.leading, 4)
        }
    }
}

/// Live mirrored front camera. Runs only while visible.
private struct CameraMirror: NSViewRepresentable {
    final class Coordinator {
        let session = AVCaptureSession()
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let layer = AVCaptureVideoPreviewLayer(session: context.coordinator.session)
        layer.videoGravity = .resizeAspectFill
        layer.setAffineTransform(CGAffineTransform(scaleX: -1, y: 1)) // mirror
        view.layer = layer
        view.wantsLayer = true

        let session = context.coordinator.session
        AVCaptureDevice.requestAccess(for: .video) { granted in
            guard granted else { return }
            DispatchQueue.global(qos: .userInitiated).async {
                guard let device = AVCaptureDevice.default(for: .video),
                      let input = try? AVCaptureDeviceInput(device: device),
                      session.canAddInput(input) else { return }
                session.beginConfiguration()
                session.sessionPreset = .high
                session.addInput(input)
                session.commitConfiguration()
                session.startRunning()
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        let session = coordinator.session
        DispatchQueue.global(qos: .userInitiated).async { session.stopRunning() }
    }
}
