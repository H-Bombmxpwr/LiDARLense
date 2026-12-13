import SwiftUI

struct SettingsView: View {
    let model: ScannerModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var settings = model.settings

        NavigationStack {
            Form {
                Section {
                    Picker("Mode", selection: Binding(get: { settings.mode }, set: model.setMode)) {
                        ForEach(ScanMode.allCases) { mode in
                            Label(mode.title, systemImage: mode.icon).tag(mode)
                        }
                    }
                    if settings.mode == .find {
                        Picker("Looking for", selection: Binding(get: { settings.findTarget }, set: model.setFindTarget)) {
                            ForEach(FindTargets.all, id: \.self) { Text($0.capitalized).tag($0) }
                        }
                    }
                } header: {
                    Text("Mode")
                } footer: {
                    Text(settings.mode.detail)
                }

                Section {
                    Picker("Units", selection: $settings.unit) {
                        ForEach(DistanceUnit.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    Picker("Range", selection: $settings.range) {
                        ForEach(settings.unit.rangePresets, id: \.self) { preset in
                            Text(Units.rangeLabel(preset, settings.unit)).tag(preset)
                        }
                    }
                } header: {
                    Text("Distance")
                } footer: {
                    Text("Only things closer than the range are announced and sounded. LiDAR is most accurate within about 5 m (16 ft).")
                }

                Section {
                    Toggle("Spatial sound", isOn: $settings.soundEnabled)
                    Picker("Explore mode sounds", selection: $settings.soundMode) {
                        ForEach(SoundMode.allCases) { Text($0.title).tag($0) }
                    }
                    LabeledSlider(title: "Volume", value: $settings.volume, range: 0.1...1, format: { "\(Int($0 * 100))%" })
                    LabeledSlider(title: "Left / right emphasis", value: $settings.directionBoost, range: 1...3, format: { String(format: "%.1f×", $0) })
                    HStack {
                        Label(model.route.outputName, systemImage: model.route.isHeadphones ? "headphones" : "speaker.wave.2")
                        Spacer()
                        RoutePickerButton(tint: UIColor(Theme.accent))
                            .frame(width: 36, height: 36)
                            .accessibilityLabel("Choose audio output")
                    }
                } header: {
                    Text("Sound")
                } footer: {
                    Text("In Explore: " + settings.soundMode.detail + " Closer things repeat faster and louder. Use headphones to hear direction.")
                }

                Section {
                    ForEach(soundGuide, id: \.title) { item in
                        Button {
                            model.previewSound(item.earcon)
                        } label: {
                            HStack {
                                Label(item.title, systemImage: item.icon)
                                Spacer()
                                Image(systemName: "play.circle.fill").foregroundStyle(Theme.accent)
                            }
                        }
                        .foregroundStyle(.primary)
                        .accessibilityLabel("Play the \(item.title) sound")
                    }
                } header: {
                    Text("Sound guide")
                } footer: {
                    Text("Tap to learn what each sound means. Scanning is paused while Settings is open.")
                }

                Section("Voice") {
                    Toggle("Spoken announcements", isOn: $settings.speechEnabled)
                    Toggle("Announce new objects", isOn: $settings.announceNewObjects)
                        // Walk only names people, animals and vehicles; Explore names everything.
                        .disabled(!settings.speechEnabled)
                    LabeledSlider(title: "Speaking rate", value: $settings.speechRate, range: 0.6...1.6, format: { String(format: "%.1f×", $0) })
                        .disabled(!settings.speechEnabled)
                }

                Section {
                    Toggle("Proximity vibration", isOn: $settings.hapticsEnabled)
                } header: {
                    Text("Haptics")
                } footer: {
                    Text("Taps speed up as you get closer to an obstacle — like a parking sensor.")
                }

                Section("Display") {
                    Toggle("Show boxes and labels", isOn: $settings.showBoxes)
                    Toggle("Show things beyond range", isOn: $settings.showOutOfRange)
                        .disabled(!settings.showBoxes)
                }

                Section {
                    LabeledSlider(title: "Minimum confidence", value: $settings.minConfidence, range: 0.25...0.85, format: { "\(Int($0 * 100))%" })
                    LabeledContent("Model", value: modelDescription)
                    LabeledContent("Depth sensor", value: model.hasLiDAR ? "LiDAR" : "Not available (estimates)")
                } header: {
                    Text("Recognition")
                } footer: {
                    Text("Lower confidence finds more objects but makes more mistakes.")
                }

                Section("Tips") {
                    Text("Hold the phone upright at chest height, pointing where you're walking.")
                    Text("Double-tap anywhere on the camera, or use the VoiceOver magic tap (two-finger double-tap), to Describe. What it says depends on the mode.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onChange(of: settings.minConfidence) { model.settingsChanged() }
            .onChange(of: settings.range) { model.settingsChanged() }
            .onChange(of: settings.hapticsEnabled) { model.settingsChanged() }
            .onChange(of: settings.speechEnabled) { model.settingsChanged() }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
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
    let format: (Float) -> String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(format(value)).foregroundStyle(.secondary).monospacedDigit()
            }
            Slider(value: $value, in: range)
                .tint(Theme.accent)
        }
        .accessibilityElement(children: .combine)
    }
}
