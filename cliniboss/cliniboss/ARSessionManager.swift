import Foundation
import ARKit
import Combine
import CoreImage

enum ScanningMode: String, CaseIterable {
    case entireBody = "Entire Body"
    case headAndNeck = "Head and Neck"
    case facialStructure = "Detailed Facial Structure"
}

enum DistanceStatus: String {
    case tooClose = "Too Close!"
    case optimal = "Optimal Distance"
    case tooFar = "Move Closer"
    case unknown = "Point at Subject"
    
    var color: String {
        switch self {
        case .tooClose, .tooFar: return "Red"
        case .optimal: return "Green"
        case .unknown: return "Gray"
        }
    }
}

/// A manager responsible for handling the ARKit session, configuring LiDAR scene reconstruction,
/// and filtering incoming frames based on spatial and temporal gating (Keyframe Filtering).
class ARSessionManager: NSObject, ObservableObject {
    @Published var isScanning = false
    @Published var sessionError: String? = nil
    @Published var scanningMode: ScanningMode = .entireBody
    
    // Tracking & Speed status
    @Published var trackingStatus: String = "Initializing..."
    @Published var isTrackingReady: Bool = false
    @Published var speedWarning: String? = nil
    
    private var lastTrackingStatusString: String = ""
    private var lastSpeedWarningString: String = ""
    
    // Immediate frame differences for speed measurement
    private var lastFrameTransform: simd_float4x4?
    private var lastFrameTimestamp: TimeInterval = 0
    
    // Guidance State
    @Published var distanceStatus: DistanceStatus = .unknown
    @Published var scanProgress: Double = 0.0
    
    // Coverage Guidance Properties
    @Published var orbitCoverage: Double = 0.0
    @Published var heightCoverage: Float = 0.0
    @Published var coverageMessage: String = ""
    
    private var orbitSectors = Array(repeating: false, count: 12)
    var initialTargetDistance: Float = 0.8
    var startTransformInverse: simd_float4x4?
    private var minYLocal: Float = 0.0
    private var maxYLocal: Float = 0.0
    
    // Core AR properties
    var session: ARSession
    @Published var capturedKeyframes: Int = 0
    
    // Photogrammetry properties
    var photogrammetryFolder: URL?
    private var frameCount = 0
    private let context = CIContext()
    
    // Gating and Concurrency for Photo Saving
    private let savingQueue = DispatchQueue(label: "com.cliniboss.savingQueue", qos: .utility)
    private var activeSavingTasks = 0
    private let maxActiveSavingTasks = 3
    
    // Keyframe Gating Parameters
    private let translationGate: Float = 0.02 // 2 cm
    private let rotationGate: Float = 5.0 * (.pi / 180.0) // 5 degrees in radians
    private let temporalGate: TimeInterval = 0.150 // 150 ms
    
    // State for Gating
    private var lastKeyframeTransform: simd_float4x4?
    private var lastKeyframeTimestamp: TimeInterval = 0
    
    // Publishers for downstream processing (Metal / Caching)
    // We will publish the accepted frames here
    let keyframePublisher = PassthroughSubject<ARFrame, Never>()
    
    init(session: ARSession = ARSession()) {
        self.session = session
        super.init()
        self.session.delegate = self
    }
    
    /// Configures the AR Session dynamically based on active mode
    func configureARSession(reset: Bool = false) {
        let options: ARSession.RunOptions = reset ? [.resetTracking, .removeExistingAnchors] : []
        
        if scanningMode == .facialStructure {
            guard ARFaceTrackingConfiguration.isSupported else {
                sessionError = "Face Tracking is not supported on this device."
                return
            }
            let configuration = ARFaceTrackingConfiguration()
            session.run(configuration, options: options)
        } else {
            guard ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) else {
                sessionError = "LiDAR Scene Reconstruction is not supported on this device."
                return
            }
            
            let configuration = ARWorldTrackingConfiguration()
            configuration.sceneReconstruction = .mesh
            
            // Use smoothed scene depth if available
            if type(of: configuration).supportsFrameSemantics(.smoothedSceneDepth) {
                configuration.frameSemantics.insert(.smoothedSceneDepth)
            } else if type(of: configuration).supportsFrameSemantics(.sceneDepth) {
                configuration.frameSemantics.insert(.sceneDepth)
            }
            
            session.run(configuration, options: options)
        }
        
