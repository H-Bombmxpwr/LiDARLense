import CoreML
import Vision

/// Wraps the bundled Core ML object detector (YOLO11 by default) behind Vision.
final class ObjectDetector {
    /// Model resources we look for in the app bundle, best first.
    static let candidateModels = ["yolo11s", "yolo11m", "yolo11n", "yolov8s", "yolov8n", "YOLOv3"]

    let modelName: String
    private let request: VNCoreMLRequest

    init(modelName: String, model: VNCoreMLModel) {
        self.modelName = modelName
        request = VNCoreMLRequest(model: model)
        // Matches how the model's boxes map back to the full image without letterbox math.
        request.imageCropAndScaleOption = .scaleFill
    }

    /// Loads the first available model. Throws `ObjectDetectorError.missing` when none is bundled.
    static func load() throws -> ObjectDetector {
        for name in candidateModels {
            guard let url = Bundle.main.url(forResource: name, withExtension: "mlmodelc") else { continue }
            let config = MLModelConfiguration()
            config.computeUnits = .cpuAndNeuralEngine // leaves the GPU to the camera view and runs cooler
            let mlModel = try MLModel(contentsOf: url, configuration: config)
            let vnModel = try VNCoreMLModel(for: mlModel)
            return ObjectDetector(modelName: name, model: vnModel)
        }
        throw ObjectDetectorError.missing
    }

    /// Runs detection synchronously on a portrait-held phone's camera image.
    ///
    /// `regionOfInterest` (upright, normalized, lower-left origin) makes the model look only at that
    /// part of the image. Returned boxes are converted back to full-image coordinates.
    func detect(in pixelBuffer: CVPixelBuffer, regionOfInterest roi: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1)) -> [Detection] {
        request.regionOfInterest = roi
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .right, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return []
        }
        let results = request.results as? [VNRecognizedObjectObservation] ?? []
        return results.compactMap { obs in
            guard let top = obs.labels.first else { return nil }
            // Vision reports boxes relative to the region of interest.
            let b = obs.boundingBox
            let full = CGRect(x: roi.minX + b.minX * roi.width, y: roi.minY + b.minY * roi.height,
                              width: b.width * roi.width, height: b.height * roi.height)
            return Detection(label: top.identifier, confidence: top.confidence, visionBox: full)
        }
    }
}

/// One raw model detection. `visionBox` is upright, normalized, lower-left origin (Vision's convention).
struct Detection {
    var label: String
    var confidence: Float
    var visionBox: CGRect
}

enum ObjectDetectorError: Error {
    case missing
}
