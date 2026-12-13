import ARKit
import Vision

struct PerceptionConfig {
    var range: Float = 3
    var minConfidence: Float = 0.45
    /// Run the object recognizer. Off in Point mode, which only needs depth.
    var detectObjects = true
    /// Size of the on-screen camera view, needed to map image coordinates to the screen.
    var viewportSize = CGSize(width: 390, height: 844)
}

/// Runs the AR session and turns each camera frame into a `PerceptionSnapshot`:
/// recognized objects with LiDAR distances, plus a depth-only obstacle scan that works for
/// anything (walls, doors, boxes) whether or not the model recognizes it.
///
/// All heavy work happens off the main thread; snapshots are delivered on the main queue.
final class PerceptionEngine: NSObject, ARSessionDelegate {
    let session = ARSession()
    let hasLiDAR = ARWorldTrackingConfiguration.supportsFrameSemantics(.smoothedSceneDepth)

    var onSnapshot: ((PerceptionSnapshot) -> Void)?
    var onTrackingStatus: ((TrackingStatus) -> Void)?
    var onModelStatus: ((ModelStatus) -> Void)?

    private let delegateQueue = DispatchQueue(label: "lidarlense.ar-delegate", qos: .userInteractive)
    private let workQueue = DispatchQueue(label: "lidarlense.perception", qos: .userInitiated)

    private let lock = NSLock()
    private var configStorage = PerceptionConfig()
    private var busy = false
    private var lastProcessed: TimeInterval = 0
    /// ~10 Hz is plenty for walking speed and keeps the phone cool.
    private let minFrameInterval: TimeInterval = 1.0 / 10.0

    // workQueue only
    private var detector: ObjectDetector?
    private let tracker = ObjectTracker()

    var config: PerceptionConfig {
        get { lock.withLock { configStorage } }
        set { lock.withLock { configStorage = newValue } }
    }

    override init() {
        super.init()
        session.delegate = self
        session.delegateQueue = delegateQueue
        loadModel()
    }

    // MARK: - Lifecycle

    func start() {
        guard ARWorldTrackingConfiguration.isSupported else {
            report(.unavailable("This device doesn't support AR world tracking."))
            return
        }
        let configuration = ARWorldTrackingConfiguration()
        if hasLiDAR {
            configuration.frameSemantics.insert(.smoothedSceneDepth)
        }
        configuration.planeDetection = [.horizontal] // used to find the floor
        configuration.environmentTexturing = .none
        report(.starting)
        session.run(configuration, options: [.resetTracking, .removeExistingAnchors])
    }

    func pause() {
        session.pause()
        workQueue.async { [tracker] in tracker.reset() }
    }

    /// Turns the flashlight on or off. Returns false when the device has no usable torch.
    @discardableResult
    func setTorch(_ on: Bool) -> Bool {
        guard let device = ARWorldTrackingConfiguration.configurableCaptureDeviceForPrimaryCamera,
              device.hasTorch else { return false }
        do {
            try device.lockForConfiguration()
            device.torchMode = on ? .on : .off
            device.unlockForConfiguration()
            return true
        } catch {
            return false
        }
    }

    private func loadModel() {
        workQueue.async { [weak self] in
            let status: ModelStatus
            do {
                let detector = try ObjectDetector.load()
                self?.detector = detector
                status = .ready(detector.modelName)
            } catch ObjectDetectorError.missing {
                status = .missing
            } catch {
                status = .failed(error.localizedDescription)
            }
            DispatchQueue.main.async { self?.onModelStatus?(status) }
        }
    }

    private func report(_ status: TrackingStatus) {
        DispatchQueue.main.async { [weak self] in self?.onTrackingStatus?(status) }
    }

    // MARK: - ARSessionDelegate

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        let timestamp = frame.timestamp
        let shouldProcess: Bool = lock.withLock {
            guard !busy, timestamp - lastProcessed >= minFrameInterval else { return false }
            busy = true
            lastProcessed = timestamp
            return true
        }
        guard shouldProcess else { return }

