import SwiftUI

/// Bottom card: what's nearest, the range selector, and big, easy-to-hit controls.
struct ControlPanel: View {
    let model: ScannerModel

    var body: some View {
        VStack(spacing: 14) {
            NearestReadout(model: model)
            RangeSelector(settings: model.settings, onChange: model.announceRange)
            HStack(spacing: 10) {
                ActionButton(
                    title: model.settings.muted ? "Unmute" : "Mute",
                    systemImage: model.settings.muted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                    isOn: nil,
                    tint: model.settings.muted ? Theme.near : nil,
                    hint: model.settings.muted ? "Turns sounds and voice back on" : "Silences all sounds and voice"
                ) {
                    model.toggleMute()
                }
                ActionButton(
                    title: "Describe",
                    systemImage: "text.viewfinder",
                    isOn: nil,
                    hint: "Reads out everything in view"
                ) {
                    model.describeScene()
                }
                ActionButton(
                    title: "Light",
                    systemImage: model.torchOn ? "flashlight.on.fill" : "flashlight.off.fill",
                    isOn: model.torchOn,
                    hint: "Flashlight, helps recognition in the dark"
                ) {
                    model.toggleTorch()
                }
            }
            Button {
                model.toggleRunning()
            } label: {
                Label("Stop", systemImage: "stop.fill")
                    .font(Theme.rounded(.title3, .bold))
                    .frame(maxWidth: .infinity, minHeight: 60)
                    .background(Theme.close.opacity(0.9), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .foregroundStyle(.white)
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("Stop scanning")
        }
        .padding(16)
        .glassCard()
    }
}

/// Shown before scanning starts: one huge button, nothing else running.
struct StartPanel: View {
    let model: ScannerModel

    var body: some View {
        VStack(spacing: 28) {
            Spacer()
            VStack(spacing: 10) {
                Image(systemName: "dot.radiowaves.forward")
                    .font(.system(size: 44, weight: .bold))
                    .foregroundStyle(Theme.accent)
                Text("LiDAR Lense")
                    .font(Theme.rounded(.largeTitle, .heavy))
                Text("Hold your phone upright at chest height and point it where you're walking.")
                    .font(Theme.rounded(.title3, .medium))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
            .accessibilityElement(children: .combine)

            Button {
                model.toggleRunning()
            } label: {
                VStack(spacing: 8) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 54, weight: .bold))
                    Text("Start")
                        .font(Theme.rounded(.title, .heavy))
                }
                .frame(width: 210, height: 210)
                .background(Theme.accent, in: Circle())
                .foregroundStyle(.black)
                .shadow(color: Theme.accent.opacity(0.5), radius: 30)
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("Start scanning")

            Spacer()

            RangeSelector(settings: model.settings)
                .padding(16)
                .glassCard()
        }
        .foregroundStyle(.white)
    }
}

struct NearestReadout: View {
    let model: ScannerModel

    var body: some View {
        let settings = model.settings
        let summary = model.nearestSummary
        let color = Theme.proximityColor(summary?.distance, range: settings.range)

        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(summary == nil ? Theme.far.opacity(0.18) : color.opacity(0.22))
                    .frame(width: 54, height: 54)
                Image(systemName: summary == nil ? "checkmark" : "arrow.up")
                    .font(.system(size: 24, weight: .heavy))
                    .foregroundStyle(summary == nil ? Theme.far : color)
                    .rotationEffect(.radians(Double(summary?.azimuth ?? 0) * 1.5))
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(summary?.title ?? "Path clear")
                    .font(Theme.rounded(.title2, .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(subtitle(summary, settings))
                    .font(Theme.rounded(.headline, .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .animation(.easeOut(duration: 0.2), value: summary?.title)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText(summary, settings))
        .accessibilityAddTraits(.updatesFrequently)
    }

    private func subtitle(_ summary: (title: String, distance: Float, azimuth: Float)?, _ settings: AppSettings) -> String {
        guard let summary else { return "Nothing within \(Units.rangeLabel(settings.range, settings.unit))" }
        return "\(Units.display(summary.distance, settings.unit)) · \(Direction.word(summary.azimuth))"
    }

    private func accessibilityText(_ summary: (title: String, distance: Float, azimuth: Float)?, _ settings: AppSettings) -> String {
        guard let summary else { return "Path clear. Nothing within \(Units.spoken(settings.range, settings.unit))." }
        return "Nearest: \(summary.title), \(Units.spoken(summary.distance, settings.unit)), \(Direction.word(summary.azimuth))."
    }
}

struct RangeSelector: View {
    @Bindable var settings: AppSettings
    var onChange: () -> Void = {}

    private var presets: [Float] { settings.unit.rangePresets }
    private var selectedIndex: Int {
        presets.indices.min(by: { abs(presets[$0] - settings.range) < abs(presets[$1] - settings.range) }) ?? 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Range", systemImage: "scope")
                    .font(Theme.rounded(.caption, .bold))
                    .textCase(.uppercase)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("Only report things within \(Units.rangeLabel(settings.range, settings.unit))")
                    .font(Theme.rounded(.caption))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                ForEach(presets.indices, id: \.self) { i in
                    let selected = i == selectedIndex
                    Button {
                        select(i)
                    } label: {
                        Text(Units.rangeLabel(presets[i], settings.unit))
                            .font(Theme.rounded(.subheadline, .bold).monospacedDigit())
                            .frame(maxWidth: .infinity, minHeight: 54)
                            .background(selected ? Theme.accent : Color.white.opacity(0.08), in: Capsule())
                            .foregroundStyle(selected ? .black : .white)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .sensoryFeedback(.selection, trigger: selectedIndex)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Range")
        .accessibilityValue(Units.spoken(settings.range, settings.unit))
        .accessibilityHint("Swipe up or down to change how far away things are reported.")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: select(min(presets.count - 1, selectedIndex + 1))
            case .decrement: select(max(0, selectedIndex - 1))
            @unknown default: break
            }
        }
    }

    private func select(_ index: Int) {
        guard index != selectedIndex || abs(presets[index] - settings.range) > 0.001 else { return }
        withAnimation(.snappy(duration: 0.2)) { settings.range = presets[index] }
        onChange()
    }
}

struct ActionButton: View {
    let title: String
    let systemImage: String
    /// nil for momentary actions, true/false for toggles.
    let isOn: Bool?
    /// Overrides the background color (e.g. orange while muted).
    var tint: Color? = nil
    var hint: String = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 30, weight: .semibold))
                    .frame(height: 34)
                Text(title)
                    .font(Theme.rounded(.headline, .bold))
            }
            .frame(maxWidth: .infinity, minHeight: 92)
            .background(
                tint ?? (isOn == true ? Theme.accent : Color.white.opacity(0.12)),
                in: RoundedRectangle(cornerRadius: 22, style: .continuous)
            )
            .foregroundStyle(tint != nil || isOn == true ? .black : .white)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .sensoryFeedback(.impact(weight: .light), trigger: isOn ?? false)
        .accessibilityLabel(title)
        .accessibilityValue(isOn.map { $0 ? "On" : "Off" } ?? "")
        .accessibilityHint(hint)
    }
}

struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