        // Reset local frame reference parameters
        lastFrameTransform = nil
        lastFrameTimestamp = 0
        lastTrackingStatusString = ""
        lastSpeedWarningString = ""
        DispatchQueue.main.async {
            self.trackingStatus = "Initializing..."
            self.isTrackingReady = false
            self.speedWarning = nil
        }
    }

    /// Starts the AR Session based on the active mode
    func startScanning() {
        // Ensure configuration is active
        configureARSession(reset: false)
        
        // Setup photogrammetry folder for head and neck or entire body mode
        if scanningMode == .headAndNeck || scanningMode == .entireBody {
            let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("photogrammetry_\(UUID().uuidString)")
            try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
            self.photogrammetryFolder = tempDir
            self.frameCount = 0
        } else {
            self.photogrammetryFolder = nil
        }
        
        isScanning = true
        
        // Reset gating and progress state
        lastKeyframeTransform = nil
        lastKeyframeTimestamp = 0
        capturedKeyframes = 0
        scanProgress = 0.0
        distanceStatus = .unknown
        
        // Reset orbit and height coverage state
        orbitSectors = Array(repeating: false, count: 12)
        orbitCoverage = 0.0
        heightCoverage = 0.0
        minYLocal = 0.0
        maxYLocal = 0.0
        coverageMessage = "Starting Scan..."
        
        if let frame = session.currentFrame {
            startTransformInverse = frame.camera.transform.inverse
            
            // Determine initial distance to target
            if scanningMode == .entireBody {
                if let depthMap = frame.sceneDepth ?? frame.smoothedSceneDepth {
                    let d = getCenterDepth(from: depthMap.depthMap)
                    initialTargetDistance = (d >= 0.6 && d <= 2.5) ? d : 1.5
                } else {
                    initialTargetDistance = 1.5
                }
            } else if scanningMode == .headAndNeck {
                if let depthMap = frame.sceneDepth ?? frame.smoothedSceneDepth {
                    let d = getCenterDepth(from: depthMap.depthMap)
                    initialTargetDistance = (d >= 0.4 && d <= 1.5) ? d : 0.8
                } else {
                    initialTargetDistance = 0.8
                }
            } else if scanningMode == .facialStructure {
                if let faceAnchor = frame.anchors.compactMap({ $0 as? ARFaceAnchor }).first {
                    let cameraTransform = frame.camera.transform
                    let faceTransform = faceAnchor.transform
                    let d = simd_distance(simd_make_float3(cameraTransform.columns.3), simd_make_float3(faceTransform.columns.3))
                    initialTargetDistance = (d >= 0.3 && d <= 0.8) ? d : 0.5
                } else {
                    initialTargetDistance = 0.5
                }
            }
        } else {
            startTransformInverse = nil
            // Dynamic defaults if frame is unavailable
            switch scanningMode {
            case .entireBody: initialTargetDistance = 1.5
            case .headAndNeck: initialTargetDistance = 0.8
            case .facialStructure: initialTargetDistance = 0.5
            }
        }
    }
    
    /// Stops the AR Session
    func stopScanning() {
        session.pause()
        isScanning = false
    }
    
    /// Checks if a frame passes the spatial and temporal gates
    private func shouldAcceptFrame(_ frame: ARFrame) -> Bool {
        guard let lastTransform = lastKeyframeTransform else {
            return true // Always accept the first frame
        }
        
        // 1. Temporal Gate
        let timeElapsed = frame.timestamp - lastKeyframeTimestamp
        if timeElapsed < temporalGate {
            return false
        }
        
        // 2. Translation Gate
        let currentTransform = frame.camera.transform
        let distance = simd_distance(
            simd_make_float3(currentTransform.columns.3),
            simd_make_float3(lastTransform.columns.3)
        )
        
        if distance > translationGate {
            return true
        }
        
        // 3. Rotation Gate
        // Extract forward vectors (column 2 in ARKit transform)
        let currentForward = simd_make_float3(currentTransform.columns.2)
        let lastForward = simd_make_float3(lastTransform.columns.2)
        
        // Dot product to get angle
        let dotProduct = simd_dot(simd_normalize(currentForward), simd_normalize(lastForward))
        // Clamp to [-1, 1] to avoid NaN in acos
        let clampedDot = max(-1.0, min(1.0, dotProduct))
        let angle = acos(clampedDot)
        
        if angle > rotationGate {
            return true
        }
        
        return false
    }
    
    /// Dynamically computes the scanning completion progress based on orbit coverage, height coverage, and keyframe counts.
    func updateScanProgress() {
        let currentOrbit = orbitCoverage
        let currentHeight = heightCoverage
        let currentKeyframes = Double(capturedKeyframes)
        
        var progress: Double = 0.0
        switch scanningMode {
        case .entireBody:
            let orbitProgress = min(1.0, currentOrbit / 0.9)
            let keyframeProgress = min(1.0, currentKeyframes / 150.0)
            progress = (orbitProgress * 0.7) + (keyframeProgress * 0.3)
            
        case .headAndNeck:
            let orbitProgress = min(1.0, currentOrbit / 0.95)
            let keyframeProgress = min(1.0, currentKeyframes / 100.0)
            progress = (orbitProgress * 0.7) + (keyframeProgress * 0.3)
            
        case .facialStructure:
            let orbitProgress = min(1.0, currentOrbit / 0.9)
            let keyframeProgress = min(1.0, currentKeyframes / 60.0)
            progress = (orbitProgress * 0.6) + (keyframeProgress * 0.4)
        }
        
        let finalProgress = min(1.0, max(0.0, progress))
        if abs(self.scanProgress - finalProgress) > 0.005 || finalProgress == 1.0 || finalProgress == 0.0 {
            self.scanProgress = finalProgress
        }
    }
}

