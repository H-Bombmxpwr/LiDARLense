import CoreGraphics
import simd

/// One detection from a single frame, before smoothing.
struct FrameDetection {
    var label: String
    var confidence: Float
    var viewRect: CGRect
    var distance: Float?
    var direction: SIMD3<Float>
    var worldPosition: SIMD3<Float>? = nil
}

/// Matches detections across frames so each real object keeps a stable ID, a smoothed box and a
/// smoothed distance. Stable IDs let the audio keep one voice per object and let speech avoid
/// repeating itself.
final class ObjectTracker {
    private var tracks: [TrackedObject] = []
    private var nextID = 1
    /// Per track: how much evidence there is for each label, so chair/couch flicker settles on one name.
    private var votes: [Int: [String: Float]] = [:]
    private var lastGeometry: CameraGeometry?

    /// Seconds an object may go unseen before it is dropped.
    private let maxAge: Double = 0.9

    func reset() {
        tracks.removeAll()
        votes.removeAll()
        lastGeometry = nil
    }

    /// Objects seen at least `minHits` times (filters one-frame false positives).
    func objects(minHits: Int) -> [TrackedObject] {
        tracks.filter { $0.hits >= minHits }
    }

    /// Shifts every track by how the camera moved since the last call, so boxes, distances and sound
    /// directions stay right between detections.
    func follow(_ geometry: CameraGeometry, display: CGAffineTransform) {
        defer { lastGeometry = geometry }
        guard let old = lastGeometry else { return }
        for i in tracks.indices {
            guard let world = tracks[i].worldPosition,
                  let before = old.project(world: world)?.applying(display),
                  let after = geometry.project(world: world)?.applying(display) else { continue }
            tracks[i].viewRect = tracks[i].viewRect.offsetBy(dx: after.x - before.x, dy: after.y - before.y)
            tracks[i].direction = geometry.listenerDirection(world: world)
            if let d = tracks[i].distance {
                let change = simd_distance(world, geometry.cameraPosition) - simd_distance(world, old.cameraPosition)
                tracks[i].distance = max(0.05, d + change)
            }
        }
    }

    /// Matches one frame's detections to the tracks. Only detections of at least `startConfidence`
    /// can begin a new track; weaker ones just keep an existing one alive.
    func update(with allDetections: [FrameDetection], at time: Double, startConfidence: Float) {
        // The model sometimes gives one object two names; keep the surer one.
        var detections: [FrameDetection] = []
        for det in allDetections.sorted(by: { $0.confidence > $1.confidence })
        where !detections.contains(where: { iou($0.viewRect, det.viewRect) > 0.75 }) {
            detections.append(det)
        }
        var unmatched = Array(detections.indices)
        var matchedTracks = Set<Int>()

        // Greedy matching by IoU, best pairs first.
        var pairs: [(track: Int, det: Int, iou: CGFloat)] = []
        for (ti, track) in tracks.enumerated() {
            for (di, det) in detections.enumerated() {
                let overlap = iou(track.viewRect, det.viewRect)
                // A different name needs a much better overlap to count as the same object.
                if overlap > (det.label == track.label ? 0.25 : 0.6) { pairs.append((ti, di, overlap)) }
            }
        }
        pairs.sort { $0.iou > $1.iou }

        for pair in pairs where !matchedTracks.contains(pair.track) && unmatched.contains(pair.det) {
            matchedTracks.insert(pair.track)
            unmatched.removeAll { $0 == pair.det }
            let det = detections[pair.det]
            var track = tracks[pair.track]

            track.viewRect = lerp(track.viewRect, det.viewRect, 0.6)
            track.direction = simd_normalize(simd_mix(track.direction, det.direction, SIMD3(repeating: 0.5)))
            track.confidence = max(det.confidence, track.confidence * 0.9)
            if let d = det.distance {
                if let old = track.distance {
                    // Follow big jumps quickly (something really moved), smooth small jitter.
                    let alpha: Float = abs(d - old) > 0.75 ? 0.7 : 0.35
                    track.distance = old + (d - old) * alpha
                } else {
                    track.distance = d
                }
            }
            if let w = det.worldPosition {
                track.worldPosition = track.worldPosition.map { simd_mix($0, w, SIMD3(repeating: 0.4)) } ?? w
            }
            var tally = (votes[track.id] ?? [:]).mapValues { $0 * 0.9 }
            tally[det.label, default: 0] += det.confidence
            votes[track.id] = tally
            if det.label != track.label, tally[det.label, default: 0] > tally[track.label, default: 0] * 1.3 {
                track.label = det.label
                track.category = ObjectCategory.from(label: det.label)
            }
            track.lastSeen = time
            track.hits += 1
            tracks[pair.track] = track
        }

        for di in unmatched where detections[di].confidence >= startConfidence {
            let det = detections[di]
            votes[nextID] = [det.label: det.confidence]
            tracks.append(TrackedObject(
                id: nextID,
                label: det.label,
                category: ObjectCategory.from(label: det.label),
                confidence: det.confidence,
                viewRect: det.viewRect,
                distance: det.distance,
                direction: det.direction,
                firstSeen: time,
                lastSeen: time,
                hits: 1,
                worldPosition: det.worldPosition
            ))
            nextID += 1
        }

        tracks.removeAll { time - $0.lastSeen > maxAge }
        let alive = Set(tracks.map(\.id))
        votes = votes.filter { alive.contains($0.key) }
    }

    private func iou(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let inter = a.intersection(b)
        guard !inter.isNull else { return 0 }
        let i = inter.width * inter.height
        let u = a.width * a.height + b.width * b.height - i
        return u > 0 ? i / u : 0
    }

    private func lerp(_ a: CGRect, _ b: CGRect, _ t: CGFloat) -> CGRect {
        CGRect(
            x: a.minX + (b.minX - a.minX) * t,
            y: a.minY + (b.minY - a.minY) * t,
            width: a.width + (b.width - a.width) * t,
            height: a.height + (b.height - a.height) * t
        )
    }
}
