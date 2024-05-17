import SwiftUI
import ARKit
import SceneKit

struct CameraView: UIViewControllerRepresentable {
    @Binding var showLiDAROverlay: Bool
    
    func makeCoordinator() -> Coordinator {
        return Coordinator(parent: self)
    }
    
    func makeUIViewController(context: Context) -> UIViewController {
        let viewController = UIViewController()
        let arView = ARSCNView(frame: viewController.view.bounds)
        arView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        arView.delegate = context.coordinator
        viewController.view.addSubview(arView)
        
        let configuration = ARWorldTrackingConfiguration()
        if ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) {
            configuration.sceneReconstruction = .mesh
        }
        arView.session.run(configuration, options: [.resetTracking, .removeExistingAnchors])
        
        context.coordinator.sceneView = arView
        return viewController
    }
    
    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {
        context.coordinator.showLiDAROverlay = showLiDAROverlay
    }
    
    class Coordinator: NSObject, ARSCNViewDelegate {
        var parent: CameraView
        var sceneView: ARSCNView?
        var showLiDAROverlay: Bool = false {
            didSet {
                sceneView?.scene.rootNode.childNodes.forEach { node in
                    node.isHidden = !showLiDAROverlay
                }
            }
        }
        
        init(parent: CameraView) {
            self.parent = parent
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
        
        func session(_ session: ARSession, didFailWithError error: Error) {
            print("ARSession failed: \(error)")
        }
        
        func sessionWasInterrupted(_ session: ARSession) {
            print("ARSession was interrupted")
        }
        
        func sessionInterruptionEnded(_ session: ARSession) {
            print("ARSession interruption ended")
            session.run(session.configuration!, options: [.resetTracking, .removeExistingAnchors])
        }
    }
}

#Preview {
    CameraView(showLiDAROverlay: .constant(true))
}
