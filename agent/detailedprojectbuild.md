# Detailed Project Build Document: clinibosss V2

This document serves as the master specification and implementation blueprint for the **clinibosss V2** mobile clinical 3D scanning application. It defines a high-performance, offline-first, native iOS ARKit and Metal-accelerated scanning pipeline.

---

## 1. Executive Summary & V2 Process Architecture

The **clinibosss V2** application provides local, low-power, and accurate 3D reconstructions on iOS Pro/iPad Pro devices. It uses a decoupled capture-and-reconstruct flow to optimize hardware performance and memory usage.

```mermaid
graph TD
    Start([Scan Initiated]) --> Capture[Capture LiDAR Depth Maps & Poses]
    Capture --> Gate{Keyframe Filter Gate}
    Gate -- Distance/Rotation/Time Gated --> Cache[Write to Binary Cache File]
    Gate -- Redundant Frame --> Ignore[Discard Frame]
    Cache --> FramePreview[Render Low-Poly Wireframe Preview at 15-30 FPS]
    FramePreview --> ScanComplete{Scan Finished?}
    ScanComplete -- No --> Capture
    ScanComplete -- Yes --> DeferredProc[Run Deferred Reconstruction: Metal Shaders]
    DeferredProc --> UVMapping[UV Unwrapping & Texture Projection]
    UVMapping --> Clip[Apply 3D Spatial Clipping Bounds < 1.2m]
    Clip --> NativeExport[Native Swift ModelIO Export: OBJ with Texture Map / USDZ]
    NativeExport --> End([Saved to Local Storage])
```

### V2 Core Pillars
* **Memory Optimization:** Binary-file caching and memory-mapped streams replace large text-string buffers to maintain a minimal RAM footprint.
* **Native Processing:** Swift and ModelIO handle spatial files natively, eliminating web-view bridge overhead and JavaScript duplication.
* **Efficient Frame Management:** Spatial and temporal frame-gating eliminates 80–90% of redundant sensor calculations.
* **Volumetric Clipping:** A native 3D spatial clip volume removes background walls and clutter automatically without face-detection logic.
* **Parallel Performance:** GPU-bound Metal compute shaders handle heavy registration, downsampling, and alignment.

---

## 2. Core Architectural Specification

The V2 architecture is built on the Offline Native ARKit pipeline:

| Metric / Parameter | Specification / Details |
| :--- | :--- |
| **Reconstruction Location** | Fully On-Device (Offline-First) |
| **Dimensional Accuracy** | **$\pm 1.0\text{ to }2.0\text{ mm}$** (LiDAR)<br>**$\pm 0.5\text{ to }1.0\text{ mm}$** (TrueDepth) |
| **Visual / Texture Quality** | High-fidelity UV-mapped texture overlay |
| **Power & Battery Profile** | Optimized via Keyframe Gating & Metal Shaders |
| **Patient Privacy** | Excellent (Data never leaves local device storage) |
| **Clinical Suitability** | Custom orthotics, prosthetics, volumetric measurement |
---

## 3. Engineering Specifications for Selected Native Pipeline

To achieve low-power consumption, high frame rates, and metric consistency without internet dependency, the offline native reconstruction pipeline leverages five core architectural strategies:

### A. Keyframe Filtering (Spatial & Temporal Gating)
Instead of feeding all 60 FPS LiDAR frames to the spatial tracking pipeline, the scan gate filters incoming frames based on physical movement thresholds:
* **Translation Gate:** Move $>2\text{ cm}$ relative to the last keyframe.
* **Rotation Gate:** Rotate $>5^\circ$ relative to the last keyframe.
* **Temporal Gate:** Minimum elapsed duration of $150\text{ ms}$ between accepted frames.
* **Result:** Eliminates 80–90% of redundant calculations, preserving CPU/GPU resources and maintaining stable thermal profiles.

### B. Decoupled & Deferred Reconstruction
The pipeline decouples real-time user feedback from heavy geometric computation:
1. **Capture Phase:** Write raw depth maps (`sceneDepth` or `smoothedSceneDepth`) and camera transformation matrices directly to a temporary binary memory cache. A lightweight, low-poly wireframe preview is rendered at a power-efficient $15\text{ to }30\text{ FPS}$.
2. **Processing Phase:** Once the scan is marked complete by the operator, the application launches the deferred reconstruction engine, performing ICP (Iterative Closest Point) alignment, point fusion, and hole filling in a single post-processing pass.

### C. Metal-Accelerated Spatial Processing
Avoid CPU bottlenecks by offloading heavy matrix math and point-cloud manipulation to Metal Shaders:
* **Compute Kernels:** Write custom `.metal` compute kernels to perform Voxel Grid Filtering (downsampling), normal vector estimation, and ICP alignment.
* **Direct GPU Buffering:** Retain vertex arrays inside dedicated `MTLBuffer` containers, minimizing high-overhead CPU-GPU memory copies.

