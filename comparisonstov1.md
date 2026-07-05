# Comparison: Proposed Solutions vs. clinibosss-1 (V1)

This document maps the architectural flaws and bugs found in the previous
codebase (`clinibosss-1`) directly against the new proposed solutions (both
Offline ARKit and Online Polycam API).

---

## 1. Technical Analysis: Flaws vs. New Architecture

### A. Memory & Performance Crashes (High RAM Usage)

- **V1 Error:** The codebase loaded full, uncompressed OBJ files into memory at
  once as a single string, splitting it with
  `.components(separatedBy: .newlines)`. For scans $>50\text{MB}$, this
  triggered memory spikes. It also instantiated a hidden `WKWebView` running
  `Three.js` to convert OBJ to GLB via JavaScript, moving raw model data across
  the native-JS bridge using inefficient Base64 encoding.
- **Offline Solution:**
  - **Keyframe Filtering:** Limits the quantity of data captured in the first
    place by gating frames based on spatial movements.
  - **Direct Serialization:** Write points/normals directly to binary formats
    (e.g., STL or PLY) in Swift using memory-mapped streams, removing the
    text-parsing overhead.
- **Online Solution (Polycam API):**
  - The device does not process or convert files locally. It captures the raw
    camera/depth feed and streams it to the cloud. The processing, conversion,
    and meshing are offloaded entirely.

### B. Thermal Throttling & Battery Drain

- **V1 Error:** Processed incoming depth maps and camera imagery continuously at
  the maximum rate (60 FPS) on the CPU and within the WebView thread. This
  caused rapid heat generation, triggering iOS to throttle CPU cores, dim the
  screen, and disrupt tracking stability.
- **Offline Solution:**
  - Uses **Metal Compute Shaders** to parallelize calculations (like spatial
    searches or voxel grid downsampling) directly on the unified memory GPU.
  - Reduces visual rendering of the live preview to 15–30 FPS with
    low-complexity wireframes.
- **Online Solution (Polycam API):**
  - On-device usage is restricted to standard camera frame recording and
    background network upload, resulting in negligible thermal load.

### C. Fragile Face-Detection & Crop Failures

- **V1 Error:** Relied on taking a 2D snapshot of the model against a flat white
  background and passing it to Apple's Vision API to find the chin and crop the
  model. It failed frequently (`faceNotFound`) due to a lack of
  shading/contrast, resulting in dirty scans (torso, walls) being uploaded.
  Additionally, a collection mutation bug (`scene.rootNode.childNodes`) caused
  half the model elements to be skipped during loading.
- **Offline Solution:**
  - **LiDAR Distance Clipping:** Configures ARKit to ignore spatial mesh anchors
    beyond a specified distance (e.g., $>1.2\text{ m}$). This physically trims
    away walls and background clutter without requiring fragile face-detection
    routines.
- **Online Solution (Polycam API):**
  - Utilizes state-of-the-art cloud-based AI segmentation (object masking). The
    cloud automatically isolates the target subject from its background
    workspace.

---

## 2. Comparison Summary Matrix

| V1 Flaw / Limitation            | Proposed Offline ARKit Solution                                          | Proposed Online (Polycam API) Solution                 |
| :------------------------------ | :----------------------------------------------------------------------- | :----------------------------------------------------- |
| **Out-Of-Memory (OOM) Crashes** | Stream-based binary file writing (avoiding single large String buffers). | File processing and rendering offloaded to cloud GPUs. |
| **Slow OBJ $\to$ GLB Bridge**   | Native Swift ModelIO or direct binary STL/PLY export.                    | Offloaded to Cloud API; returns GLB/STL directly.      |
| **High Thermal Load**           | Spatial gating (10–15Hz capture) + GPU/Metal offloading.                 | Power usage limited to video recording and upload.     |
| **Unreliable Neck Cropping**    | Direct LiDAR distance clipping bounds.                                   | Cloud-based object-masking segmentation.               |
| **Collection Mutation Bug**     | Correct Swift index copying when moving nodes.                           | N/A (mesh generation handled entirely in the cloud).   |
