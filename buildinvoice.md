# INVOICE



---

### **Billed From**

**Fetadify IT**

### **Billed To**

**Cliniboss Systems**\
Clinical 3D Scanning \
_Project:_ clinibosss V2 Rebuild

---

## **Project Description**

Full architectural overhaul and software rebuild of the **clinibosss**
application. Transitioning from the legacy V1 architecture (Web-view based
Three.js rendering, face-crop post-processing, and high-RAM OBJ parsing) to a
native, high-efficiency, offline-first iOS ARKit & Metal pipeline.

---

## **Line Items**

| Description                                                                                                                                                                                                                                                                                                                     | Qty | Unit Price |   Total    |
| :------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | :-: | :--------: | :--------: |
| **Phase 1: Native iOS ARKit & Keyframe Filtering**<br>• Implementation of native `ARWorldTrackingConfiguration.SceneReconstruction` capture engine.<br>• Integration of spatial & temporal keyframe gating (translation $>2\text{ cm}$, rotation $>5^\circ$, interval $>150\text{ ms}$) to reduce raw frame overhead by 80-90%. |  1  |  700.00 €  |  700.00 €  |
| **Phase 2: Deferred Reconstruction & Metal Acceleration**<br>• Setup of binary caching pipeline for raw depth maps (`sceneDepth`/`smoothedSceneDepth`) and camera poses.<br>• Offloading computation-heavy mesh fusion, ICP alignment, and spatial transformations to GPU via Metal Compute Shaders.                            |  1  |  600.00 €  |  600.00 €  |
| **Phase 3: Clean Export & Native Mesh Serialization**<br>• Creation of offline binary STL, PLY, and OBJ writers directly in Swift (ModelIO), replacing legacy Javascript/WKWebView rendering bridge.<br>• Spatial bounding box clipping algorithms to physically trim meshes beyond clinical range ($1.2\text{ m}$).            |  1  |  400.00 €  |  400.00 €  |
| **Phase 4: Optimization, Calibration & Accuracy Validation**<br>• Memory-mapping optimization for large-scale clinical scans to prevent OOM crashes.<br>• Verification of dimensional target metrics ($\pm 1.0\text{ to }2.0\text{ mm}$ for LiDAR, $\pm 0.5\text{ to }1.0\text{ mm}$ for TrueDepth).                            |  1  |  300.00 €  |  300.00 €  |

---

### **Summary**

|                                 |                |
| :------------------------------ | -------------: |
| **Subtotal:**                   |     2,000.00 € |
| **VAT (Reverse Charge / B2B):** |         0.00 € |
| **Total Due:**                  | **2,000.00 €** |

---
