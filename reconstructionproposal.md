# Proposed Technical Solution

## Clinical 3D Scanning Platform

### Architecture Review & Rebuild Proposal

---

# Executive Summary

The existing **clinibosss V1** successfully demonstrated the concept of mobile
3D scanning but has reached the limits of its architecture.

The current implementation suffers from several fundamental engineering problems
that cannot be solved through incremental bug fixes because they originate from
core architectural decisions rather than isolated coding issues.

These include:

- Excessive memory consumption
- Thermal throttling during scanning
- CPU-intensive model processing
- Browser-based 3D conversion pipeline
- Fragile mesh cleanup process
- Poor scalability
- Long processing times
- Increased crash probability on larger scans

Instead of continuing to patch the current implementation, we recommend
rebuilding the scanner using Apple's native spatial frameworks or a dedicated
cloud reconstruction service.

A clean rebuild provides a faster, more maintainable, and clinically reliable
platform while preserving future scalability.

---

# Current System Assessment (clinibosss V1)

## Existing Architecture

The current application performs the following sequence:

```text
Capture Scan
    │
    ▼
Generate OBJ
    │
    ▼
Load Entire OBJ Into RAM
    │
    ▼
Transfer OBJ to WKWebView
    │
    ▼
Three.js Converts OBJ → GLB
    │
    ▼
Take Screenshot
    │
    ▼
Run Vision Face Detection
    │
    ▼
Crop Model
    │
    ▼
Export
```

Although functional, this workflow introduces multiple performance bottlenecks.

---

# Major Architectural Limitations

## 1. Memory Inefficiency

The current system loads entire OBJ files into memory as a single string before
parsing.

Large clinical scans (>50 MB) create significant RAM spikes.

### Consequences

- Out-of-memory crashes
- Slow loading
- Increased memory pressure
- Reduced application stability

---

## 2. Browser-Based 3D Processing

Instead of using native iOS frameworks, the application launches a hidden
**WKWebView** running **Three.js**.

The mesh is transferred to JavaScript using Base64 encoding.

### Consequences

- Duplicate memory allocation
- JavaScript bridge overhead
- Slower model conversion
- Increased processing time

Native Swift frameworks remove this entire processing layer.

---

## 3. Continuous High-Power Processing

Every LiDAR frame is processed in real time.

At 60 FPS this means:

- Continuous CPU utilization
- Continuous GPU utilization
- High battery consumption
- Device overheating

Once thermal limits are reached, iOS throttles performance, directly affecting
scan quality.

---

## 4. Fragile Cropping Pipeline

The current implementation detects the patient's face by rendering the mesh to
an image and running Apple's Vision framework.

This frequently fails due to:

- Poor lighting
- Low mesh contrast
- Partial face visibility
- Inadequate shading

### Consequences

- Neck detection failures
- Remaining torso geometry
- Background walls included
- Unusable clinical models

---

## 5. Processing Bottlenecks

The application performs several computationally expensive tasks simultaneously
during scanning:

- Mesh reconstruction
- Surface smoothing
- File conversion
- Face detection
- Live rendering

This significantly increases power consumption and reduces reliability.

---

# Why Rebuilding Is Recommended

The issues above are architectural rather than implementation bugs.

Resolving them requires replacing nearly every major subsystem:

- Capture engine
- Processing pipeline
- Export system
- Mesh cleanup
- Reconstruction engine
- Rendering pipeline

At that point, maintaining the existing architecture becomes more expensive than
building a modern solution from scratch.

A clean rebuild provides:

- Modern iOS APIs
- Better stability
- Reduced maintenance cost
- Long-term scalability

---

# Proposed Solution A

# Offline Native ARKit Pipeline

## Overview

This approach performs all scanning and reconstruction directly on the device.

No internet connection is required.

Patient data never leaves the device.

---

## Core Technologies

- ARKit Scene Reconstruction
- ARMeshAnchor
- Metal
- Metal Performance Shaders (MPS)
- ModelIO
- STL / OBJ / PLY Export

---

## Architecture

```text
LiDAR Capture
      │
      ▼
Keyframe Filtering
      │
      ▼
Depth Buffer + Camera Pose Storage
      │
      ▼
Deferred Reconstruction
      │
      ▼
GPU Mesh Processing (Metal)
      │
      ▼
Mesh Cleaning
      │
      ▼
Binary STL / OBJ / PLY Export
```

---

# Engineering Improvements

## Intelligent Frame Filtering

Rather than processing every LiDAR frame, a frame is accepted only when:

- Translation > 2 cm
- Rotation > 5°
- Minimum interval of 150 ms

### Benefits

- 80–90% fewer processed frames
- Lower battery consumption
- Reduced thermal load
- Smoother scanning experience

---

## Deferred Reconstruction

Heavy reconstruction is postponed until scanning is complete.

### Capture Phase

- Store depth maps
- Store camera poses
- Display lightweight preview

### Processing Phase

- Point cloud fusion
- Mesh generation
- Mesh cleaning
- Export

### Benefits

- Reduced CPU load
- Improved responsiveness
- Better battery life

---

## GPU Acceleration

Computationally intensive operations are moved from the CPU to Metal Compute
Shaders.

Examples include:

- Voxel filtering
- ICP registration
- Matrix transformations
- Point cloud processing

### Benefits

- Faster processing
- Lower heat generation
- Better energy efficiency

---

## Efficient Memory Management

Instead of storing full `ARFrame` objects:

