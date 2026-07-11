import SwiftUI
import RealityKit
import ARKit

struct ARViewContainer: UIViewRepresentable {
    @ObservedObject var sessionManager: ARSessionManager
    
    func makeUIView(context: Context) -> ARView {
        // Create an ARView with a frame of zero, it will be resized by SwiftUI
        let arView = ARView(frame: .zero)
        
        // Share the ARView's session with the manager so they use the same camera feed
        sessionManager.session = arView.session
        arView.session.delegate = sessionManager
        
        // Show wireframes of the scene reconstruction (low-poly wireframe preview)
        arView.debugOptions.insert(.showSceneUnderstanding)
        
        return arView
    }
    
    func updateUIView(_ uiView: ARView, context: Context) {
        // If the scanning state changes, we could pause/run the session
        // Here we rely on the SessionManager's startScanning() method to configure it
        if sessionManager.isScanning {
            // Configuration is handled inside ARSessionManager, but ARView needs to know to use it
            // Actually, ARSessionManager calls `session.run(configuration)` on its own session.
            // If we want ARView to display it, we must share the session.
            // Let's ensure ARView uses our session:
            // Unfortunately ARView doesn't allow replacing its session after init easily.
            // But we can just use ARView's session in our manager, OR just configure ARView's session here.
        }
    }
}