// MARK: - ARSessionDelegate
extension ARSessionManager: ARSessionDelegate {
    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        // 1. Monitor Tracking Readiness Status
        updateTrackingStatus(for: frame)
        
        // 2. Movement speed warning logic
        monitorCameraSpeed(for: frame)
        
        guard isScanning else { return }
        
        // 3. Monitor coverage details
        updateCoverageMetrics(for: frame)
        
        frameCount += 1
        
        // 3. Calculate Distance
        if scanningMode == .facialStructure {
            // For Face Tracking, calculate distance to the face anchor
            if let faceAnchor = frame.anchors.compactMap({ $0 as? ARFaceAnchor }).first {
                let cameraTransform = frame.camera.transform
                let faceTransform = faceAnchor.transform
                let distance = simd_distance(simd_make_float3(cameraTransform.columns.3), simd_make_float3(faceTransform.columns.3))
                updateDistanceStatus(distance)
            } else {
                DispatchQueue.main.async { self.distanceStatus = .unknown }
            }
        } else {
            // For LiDAR, use the center of the depth map
            if let depthMap = frame.sceneDepth ?? frame.smoothedSceneDepth {
                let distance = getCenterDepth(from: depthMap.depthMap)
                updateDistanceStatus(distance)
            } else {
                DispatchQueue.main.async { self.distanceStatus = .unknown }
            }
        }
        
