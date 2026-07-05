# Offline ARKit vs. Polycam API (Online): Quality Comparison

When comparing the quality of the offline ARKit mesh to the online Polycam API, it depends on how **quality** is defined: **Visual/Aesthetic Quality** versus **Geometric/Clinical Accuracy**.

---

## 1. Visual & Aesthetic Quality (The Winner: Polycam API)
If "quality" means how realistic, clean, and detailed the 3D model looks to the human eye:

* **Polycam API (Online):** **Significantly Better.**
  * Uses advanced photogrammetry (and newer technologies like NeRFs or Gaussian Splatting) on high-end cloud GPUs.
  * Captures extremely sharp textures, fine creases in skin, exact colors, and clean geometric edges.
  * The model looks like a high-fidelity 3D photograph of the patient.
* **Offline ARKit (Local):** **Coarse / CAD-like.**
  * Generates a mesh with vertex colors or a low-resolution texture map to save local memory.
  * Edges of the body/limbs can look slightly "melted" or rounded off.
  * Suitable for measurements, but visually looks like a simple 3D CAD asset.

---

## 2. Geometric & Dimensional Quality (The Winner: Offline ARKit)
If "quality" means how precisely the 3D model matches the physical dimensions ($1\text{ to }1$ metric scale) of the patient:

* **Offline ARKit (Local):** **More Consistent.**
  * Directly maps the physical time-of-flight reflections of the LiDAR laser.
  * It does not "guess" shapes; it simply records exact physical coordinates where the laser hits.
  * **Metric scale is guaranteed** to be consistent across the entire model.
* **Polycam API (Online):** **Subject to Scale Drift / Distortion.**
  * Photogrammetry relies on matching pixels between photos. If a patient has smooth, featureless skin (e.g., a leg with no hair, tattoos, or distinct markers), the algorithm struggles to match pixels and may "warp" or "hallucinate" the curve.
  * While it uses LiDAR to anchor the scale, minor dimensional scaling errors ($\pm 3\%$ drift) are common in cloud reconstructions, which can be critical for orthotics.

---

## Summary Verdict

* **Use the Offline ARKit Pipeline if:** You are making custom orthotics, prosthetics, or volume measurements where a **$\pm 1\text{ mm}$ error is a fail condition**.
* **Use the Polycam API (Online) if:** You are tracking wound healing, dermatology conditions, or doing visual orthopedic assessments where **what the scan looks like** is more important than sub-millimeter manufacturing tolerances.
