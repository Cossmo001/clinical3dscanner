import Foundation
import ARKit
import Combine

/// Manages caching of raw depth data and camera poses to disk to save memory during scanning.
class BinaryCacheManager {
    private var fileHandle: FileHandle?
    private var cacheFileURL: URL?
    private var cancellables = Set<AnyCancellable>() 
    private let cacheQueue = DispatchQueue(label: "com.cliniboss.cacheQueue", qos: .userInitiated)
    
    struct FrameHeader {
        let timestamp: Double
        let transform: simd_float4x4
        let depthWidth: Int32
        let depthHeight: Int32
    }
    
    init(sessionManager: ARSessionManager) {
        // Subscribe to gated keyframes
        sessionManager.keyframePublisher
            .sink { [weak self] frame in
                self?.cacheFrame(frame)
            }
            .store(in: &cancellables)
    }
    
    func startNewScan() {
        cacheQueue.async {
            let tempDirectory  = FileManager.default.temporaryDirectory
            self.cacheFileURL = tempDirectory.appendingPathComponent(UUID().uuidString + ".scanbin")
            
            if let url = self.cacheFileURL {
                FileManager.default.createFile(atPath: url.path, contents: nil, attributes: nil)
                do {
                    self.fileHandle = try FileHandle(forWritingTo: url)
                    print("Started caching at \(url.path)")
                } catch {
                    print("Failed to create file handle: \(error)")
                }
            }
        }
    }
    
    func endScan() -> URL? {
        // Synchronously close the file to ensure all writes complete
        cacheQueue.sync {
            self.fileHandle?.closeFile()
            self.fileHandle = nil
        }
        return cacheFileURL
    }
    
    private func cacheFrame(_ frame: ARFrame) {
        guard let depthMap = frame.smoothedSceneDepth ?? frame.sceneDepth else { return }
        
        let timestamp = frame.timestamp
        let transform = frame.camera.transform
        
        // Depth map properties
        let depthWidth = Int32(CVPixelBufferGetWidth(depthMap.depthMap))
        let depthHeight = Int32(CVPixelBufferGetHeight(depthMap.depthMap))
        
        // Extract raw depth data
        CVPixelBufferLockBaseAddress(depthMap.depthMap, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(depthMap.depthMap, .readOnly) }
        
        guard let depthAddress = CVPixelBufferGetBaseAddress(depthMap.depthMap) else { return }
        let depthSize = CVPixelBufferGetBytesPerRow(depthMap.depthMap) * Int(depthHeight)
        let depthData = Data(bytes: depthAddress, count: depthSize)
        
        let header = FrameHeader(
            timestamp: timestamp,
            transform: transform,
            depthWidth: depthWidth,
            depthHeight: depthHeight
        )
        
        // Write to file on background queue
        cacheQueue.async { [weak self] in
            guard let self = self, let handle = self.fileHandle else { return }
            
            var headerData = Data()
            withUnsafePointer(to: header) { ptr in
                headerData.append(UnsafeBufferPointer(start: ptr, count: 1))
            }
            
            // Append header then depth data
            handle.write(headerData)
            handle.write(depthData)
        }
    }
}
