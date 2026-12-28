import SwiftUI

/// The one and only main screen: live camera, boxes with distances, and controls.
struct ScannerView: View {
    @State private var model = ScannerModel()
    @State private var showSettings = false
    /// Hides every panel so just the camera, boxes and crosshair remain. Remembered between launches.
    @AppStorage("controlsHidden") private var controlsHidden = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    var body: some View {
        ZStack {
            camera

            if model.isRunning || model.isPausedForSettings {
                scanningLayer
            } else {
                Color.black.opacity(0.85).ignoresSafeArea()
                VStack(spacing: 10) {
                    TopBar(model: model, showSettings: $showSettings)
                    StartPanel(model: model)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 4)
            }
        }
        .background(Color.black)
        .preferredColorScheme(.dark)
        .animation(.easeInOut(duration: 0.25), value: model.isRunning)
        .sheet(isPresented: $showSettings, onDismiss: model.resumeAfterSettings) {
            SettingsView(model: model)
        }
        .onChange(of: showSettings) { _, open in
            if open { model.pauseForSettings() }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: model.appDidBecomeActive()
            case .background: model.appDidEnterBackground()
            default: break
            }
        }
        .accessibilityAction(.magicTap) { model.describeScene() }
    }

    @ViewBuilder
    private var scanningLayer: some View {
            LiveOverlay(model: model)

            // Hiding the controls only makes sense for people looking at the camera.
            if controlsHidden && !voiceOver {
                VStack {
                    Spacer()
                    Button {
                        withAnimation(.snappy(duration: 0.25)) { controlsHidden = false }
                    } label: {
                        Label("Show controls", systemImage: "eye.fill")
                            .font(Theme.rounded(.headline, .bold))
                            .padding(.horizontal, 20)
                            .frame(minHeight: 48)
                            .glassCard(cornerRadius: 30)
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(PressableStyle())
                }
                .padding(.bottom, 12)
                .transition(.opacity)
            } else {
                VStack(spacing: 10) {
                    TopBar(model: model, showSettings: $showSettings, onHide: voiceOver ? nil : {
                        withAnimation(.snappy(duration: 0.25)) { controlsHidden = true }
                    })
                    StatusBanner(model: model)
                    Spacer()
                    if model.settings.mode == .walk || model.settings.mode == .explore {
                        LiveObstacleBar(model: model)
                            .padding(.horizontal, 28)
                    }
                    ControlPanel(model: model)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 4)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
    }

    private var camera: some View {
        GeometryReader { geo in
            ARCameraView(session: model.engine.session)
                .onAppear { model.setViewportSize(geo.size) }
                .onChange(of: geo.size) { _, size in model.setViewportSize(size) }
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { model.describeScene() }
        .accessibilityElement()
        .accessibilityLabel("Camera view")
        .accessibilityHint("Double tap to hear what's around you.")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.describeScene() }
    }
}

/// The parts that redraw with every camera update, kept apart so the controls around them don't.
private struct LiveOverlay: View {
    let model: ScannerModel

    var body: some View {
        if model.settings.showBoxes {
            // Find and Point aren't limited by range: show the target / pointed thing wherever it is.
            let focused = model.settings.mode == .find || model.settings.mode == .point
            DetectionOverlay(
                objects: model.displayedObjects,
                range: focused ? 5 : model.settings.range,
                unit: model.settings.unit,
                showOutOfRange: focused || model.settings.showOutOfRange
            )
            .ignoresSafeArea()
        }
        CenterReticle(distance: model.snapshot.centerDistance, range: model.settings.range, unit: model.settings.unit)
    }
}

private struct LiveObstacleBar: View {
    let model: ScannerModel

    var body: some View {
        ObstacleBar(sectors: model.snapshot.sectors, range: model.settings.range)
    }
}

private struct TopBar: View {
    let model: ScannerModel
    @Binding var showSettings: Bool
    /// When set (while scanning), shows a button that hides all the controls.
    var onHide: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 8) {
            ModeMenu(model: model)

            Spacer(minLength: 0)

            AudioRouteChip(route: model.route)

            if let onHide {
                IconChip(systemImage: "eye.slash.fill", action: onHide)
                    .accessibilityLabel("Hide controls")
            }

            IconChip(systemImage: "slider.horizontal.3") { showSettings = true }
                .accessibilityLabel("Settings")
        }
        .foregroundStyle(.white)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// Top-left chip showing the current mode; tap to switch.
private struct ModeMenu: View {
    let model: ScannerModel

    var body: some View {
        Menu {
            Picker("Mode", selection: Binding(get: { model.settings.mode }, set: model.setMode)) {
                ForEach(ScanMode.allCases) { mode in
                    Label(mode.title, systemImage: mode.icon).tag(mode)
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: model.settings.mode.icon)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Theme.accent)
                Text(model.settings.mode.title)
                    .font(Theme.rounded(.headline, .bold))
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .heavy))
                    .foregroundStyle(.secondary)
            }
            .fixedSize()
            .padding(.horizontal, 16)
            .frame(minHeight: 50)
            .glassCard(cornerRadius: 25)
            .foregroundStyle(.white)
        }
        .accessibilityLabel("Mode: \(model.settings.mode.title)")
        .accessibilityHint("Double tap to choose, or swipe up or down to switch between Walk, Explore, Find and Point")
        .accessibilityAdjustableAction { direction in
            let modes = ScanMode.allCases
            guard let i = modes.firstIndex(of: model.settings.mode) else { return }
            switch direction {
            case .increment: model.setMode(modes[(i + 1) % modes.count])
            case .decrement: model.setMode(modes[(i + modes.count - 1) % modes.count])
            @unknown default: break
            }
        }
    }
}