        workQueue.async { [weak self] in
            guard let self else { return }
            let snapshot = self.process(frame)
            self.lock.withLock { self.busy = false }
            DispatchQueue.main.async { self.onSnapshot?(snapshot) }
        }
    }

    func session(_ session: ARSession, cameraDidChangeTrackingState camera: ARCamera) {
        switch camera.trackingState {
        case .normal:
            report(.normal)
        case .notAvailable:
            report(.unavailable("Camera tracking isn't available right now."))
        case .limited(let reason):
            switch reason {
            case .initializing: report(.limited("Getting ready. Hold the phone upright and move it slowly."))
            case .excessiveMotion: report(.limited("Moving too fast. Slow down a little."))
            case .insufficientFeatures: report(.limited("Too dark or too plain to see. Try the light."))
            case .relocalizing: report(.limited("Re-orienting…"))
            @unknown default: report(.limited("Tracking is limited."))
            }
        }
    }

    func session(_ session: ARSession, didFailWithError error: Error) {
        if let arError = error as? ARError, arError.code == .cameraUnauthorized {
            report(.unavailable("Camera access is off. Turn it on in Settings › LiDARLense."))
        } else {
            report(.unavailable(error.localizedDescription))
        }
    }

    func sessionWasInterrupted(_ session: ARSession) {
        report(.limited("Paused."))
    }

    func sessionInterruptionEnded(_ session: ARSession) {
        DispatchQueue.main.async { [weak self] in self?.start() }
    }

    // MARK: - Frame processing (workQueue)

    private func process(_ frame: ARFrame) -> PerceptionSnapshot {
        let cfg = config
        let geometry = CameraGeometry(frame: frame)
        let display = frame.displayTransform(for: .portrait, viewportSize: cfg.viewportSize)
        let depthData = frame.smoothedSceneDepth ?? frame.sceneDepth

        var snapshot = PerceptionSnapshot()
        snapshot.timestamp = frame.timestamp
        snapshot.worldToListener = frame.camera.viewMatrix(for: .portrait)

        // 1. Recognize objects (no depth needed yet).
        let observations: [VNRecognizedObjectObservation] = cfg.detectObjects ? (detector?.detect(in: frame.capturedImage) ?? []) : []
        var candidates: [(label: String, confidence: Float, raw: CGRect)] = []
        for observation in observations {
            guard let top = observation.labels.first, top.confidence >= cfg.minConfidence else { continue }
            candidates.append((Labels.friendly(top.identifier), top.confidence, CameraGeometry.rawRect(fromVisionBox: observation.boundingBox)))
        }

        // 2. Measure everything against the LiDAR depth map.
        var detections: [FrameDetection] = []
        let floor = floorHeight(in: frame, cameraY: geometry.cameraPosition.y)
        let floorY = floor.y

        let measured: Void? = depthData.flatMap { data in
            DepthSampler.with(data) { sampler in
                let scan = scanObstacles(sampler, geometry: geometry, floorY: floorY, floorIsReal: floor.detected, range: cfg.range)
                snapshot.sectors = scan.sectors
                snapshot.columns = scan.columns
                snapshot.nearestObstacle = scan.nearest
                snapshot.drop = scan.drop

                if let z = sampler.robustDepth(in: CGRect(x: 0.47, y: 0.47, width: 0.06, height: 0.06), percentile: 0.5) {
                    snapshot.centerDistance = simd_length(geometry.cameraPoint(rawX: 0.5, rawY: 0.5, depth: z))
                }

                for c in candidates {
                    let cx = Float(c.raw.midX), cy = Float(c.raw.midY)
                    // Sample the middle of the box, where the object (not the background) usually is.
                    let inner = c.raw.insetBy(dx: c.raw.width * 0.25, dy: c.raw.height * 0.25)
                    let point = sampler.robustDepth(in: inner).map { geometry.cameraPoint(rawX: cx, rawY: cy, depth: $0) }
                    detections.append(FrameDetection(
                        label: c.label,
                        confidence: c.confidence,
                        viewRect: c.raw.applying(display),
                        distance: point.map(simd_length),
                        direction: geometry.listenerDirection(rawX: cx, rawY: cy),
                        worldPosition: point.map(geometry.world)
                    ))
                }
            }
        }

        // No LiDAR (or depth not ready yet): fall back to ARKit raycasts against estimated surfaces.
        if measured == nil {
            snapshot.centerDistance = raycastDistance(frame, rawX: 0.5, rawY: 0.5, geometry: geometry)
            for c in candidates {
                let cx = Float(c.raw.midX), cy = Float(c.raw.midY)
                let hit = raycastPoint(frame, rawX: cx, rawY: cy)
                detections.append(FrameDetection(
                    label: c.label,
                    confidence: c.confidence,
                    viewRect: c.raw.applying(display),
                    distance: hit.map { simd_distance($0, geometry.cameraPosition) },
                    direction: geometry.listenerDirection(rawX: cx, rawY: cy),
                    worldPosition: hit
                ))
            }
        }

        snapshot.objects = tracker.update(with: detections, at: frame.timestamp)
            .sorted { ($0.distance ?? .infinity) < ($1.distance ?? .infinity) }
        return snapshot
    }

    /// One pass over the depth map that finds:
    /// - the nearest surface per sector/column that is tall enough to trip over or walk into
    ///   (above the floor, below head height), for the obstacle tick, the on-screen bar and gap finding;
    /// - where the floor drops away in a strip straight ahead (stairs down, curbs, ledges).
    private func scanObstacles(
        _ sampler: DepthSampler,
        geometry g: CameraGeometry,
        floorY: Float,
        floorIsReal: Bool,
        range: Float
    ) -> (sectors: [Float?], columns: [Float?], nearest: Obstacle?, drop: Float?) {
        let sectorCount = PerceptionSnapshot.sectorCount
        let columnCount = PerceptionSnapshot.columnCount
        let halfFOV = PerceptionSnapshot.halfFOV
        var buckets = Array(repeating: [(distance: Float, point: SIMD3<Float>)](), count: sectorCount)
        var columnHits = Array(repeating: [Float](), count: columnCount)

        let minHeight = floorY + 0.12
        let maxHeight = g.cameraPosition.y + 0.6
        let scaleX = g.imageWidth / Float(sampler.width)
        let scaleY = g.imageHeight / Float(sampler.height)
        let step = 3

        // Drop scan: a 70 cm-wide strip along the direction the camera faces, flattened to the floor,
        // split into 20 cm bins from 0.4 m to 3 m.
        let forward3 = -SIMD3(g.cameraToWorld.columns.2.x, 0, g.cameraToWorld.columns.2.z)
        let flatLength = simd_length(forward3)
        let heading = flatLength > 0.2 ? forward3 / flatLength : nil // nil when pointing at the floor/ceiling
        let right = heading.map { SIMD3(-$0.z, 0, $0.x) }
        let binSize: Float = 0.2, binStart: Float = 0.4, binCount = 13
        var floorBins = Array(repeating: 0, count: binCount)
        var belowBins = Array(repeating: 0, count: binCount)
        let scanDepth = max(range + 1, 3.5)

        for y in stride(from: 0, to: sampler.height, by: step) {
            let ny = -((Float(y) + 0.5) * scaleY - g.cy) / g.fy
            for x in stride(from: 0, to: sampler.width, by: step) {
                guard let d = sampler.depth(x: x, y: y), d < scanDepth else { continue }
                let nx = ((Float(x) + 0.5) * scaleX - g.cx) / g.fx
                let cameraPoint = SIMD4<Float>(nx * d, ny * d, -d, 1)
                let world = g.cameraToWorld * cameraPoint

                if floorIsReal, let heading, let right {
                    let rel = SIMD3(world.x, world.y, world.z) - g.cameraPosition
                    let fwd = simd_dot(rel, heading)
                    if abs(simd_dot(rel, right)) < 0.35, fwd >= binStart {
                        let bin = Int((fwd - binStart) / binSize)
                        if bin < binCount {
                            if abs(world.y - floorY) < 0.07 { floorBins[bin] += 1 }
                            else if world.y < floorY - 0.15 { belowBins[bin] += 1 }
                        }
                    }
                }

                guard d < range + 1, world.y > minHeight, world.y < maxHeight else { continue }
                let p = g.cameraToListener * cameraPoint
                guard p.z < 0 else { continue }
                let horizontal = (p.x * p.x + p.z * p.z).squareRoot()
                guard horizontal > 0.15, horizontal <= range + 1 else { continue }

                let azimuth = atan2(p.x, -p.z)
                let unit = (azimuth + halfFOV) / (2 * halfFOV)
                let column = min(columnCount - 1, max(0, Int(unit * Float(columnCount))))
                columnHits[column].append(horizontal)
                guard horizontal <= range else { continue }
                let index = min(sectorCount - 1, max(0, Int(unit * Float(sectorCount))))
                buckets[index].append((horizontal, SIMD3(p.x, p.y, p.z)))
            }
        }

        var sectors: [Float?] = Array(repeating: nil, count: sectorCount)
        var nearest: Obstacle?
        for (i, bucket) in buckets.enumerated() where bucket.count >= 4 {
            // Skip the very closest couple of samples to reject LiDAR speckle noise.
            let sorted = bucket.sorted { $0.distance < $1.distance }
            let pick = sorted[min(sorted.count - 1, max(2, sorted.count / 40))]
            sectors[i] = pick.distance
            // Only the middle sectors (the path you are walking) count as "the" obstacle;
            // the outer ones just feed the on-screen bar.
            let inWalkingPath = i > 0 && i < sectorCount - 1
            if inWalkingPath, pick.distance < (nearest?.distance ?? .infinity) {
                nearest = Obstacle(distance: pick.distance, direction: simd_normalize(pick.point))
            }
        }

        let columns: [Float?] = columnHits.map { hits in
            guard hits.count >= 3 else { return nil }
            let sorted = hits.sorted()
            return sorted[min(sorted.count - 1, max(1, sorted.count / 30))]
        }

        // A drop: walking outward, we've been seeing floor, then a bin is mostly below the floor.
        var drop: Float?
        var floorSoFar = 0
        for bin in 0..<binCount {
            if belowBins[bin] >= 6, belowBins[bin] > floorBins[bin] * 2, floorSoFar >= 8 {
                drop = binStart + Float(bin) * binSize
                break
            }
            floorSoFar += floorBins[bin]
        }

        return (sectors, columns, nearest, drop)
    }

    /// Height of the floor in world space: a plane ARKit classified as floor, else the lowest
    /// horizontal plane well below the phone, else a typical hand-held height guess.
    /// `detected` is false when it's only a guess, in which case drop detection is skipped.
    private func floorHeight(in frame: ARFrame, cameraY: Float) -> (y: Float, detected: Bool) {
        var classified: Float?
        var lowest: Float?
        for case let plane as ARPlaneAnchor in frame.anchors where plane.alignment == .horizontal {
            let y = plane.transform.columns.3.y
            guard y < cameraY - 0.3 else { continue }
            if plane.classification == .floor { classified = min(classified ?? y, y) }
            if y < cameraY - 0.9 { lowest = min(lowest ?? y, y) }
        }
        if let y = classified ?? lowest { return (y, true) }
        return (cameraY - 1.25, false)
    }

    private func raycastDistance(_ frame: ARFrame, rawX: Float, rawY: Float, geometry: CameraGeometry) -> Float? {
        raycastPoint(frame, rawX: rawX, rawY: rawY).map { simd_distance($0, geometry.cameraPosition) }
    }

    private func raycastPoint(_ frame: ARFrame, rawX: Float, rawY: Float) -> SIMD3<Float>? {
        let query = frame.raycastQuery(from: CGPoint(x: CGFloat(rawX), y: CGFloat(rawY)), allowing: .estimatedPlane, alignment: .any)
        guard let hit = session.raycast(query).first else { return nil }
        let p = hit.worldTransform.columns.3
        return SIMD3(p.x, p.y, p.z)
    }
}
