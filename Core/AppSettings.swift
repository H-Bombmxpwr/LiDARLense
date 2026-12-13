import Foundation
import Observation

enum DistanceUnit: String, CaseIterable, Identifiable {
    case meters
    case feet

    var id: String { rawValue }
    var title: String { self == .meters ? "Meters" : "Feet" }

    /// Preset detection ranges offered in the range picker, stored in meters. Walk stays within what
    /// LiDAR measures well (~5 m); the other modes reach further using ARKit's estimated surfaces.
    func rangePresets(for mode: ScanMode) -> [Float] {
        let far = mode != .walk
        switch self {
        case .meters: return far ? [1, 2, 3, 5, 7, 10] : [1, 1.5, 2, 3, 4, 5]
        case .feet: return (far ? [3, 7, 10, 16, 23, 33] : [3, 5, 7, 10, 13, 16]).map { $0 / Units.feetPerMeter }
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

/// What the app is helping with right now. Each mode answers one question, and stays quiet
/// when the answer is "nothing to worry about".
enum ScanMode: String, CaseIterable, Identifiable {
    /// "Can I keep walking this way?" Obstacles in your path only, plus people and moving things.
    case walk
    /// "What's around me?" Every recognized object gets announced and a tone (the original mode).
    case explore
    /// "Where is the thing I want?" A homing beacon for one kind of object; everything else is silent.
    case find
    /// "What am I pointing at?" A cane-like tick for whatever is under the crosshair; tap to hear what it is.
    case point

    var id: String { rawValue }

    var defaultRange: Float {
        switch self {
        case .walk: return 3
        case .explore: return 5
        case .find: return 10
        case .point: return 10
        }
    }

    /// One line shown under the mode name; the full description expands on demand.
    var tagline: String {
        switch self {
        case .walk: return "Getting around safely"
        case .explore: return "Learn what's around you"
        case .find: return "Locate one kind of object"
        case .point: return "Measure what the crosshair is on"
        }
    }

    var title: String {
        switch self {
        case .walk: return "Walk"
        case .explore: return "Explore"
        case .find: return "Find"
        case .point: return "Point"
        }
    }

    var icon: String {
        switch self {
        case .walk: return "figure.walk"
        case .explore: return "sparkle.magnifyingglass"
        case .find: return "scope"
        case .point: return "hand.point.up.left.fill"
        }
    }

    var detail: String {
        switch self {
        case .walk: return "For getting around. Quiet while your path is clear. Ticks when something is in your way, chimes toward a doorway or opening when you're blocked, and warns about drops and stairs. Shows everything it recognizes but only names people, animals and vehicles."
        case .explore: return "For learning a space. Names everything it recognizes as it comes into range, plays a tone for the nearest object and a tick for obstacles, and warns about drops."
        case .find: return "For locating one thing. Pick what to look for; the model ignores everything else, so only that is boxed. A beacon plays from its direction and speeds up as you get closer. If it's out of view, Describe says where you last saw it."
        case .point: return "For measuring. The object model only looks at the middle of the view and only boxes what's under the crosshair. A tick speeds up as the surface gets closer, like a cane. Describe says what it is and how far."
        }
    }
}

/// Things the object model can recognize that are worth searching for, using friendly names.
enum FindTargets {
    static let all = [
        "person", "chair", "couch", "table", "bed", "toilet", "sink", "refrigerator", "microwave", "oven",
        "TV", "laptop", "phone", "keyboard", "book", "cup", "bottle", "bowl", "backpack", "handbag",
        "suitcase", "plant", "bench", "dog", "cat", "car", "bicycle",
    ]
}

/// User preferences, persisted to UserDefaults. Read on the main thread.
@Observable
final class AppSettings {
    @ObservationIgnored private let defaults = UserDefaults.standard

    /// Maximum distance (meters) at which things are reported. Each mode keeps its own.
    var range: Float { didSet { defaults.set(range, forKey: "range.\(mode.rawValue)") } }
    var unit: DistanceUnit {
        didSet {
            defaults.set(unit.rawValue, forKey: "unit")
            range = Self.snap(range, unit.rangePresets(for: mode))
        }
    }
    var rangePresets: [Float] { unit.rangePresets(for: mode) }

    private static func snap(_ value: Float, _ presets: [Float]) -> Float {
        presets.min(by: { abs($0 - value) < abs($1 - value) }) ?? value
    }

    private static func savedRange(_ mode: ScanMode, _ unit: DistanceUnit) -> Float {
        let d = UserDefaults.standard
        let key = "range.\(mode.rawValue)"
        let value = d.object(forKey: key) == nil ? mode.defaultRange : d.float(forKey: key)
        return snap(value, unit.rangePresets(for: mode))
    }
    var mode: ScanMode {
        didSet {
            defaults.set(mode.rawValue, forKey: "mode")
            range = Self.savedRange(mode, unit)
        }
    }
    /// Friendly label searched for in Find mode.
    var findTarget: String { didSet { defaults.set(findTarget, forKey: "findTarget") } }
    /// Walk mode: chime from the direction of a doorway/opening when the path ahead is blocked.
    var gapChime: Bool { didSet { defaults.set(gapChime, forKey: "gapChime") } }
    /// Walk & Explore: warn when the floor drops away ahead (stairs, curbs).
    var dropWarnings: Bool { didSet { defaults.set(dropWarnings, forKey: "dropWarnings") } }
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
        let savedMode = ScanMode(rawValue: d.string(forKey: "mode") ?? "") ?? .walk
        mode = savedMode
        range = Self.savedRange(savedMode, savedUnit)
        findTarget = d.string(forKey: "findTarget") ?? "chair"
        gapChime = bool("gapChime", true)
        dropWarnings = bool("dropWarnings", true)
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