private struct IconChip: View {
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .semibold))
                .frame(width: 50, height: 50)
                .glassCard(cornerRadius: 25)
        }
        .buttonStyle(PressableStyle())
    }
}

private struct AudioRouteChip: View {
    let route: AudioRouteMonitor

    var body: some View {
        Image(systemName: route.isHeadphones ? "headphones" : "speaker.wave.2.fill")
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(route.isHeadphones ? Theme.far : Theme.near)
            .frame(width: 50, height: 50)
        .glassCard(cornerRadius: 25)
        .overlay {
            // The real system picker sits on top, nearly invisible, so a tap opens the output menu.
            RoutePickerButton(tint: .clear)
                .opacity(0.05)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Audio output: \(route.outputName)")
        .accessibilityHint(route.isHeadphones ? "" : "Connect headphones for directional sound.")
    }
}

private struct StatusBanner: View {
    let model: ScannerModel

    var body: some View {
        if let message {
            Label(message.text, systemImage: message.icon)
                .font(Theme.rounded(.subheadline, .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassCard(cornerRadius: 18)
                .transition(.move(edge: .top).combined(with: .opacity))
                .accessibilityAddTraits(.updatesFrequently)
        }
    }

    private var message: (text: String, icon: String)? {
        if model.isPausedForSettings {
            return ("Paused while Settings is open.", "pause.fill")
        }
        switch model.tracking {
        case .unavailable(let text): return (text, "exclamationmark.triangle.fill")
        case .limited(let text): return (text, "hand.raised.fill")
        case .starting: return ("Starting camera…", "camera.fill")
        case .normal: break
        }
        switch model.modelStatus {
        case .missing: return ("No object model bundled. Still sensing obstacles with LiDAR.", "cube.transparent")
        case .failed: return ("Object recognition failed to load. Still sensing obstacles.", "cube.transparent")
        default: break
        }
        if !model.hasLiDAR {
            return ("No LiDAR on this device. Distances are estimates.", "ruler")
        }
        return nil
    }
}

#Preview {
    ScannerView()
}
