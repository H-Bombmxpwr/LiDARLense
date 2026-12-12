import SwiftUI

/// The one and only main screen: live camera, boxes with distances, and controls.
struct ScannerView: View {
    @State private var model = ScannerModel()
    @State private var showSettings = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            camera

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

            VStack(spacing: 10) {
                TopBar(model: model, showSettings: $showSettings)
                StatusBanner(model: model)
                Spacer()
                ObstacleBar(sectors: model.snapshot.sectors, range: model.settings.range)
                    .padding(.horizontal, 28)
                ControlPanel(model: model)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 4)
        }
        .background(Color.black)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showSettings, onDismiss: model.settingsChanged) {
            SettingsView(model: model)
        }
        .onAppear { model.start() }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: model.start()
            case .background: model.stop()
            default: break
            }
        }
        .accessibilityAction(.magicTap) { model.describeScene() }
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

    var body: some View {
        HStack(spacing: 10) {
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
