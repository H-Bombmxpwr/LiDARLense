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
            config.computeUnits = .all // Neural Engine when available
            let mlModel = try MLModel(contentsOf: url, configuration: config)
            let vnModel = try VNCoreMLModel(for: mlModel)
            return ObjectDetector(modelName: name, model: vnModel)
        }
        throw ObjectDetectorError.missing
    }

    /// Runs detection synchronously on a portrait-held phone's camera image.
    func detect(in pixelBuffer: CVPixelBuffer) -> [VNRecognizedObjectObservation] {
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .right, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return []
        }
        return request.results as? [VNRecognizedObjectObservation] ?? []
    }
}

enum ObjectDetectorError: Error {
    case missing
}
