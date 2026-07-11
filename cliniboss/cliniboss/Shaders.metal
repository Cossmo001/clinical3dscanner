#include <metal_stdlib>
using namespace metal;

// Defines the 3D Point structure we'll output
struct Point3D {
    packed_float3 position;
    packed_float3 color;
};

// Camera Intrinsics
struct CameraIntrinsics {
    float fx;
    float fy;
    float ox;
    float oy;
};

// Kernel to unproject depth map into a 3D point cloud
kernel void unprojectDepth(texture2d<half, access::read> depthTexture [[texture(0)]],
                           constant float4x4& cameraToWorld [[buffer(0)]],
                           constant CameraIntrinsics& intrinsics [[buffer(1)]],
                           device Point3D* outputPoints [[buffer(2)]],
                           uint2 gridPos [[thread_position_in_grid]]) {
    
    // Ensure we are within bounds
    if (gridPos.x >= depthTexture.get_width() || gridPos.y >= depthTexture.get_height()) {
        return;
    }
    
    // Read the depth value (Float16)
    half depth = depthTexture.read(gridPos).r;
    
    // Ignore invalid depth
    if (depth <= 0.0h || depth > 5.0h) {
        return;
    }
    
    // Convert to normalized device coordinates
    float x_ndc = (float(gridPos.x) - intrinsics.ox) / intrinsics.fx;
    float y_ndc = (float(gridPos.y) - intrinsics.oy) / intrinsics.fy;
    
    // Unproject to camera space
    float3 posCamera = float3(x_ndc * float(depth), y_ndc * float(depth), float(depth));
    
    // Transform to world space
    float4 posWorld = cameraToWorld * float4(posCamera, 1.0);
    
    // Output point
    uint index = gridPos.y * depthTexture.get_width() + gridPos.x;
    
    Point3D point;
    point.position = packed_float3(posWorld.xyz);
    point.color = packed_float3(0.5, 0.5, 0.5); // Placeholder color
    
    outputPoints[index] = point;
}
