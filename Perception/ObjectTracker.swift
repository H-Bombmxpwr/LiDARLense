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

    /// Frames an object must be seen before it is reported (filters one-frame false positives).
    private let minHits = 2
    /// Seconds an object may go unseen before it is dropped.
    private let maxAge: Double = 0.9

    func reset() {
        tracks.removeAll()
    }

    /// `minHits` overrides how many frames something must be seen before it's reported.
    func update(with detections: [FrameDetection], at time: Double, minHits: Int? = nil) -> [TrackedObject] {
        let minHits = minHits ?? self.minHits
        var unmatched = Array(detections.indices)
        var matchedTracks = Set<Int>()

        // Greedy matching by IoU, best pairs first.
        var pairs: [(track: Int, det: Int, iou: CGFloat)] = []
        for (ti, track) in tracks.enumerated() {
            for (di, det) in detections.enumerated() where det.label == track.label {
                let overlap = iou(track.viewRect, det.viewRect)
                if overlap > 0.25 { pairs.append((ti, di, overlap)) }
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
            track.lastSeen = time
            track.hits += 1
            tracks[pair.track] = track
        }

        for di in unmatched {
            let det = detections[di]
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
        return tracks.filter { $0.hits >= minHits }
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