### D. Smart Memory Allocation
* **Optimized Image Buffer Retention:** Retain only the selected keyframe camera image buffers (gated by the keyframe filter) compressed in JPEG/HEIC format within the binary cache. Discard all intermediate/non-keyframe camera images immediately to manage RAM pressure while preserving necessary imagery for UV texture projection.
* **Half-Precision (Float16):** Use 16-bit float values (`Float16` / `half`) for point coordinates and normal vectors, cutting RAM bandwidth and storage footprints in half.

### E. Spatial Bounding Box Clipping (Distance Clipping)
To ensure automatic and reliable mesh cropping, V2 implements a native 3D spatial clip volume.
* ARKit is configured to discard and ignore all `ARMeshAnchor` geometry generated beyond a strict metric threshold:
  $$\text{Depth} > 1.2\text{ meters}$$
* This physically trims background walls, ceilings, and clutter in real time during the voxelization phase, ensuring a clean clinical mesh without post-processing guesswork.

---

## 4. Rebuild Implementation Plan

The V2 project execution is structured into four sequential phases:

```mermaid
graph LR
    subgraph Phase 1: Native ARKit Engine
        P1_Start([Start]) --> P1_ARKit[Configure ARKit Scene Reconstruction]
        P1_ARKit --> P1_Gating[Apply Spatial/Temporal Keyframe Gating]
    end

    subgraph Phase 2: Deferred Metal Reconstruction
        P1_Gating --> P2_Cache[Write Raw Depth & Poses to Binary Cache]
        P2_Cache --> P2_Metal[Metal Shaders: ICP Alignment & Voxel Fusion]
    end

    subgraph Phase 3: Clean Native Export
        P2_Metal --> P3_UV[UV Unwrapping & Texture Atlas Generation]
        P3_UV --> P3_Clip[Apply Spatial Distance Clipping < 1.2m]
        P3_Clip --> P3_ModelIO[Swift ModelIO Export: OBJ/MTL, USDZ, STL]
    end

    subgraph Phase 4: Calibration & Optimization
        P3_ModelIO --> P4_MemMap[Memory-Map Large Clinical Scans]
        P4_MemMap --> P4_Calib[Validate Precision: LiDAR 1-2mm / Face 0.5-1mm]
        P4_Calib --> V2_Ready([V2 Production Ready])
    end
```

### Phase Details

#### **Phase 1: Native iOS ARKit & Keyframe Filtering**
* **Objectives:** Build native `ARWorldTrackingConfiguration.SceneReconstruction` capture engine.
* **Key Deliverables:** Implementation of the spatial/temporal gating logic.

#### **Phase 2: Deferred Reconstruction & Metal Acceleration**
* **Objectives:** Build the binary cache for raw depth maps (`sceneDepth`) and camera poses.
* **Key Deliverables:** Metal compute shaders for point cloud fusion and ICP alignment.

#### **Phase 3: Clean Export, UV Texturing & Native Serialization**
* **Objectives:** Implement native UV unwrapping, texture coordinate projection from cached keyframe images, and exporting to textured OBJ (with PNG texture atlas and MTL) or USDZ via Swift and ModelIO.
* **Key Deliverables:** UV texture generation pipeline and spatial bounding box clipping algorithms to physically trim meshes beyond $1.2\text{ m}$.

#### **Phase 4: Optimization, Calibration & Accuracy Validation**
* **Objectives:** Memory-map output files to prevent RAM exhaustion on large scans.
* **Key Deliverables:** Validate output meshes against known physical calibration targets ($\pm 1.0\text{ to }2.0\text{ mm}$ for LiDAR, $\pm 0.5\text{ to }1.0\text{ mm}$ for TrueDepth).

---

## 5. Summary Matrix of Target Metrics

| Specification | Target Value / Protocol | Notes |
| :--- | :--- | :--- |
| **Rear LiDAR Accuracy** | $\pm 1.0\text{ to }2.0\text{ mm}$ | Optimized for distance between $30\text{ and }80\text{ cm}$. |
| **Front TrueDepth Accuracy** | $\pm 0.5\text{ to }1.0\text{ mm}$ | Best for face scans, ears, or high-detail landmarks. |
| **Frame Process Rate** | $10\text{ to }15\text{ Hz}$ (Gated) | Reduces thermal footprint compared to raw $60\text{ FPS}$ stream. |
| **Clip Volume Bounds** | $x, y \in [-0.5, 0.5]\text{ m}$, $z \le 1.2\text{ m}$ | Direct volumetric clipping, removing background clutter. |
| **Output Formats** | Binary STL, OBJ (with UV texture map & MTL), USDZ | Full offline generation directly on Swift threads. |
...........................................
**The $ sign is just a formular not a currency and the / sign stands for ± plus or minus**  