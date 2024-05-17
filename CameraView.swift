import SwiftUI
import ARKit
import SceneKit
import Vision
import AVFoundation

struct CameraView: UIViewControllerRepresentable {
    @Binding var showLiDAROverlay: Bool
    @Binding var showObjectDetection: Bool
    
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
        
        viewController.view.addSubview(arView)
        
        let configuration = ARWorldTrackingConfiguration()
        if ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) {
            configuration.sceneReconstruction = .mesh
        }
        arView.session.run(configuration, options: [.resetTracking, .removeExistingAnchors])
        
        context.coordinator.sceneView = arView
        
        context.coordinator.setupVisionModel()
        
        return viewController
    }
    
    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {
        context.coordinator.showLiDAROverlay = showLiDAROverlay
        context.coordinator.showObjectDetection = showObjectDetection
    }
    
    class Coordinator: NSObject, ARSCNViewDelegate, ARSessionDelegate {
        var parent: CameraView
        var sceneView: ARSCNView?
        var showLiDAROverlay: Bool = false {
            didSet {
                sceneView?.scene.rootNode.childNodes.forEach { node in
                    node.isHidden = !showLiDAROverlay
                }
            }
        }
        var showObjectDetection: Bool = false
        
        private var request: VNCoreMLRequest?
        private var lastVisionRequestTime = Date()
        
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
        
        func renderer(_ renderer: SCNSceneRenderer, didAdd node: SCNNode, for anchor: ARAnchor) {
            guard let meshAnchor = anchor as? ARMeshAnchor else { return }
            let mesh = meshAnchor.geometry
            
            let vertexBuffer = mesh.vertices.buffer.contents()
            let vertexCount = mesh.vertices.count
            let vertexStride = mesh.vertices.stride
            
            var vertices: [SCNVector3] = []
            for i in 0..<vertexCount {
                let offset = vertexStride * i
                let x = vertexBuffer.load(fromByteOffset: offset, as: Float.self)
                let y = vertexBuffer.load(fromByteOffset: offset + MemoryLayout<Float>.stride, as: Float.self)
                let z = vertexBuffer.load(fromByteOffset: offset + 2 * MemoryLayout<Float>.stride, as: Float.self)
                vertices.append(SCNVector3(x, y, z))
            }
            
            let vertexSource = SCNGeometrySource(vertices: vertices)
            let indices: [Int32] = Array(0..<Int32(vertices.count))
            let element = SCNGeometryElement(indices: indices, primitiveType: .triangles)
            
            let geometry = SCNGeometry(sources: [vertexSource], elements: [element])
            let material = SCNMaterial()
            material.diffuse.contents = UIColor.green.withAlphaComponent(0.6)
            geometry.materials = [material]
            
            let meshNode = SCNNode(geometry: geometry)
            meshNode.isHidden = !showLiDAROverlay
            node.addChildNode(meshNode)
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
                    let overlay = UIView(frame: rect)
                    overlay.layer.borderColor = UIColor.green.cgColor
                    overlay.layer.borderWidth = 2
                    
                    let label = UILabel(frame: CGRect(x: rect.origin.x, y: rect.origin.y - 40, width: max(rect.width, 100), height: 20))
                    let description = observation.labels.first?.identifier ?? "Unknown"
                    let confidence = min(observation.confidence * 100, 100)
                    label.text = "\(description): \(confidence)%"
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
