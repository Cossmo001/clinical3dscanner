import Foundation
import ARKit
import CoreImage

class ImageExtractor {
    static func extractJPEG(from frame: ARFrame) -> URL? {
        let pixelBuffer = frame.capturedImage
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        let context = CIContext(options: nil)
        
        // Ensure orientation is correct for portrait view if needed, or keep native
        // Actually, if we map using native landscape, we should save native landscape image.
        guard let cgImage = context.createCGImage(ciImage, from: ciImage.extent) else { return nil }
        
        // We'll just save the raw landscape image as the texture!
        let uiImage = UIImage(cgImage: cgImage)
        guard let data = uiImage.jpegData(compressionQuality: 0.9) else { return nil }
        
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("face_texture_\(UUID().uuidString).jpg")
        try? data.write(to: url)
        return url
    }
}
