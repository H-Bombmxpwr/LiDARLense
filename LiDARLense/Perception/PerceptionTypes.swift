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
    /// Where it is in ARKit world space (meters), used to remember objects after they leave view.
    var worldPosition: SIMD3<Float>?

    /// Radians, negative = left.
    var azimuth: Float { atan2(direction.x, -direction.z) }
}

/// The nearest physical surface in the walking corridor, from raw LiDAR depth.
struct Obstacle: Equatable {
    var distance: Float
    var direction: SIMD3<Float>
    var azimuth: Float { atan2(direction.x, -direction.z) }

    /// Smooths small jitter, follows approaching things faster than receding ones, and jumps
    /// straight to something that's clearly a different surface.
    func blended(toward new: Obstacle) -> Obstacle {
        guard abs(new.distance - distance) < 0.8 else { return new }
        let alpha: Float = new.distance < distance ? 0.6 : 0.35
        return Obstacle(distance: distance + (new.distance - distance) * alpha,
                        direction: simd_normalize(simd_mix(direction, new.direction, SIMD3(repeating: 0.4))))
    }
}

/// Turns a flickering measurement into a steady one: it must be present for `confirm` seconds before
/// it counts, and its last value is held through gaps of up to `release` seconds.
struct Latch<Value> {
    let confirm: Double
    let release: Double
    private var value: Value?
    private var since: Double?
    private var lastSeen = 0.0
    private var confirmed = false

    init(confirm: Double, release: Double) {
        self.confirm = confirm
        self.release = release
    }

    mutating func reset() {
        value = nil
        since = nil
        confirmed = false
    }

    /// `blend` combines the held value with the new one; without it the new value is used as is.
    mutating func update(_ new: Value?, at time: Double, blend: (Value, Value) -> Value = { $1 }) -> Value? {
        if let new {
            value = value.map { blend($0, new) } ?? new
            lastSeen = time
            let start = since ?? time
            since = start
            if time - start >= confirm { confirmed = true }
        } else if !confirmed || time - lastSeen > release {
            reset()
        }
        return confirmed ? value : nil
    }
}

struct PerceptionSnapshot {
    static let sectorCount = 5

    var objects: [TrackedObject] = []
    /// Nearest obstacle distance per horizontal sector, left → right (nil = nothing in range).
    var sectors: [Float?] = Array(repeating: nil, count: sectorCount)
    var nearestObstacle: Obstacle?
    /// Distance to whatever is at the exact center of the screen.
    var centerDistance: Float?
    /// Finer free-space profile for finding gaps: nearest obstacle per column, left → right, over the
    /// same field of view as `sectors` (nil = open as far as we look).
    var columns: [Float?] = []
    /// Horizontal distance to where the floor drops away (stairs down, curb, ledge) in your path.
    var drop: Float?
    /// World → listener transform for this frame, to say where remembered objects are relative to you.
    var worldToListener: simd_float4x4 = matrix_identity_float4x4
    var timestamp: Double = 0

    static let columnCount = 15
    /// Half the horizontal field of view the sectors and columns cover, in radians.
    static let halfFOV: Float = 0.45

    /// Walk mode: when the path straight ahead is blocked, the azimuth of the nearest-to-center opening
    /// wide enough to walk through (≈ 0.6 m), or nil if there's none or the path isn't blocked.
    func opening(range: Float) -> Float? {
        let n = columns.count
        guard n >= 5 else { return nil }
        let mid = n / 2
        // "Blocked" = the middle three columns all have something within the closer 60% of range.
        let center = columns[(mid - 1)...(mid + 1)].map { $0 ?? .infinity }
        guard let blocked = center.max(), blocked < range * 0.6 else { return nil }

        let colWidth = 2 * Self.halfFOV / Float(n)
        func isOpen(_ d: Float?) -> Bool { (d ?? .infinity) > blocked + 0.6 }
        var best: (azimuth: Float, offCenter: Float)?
        var i = 0
        while i < n {
            guard isOpen(columns[i]) else { i += 1; continue }
            var j = i
            while j + 1 < n, isOpen(columns[j + 1]) { j += 1 }
            let angle = Float(j - i + 1) * colWidth
            let touchesEdge = i == 0 || j == n - 1 // may continue beyond what the camera sees
            if angle * blocked >= 0.6 || (touchesEdge && angle * blocked >= 0.35) {
                let az = -Self.halfFOV + (Float(i + j + 1) / 2) * colWidth
                if abs(az) < (best?.offCenter ?? .infinity) { best = (az, abs(az)) }
            }
            i = j + 1
        }
        return best?.azimuth
    }
}

/// Where the app last saw each object this session, in world space. Cleared when scanning stops,
/// because ARKit's world origin resets every time a session starts.
final class ObjectMemory {
    struct Item {
        var label: String
        var position: SIMD3<Float>
        var lastSeen: Double
    }

    private(set) var items: [Item] = []

    func reset() { items.removeAll() }

    func record(_ objects: [TrackedObject], at time: Double) {
        for object in objects {
            guard let p = object.worldPosition else { continue }
            if let i = items.firstIndex(where: { $0.label == object.label && simd_distance($0.position, p) < 0.8 }) {
                items[i].position = simd_mix(items[i].position, p, SIMD3(repeating: 0.3))
                items[i].lastSeen = time
            } else {
                items.append(Item(label: object.label, position: p, lastSeen: time))
            }
        }
        if items.count > 300 { items.removeFirst(items.count - 300) }
    }

    /// The nearest remembered instance of a label, relative to the listener now.
    func locate(_ label: String, worldToListener: simd_float4x4) -> (distance: Float, azimuth: Float, lastSeen: Double)? {
        items.filter { $0.label == label }
            .map { item -> (Float, Float, Double) in
                let p = worldToListener * SIMD4(item.position, 1)
                return ((p.x * p.x + p.z * p.z).squareRoot(), atan2(p.x, -p.z), item.lastSeen)
            }
            .min { $0.0 < $1.0 }
            .map { (distance: $0.0, azimuth: $0.1, lastSeen: $0.2) }
    }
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
