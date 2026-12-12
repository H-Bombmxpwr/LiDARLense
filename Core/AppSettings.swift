import Foundation
import Observation

enum DistanceUnit: String, CaseIterable, Identifiable {
    case meters
    case feet

    var id: String { rawValue }
    var title: String { self == .meters ? "Meters" : "Feet" }

    /// Preset detection ranges offered in the range picker, stored in meters.
    var rangePresets: [Float] {
        switch self {
        case .meters: return [1, 1.5, 2, 3, 4, 5]
        case .feet: return [3, 5, 7, 10, 13, 16].map { $0 / Units.feetPerMeter }
        }
    }
}

enum SoundMode: String, CaseIterable, Identifiable {
    case everything
    case obstacles
    case objects

    var id: String { rawValue }

    var title: String {
        switch self {
        case .everything: return "Obstacles + Objects"
        case .obstacles: return "Obstacles only"
        case .objects: return "Objects only"
        }
    }

    var detail: String {
        switch self {
        case .everything: return "A sonar tick for the nearest obstacle, plus a distinct tone for each recognized object."
        case .obstacles: return "Only the sonar tick for whatever is nearest, recognized or not."
        case .objects: return "Only tones for recognized objects (people, chairs, tables…)."
        }
    }

    var includesObstacles: Bool { self != .objects }
    var includesObjects: Bool { self != .obstacles }
}

/// User preferences, persisted to UserDefaults. Read on the main thread.
@Observable
final class AppSettings {
    @ObservationIgnored private let defaults = UserDefaults.standard

    /// Maximum distance (meters) at which things are reported.
    var range: Float { didSet { defaults.set(range, forKey: "range") } }
    var unit: DistanceUnit {
        didSet {
            defaults.set(unit.rawValue, forKey: "unit")
            range = unit.rangePresets.min(by: { abs($0 - range) < abs($1 - range) }) ?? range
        }
    }
    var soundEnabled: Bool { didSet { defaults.set(soundEnabled, forKey: "soundEnabled") } }
    var soundMode: SoundMode { didSet { defaults.set(soundMode.rawValue, forKey: "soundMode") } }
    var volume: Float { didSet { defaults.set(volume, forKey: "volume") } }
    /// How strongly left/right is exaggerated in the headphones (1 = physically accurate).
    var directionBoost: Float { didSet { defaults.set(directionBoost, forKey: "directionBoost") } }
    var speechEnabled: Bool { didSet { defaults.set(speechEnabled, forKey: "speechEnabled") } }
    var announceNewObjects: Bool { didSet { defaults.set(announceNewObjects, forKey: "announceNewObjects") } }
    var speechRate: Float { didSet { defaults.set(speechRate, forKey: "speechRate") } }
    var hapticsEnabled: Bool { didSet { defaults.set(hapticsEnabled, forKey: "hapticsEnabled") } }
    var showBoxes: Bool { didSet { defaults.set(showBoxes, forKey: "showBoxes") } }
    var showOutOfRange: Bool { didSet { defaults.set(showOutOfRange, forKey: "showOutOfRange") } }
    var minConfidence: Float { didSet { defaults.set(minConfidence, forKey: "minConfidence") } }
    /// Silences all sounds and speech. Deliberately not saved, so the app never starts silent by surprise.
    var muted = false

    init() {
        let d = UserDefaults.standard
        func float(_ key: String, _ fallback: Float) -> Float { d.object(forKey: key) == nil ? fallback : d.float(forKey: key) }
        func bool(_ key: String, _ fallback: Bool) -> Bool { d.object(forKey: key) == nil ? fallback : d.bool(forKey: key) }

        let defaultUnit: DistanceUnit = Locale.current.measurementSystem == .us ? .feet : .meters
        let savedUnit = DistanceUnit(rawValue: d.string(forKey: "unit") ?? "") ?? defaultUnit
        unit = savedUnit
        let savedRange = float("range", 3)
        range = savedUnit.rangePresets.min(by: { abs($0 - savedRange) < abs($1 - savedRange) }) ?? savedRange
        soundEnabled = bool("soundEnabled", true)
        soundMode = SoundMode(rawValue: d.string(forKey: "soundMode") ?? "") ?? .everything
        volume = float("volume", 0.8)
        directionBoost = float("directionBoost", 1.8)
        speechEnabled = bool("speechEnabled", true)
        announceNewObjects = bool("announceNewObjects", true)
        speechRate = float("speechRate", 1.0)
        hapticsEnabled = bool("hapticsEnabled", false)
        showBoxes = bool("showBoxes", true)
        showOutOfRange = bool("showOutOfRange", false)
        minConfidence = float("minConfidence", 0.45)
    }
}
