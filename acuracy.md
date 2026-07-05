# Clinical Scan Quality & Accuracy (iOS LiDAR)

This document details the expected scanning quality, precision limits, and clinical viability of using iOS LiDAR and TrueDepth sensors.

---

## 1. Metric Accuracy & Resolution Specs

The "quality" of a clinical scan is measured by both **Dimensional Accuracy** (metric scale error) and **Mesh Resolution** (surface detail density).

### A. Dimensional Accuracy
Under optimal scanning conditions (distance of $30\text{ to }80\text{ cm}$, static subject):

* **Rear LiDAR (ARKit):** **$\pm 1.0\text{ to }2.0\text{ mm}$** of dimensional error.
  * *Clinical Fit:* Highly suitable for prosthetics, custom orthotics (foot/limb casts), cranial molding helmets, torso/scoliosis tracking, and custom wheelchair seating.
* **Front TrueDepth (FaceID / Structured Light):** **$\pm 0.5\text{ to }1.0\text{ mm}$** of error.
  * *Clinical Fit:* Best for high-precision facial/dental scans or ear canal modeling, but requires close-up scanning ($20\text{ to }50\text{ cm}$).

### B. Mesh & Surface Resolution
* **Raw Sensor Resolution:** The rear LiDAR sensor captures a depth map of $256 \times 192$ points (approximately 49,000 depth points per frame).
* **Fused Mesh Density:** During the offline post-processing phase (TSDF Fusion), the reconstruction voxel grid can be configured down to **$1.0\text{ mm}$**. This generates a smooth, watertight, closed 3D manifold mesh representing muscles, contours, and landmarks cleanly.
* **Photorealistic Textures:** Projecting the device's main RGB camera stream ($12\text{ or }48\text{ MP}$) onto the generated 3D geometry provides high-resolution color representation, useful for tracking dermatological conditions, surgical markers, or wound margins.

---

## 2. Comparison: iOS vs. Specialized Clinical Scanners

| Parameter | iOS LiDAR / TrueDepth | Industrial Scanner (e.g., EinScan, Go!Scan 3D) |
| :--- | :--- | :--- |
| **Accuracy** | $\pm 1.0\text{ to }2.0\text{ mm}$ (LiDAR) <br> $\pm 0.5\text{ to }1.0\text{ mm}$ (TrueDepth) | $\pm 0.05\text{ to }0.5\text{ mm}$ |
| **Device Cost** | ~$1,000 (standard iPhone/iPad Pro) | $5,000 – $25,000+ |
| **Portability** | Fits in pocket; fully wireless, offline | Requires high-performance laptop + cabling |
| **Ease of Use** | High (familiar mobile app UI) | Medium to Low (requires continuous calibration) |
| **Target Area** | Limbs, torso, orthotics, prosthetics, posture | Micro-accuracy (dental crowns, jewelry, small mechanical parts) |

---

## 3. Operational Factors Affecting Scan Quality

To consistently achieve the maximum accuracy of $\pm 1.0\text{ to }2.0\text{ mm}$, the scanning process must control the following variables:

1. **Patient Movement:** ARKit's SLAM tracking assumes a static scene. If the patient moves their limb, it causes double-surfacing (overlapping mesh layers). The patient must remain completely still.
2. **Optimal Scan Distance:** The sweet spot is **$30\text{ to }80\text{ cm}$** from the target body part. Scanning too close ($<20\text{ cm}$ for LiDAR) or too far ($>1.5\text{ m}$) degrades precision exponentially.
3. **Ambient Lighting:** While LiDAR uses active infrared (meaning depth capture works in the dark), ARKit’s visual SLAM tracking requires decent ambient lighting to prevent tracking drift.
4. **Surface Reflectivity:** Extremely dark (carbon fiber/black fabric) or highly specular (wet/metallic/glossy) surfaces absorb or scatter the infrared laser, causing noise or holes in the mesh. Standard clinical environments typically do not present these limitations.
