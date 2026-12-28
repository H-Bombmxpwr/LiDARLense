import SwiftUI

struct SettingsView: View {
    let model: ScannerModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var settings = model.settings

        NavigationStack {
            Form {
                Section {
                    ForEach(ScanMode.allCases) { mode in
                        ModeRow(mode: mode, selected: settings.mode == mode) { model.setMode(mode) }
                    }
                    if settings.mode == .find {
                        Picker("Looking for", selection: Binding(get: { settings.findTarget }, set: model.setFindTarget)) {
                            ForEach(FindTargets.all, id: \.self) { Text($0.capitalized).tag($0) }
                        }
                    }
                } header: {
                    Text("Mode")
                } footer: {
                    Text("You can also switch modes from the button at the top left of the camera screen.")
                }

                Section {
                    Picker("Units", selection: $settings.unit) {
                        ForEach(DistanceUnit.allCases) { Text($0.title).tag($0) }
                    }
                    Picker("\(settings.mode.title) range", selection: $settings.range) {
                        ForEach(settings.rangePresets, id: \.self) { preset in
                            Text(Units.rangeLabel(preset, settings.unit)).tag(preset)
                        }
                    }
                } header: {
                    Text("Distance")
                } footer: {
                    Text("Only things closer than the range are reported. Each mode remembers its own.")
                }

                Section {
                    Toggle("Spatial sound", isOn: $settings.soundEnabled)
                    LabeledSlider(title: "Volume", value: $settings.volume, range: 0.1...1, step: 0.05, format: { "\(Int(($0 * 100).rounded()))%" })
                        .disabled(!settings.soundEnabled)
                    Toggle("Spoken announcements", isOn: $settings.speechEnabled)
                    LabeledSlider(title: "Speaking rate", value: $settings.speechRate, range: 0.6...1.6, step: 0.1, format: { String(format: "%.1f×", $0) })
                        .disabled(!settings.speechEnabled)
                    Toggle("Vibration", isOn: $settings.hapticsEnabled)
                    NavigationLink("Learn the sounds") { soundGuideScreen }
                } header: {
                    Text("Feedback")
                } footer: {
                    Text("Sound and vibration speed up as an obstacle gets closer. Use headphones to hear direction.")
                }

                Section {
                    Toggle("Drop and stair warnings", isOn: $settings.dropWarnings)
                    Toggle("Doorway chime", isOn: $settings.gapChime)
                } header: {
                    Text("Guidance")
                } footer: {
                    Text("Drops are only seen when the floor ahead is in view, so tilt the phone down a little. The doorway chime plays in Walk, from the nearest opening, when your path is blocked.")
                }

                Section {
                    NavigationLink("Advanced") { advancedScreen }
                } footer: {
                    Text("To hear a description at any time, double-tap the camera, or use the VoiceOver magic tap (two-finger double-tap).")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    private var soundGuideScreen: some View {
        Form {
            Section {
                ForEach(soundGuide, id: \.title) { item in
                    SoundPreviewRow(title: item.title, icon: item.icon) {
                        model.previewSound(item.earcon)
                    }
                }
            } footer: {
                Text("Tap to hear what each sound means. Scanning is paused while Settings is open.")
            }
        }
        .navigationTitle("Learn the sounds")
    }

    private var advancedScreen: some View {
        @Bindable var settings = model.settings

        return Form {
            Section {
                Picker("Explore sounds", selection: $settings.soundMode) {
                    ForEach(SoundMode.allCases) { Text($0.title).tag($0) }
                }
                LabeledSlider(title: "Left / right emphasis", value: $settings.directionBoost, range: 1...3, step: 0.1, format: { String(format: "%.1f×", $0) })
                Toggle("Announce new objects", isOn: $settings.announceNewObjects)
                    .disabled(!settings.speechEnabled)
                HStack {
                    Label(model.route.outputName, systemImage: model.route.isHeadphones ? "headphones" : "speaker.wave.2")
                    Spacer()
                    RoutePickerButton(tint: UIColor(Theme.accent))
                        .frame(width: 44, height: 44)
                        .accessibilityLabel("Choose audio output")
                }
            } header: {
                Text("Sound and voice")
            } footer: {
                Text(settings.soundMode.detail)
            }

            Section("Display") {
                Toggle("Show boxes and labels", isOn: $settings.showBoxes)
                Toggle("Show things beyond range", isOn: $settings.showOutOfRange)
                    .disabled(!settings.showBoxes)
            }

            Section {
                LabeledSlider(title: "Minimum confidence", value: $settings.minConfidence, range: 0.25...0.85, step: 0.05, format: { "\(Int(($0 * 100).rounded()))%" })
                LabeledContent("Model", value: modelDescription)
                LabeledContent("Depth sensor", value: model.hasLiDAR ? "LiDAR" : "Not available (estimates)")
            } header: {
                Text("Recognition")
            } footer: {
                Text("Lower confidence finds more objects but makes more mistakes.")
            }
        }
        .navigationTitle("Advanced")
    }

    private var modelDescription: String {
        switch model.modelStatus {
        case .loading: return "Loading…"
        case .ready(let name): return name.uppercased()
        case .missing: return "Not bundled"
        case .failed: return "Failed to load"
        }
    }

    private var soundGuide: [(title: String, icon: String, earcon: Earcon)] {
        [
            ("Obstacle, far", "dot.radiowaves.forward", .obstacle(level: 0)),
            ("Obstacle, very close", "exclamationmark.octagon", .obstacle(level: 3)),
            ("Doorway / opening this way", "door.left.hand.open", .gap),
            ("Drop or stairs ahead", "stairs", .drop),
            ("Person", "figure.stand", .object(.person)),
            ("Chair, couch, bed", "chair.lounge", .object(.seating)),
            ("Table", "table.furniture", .object(.table)),
            ("Vehicle or bike", "car", .object(.vehicle)),
            ("Animal", "pawprint", .object(.animal)),
            ("Large item (plant, TV, fridge…)", "shippingbox", .object(.largeItem)),
            ("Small item (cup, phone…)", "cup.and.saucer", .object(.smallItem)),
        ]
    }
}

private struct LabeledSlider: View {
    let title: String
    @Binding var value: Float
    let range: ClosedRange<Float>
    let step: Float
    let format: (Float) -> String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(format(value)).foregroundStyle(.secondary).monospacedDigit()
            }
            .accessibilityHidden(true) // the slider itself says both
            Slider(value: $value, in: range, step: step)
                .tint(Theme.accent)
                .accessibilityLabel(title)
                .accessibilityValue(format(value))
        }
    }
}

