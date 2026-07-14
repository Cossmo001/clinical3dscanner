import Foundation
import ARKit
import ModelIO
import MetalKit
import CoreGraphics
import CoreVideo
import SceneKit
import SceneKit.ModelIO

/// Handles exporting reconstructed ARKit meshes and TrueDepth Face meshes to native 3D formats (OBJ / USDZ)
class ModelIOExporter {
    
    enum ExportFormat {
        case obj
        case usdz
    }
    
    // MARK: - Face Mesh Export (TrueDepth)
    
    /// Exports the high-resolution face geometry from the TrueDepth camera.
    func exportFaceMeshes(_ anchors: [ARFaceAnchor], cameraTransform: simd_float4x4, frame: ARFrame, format: ExportFormat, completion: @escaping (Result<URL, Error>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            guard let device = MTLCreateSystemDefaultDevice() else {
                self.fail(completion, "Metal not supported")
                return
            }
            
            let allocator = MTKMeshBufferAllocator(device: device)
            let asset = MDLAsset(bufferAllocator: allocator)
            
            let imageBuffer = frame.capturedImage
            let imageWidth = Float(CVPixelBufferGetWidth(imageBuffer))
            let imageHeight = Float(CVPixelBufferGetHeight(imageBuffer))
            let imageSize = CGSize(width: CGFloat(imageWidth), height: CGFloat(imageHeight))
            
            // Extract the texture image
            let ciImage = CIImage(cvPixelBuffer: imageBuffer)
            let context = CIContext(options: nil)
            var textureURL: URL? = nil
            if let cgImage = context.createCGImage(ciImage, from: ciImage.extent) {
                let uiImage = UIImage(cgImage: cgImage)
                if let data = uiImage.jpegData(compressionQuality: 0.9) {
                    let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("face_texture_\(UUID().uuidString).jpg")
                    try? data.write(to: tempURL)
                    textureURL = tempURL
                }
            }
            
            struct TexturedVertex {
                var position: simd_float3
                var texCoord: simd_float2
            }
            
            for anchor in anchors {
                let geometry = anchor.geometry
                let transform = anchor.transform
                
                var vertices: [TexturedVertex] = []
                
                func addVertex(_ localPosition: simd_float4, parentTransform: simd_float4x4) {
                    let vertexWorld = parentTransform * localPosition
                    let projectedPoint = frame.camera.projectPoint(simd_make_float3(vertexWorld), orientation: .landscapeRight, viewportSize: imageSize)
                    var u = Float(projectedPoint.x) / imageWidth
                    var v = Float(projectedPoint.y) / imageHeight
                    v = 1.0 - v
                    u = max(0, min(1, u))
                    v = max(0, min(1, v))
                    vertices.append(TexturedVertex(position: simd_make_float3(vertexWorld), texCoord: simd_make_float2(u, v)))
                }
                
                let sourceVertices = geometry.vertices
                for i in 0..<sourceVertices.count {
                    let vertexLocal = sourceVertices[i]
                    addVertex(simd_float4(vertexLocal, 1.0), parentTransform: transform)
                }
                
                var indices: [UInt32] = []
                let sourceIndices = geometry.triangleIndices
                for i in 0..<sourceIndices.count {
                    indices.append(UInt32(sourceIndices[i]))
                }
                
                // Add flat quads to fill the eye holes
                let eyeWidth: Float = 0.025
                let eyeHeight: Float = 0.025
                let localQuad = [
                    simd_float4(-eyeWidth, -eyeHeight, 0, 1),
                    simd_float4( eyeWidth, -eyeHeight, 0, 1),
                    simd_float4(-eyeWidth,  eyeHeight, 0, 1),
                    simd_float4( eyeWidth,  eyeHeight, 0, 1)
                ]
                let quadIndices: [UInt32] = [0, 1, 2, 1, 3, 2]
                
                let leftEyeTransform = transform * anchor.leftEyeTransform
                let leftOffset = UInt32(vertices.count)
                for v in localQuad { addVertex(v, parentTransform: leftEyeTransform) }
                for i in quadIndices { indices.append(leftOffset + i) }
                
                let rightEyeTransform = transform * anchor.rightEyeTransform
                let rightOffset = UInt32(vertices.count)
                for v in localQuad { addVertex(v, parentTransform: rightEyeTransform) }
                for i in quadIndices { indices.append(rightOffset + i) }
                
                if !vertices.isEmpty && !indices.isEmpty {
                    let vertexBuffer = allocator.newBuffer(with: Data(bytes: vertices, count: vertices.count * MemoryLayout<TexturedVertex>.stride), type: .vertex)
                    let vertexDescriptor = MDLVertexDescriptor()
                    vertexDescriptor.attributes[0] = MDLVertexAttribute(name: MDLVertexAttributePosition, format: .float3, offset: 0, bufferIndex: 0)
                    vertexDescriptor.attributes[1] = MDLVertexAttribute(name: MDLVertexAttributeTextureCoordinate, format: .float2, offset: MemoryLayout<simd_float3>.stride, bufferIndex: 0)
                    vertexDescriptor.layouts[0] = MDLVertexBufferLayout(stride: MemoryLayout<TexturedVertex>.stride)
                    
                    let indexBuffer = allocator.newBuffer(with: Data(bytes: indices, count: indices.count * MemoryLayout<UInt32>.stride), type: .index)
                    
                    var material: MDLMaterial? = nil
                    if let url = textureURL {
                        material = MDLMaterial(name: "faceMaterial", scatteringFunction: MDLPhysicallyPlausibleScatteringFunction())
                        let property = MDLMaterialProperty(name: "baseColor", semantic: .baseColor, url: url)
                        material?.setProperty(property)
                    }
                    
                    let submesh = MDLSubmesh(indexBuffer: indexBuffer, indexCount: indices.count, indexType: .uInt32, geometryType: .triangles, material: material)
                    let mesh = MDLMesh(vertexBuffer: vertexBuffer, vertexCount: vertices.count, descriptor: vertexDescriptor, submeshes: [submesh])
                    
                    asset.add(mesh)
                }
            }
            
            self.exportAsset(asset, format: format, completion: completion)
        }
    }
    
