import SwiftUI

/// Bottom card: what matters most right now, the range (or Find target), and a single row of
/// compact controls, so most of the screen stays camera.
struct ControlPanel: View {
    let model: ScannerModel

    var body: some View {
        VStack(spacing: 10) {
            NearestReadout(model: model)
            if model.settings.mode == .find {
                FindTargetPicker(model: model)
            } else {
                RangeSelector(settings: model.settings, compact: true, onChange: model.announceRange)
            }
            // The one thing you reach for most gets the biggest target.
            ActionButton(
                title: "Describe",
                systemImage: "text.viewfinder",
                isOn: nil,
                tint: Theme.accent,
                wide: true,
                hint: describeHint
            ) {
                model.describeScene()
            }
            HStack(spacing: 8) {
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
                    title: "Light",
                    systemImage: model.torchOn ? "flashlight.on.fill" : "flashlight.off.fill",
                    isOn: model.torchOn,
                    hint: "Flashlight, helps recognition in the dark"
                ) {
                    model.toggleTorch()
                }
                ActionButton(
                    title: "Stop",
                    systemImage: "stop.fill",
                    isOn: nil,
                    tint: Theme.close.opacity(0.9),
                    foreground: .white,
                    hint: "Stops scanning"
                ) {
                    model.toggleRunning()
                }
            }
        }
        .padding(12)
        .glassCard(cornerRadius: 28)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private var describeHint: String {
        switch model.settings.mode {
        case .walk, .explore: return "Reads out everything in view"
        case .find: return "Says where the \(model.settings.findTarget) is"
        case .point: return "Says what the crosshair is pointing at"
        }
    }
}

/// Find mode: choose what to look for.
struct FindTargetPicker: View {
    let model: ScannerModel

    var body: some View {
        Menu {
            Picker("Looking for", selection: Binding(get: { model.settings.findTarget }, set: model.setFindTarget)) {
                ForEach(FindTargets.all, id: \.self) { Text($0.capitalized).tag($0) }
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "scope")
                    .foregroundStyle(Theme.accent)
                Text("Looking for")
                    .foregroundStyle(.secondary)
                Text(model.settings.findTarget.capitalized)
                    .fontWeight(.bold)
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
            }
            .font(Theme.rounded(.subheadline, .semibold))
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(Theme.control, in: Capsule())
            .foregroundStyle(.white)
        }
        .accessibilityLabel("Looking for \(model.settings.findTarget)")
        .accessibilityHint("Choose what kind of object to find")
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
            .accessibilityAddTraits(.isHeader)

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
                .shadow(color: Theme.accent.opacity(0.35), radius: 30)
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("Start scanning")

            if !model.route.isHeadphones && model.settings.soundEnabled {
                Label("Headphones let you hear which direction things are.", systemImage: "headphones")
                    .font(Theme.rounded(.subheadline, .medium))
                    .foregroundStyle(Theme.near)
                    .multilineTextAlignment(.center)
            }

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
        let r = model.readout
        let color = Theme.proximityColor(r.distance, range: model.settings.mode == .find ? 5 : model.settings.range)
        let idle = r.distance == nil
        let idleColor = r.isWarning ? Theme.near : Theme.far

        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(idle ? idleColor.opacity(0.18) : color.opacity(0.22))
                    .frame(width: 48, height: 48)
                Image(systemName: r.icon)
                    .font(.system(size: 22, weight: .heavy))
                    .foregroundStyle(idle ? idleColor : color)
                    .rotationEffect(.radians(r.icon == "arrow.up" ? Double(r.azimuth ?? 0) * 1.5 : 0))
            }

            VStack(alignment: .leading, spacing: 0) {
                Text(r.title)
                    .font(Theme.rounded(.title2, .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(r.detail)
                    .font(Theme.rounded(.title3, .semibold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .animation(.easeOut(duration: 0.2), value: r.title)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(r.title). \(r.detail).")
        .accessibilityAddTraits(.updatesFrequently)
    }
}

struct RangeSelector: View {
    @Bindable var settings: AppSettings
    /// Single row without the caption, for the in-scan panel.
    var compact = false
    var onChange: () -> Void = {}

    private var presets: [Float] { settings.rangePresets }
    private var selectedIndex: Int {
        presets.indices.min(by: { abs(presets[$0] - settings.range) < abs(presets[$1] - settings.range) }) ?? 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !compact {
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
            }
            HStack(spacing: 6) {
                ForEach(presets.indices, id: \.self) { i in
                    let selected = i == selectedIndex
                    Button {
                        select(i)
                    } label: {
                        Text(Units.rangeLabel(presets[i], settings.unit))
                            .font(Theme.rounded(.subheadline, .bold).monospacedDigit())
                            .frame(maxWidth: .infinity, minHeight: compact ? 44 : 54)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .background(selected ? Color.white : Theme.control, in: Capsule())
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
    var foreground: Color? = nil
    /// Full-width primary button: icon beside a larger title.
    var wide = false
    var hint: String = ""
    let action: () -> Void

    @State private var taps = 0

    var body: some View {
        Button {
            taps += 1
            action()
        } label: {
            let layout = wide ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: 3))
            layout {
                Image(systemName: systemImage)
                    .font(.system(size: wide ? 22 : 20, weight: .semibold))
                    .frame(height: 24)
                Text(title)
                    .font(Theme.rounded(wide ? .title3 : .footnote, .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 60)
            .background(
                tint ?? (isOn == true ? Color.white : Theme.control),
                in: RoundedRectangle(cornerRadius: 18, style: .continuous)
            )
            .foregroundStyle(foreground ?? (tint != nil || isOn == true ? .black : .white))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        // A tap you can feel, so it's clear the press registered even before anything is heard.
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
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