/// A mode with its one-line tagline; the full description folds open with the info button.
private struct ModeRow: View {
    let mode: ScanMode
    let selected: Bool
    let select: () -> Void
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Button(action: select) {
                    HStack(spacing: 12) {
                        Image(systemName: mode.icon)
                            .font(.title3)
                            .foregroundStyle(Theme.accent)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(mode.title).font(.headline)
                            Text(mode.tagline).font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        if selected {
                            Image(systemName: "checkmark")
                                .font(.body.weight(.bold))
                                .foregroundStyle(Theme.accent)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)

                Button {
                    withAnimation(.snappy(duration: 0.2)) { expanded.toggle() }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.bold))
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                        .foregroundStyle(.secondary)
                        .frame(width: 36, height: 36)
                        .background(Color.secondary.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(expanded ? "Hide details" : "Show details")
                .accessibilityHint("About \(mode.title) mode")
            }
            if expanded {
                Text(mode.detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 40)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.vertical, 2)
    }
}

/// A sound-guide row that clearly reacts while its sample plays: highlight, animated speaker, haptic.
private struct SoundPreviewRow: View {
    let title: String
    let icon: String
    let play: () -> Void
    @State private var playing = false
    @State private var taps = 0

    var body: some View {
        Button {
            play()
            taps += 1
            let tap = taps
            withAnimation(.easeOut(duration: 0.12)) { playing = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                guard tap == taps else { return } // a newer tap restarted the highlight
                withAnimation(.easeOut(duration: 0.3)) { playing = false }
            }
        } label: {
            HStack {
                Label(title, systemImage: icon)
                Spacer()
                Image(systemName: playing ? "speaker.wave.3.fill" : "play.circle.fill")
                    .font(.title3)
                    .foregroundStyle(Theme.accent)
                    .symbolEffect(.variableColor.iterative, isActive: playing)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 30)
            }
            .contentShape(Rectangle())
        }
        .foregroundStyle(.primary)
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
        .listRowBackground(playing ? Theme.accent.opacity(0.22) : Color(.secondarySystemGroupedBackground))
        .accessibilityLabel("Play the \(title) sound")
    }
}