    // MARK: - LiDAR Scene Mesh Export (Entire Body)
    
    /// Converts an array of ARMeshAnchors into an MDLAsset and exports it to disk.
    func exportMeshes(_ anchors: [ARMeshAnchor], frame: ARFrame, mode: ScanningMode, startTransformInverse: simd_float4x4, initialTargetDistance: Float, format: ExportFormat, completion: @escaping (Result<URL, Error>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            guard let device = MTLCreateSystemDefaultDevice() else {
                self.fail(completion, "Metal not supported")
                return
            }
            
            let allocator = MTKMeshBufferAllocator(device: device)
            let asset = MDLAsset(bufferAllocator: allocator)
            
            let cameraTransform = frame.camera.transform
            
            // For Vertex Coloring
            let imageBuffer = frame.capturedImage
            let imageSize = CGSize(width: CVPixelBufferGetWidth(imageBuffer), height: CVPixelBufferGetHeight(imageBuffer))
            
            CVPixelBufferLockBaseAddress(imageBuffer, .readOnly)
            let lumaBaseAddress = CVPixelBufferGetBaseAddressOfPlane(imageBuffer, 0)
            let chromaBaseAddress = CVPixelBufferGetBaseAddressOfPlane(imageBuffer, 1)
            let lumaBytesPerRow = CVPixelBufferGetBytesPerRowOfPlane(imageBuffer, 0)
            let chromaBytesPerRow = CVPixelBufferGetBytesPerRowOfPlane(imageBuffer, 1)
            
            for anchor in anchors {
                let transform = anchor.transform
                let geometry = anchor.geometry
                
                let verticesSource = geometry.vertices
                let facesSource = geometry.faces
                let normalsSource = geometry.normals
                
                let verticesPointer = verticesSource.buffer.contents()
                let vStride = verticesSource.stride
                
                let normalsPointer = normalsSource.buffer.contents()
                let nStride = normalsSource.stride
                
                let facesPointer = facesSource.buffer.contents()
                let indicesPerFace = facesSource.indexCountPerPrimitive
                guard indicesPerFace == 3 else { continue }
                let fStride = facesSource.bytesPerIndex * indicesPerFace
                let fBytesPerIndex = facesSource.bytesPerIndex
                
                // We will extract Position and Color
                struct Vertex {
                    var position: simd_float3
                    var color: simd_float3
                }
                
                var filteredVertices: [Vertex] = []
                var filteredIndices: [UInt32] = []
                var indexMap = [Int: Int]()
                
                func getIndex(at faceIndex: Int, vertexOffset: Int) -> Int {
                    let ptr = facesPointer.advanced(by: faceIndex * fStride + vertexOffset * fBytesPerIndex)
                    if fBytesPerIndex == 2 {
                        return Int(ptr.assumingMemoryBound(to: UInt16.self).pointee)
                    } else {
                        return Int(ptr.assumingMemoryBound(to: UInt32.self).pointee)
                    }
                }
                
                for i in 0..<facesSource.count {
                    let i0 = getIndex(at: i, vertexOffset: 0)
                    let i1 = getIndex(at: i, vertexOffset: 1)
                    let i2 = getIndex(at: i, vertexOffset: 2)
                    
                    func isWithinBounds(index: Int) -> Bool {
                        let vPtr = verticesPointer.advanced(by: index * vStride).assumingMemoryBound(to: simd_float3.self)
                        let vertexWorld = transform * simd_float4(vPtr.pointee, 1.0)
                        
                        // Transform vertex from world coordinates to camera start local space
                        let vertexLocal = startTransformInverse * vertexWorld
                        let targetDist = initialTargetDistance
                        
                        if mode == .entireBody {
                            // Upper Body: Center of the body is at local Z = -targetDist
                            // Width (X): +/- 0.5m (1.0m total width)
                            // Depth (Z): +/- 0.6m around -targetDist (1.2m total depth)
                            // Height (Y): -0.8m to +0.4m relative to camera start height (torso to head)
                            return abs(vertexLocal.x) <= 0.5 &&
                                   abs(vertexLocal.z + targetDist) <= 0.6 &&
                                   vertexLocal.y >= -0.8 && vertexLocal.y <= 0.4
                        } else {
                            // Head and Neck: Center of the head/neck is at local Z = -targetDist
                            // Width (X): +/- 0.25m (50cm total width)
                            // Depth (Z): +/- 0.25m around -targetDist (50cm total depth)
                            // Height (Y): -0.18m to +0.3m relative to camera start height (isolates head/neck above the neck line)
                            return abs(vertexLocal.x) <= 0.25 &&
                                   abs(vertexLocal.z + targetDist) <= 0.25 &&
                                   vertexLocal.y >= -0.18 && vertexLocal.y <= 0.3
                        }
                    }
                    
                    if isWithinBounds(index: i0) && isWithinBounds(index: i1) && isWithinBounds(index: i2) {
                        for idx in [i0, i1, i2] {
                            if let newIdx = indexMap[idx] {
                                filteredIndices.append(UInt32(newIdx))
                            } else {
                                let vPtr = verticesPointer.advanced(by: idx * vStride).assumingMemoryBound(to: simd_float3.self)
                                let vertexWorld = transform * simd_float4(vPtr.pointee, 1.0)
                                
                                // Normal extraction for visibility check
                                let nPtr = normalsPointer.advanced(by: idx * nStride).assumingMemoryBound(to: simd_float3.self)
                                let normalLocal = nPtr.pointee
                                let normalWorld = simd_normalize(simd_make_float3(transform * simd_float4(normalLocal, 0.0)))
                                
                                let cameraPos = simd_make_float3(cameraTransform.columns.3)
                                let vertexToCamera = simd_normalize(cameraPos - simd_make_float3(vertexWorld))
                                let isFacingCamera = simd_dot(normalWorld, vertexToCamera) > 0.2
                                
                                // Color extraction
                                let projectedPoint = frame.camera.projectPoint(simd_make_float3(vertexWorld), orientation: .portrait, viewportSize: imageSize)
                                var color = simd_make_float3(0.5, 0.5, 0.5) // Default grey
                                
                                if isFacingCamera && projectedPoint.x >= 0 && projectedPoint.x < imageSize.width && projectedPoint.y >= 0 && projectedPoint.y < imageSize.height {
                                    let x = Int(projectedPoint.x)
                                    let y = Int(projectedPoint.y)
                                    if let lumaAddr = lumaBaseAddress, let chromaAddr = chromaBaseAddress {
                                        let luma = lumaAddr.advanced(by: y * lumaBytesPerRow + x).assumingMemoryBound(to: UInt8.self).pointee
                                        let cbcr = chromaAddr.advanced(by: (y / 2) * chromaBytesPerRow + (x / 2) * 2).assumingMemoryBound(to: UInt8.self)
                                        let cb = cbcr[0]
                                        let cr = cbcr[1]
                                        
                                        // YCbCr to RGB conversion
                                        let yF = Float(luma)
                                        let cbF = Float(cb) - 128.0
                                        let crF = Float(cr) - 128.0
                                        
                                        let r = max(0, min(255, yF + 1.402 * crF)) / 255.0
                                        let g = max(0, min(255, yF - 0.344136 * cbF - 0.714136 * crF)) / 255.0
                                        let b = max(0, min(255, yF + 1.772 * cbF)) / 255.0
                                        color = simd_make_float3(r, g, b)
                                    }
                                }
                                
                                let newVertex = Vertex(position: simd_make_float3(vertexWorld), color: color)
                                filteredVertices.append(newVertex)
                                
                                let newIdx = filteredVertices.count - 1
                                indexMap[idx] = newIdx
                                filteredIndices.append(UInt32(newIdx))
                            }
                        }
                    }
                }
                
                if !filteredVertices.isEmpty && !filteredIndices.isEmpty {
                    let vertexBuffer = allocator.newBuffer(with: Data(bytes: filteredVertices, count: filteredVertices.count * MemoryLayout<Vertex>.stride), type: .vertex)
                    let vertexDescriptor = MDLVertexDescriptor()
                    vertexDescriptor.attributes[0] = MDLVertexAttribute(name: MDLVertexAttributePosition, format: .float3, offset: 0, bufferIndex: 0)
                    vertexDescriptor.attributes[1] = MDLVertexAttribute(name: MDLVertexAttributeColor, format: .float3, offset: MemoryLayout<simd_float3>.stride, bufferIndex: 0)
                    vertexDescriptor.layouts[0] = MDLVertexBufferLayout(stride: MemoryLayout<Vertex>.stride)
                    
                    let indexBuffer = allocator.newBuffer(with: Data(bytes: filteredIndices, count: filteredIndices.count * MemoryLayout<UInt32>.stride), type: .index)
                    let submesh = MDLSubmesh(indexBuffer: indexBuffer, indexCount: filteredIndices.count, indexType: .uInt32, geometryType: .triangles, material: nil)
                    let mesh = MDLMesh(vertexBuffer: vertexBuffer, vertexCount: filteredVertices.count, descriptor: vertexDescriptor, submeshes: [submesh])
                    
                    asset.add(mesh)
                }
            }
            
            CVPixelBufferUnlockBaseAddress(imageBuffer, .readOnly)
            self.exportAsset(asset, format: format, completion: completion)
        }
    }
    
