import ARKit
import simd

/// Converts between the camera image, 3D camera space, world space and "listener space".
///
/// Coordinate systems used throughout the app:
/// - **raw normalized**: (0...1) coordinates in `ARFrame.capturedImage` / the depth map, which are
///   in the sensor's native landscape orientation, top-left origin.
/// - **upright normalized**: the same image rotated for a portrait phone (what Vision sees with `.right`).
/// - **listener space**: meters relative to the phone held in portrait; x right, y up, -z straight ahead.
///   This is what the spatial audio engine consumes, so "right of the phone" sounds in the right ear.
struct CameraGeometry {
    let fx: Float, fy: Float, cx: Float, cy: Float
    let imageWidth: Float, imageHeight: Float
    let cameraToWorld: simd_float4x4
    let cameraToListener: simd_float4x4
    let cameraPosition: SIMD3<Float>

    init(frame: ARFrame) {
        let camera = frame.camera
        let k = camera.intrinsics
        fx = k[0][0]; fy = k[1][1]; cx = k[2][0]; cy = k[2][1]
        imageWidth = Float(camera.imageResolution.width)
        imageHeight = Float(camera.imageResolution.height)
        cameraToWorld = camera.transform
        cameraToListener = camera.viewMatrix(for: .portrait) * camera.transform
        let t = camera.transform.columns.3
        cameraPosition = SIMD3(t.x, t.y, t.z)
    }

    /// Back-projects a raw-normalized image point at the given z-depth into ARKit camera space.
    func cameraPoint(rawX: Float, rawY: Float, depth: Float) -> SIMD3<Float> {
        let px = rawX * imageWidth
        let py = rawY * imageHeight
        return SIMD3((px - cx) / fx * depth, -(py - cy) / fy * depth, -depth)
    }

    func world(_ cameraPoint: SIMD3<Float>) -> SIMD3<Float> {
        let w = cameraToWorld * SIMD4(cameraPoint, 1)
        return SIMD3(w.x, w.y, w.z)
    }

    func listener(_ cameraPoint: SIMD3<Float>) -> SIMD3<Float> {
        let l = cameraToListener * SIMD4(cameraPoint, 1)
        return SIMD3(l.x, l.y, l.z)
    }

    /// Where a world point lands in the raw-normalized image, or nil when it's behind the camera.
    func project(world p: SIMD3<Float>) -> CGPoint? {
        let c = cameraToWorld.inverse * SIMD4(p, 1)
        guard c.z < -0.05 else { return nil }
        return CGPoint(x: CGFloat((cx + fx * c.x / -c.z) / imageWidth),
                       y: CGFloat((cy - fy * c.y / -c.z) / imageHeight))
    }

    /// Unit vector (listener space) toward a world point.
    func listenerDirection(world p: SIMD3<Float>) -> SIMD3<Float> {
        let l = cameraToListener * (cameraToWorld.inverse * SIMD4(p, 1))
        return simd_normalize(SIMD3(l.x, l.y, l.z))
    }

    /// Unit vector (listener space) pointing through a raw-normalized image point.
    func listenerDirection(rawX: Float, rawY: Float) -> SIMD3<Float> {
        simd_normalize(listener(cameraPoint(rawX: rawX, rawY: rawY, depth: 1)))
    }

    /// Converts a Vision bounding box (upright image, bottom-left origin) to raw-normalized image space.
    static func rawRect(fromVisionBox box: CGRect) -> CGRect {
        // Upright, top-left origin.
        let upright = CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
        // For `.right` orientation: rawX = uprightY, rawY = 1 - uprightX.
        return CGRect(x: upright.minY, y: 1 - upright.maxX, width: upright.height, height: upright.width)
    }
}

/// Read-only view of a LiDAR depth map plus its confidence map, valid only inside `DepthSampler.with`.
struct DepthSampler {
    let width: Int
    let height: Int
    private let depth: UnsafePointer<Float32>
    private let depthRowStride: Int
    private let confidence: UnsafePointer<UInt8>?
    private let confidenceRowStride: Int

    /// Locks the depth buffers for the duration of `body`.
    static func with<T>(_ data: ARDepthData, _ body: (DepthSampler) -> T) -> T? {
        let depthMap = data.depthMap
        CVPixelBufferLockBaseAddress(depthMap, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(depthMap, .readOnly) }
        guard let depthBase = CVPixelBufferGetBaseAddress(depthMap) else { return nil }

        var confBase: UnsafeMutableRawPointer?
        var confStride = 0
        if let conf = data.confidenceMap {
            CVPixelBufferLockBaseAddress(conf, .readOnly)
            confBase = CVPixelBufferGetBaseAddress(conf)
            confStride = CVPixelBufferGetBytesPerRow(conf)
        }
        defer { if let conf = data.confidenceMap { CVPixelBufferUnlockBaseAddress(conf, .readOnly) } }

        let sampler = DepthSampler(
            width: CVPixelBufferGetWidth(depthMap),
            height: CVPixelBufferGetHeight(depthMap),
            depth: UnsafePointer(depthBase.assumingMemoryBound(to: Float32.self)),
            depthRowStride: CVPixelBufferGetBytesPerRow(depthMap) / MemoryLayout<Float32>.stride,
            confidence: confBase.map { UnsafePointer($0.assumingMemoryBound(to: UInt8.self)) },
            confidenceRowStride: confStride
        )
        return body(sampler)
    }

    /// Depth in meters at a pixel, or nil if invalid / below the requested confidence (0 low, 1 medium, 2 high).
    @inline(__always)
    func depth(x: Int, y: Int, minConfidence: UInt8 = 1) -> Float? {
        if let confidence, confidence[y * confidenceRowStride + x] < minConfidence { return nil }
        let d = depth[y * depthRowStride + x]
        return d > 0.05 && d.isFinite ? d : nil
    }

    /// A robust "front surface" depth inside a raw-normalized rect: a low percentile of valid samples,
    /// which favors the object over background that leaks into the bounding box.
    func robustDepth(in rect: CGRect, percentile: Float = 0.3, maxSamples: Int = 600) -> Float? {
        let x0 = max(0, Int(rect.minX * CGFloat(width))), x1 = min(width - 1, Int(rect.maxX * CGFloat(width)))
        let y0 = max(0, Int(rect.minY * CGFloat(height))), y1 = min(height - 1, Int(rect.maxY * CGFloat(height)))
        guard x1 >= x0, y1 >= y0 else { return nil }

        let area = (x1 - x0 + 1) * (y1 - y0 + 1)
        let step = max(1, Int(Float(area / maxSamples).squareRoot()))

        func collect(minConfidence: UInt8) -> [Float] {
            var values: [Float] = []
            values.reserveCapacity(min(area, maxSamples * 2))
            for y in stride(from: y0, through: y1, by: step) {
                for x in stride(from: x0, through: x1, by: step) {
                    if let d = depth(x: x, y: y, minConfidence: minConfidence) { values.append(d) }
                }
            }
            return values
        }

        var values = collect(minConfidence: 1)
        if values.count < 4 { values = collect(minConfidence: 0) }
        guard !values.isEmpty else { return nil }
        values.sort()
        return values[min(values.count - 1, Int(Float(values.count) * percentile))]
    }
}
