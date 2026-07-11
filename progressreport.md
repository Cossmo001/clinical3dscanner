# Clinical 3D Scanner (cliniboss V2) - Progress Report

## 1. Executive Summary
This report summarizes the progress made in developing **cliniboss V2**, a native, offline-first, low-power iOS 3D scanning application. The project leverages **ARKit** (LiDAR & TrueDepth) and **Metal** GPU compute shaders to deliver precise 3D scans for clinical orthotics, prosthetics, and volumetric measurements without relying on external cloud processing.

We have successfully migrated from a cloud-dependent or high-power reconstruction workflow to a **decoupled capture-and-reconstruct flow**. Key architecture pillars—such as keyframe gating, binary cache management, spatial bounding box clipping, and native ModelIO serialization—are fully implemented in Swift and Metal.

---

## 2. Completed Implementations & Core Architecture

The V2 architecture is divided into the **Real-Time Capture Phase** (low computational footprint) and the **Deferred Processing/Export Phase** (offline calculation).

### A. Real-Time Capture Phase & Guidance
* **ARKit Integration (`ARSessionManager.swift`)**:
  - Implements **Entire Body** and **Head and Neck** configurations using LiDAR-backed Scene Reconstruction (`ARWorldTrackingConfiguration.SceneReconstruction.mesh`).
  - Implements **Detailed Facial Structure** configuration using the TrueDepth camera (`ARFaceTrackingConfiguration`).
  - Configures optimal depth frame semantics, falling back automatically from `.smoothedSceneDepth` to `.sceneDepth` based on device compatibility.
* **Keyframe Filtering (Spatial & Temporal Gating)**:
  - Designed and built a physical movement gate inside `ARSessionManager.shouldAcceptFrame(_:)` that discards redundant sensor frames to mitigate GPU overheating and conserve battery.
  - **Gating thresholds**: Temporal (`>= 150 ms`), Translation (`>= 2 cm`), and Rotation (`>= 5 degrees`).
* **Distance Guidance & Progress Indicators**:
  - Computes physical distance to target (using face anchor for TrueDepth; center pixels of the depth map for LiDAR) and maps feedback in real-time (`Too Close`, `Optimal Distance`, `Move Closer`).
  - Dynamic scanning progress calculations targeting optimal keyframe thresholds per mode (150 for Entire Body, 100 for Head & Neck, 60 for Facial Structure).
* **Temporary Binary Disk Caching (`BinaryCacheManager.swift`)**:
  - Rather than storing massive memory buffers of frame sequences (which causes RAM crashes), frame headers (timestamps, camera poses) and raw float depth maps are streamed asynchronously to a binary cache file (`.scanbin`) using a dedicated background dispatch queue (`com.cliniboss.cacheQueue`).

### B. User Interface & Multi-Engine Integration (`ContentView.swift`)
* **RealityKit View Container (`ARViewContainer.swift`)**:
  - Wraps `ARView` in SwiftUI. Integrates `.showSceneUnderstanding` debug options to display a low-poly wireframe preview in real-time, providing tactile operator feedback without draining CPU/GPU cycles.
* **Photogrammetry Engine (`ContentView.swift` / `PhotogrammetryEngine`)**:
  - Leverages iOS 17+ `PhotogrammetrySession` to asynchronously process sequence photos saved from keyframes during **Head and Neck** scans, converting them locally into highly detailed `USDZ` models.
* **Native Previews & Native Share Sheet**:
  - Integrated SwiftUI sheets with `QuickLookPreview` (wrapping `QLPreviewController`) so clinicians can immediately view and inspect the exported 3D USDZ files in full 3D.
  - Linked native sharing and saving sheets via `ActivityViewController`.

### C. Deferred Processing & Native Exporter (`ModelIOExporter.swift`)
* **3D Spatial Bounding Box Clipping**:
  - To prevent background walls, ceilings, and clutter from contaminating the scan, the exporter evaluates vertices relative to the camera starting position.
  - **Body scans**: Constrains volume to `Z in [-3.0, 0.5] meters`, `|X| <= 1.5 meters`, `Y in [-2.0, 1.0] meters`.
  - **Face and Head scans**: Clips objects strictly within a `Z in [-1.0, -0.1] meters` window, creating a tight bounding box in front of the camera.
