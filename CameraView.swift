import SwiftUI
import ARKit
import SceneKit
import AVFoundation

struct CameraView: UIViewControllerRepresentable {
    @Binding var showObjectDetection: Bool
    @Binding var useFeet: Bool
    @Binding var flashOn: Bool

    func makeCoordinator() -> Coordinator {
        return Coordinator(parent: self)
    }

    func makeUIViewController(context: Context) -> UIViewController {
        let viewController = UIViewController()
        let arView = ARSCNView(frame: viewController.view.bounds)
        arView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        arView.delegate = context.coordinator
        arView.session.delegate = context.coordinator
        arView.scene = SCNScene()

        let pinchGesture = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(context.coordinator.handlePinch(_:)))
        arView.addGestureRecognizer(pinchGesture)

        viewController.view.addSubview(arView)

        let configuration = ARWorldTrackingConfiguration()
        if ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) {
            configuration.frameSemantics = .sceneDepth
        }
        arView.session.run(configuration, options: [.resetTracking, .removeExistingAnchors])

        context.coordinator.sceneView = arView
        context.coordinator.setupVisionModel()

        return viewController
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {
        context.coordinator.showObjectDetection = showObjectDetection
        context.coordinator.useFeet = useFeet
        context.coordinator.flashOn = flashOn
        context.coordinator.updateObjectDetection()
        context.coordinator.updateFlashSettings()
    }

    class Coordinator: NSObject, ARSCNViewDelegate, ARSessionDelegate {
        var parent: CameraView
        var sceneView: ARSCNView?
        var showObjectDetection: Bool = false
        var useFeet: Bool = false
        var flashOn: Bool = false
        private var request: VNCoreMLRequest?
        private var lastVisionRequestTime = Date()
        private var zoomIndicator: UILabel?
        private var lastPinchTime = Date()
        private var currentZoomLevel: CGFloat = 1.0

        init(parent: CameraView) {
            self.parent = parent
            super.init()
        }

        func setupVisionModel() {
            guard let modelURL = Bundle.main.url(forResource: "YOLOv3", withExtension: "mlmodelc") else {
                print("Failed to load Core ML model")
                return
            }

            do {
                let model = try VNCoreMLModel(for: MLModel(contentsOf: modelURL))
                self.request = VNCoreMLRequest(model: model, completionHandler: visionRequestDidComplete)
                self.request?.imageCropAndScaleOption = .scaleFill
            } catch {
                print("Failed to create VNCoreMLModel: \(error)")
            }
        }

        func session(_ session: ARSession, didUpdate frame: ARFrame) {
            guard showObjectDetection, let sceneView = sceneView else {
                return
            }

            let currentTime = Date()
            guard currentTime.timeIntervalSince(lastVisionRequestTime) > 1 else {
                return
            }

            lastVisionRequestTime = currentTime

            let pixelBuffer = frame.capturedImage
            let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, options: [:])
            do {
                try handler.perform([self.request!])
            } catch {
                print("Failed to perform Core ML request: \(error)")
            }
        }

        func session(_ session: ARSession, didFailWithError error: Error) {
            print("ARSession failed: \(error)")
        }

        func sessionWasInterrupted(_ session: ARSession) {
            print("ARSession was interrupted")
        }

        func sessionInterruptionEnded(_ session: ARSession) {
            session.run(session.configuration!, options: [.resetTracking, .removeExistingAnchors])
        }

        func updateObjectDetection() {
            guard let sceneView = sceneView else { return }
            if !showObjectDetection {
                // Remove all subviews related to object detection
                sceneView.subviews.forEach { subview in
                    if subview is UILabel || subview is UIView {
                        subview.removeFromSuperview()
                    }
                }
            }
        }

        func updateFlashSettings() {
            guard let device = AVCaptureDevice.default(for: .video) else { return }
            do {
                try device.lockForConfiguration()
                device.torchMode = flashOn ? .on : .off
                device.unlockForConfiguration()
            } catch {
                print("Torch could not be used")
            }
        }

        @objc func handlePinch(_ gesture: UIPinchGestureRecognizer) {
            guard let sceneView = sceneView else { return }
            if gesture.state == .changed {
                let scale = gesture.scale
                let newZoomLevel = currentZoomLevel * scale
                if newZoomLevel >= 0.5 && newZoomLevel <= 15.0 {
                    currentZoomLevel = newZoomLevel
                    let camera = sceneView.pointOfView?.camera
                    camera?.orthographicScale = 1.0 / Double(currentZoomLevel)
                    showZoomIndicator(currentZoomLevel)
                }
                gesture.scale = 1.0
                lastPinchTime = Date()
            }
        }

        private func showZoomIndicator(_ zoomLevel: CGFloat) {
            zoomIndicator?.removeFromSuperview()
            zoomIndicator = UILabel(frame: CGRect(x: 20, y: 20, width: 100, height: 40))
            zoomIndicator?.text = String(format: "%.1fx", zoomLevel)
            zoomIndicator?.textColor = .white
            zoomIndicator?.backgroundColor = UIColor.black.withAlphaComponent(0.5)
            zoomIndicator?.textAlignment = .center
            zoomIndicator?.layer.cornerRadius = 5
            zoomIndicator?.layer.masksToBounds = true
            sceneView?.addSubview(zoomIndicator!)

            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                if Date().timeIntervalSince(self.lastPinchTime) >= 1.0 {
                    self.zoomIndicator?.removeFromSuperview()
                }
            }
        }

        private func visionRequestDidComplete(request: VNRequest, error: Error?) {
            if let error = error {
                print("Vision request error: \(error)")
                return
            }

            guard let results = request.results as? [VNRecognizedObjectObservation] else {
                return
            }

            DispatchQueue.main.async {
                // Remove old subviews
                self.sceneView?.subviews.forEach { subview in
                    if subview is UILabel || subview is UIView {
                        subview.removeFromSuperview()
                    }
                }

                // Add new subviews for detections
                for observation in results {
                    let boundingBox = observation.boundingBox
                    let rect = self.boundingBoxRect(boundingBox)
                    let distance = self.getDistanceTo(objectAt: rect)
                    let distanceString = self.formatDistance(distance)
                    
                    let overlay = UIView(frame: rect)
                    overlay.layer.borderColor = UIColor.green.cgColor
                    overlay.layer.borderWidth = 2

                    let label = UILabel(frame: CGRect(x: rect.origin.x, y: rect.origin.y - 40, width: max(rect.width, 150), height: 50))
                    let description = observation.labels.first?.identifier ?? "Unknown"
                    label.numberOfLines = 2
                    label.text = "\(description)\nDistance: \(distanceString)"
                    label.textColor = .green
                    label.backgroundColor = .black
                    label.textAlignment = .center

                    self.sceneView?.addSubview(overlay)
                    self.sceneView?.addSubview(label)
                }
            }
        }

        private func boundingBoxRect(_ boundingBox: CGRect) -> CGRect {
            guard let sceneView = sceneView else { return .zero }
            let width = sceneView.bounds.width
            let height = sceneView.bounds.height

            let x = boundingBox.origin.x * width
            let y = (1 - boundingBox.origin.y - boundingBox.height) * height
            let w = boundingBox.width * width
            let h = boundingBox.height * height

            return CGRect(x: x, y: y, width: w, height: h)
        }

        private func getDistanceTo(objectAt rect: CGRect) -> Float {
            guard let sceneView = sceneView else { return 0 }
            let midX = rect.midX
            let midY = rect.midY

            let hitTestResults = sceneView.hitTest(CGPoint(x: midX, y: midY), types: [.featurePoint])
            if let result = hitTestResults.first {
                return Float(result.distance)
            } else {
                return 0
            }
        }

        private func formatDistance(_ distance: Float) -> String {
            if useFeet {
                let distanceInFeet = distance * 3.28084
                return String(format: "%.2f ft", distanceInFeet)
            } else {
                return String(format: "%.2f m", distance)
            }
        }
    }
}

extension UIImage {
    convenience init?(pixelBuffer: CVPixelBuffer) {
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        let context = CIContext()
        if let cgImage = context.createCGImage(ciImage, from: ciImage.extent) {
            self.init(cgImage: cgImage)
        } else {
            return nil
        }
    }
}
