import CoreGraphics
import simd

/// Coarse object families, used to pick a distinct sound for each kind of thing.
enum ObjectCategory: CaseIterable {
    case person, seating, table, vehicle, animal, largeItem, smallItem

    static func from(label: String) -> ObjectCategory {
        switch label {
        case "person": return .person
        case "chair", "couch", "sofa", "bench", "bed", "toilet": return .seating
        case "table", "dining table", "diningtable": return .table
        case "car", "bicycle", "motorcycle", "motorbike", "bus", "truck", "train", "boat", "airplane": return .vehicle
        case "dog", "cat", "bird", "horse", "sheep", "cow", "elephant", "bear", "zebra", "giraffe": return .animal
        case "plant", "potted plant", "pottedplant", "suitcase", "refrigerator", "oven", "sink", "TV", "tv",
             "fire hydrant", "stop sign", "parking meter", "backpack", "umbrella", "microwave":
            return .largeItem
        default: return .smallItem
        }
    }
}

/// A recognized object, smoothed over several frames.
struct TrackedObject: Identifiable, Equatable {
    let id: Int
    var label: String
    var category: ObjectCategory
    var confidence: Float
    /// Bounding box in normalized view coordinates (0...1, top-left origin).
    var viewRect: CGRect
    /// Straight-line distance from the phone in meters, if it could be measured.
    var distance: Float?
    /// Unit vector toward the object in "listener space": x right, y up, -z straight ahead of the phone.
    var direction: SIMD3<Float>
    var firstSeen: Double
    var lastSeen: Double
    var hits: Int

    /// Radians, negative = left.
    var azimuth: Float { atan2(direction.x, -direction.z) }
}

/// The nearest physical surface in the walking corridor, from raw LiDAR depth.
struct Obstacle: Equatable {
    var distance: Float
    var direction: SIMD3<Float>
    var azimuth: Float { atan2(direction.x, -direction.z) }
}

struct PerceptionSnapshot {
    static let sectorCount = 5

    var objects: [TrackedObject] = []
    /// Nearest obstacle distance per horizontal sector, left → right (nil = nothing in range).
    var sectors: [Float?] = Array(repeating: nil, count: sectorCount)
    var nearestObstacle: Obstacle?
    /// Distance to whatever is at the exact center of the screen.
    var centerDistance: Float?
    var timestamp: Double = 0
}

enum TrackingStatus: Equatable {
    case starting
    case normal
    case limited(String)
    case unavailable(String)
}

enum ModelStatus: Equatable {
    case loading
    case ready(String)
    case missing
    case failed(String)
}
