# Technical Architecture: Offline, Low-Power Clinical 3D Scanner (iOS LiDAR)

This document details the technical aspects of building an offline, energy-efficient 3D scanning pipeline specifically for iOS devices with LiDAR capabilities (e.g., iPhone Pro/Pro Max and iPad Pro models).

---

## 1. Core API Selection: Native ARKit vs. Object Capture

To ensure low power consumption and full offline capability, the choice of Apple's spatial frameworks is critical:

| API / Framework | How it Works | Power Efficiency | Offline Support | Recommendation |
| :--- | :--- | :--- | :--- | :--- |
| **ARKit Scene Reconstruction** (`ARWorldTrackingConfiguration.SceneReconstruction`) | Uses hardware-accelerated ISP and Neural Engine pipelines to generate a real-time 3D mesh (`ARMeshAnchor`). | **High** (Optimized at the OS level) | Fully Offline | **Recommended** for body/limb scans. |
| **Object Capture API** (iOS 17+) | Performs full photogrammetry reconstruction using series of photos and depth maps. | **Low** (Extremely CPU/GPU-heavy; causes thermal throttling) | On-Device (requires high-end A17 Pro/M-series) | **Not recommended** for rapid clinical workflows. |

---

## 2. Low-Power Engineering Strategies

Running 3D reconstruction locally drains battery primarily through heavy GPU, CPU, and screen usage. The following strategies mitigate this:

### A. Keyframe Filtering (Spatial & Temporal)
LiDAR sensor streams run at **60 FPS**. Processing every depth frame rapidly heats the device and exhausts the battery.
* **Mechanism:** Implement an incoming frame gate. Only accept a depth frame into the meshing/reconstruction buffer if:
  * **Translation:** The camera has moved by $> 2\text{ cm}$.
  * **Rotation:** The camera has rotated by $> 5^\circ$.
  * **Time:** A minimum interval has passed (e.g., at least $150\text{ ms}$).
* **Result:** Reduces real-time processing requirements by up to 80-90% without sacrificing clinical mesh accuracy.

### B. Decoupled Processing Pipeline
Do not attempt to reconstruct, smooth, and close the clinical mesh in real time.
1. **Capture Phase (Low Power):** 
   * Store raw depth maps (downsampled to float arrays) and camera poses in memory or a temporary binary cache.
   * Render a low-poly preview or point cloud for visual guidance at **30 FPS** or **15 FPS** rather than 60 FPS.
2. **Post-Processing Phase (Deferred):**
   * After the scan is complete, execute the heavy alignment, point-cloud fusion, meshing, and cleaning. This isolates the computational spike to a short post-scan window rather than running it continuously.

### C. GPU Acceleration with Metal
Avoid running math-heavy operations (e.g., Voxel Grid Filtering or normal estimation) on the CPU.
* **MTLBuffers:** Load captured points into a Metal Buffer (`MTLBuffer`) and keep them in GPU memory. Passing data between CPU and GPU is high-overhead.
* **Compute Shaders:** Write custom Metal Compute Shaders or leverage **Metal Performance Shaders (MPS)** for fast matrix transformations and spatial registration (e.g., Iterative Closest Point).

### D. Smart Memory & Data Representation
* **Avoid keeping full `ARFrame` objects:** They contain high-resolution color buffers. Immediately extract the depth map (`sceneDepth` or `smoothedSceneDepth`) and camera transformation matrix, and release the `ARFrame` memory.
* **Float16 Precision:** Use half-precision floats for points/normals when storing point clouds. This halves memory bandwidth and improves cache locality.

### E. Clinical Data Export
Serialize the final mesh to lightweight, standard formats fully offline:
* **STL:** Industry standard for orthotics and 3D printing; supports compact binary format.
* **OBJ / PLY:** Supports vertex coloring (if visual tracking of skin/wound color is necessary).