    // MARK: - Export Logic
    
    private func exportAsset(_ asset: MDLAsset, format: ExportFormat, completion: @escaping (Result<URL, Error>) -> Void) {
        if asset.count == 0 {
            fail(completion, "No geometry left after clipping.")
            return
        }
        
        let tempDir = FileManager.default.temporaryDirectory
        let ext = format == .obj ? "obj" : "usdz"
        let fileURL = tempDir.appendingPathComponent("cliniboss_scan_\(UUID().uuidString).\(ext)")
        
        do {
            if format == .usdz {
                let scene = SCNScene(mdlAsset: asset)
                let success = scene.write(to: fileURL, options: nil, delegate: nil, progressHandler: nil)
                if !success {
                    fail(completion, "SceneKit failed to write USDZ.")
                    return
                }
            } else {
                try asset.export(to: fileURL)
            }
            
            DispatchQueue.main.async { completion(.success(fileURL)) }
        } catch {
            DispatchQueue.main.async { completion(.failure(error)) }
        }
    }
    
    private func fail(_ completion: @escaping (Result<URL, Error>) -> Void, _ msg: String) {
        DispatchQueue.main.async {
            completion(.failure(NSError(domain: "ModelIOExporter", code: 1, userInfo: [NSLocalizedDescriptionKey: msg])))
        }
    }
}
