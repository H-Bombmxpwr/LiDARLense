import SwiftUI

/// The one and only main screen: live camera, boxes with distances, and controls.
struct ScannerView: View {
    @State private var model = ScannerModel()
    @State private var showSettings = false
    /// Hides every panel so just the camera, boxes and crosshair remain. Remembered between launches.
    @AppStorage("controlsHidden") private var controlsHidden = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            camera

            if model.isRunning {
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
        .sheet(isPresented: $showSettings, onDismiss: model.settingsChanged) {
            SettingsView(model: model)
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
            if model.settings.showBoxes {
                DetectionOverlay(
                    objects: model.snapshot.objects,
                    range: model.settings.range,
                    unit: model.settings.unit,
                    showOutOfRange: model.settings.showOutOfRange
                )
                .ignoresSafeArea()
            }

            CenterReticle(distance: model.snapshot.centerDistance, range: model.settings.range, unit: model.settings.unit)

            if controlsHidden {
                VStack {
                    Spacer()
                    Button {
                        withAnimation(.snappy(duration: 0.25)) { controlsHidden = false }
                    } label: {
                        Label("Show controls", systemImage: "eye.fill")
                            .font(Theme.rounded(.title3, .bold))
                            .padding(.horizontal, 24)
                            .frame(minHeight: 60)
                            .glassCard(cornerRadius: 30)
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(PressableStyle())
                }
                .padding(.bottom, 12)
                .transition(.opacity)
            } else {
                VStack(spacing: 10) {
                    TopBar(model: model, showSettings: $showSettings) {
                        withAnimation(.snappy(duration: 0.25)) { controlsHidden = true }
                    }
                    StatusBanner(model: model)
                    Spacer()
                    ObstacleBar(sectors: model.snapshot.sectors, range: model.settings.range)
                        .padding(.horizontal, 28)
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

private struct TopBar: View {
    let model: ScannerModel
    @Binding var showSettings: Bool
    /// When set (while scanning), a Hide button replaces the app name.
    var onHide: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 10) {
            if let onHide {
                Button(action: onHide) {
                    Label("Hide", systemImage: "eye.slash.fill")
                        .font(Theme.rounded(.headline, .bold))
                        .padding(.horizontal, 16)
                        .frame(height: 44)
                        .glassCard(cornerRadius: 22)
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel("Hide controls")
            } else {
                brand
            }

            Spacer()

            AudioRouteChip(route: model.route)

            Button {
                showSettings = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .glassCard(cornerRadius: 22)
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("Settings")
        }
        .foregroundStyle(.white)
    }

    private var brand: some View {
            HStack(spacing: 8) {
                Image(systemName: "dot.radiowaves.forward")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Theme.accent)
                Text("LiDAR Lense")
                    .font(Theme.rounded(.headline, .bold))
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
            .glassCard(cornerRadius: 22)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct AudioRouteChip: View {
    let route: AudioRouteMonitor

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: route.isHeadphones ? "headphones" : "speaker.wave.2.fill")
                .font(.system(size: 14, weight: .bold))
            Text(route.isHeadphones ? route.outputName : "Speaker")
                .font(Theme.rounded(.subheadline, .semibold))
                .lineLimit(1)
                .frame(maxWidth: 110)
                .fixedSize()
        }
        .foregroundStyle(route.isHeadphones ? Theme.far : Theme.near)
        .padding(.horizontal, 12)
        .frame(height: 44)
        .glassCard(cornerRadius: 22)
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
        if !model.route.isHeadphones && model.settings.soundEnabled {
            return ("Connect headphones to hear which direction things are.", "headphones")
        }
        return nil
    }
}

#Preview {
    ScannerView()
}