        // 4. Check gating
        if shouldAcceptFrame(frame) {
            // Update gating state
            lastKeyframeTransform = frame.camera.transform
            lastKeyframeTimestamp = frame.timestamp
            
            // Increment progress
            capturedKeyframes += 1
            DispatchQueue.main.async {
                self.updateScanProgress()
            }
            
            // Save frame for photogrammetry if in head and neck or entire body mode
            if (scanningMode == .headAndNeck || scanningMode == .entireBody), let folder = photogrammetryFolder {
                var shouldProcess = false
                if self.activeSavingTasks < self.maxActiveSavingTasks {
                    self.activeSavingTasks += 1
                    shouldProcess = true
                }
                
                if shouldProcess {
                    let imageBuffer = frame.capturedImage
                    let currentFrameCount = frameCount
                    
                    if let copiedBuffer = copyPixelBuffer(from: imageBuffer) {
                        savingQueue.async { [weak self] in
                            guard let self = self else { return }
                            defer {
                                DispatchQueue.main.async {
                                    self.activeSavingTasks -= 1
                                }
                            }
                            
                            let ciImage = CIImage(cvPixelBuffer: copiedBuffer)
                            if let cgImage = self.context.createCGImage(ciImage, from: ciImage.extent) {
                                let uiImage = UIImage(cgImage: cgImage)
                                if let data = uiImage.jpegData(compressionQuality: 0.9) {
                                    let fileURL = folder.appendingPathComponent("frame_\(currentFrameCount).jpg")
                                    try? data.write(to: fileURL)
                                }
                            }
                        }
                    } else {
                        self.activeSavingTasks -= 1
                    }
                }
            }
            
            // Pass the frame to the publisher
            keyframePublisher.send(frame)
        }
    }
    
    private func getCenterDepth(from pixelBuffer: CVPixelBuffer) -> Float {
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
        
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else { return -1.0 }
        
        let isFloat32 = CVPixelBufferGetPixelFormatType(pixelBuffer) == kCVPixelFormatType_DepthFloat32
        
        // Scan a grid in the central 40% area of the screen to find the closest valid depth
        let startX = Int(Double(width) * 0.3)
        let endX = Int(Double(width) * 0.7)
        let startY = Int(Double(height) * 0.3)
        let endY = Int(Double(height) * 0.7)
        
        var minDepth: Float = Float.infinity
        
        // Sample every 4 pixels horizontally and vertically to keep it fast
        let step = 4
        
        for y in stride(from: startY, to: endY, by: step) {
            let rowData = baseAddress.advanced(by: y * bytesPerRow)
            if isFloat32 {
                let pointer = rowData.assumingMemoryBound(to: Float32.self)
                for x in stride(from: startX, to: endX, by: step) {
                    let depth = pointer[x]
                    if depth > 0.3 && depth < minDepth { // Ignore values <= 0.3 (too close/noise)
                        minDepth = depth
                    }
                }
            } else {
                let pointer = rowData.assumingMemoryBound(to: Float16.self)
                for x in stride(from: startX, to: endX, by: step) {
                    let depth = Float(pointer[x])
                    if depth > 0.3 && depth < minDepth {
                        minDepth = depth
                    }
                }
            }
        }
        
        if minDepth < Float.infinity {
            return minDepth
        }
        
        return -1.0
    }
    
    private func updateDistanceStatus(_ depth: Float) {
        if depth <= 0 {
            DispatchQueue.main.async { self.distanceStatus = .unknown }
            return
        }
        
        var minDepth: Float
        var maxDepth: Float
        
        switch scanningMode {
        case .facialStructure:
            minDepth = 0.3
            maxDepth = 0.6
        case .headAndNeck:
            minDepth = 0.3
            maxDepth = 1.0
        case .entireBody:
            minDepth = 0.5
            maxDepth = 2.5
        }
        
        DispatchQueue.main.async {
            if depth < minDepth {
                self.distanceStatus = .tooClose
            } else if depth > maxDepth {
                self.distanceStatus = .tooFar
            } else {
                self.distanceStatus = .optimal
            }
        }
    }
    
    func session(_ session: ARSession, didFailWithError error: Error) {
        DispatchQueue.main.async {
            self.sessionError = error.localizedDescription
            self.isScanning = false
        }
    }
    
    /// Synchronously copies a CVPixelBuffer using a fast memory copy.
    private func copyPixelBuffer(from src: CVPixelBuffer) -> CVPixelBuffer? {
        let width = CVPixelBufferGetWidth(src)
        let height = CVPixelBufferGetHeight(src)
        let format = CVPixelBufferGetPixelFormatType(src)
        
        let attrs = [
            kCVPixelBufferCGImageCompatibilityKey: kCFBooleanTrue,
            kCVPixelBufferCGBitmapContextCompatibilityKey: kCFBooleanTrue
        ] as CFDictionary
        
        var pixelBuffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(kCFAllocatorDefault, width, height, format, attrs, &pixelBuffer)
        guard status == kCVReturnSuccess, let copy = pixelBuffer else {
            return nil
        }
        
        CVPixelBufferLockBaseAddress(src, .readOnly)
        CVPixelBufferLockBaseAddress(copy, [])
        defer {
            CVPixelBufferUnlockBaseAddress(src, .readOnly)
            CVPixelBufferUnlockBaseAddress(copy, [])
        }
        
        if CVPixelBufferIsPlanar(src) {
            let planeCount = CVPixelBufferGetPlaneCount(src)
            for plane in 0..<planeCount {
                guard let srcBase = CVPixelBufferGetBaseAddressOfPlane(src, plane),
                      let dstBase = CVPixelBufferGetBaseAddressOfPlane(copy, plane) else {
                    continue
                }
                let srcBytesPerRow = CVPixelBufferGetBytesPerRowOfPlane(src, plane)
                let dstBytesPerRow = CVPixelBufferGetBytesPerRowOfPlane(copy, plane)
                let heightOfPlane = CVPixelBufferGetHeightOfPlane(src, plane)
                
                if srcBytesPerRow == dstBytesPerRow {
                    memcpy(dstBase, srcBase, srcBytesPerRow * heightOfPlane)
                } else {
                    for row in 0..<heightOfPlane {
                        let rowSrc = srcBase.advanced(by: row * srcBytesPerRow)
                        let rowDst = dstBase.advanced(by: row * dstBytesPerRow)
                        memcpy(rowDst, rowSrc, min(srcBytesPerRow, dstBytesPerRow))
                    }
                }
            }
        } else {
            guard let srcBase = CVPixelBufferGetBaseAddress(src),
                  let dstBase = CVPixelBufferGetBaseAddress(copy) else {
                return nil
            }
            let srcBytes = CVPixelBufferGetBytesPerRow(src) * height
            memcpy(dstBase, srcBase, srcBytes)
        }
        
        return copy
    }
    
    /// Monitors tracking status changes and updates UI status string accordingly.
    private func updateTrackingStatus(for frame: ARFrame) {
        let currentState = frame.camera.trackingState
        var statusStr = ""
        var ready = false
        
        switch currentState {
        case .normal:
            statusStr = "Tracking Ready"
            ready = true
        case .notAvailable:
            statusStr = "Tracking Unavailable"
        case .limited(let reason):
            switch reason {
            case .initializing:
                statusStr = "Initializing Tracking... Please wait"
            case .excessiveMotion:
                statusStr = "Excessive Motion! Hold still"
            case .insufficientFeatures:
                statusStr = "Insufficient Features! Scan a textured surface"
            case .relocalizing:
                statusStr = "Relocalizing..."
            @unknown default:
                statusStr = "Limited Tracking"
            }
        }
        
        if lastTrackingStatusString != statusStr {
            lastTrackingStatusString = statusStr
            DispatchQueue.main.async {
                self.trackingStatus = statusStr
                self.isTrackingReady = ready
            }
        }
    }
    
    /// Monitors camera movement speeds and sets warnings if linear/angular thresholds are exceeded.
    private func monitorCameraSpeed(for frame: ARFrame) {
        let currentTransform = frame.camera.transform
        let currentTimestamp = frame.timestamp
        
        if let lastTransform = lastFrameTransform, lastFrameTimestamp > 0 {
            let deltaTime = currentTimestamp - lastFrameTimestamp
            if deltaTime > 0 && deltaTime < 1.0 { // ignore large jumps
                // Linear velocity (meters per second)
                let currentPos = simd_make_float3(currentTransform.columns.3)
                let lastPos = simd_make_float3(lastTransform.columns.3)
                let linearSpeed = simd_distance(currentPos, lastPos) / Float(deltaTime)
                
                // Angular velocity (radians per second)
                let currentForward = simd_make_float3(currentTransform.columns.2)
                let lastForward = simd_make_float3(lastTransform.columns.2)
                let dotProduct = simd_dot(simd_normalize(currentForward), simd_normalize(lastForward))
                let clampedDot = max(-1.0, min(1.0, dotProduct))
                let angularSpeed = acos(clampedDot) / Float(deltaTime)
                
                let maxLinearSpeed: Float = 0.35 // 35 cm/s
                let maxAngularSpeed: Float = 45.0 * (.pi / 180.0) // 45 degrees/s
                
                let isMovingTooFast = linearSpeed > maxLinearSpeed || angularSpeed > maxAngularSpeed
                if isMovingTooFast {
                    if lastSpeedWarningString != "Move Slower!" {
                        lastSpeedWarningString = "Move Slower!"
                        DispatchQueue.main.async {
                            self.speedWarning = "Move Slower!"
                        }
                    }
                } else {
                    if lastSpeedWarningString != "" {
                        lastSpeedWarningString = ""
                        DispatchQueue.main.async {
                            self.speedWarning = nil
                        }
                    }
                }
            }
        }
        lastFrameTransform = currentTransform
        lastFrameTimestamp = currentTimestamp
    }
    
    /// Calculates real-time 360-degree orbit and height coverage based on start pose.
    private func updateCoverageMetrics(for frame: ARFrame) {
        guard let startInverse = startTransformInverse else { return }
        
        let currentTransform = frame.camera.transform
        
        // Transform the current world position to the starting camera's local space
        let currentPosWorld = currentTransform.columns.3
        let currentPosLocal = startInverse * currentPosWorld
        
        let xLocal = currentPosLocal.x
        let yLocal = currentPosLocal.y
        let zLocal = currentPosLocal.z
        
        // 1. Calculate Orbit coverage
        // Target is at (0, 0, -initialTargetDistance) in local space
        let dx = xLocal
        let dz = zLocal + initialTargetDistance
        
        let theta = atan2(dx, dz) // angle from starting forward
        var normalizedAngle = Double(theta) + .pi // range [0, 2pi]
        if normalizedAngle < 0 { normalizedAngle += 2.0 * .pi }
        if normalizedAngle >= 2.0 * .pi { normalizedAngle -= 2.0 * .pi }
        
        let sectorIndex = Int((normalizedAngle / (2.0 * .pi) * 12.0).rounded(.down)) % 12
        orbitSectors[sectorIndex] = true
        
        let coveredSectorsCount = orbitSectors.filter { $0 }.count
        let currentOrbitCoverage = Double(coveredSectorsCount) / 12.0
        
        // 2. Compile guidance message
        var message = ""
        switch scanningMode {
        case .facialStructure:
            if currentOrbitCoverage < 0.9 {
                message = "Orbit: \(Int(currentOrbitCoverage * 100))%. Slowly rotate around the face."
            } else {
                message = "Face scan coverage optimal. Hold still to finish."
            }
        case .headAndNeck:
            if currentOrbitCoverage < 0.95 {
                message = "Orbit: \(Int(currentOrbitCoverage * 100))%. Circle fully around the subject's head."
            } else {
                message = "Head & Neck orbit complete. Hold still to finish."
            }
        case .entireBody:
            let orbitReady = currentOrbitCoverage >= 0.9
            if !orbitReady {
                message = "Orbit: \(Int(currentOrbitCoverage * 100))%. Walk 360° around the subject."
            } else {
                message = "Full body coverage optimal! Hold still to finish."
            }
        }
        
        // Optimization: only dispatch when metrics change significantly
        let orbitChanged = abs(self.orbitCoverage - currentOrbitCoverage) > 0.01
        
        if orbitChanged || self.coverageMessage != message {
            DispatchQueue.main.async {
                self.orbitCoverage = currentOrbitCoverage
                self.coverageMessage = message
                self.updateScanProgress()
            }
        }
    }
}