* **Native ModelIO Export Pipeline**:
  - **`exportFaceMeshes`**: Maps vertices to 2D image coordinates, projects UV coordinates, patches structural gaps (fills eye sockets with flat quad meshes), overlays JPEG texture maps, and writes to USDZ.
  - **`exportMeshes`**: Iterates through LiDAR mesh anchors, applies bounding box clipping, and extracts vertex colors dynamically by converting YCbCr pixels (luma and chroma planes) into RGB values.
  - Supports full offline file exports to binary `.stl`, `.obj` (with MTL materials), and `.usdz` formats.

### D. GPU Math Shaders (`Shaders.metal`)
* **Metal Unprojection Kernel (`unprojectDepth`)**:
  - An offline Metal compute shader that reads 2D half-precision depth maps and converts them back to 3D points (`Point3D`) in world coordinates using camera intrinsics and the camera-to-world transformation matrix.
  - Includes a depth gate (`0.0` to `5.0` meters) to ignore invalid sensor outputs.

---

## 3. Directory Structure & File Map

Here is how the active components are organized inside the workspace:

```text
├── .agents/
│   └── rules/
│       └── 3dbuild.md                 # Workspace build config & rule templates
├── agent/
│   ├── apppurpose.md                  # Scope of clinical scanning modes (Body, Face, Head)
│   ├── detailedprojectbuild.md        # Master technical architecture & pipeline blueprints
│   └── plan.md                        # High-level technical planning documentation
├── cliniboss/
│   ├── clinibossApp.swift             # Main entry point of the Swift app
│   ├── cliniboss/
│   │   ├── ARSessionManager.swift     # Handles ARSession, gating logic, and distance tracking
│   │   ├── ARViewContainer.swift      # RealityKit wrapper displaying real-time wireframes
│   │   ├── BinaryCacheManager.swift   # High-efficiency binary caching (.scanbin) of depth maps
│   │   ├── MetalReconstructionEngine.swift  # Scaffolding for Metal-accelerated deferred fusion
│   │   ├── Shaders.metal              # Metal compute shader for unprojecting 2D depth to 3D
│   │   ├── ModelIOExporter.swift      # Mesh clipping, vertex coloring, and USDZ/OBJ serialization
│   │   ├── ImageExtractor.swift       # Frame pixel buffer JPEG conversion helpers
│   │   ├── ContentView.swift          # Main UI view controller, QuickLook, PhotogrammetryEngine
│   │   └── ActivityViewController.swift     # UIActivityViewController bridging for sharesheet
│   └── cliniboss.xcodeproj/           # Xcode project configuration
└── result/
    └── [Generated Scans].obj          # Verified exported test models
```

---

## 4. Current Status of Test Outputs
The local output folder (`result/`) contains several successful test meshes generated during system calibration trials:

These models confirm that the native Swift and ModelIO exporter is successfully executing bounding box clipping, compiling vertices, and writing valid wave-front OBJ files directly to the disk without external server dependencies.

---

## 5. Next Steps / Remaining Tasks

While the native, low-power capture and UI flow is solid, the following items remain to finalize V2 production readiness:

1. **Connect Binary Cache to Metal Shader Engine**:
   - Currently, [MetalReconstructionEngine.swift]is a stub. We need to implement the reader loop for the `.scanbin` file.
   - Build a compute pass in `MetalReconstructionEngine` that loads each cached depth frame, binds it to a Metal texture, runs `unprojectDepth` in [Shaders.metal], and executes a basic point cloud alignment/fusion algorithm.
2. **Refine Texture Projection & UV Mapping**:
   - Extend the [ModelIOExporter.swift] to support full UV unwrapping and texture atlas projections for raw LiDAR mesh outputs (currently LiDAR uses vertex color, whereas TrueDepth uses the projected JPEG texture).
3. **Calibrate and Validate Precision**:
   - Perform strict dimensional validation checks on physical calibration cylinders/scans to guarantee we hit target specifications:
     - Rear LiDAR Mode: `± 1.0 to 2.0 mm`
     - Front TrueDepth Face Mode: `± 0.5 to 1.0 mm`
4. **Memory Map Large Files**:
   - Integrate memory mapping for output serialization to prevent device crash/OOM situations when dealing with long scanning sessions.