Store only:

- Depth map
- Camera pose
- Confidence values

Immediately release image buffers.

### Benefits

- Reduced RAM usage
- Improved stability
- Better cache efficiency

---

## Clinical Export

Native export formats include:

- Binary STL
- OBJ
- PLY

No browser-based conversion required.

---

# Expected Clinical Performance

## Dimensional Accuracy

### Rear LiDAR

Accuracy:

**±1–2 mm**

Suitable for:

- Prosthetics
- Orthotics
- Limb measurements
- Wheelchair seating
- Scoliosis tracking

---

### Front TrueDepth

Accuracy:

**±0.5–1 mm**

Suitable for:

- Facial scanning
- Cranial modeling
- Ear modeling

---

# Advantages

- Fully offline
- Maximum patient privacy
- Low battery usage
- Native iOS performance
- Accurate metric measurements
- Fast export
- No cloud dependency

---

# Limitations

Visual appearance is less photorealistic than cloud photogrammetry.

Meshes prioritize measurement accuracy over visual realism.

---

# Proposed Solution B

# Polycam Cloud Reconstruction

Instead of reconstructing locally, the application uploads captured images and
depth information to Polycam.

Cloud infrastructure performs all reconstruction.

---

## Architecture

```text
Capture
    │
    ▼
Upload
    │
    ▼
Cloud Reconstruction
    │
    ▼
AI Segmentation
    │
    ▼
High Resolution Mesh
    │
    ▼
Download STL / GLB
```

---

# Advantages

- Extremely realistic models
- High-resolution textures
- Automatic background removal
- AI object segmentation
- Minimal device processing
- Very low battery consumption

---

# Limitations

- Internet connection required
- Ongoing API costs
- Patient data processed in the cloud
- Potential regulatory considerations
- Slight dimensional drift compared with native LiDAR

---

# Clinical Accuracy Comparison

| Feature                            | Offline ARKit | Polycam Cloud             |
| ---------------------------------- | ------------- | ------------------------- |
| Dimensional Accuracy               | ⭐⭐⭐⭐⭐    | ⭐⭐⭐⭐                  |
| Visual Quality                     | ⭐⭐⭐        | ⭐⭐⭐⭐⭐                |
| Battery Usage                      | ⭐⭐⭐⭐⭐    | ⭐⭐⭐⭐⭐                |
| Internet Required                  | No            | Yes                       |
| Patient Privacy                    | Excellent     | Depends on cloud policies |
| Clinical Manufacturing             | Excellent     | Good                      |
| Dermatology / Visual Documentation | Good          | Excellent                 |

---

# Comparison with Existing System

| Existing System                   | Offline Rebuild              | Polycam Cloud             |
| --------------------------------- | ---------------------------- | ------------------------- |
| Entire OBJ loaded into RAM        | Streamed binary processing   | Cloud processing          |
| Three.js conversion in WKWebView  | Native Swift export          | Cloud export              |
| High thermal load                 | GPU optimized                | Minimal device load       |
| Vision face detection             | LiDAR distance clipping      | AI segmentation           |
| Continuous processing during scan | Deferred processing pipeline | Cloud reconstruction      |
| High crash probability            | Stable native architecture   | Stable cloud architecture |

---

# Why Starting From Scratch Is the Better Investment

Although portions of the existing application could technically be reused, the
underlying architecture introduces limitations that will continue to impact
performance, reliability, and maintainability.

A clean rebuild offers:

## Reduced Technical Debt

Eliminates browser-based rendering, inefficient memory handling, and legacy
design constraints.

## Improved Performance

- Faster scanning
- Lower battery usage
- Reduced heat generation
- Better application stability

## Better Scalability

A modular architecture enables future additions such as:

- New scan types
- Additional export formats
- AI analysis
- Automated measurements
- Clinical reporting

without major architectural changes.

## Easier Maintenance

Fewer dependencies and cleaner subsystem separation reduce long-term development
costs.

## Future Ready

Built around Apple's latest ARKit, Metal, and Spatial Computing frameworks.

---

# Final Recommendation

Both proposed solutions solve the major architectural limitations present in
clinibosss V1, but they address different business priorities.

## Offline Native ARKit

Recommended when:

- Clinical measurement accuracy is critical
- Patient privacy is required
- Offline operation is necessary
- Manufacturing workflows depend on precise dimensions

Ideal for:

- Orthotics
- Prosthetics
- Rehabilitation
- Volume measurement
- Clinical assessment

---

## Polycam Cloud Reconstruction

Recommended when:

- Visual quality is the primary objective
- Automatic segmentation is desirable
- Internet connectivity is acceptable
- Cloud processing costs are acceptable

Ideal for:

- Patient education
- Dermatology documentation
- Marketing demonstrations
- Presentation-quality models

---

# Conclusion

Continuing development on the existing clinibosss V1 would require replacing
nearly every major subsystem, including capture, reconstruction, rendering,
export, and mesh cleanup. Incremental fixes would retain legacy complexity while
approaching the cost of a complete rebuild.

For this reason, we recommend developing a new modular platform from the ground
up.

Depending on project priorities, the platform can be implemented using either:

1. **Offline Native ARKit** for maximum clinical accuracy, privacy, and offline
   capability.

2. **Polycam Cloud Reconstruction** for superior visual quality, automated
   segmentation, and simplified on-device processing.

Both approaches provide a significantly more reliable, maintainable, and
scalable foundation than continuing development on the existing architecture.
