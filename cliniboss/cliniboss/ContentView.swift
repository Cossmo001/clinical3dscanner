//
//  ContentView.swift
//  cliniboss
//

import SwiftUI
import ARKit
import RealityKit
import QuickLook

struct ContentView: View {
    @StateObject private var sessionManager = ARSessionManager()
    @StateObject private var photogrammetryEngine = PhotogrammetryEngine()
    private var cacheManager: BinaryCacheManager?
    private let exporter = ModelIOExporter()
    
    @State private var isExporting = false
    @State private var exportedURL: URL?
    @State private var showShareSheet = false
    @State private var showPreview = false
    
    // We use a custom init so we can initialize the cacheManager with the sessionManager
    init() {
        let manager = ARSessionManager()
        _sessionManager = StateObject(wrappedValue: manager)
        self.cacheManager = BinaryCacheManager(sessionManager: manager)
    }
    
    var body: some View {
        ZStack {
            // AR View Container
            ARViewContainer(sessionManager: sessionManager)
                .edgesIgnoringSafeArea(.all)
            
            // Speed Warning Overlay
            if let warning = sessionManager.speedWarning {
                VStack {
                    Text(warning)
                        .font(.title2)
                        .fontWeight(.heavy)
                        .foregroundColor(.white)
                        .padding()
                        .background(Color.red.opacity(0.85))
                        .cornerRadius(12)
                        .padding(.top, 120)
                        .transition(.opacity)
                        .animation(.easeInOut, value: warning)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.red.opacity(0.15))
                .edgesIgnoringSafeArea(.all)
                .allowsHitTesting(false)
            }
            
            // Guide System UI
            if sessionManager.isScanning {
                VStack {
                    // Progress Bar
                    ProgressView(value: sessionManager.scanProgress)
                        .progressViewStyle(LinearProgressViewStyle(tint: sessionManager.scanProgress >= 1.0 ? .green : .blue))
                        .padding(.horizontal, 40)
                        .padding(.top, 60)
                        .scaleEffect(x: 1, y: 4, anchor: .center)
                    
                    Text("\(Int(sessionManager.scanProgress * 100))% Frames Cached")
                        .font(.caption)
                        .foregroundColor(.white)
                        .padding(.top, 8)
                    
                    // Dynamic Coverage Instructions Banner
                    Text(sessionManager.coverageMessage)
                        .font(.headline)
                        .multilineTextAlignment(.center)
                        .foregroundColor(.white)
                        .padding(.vertical, 8)
                        .padding(.horizontal, 16)
                        .background(Color.blue.opacity(0.85))
                        .cornerRadius(12)
                        .padding(.horizontal, 30)
                        .padding(.top, 10)
                    
                    // Coverage Details Badges
                    HStack(spacing: 15) {
                        // Orbit Progress Badge
                        HStack {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .foregroundColor(.cyan)
                            Text("Orbit: \(Int(sessionManager.orbitCoverage * 100))%")
                                .font(.caption)
                                .fontWeight(.bold)
                                .foregroundColor(.white)
                        }
                        .padding(.vertical, 6)
                        .padding(.horizontal, 12)
                        .background(Color.black.opacity(0.6))
                        .cornerRadius(15)
                        

                    }
                    .padding(.top, 8)
                    
                    Spacer()
                    
                    // Distance Guidance
                    Text(sessionManager.distanceStatus.rawValue)
                        .font(.title2)
                        .fontWeight(.bold)
                        .foregroundColor(.white)
                        .padding()
                        .background(colorForDistance(sessionManager.distanceStatus))
                        .cornerRadius(10)
                        .padding(.bottom, 20)
                }
            }
            
            VStack {
                // Mode Picker & Status
                if !sessionManager.isScanning {
                    VStack {
                        Picker("Scanning Mode", selection: $sessionManager.scanningMode) {
                            ForEach(ScanningMode.allCases, id: \.self) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .pickerStyle(SegmentedPickerStyle())
                        .padding()
                        .background(Color.black.opacity(0.5))
                        .cornerRadius(8)
                        .padding(.top, 50)
                        
                        // Tracking Status Banner
                        HStack {
                            Image(systemName: sessionManager.isTrackingReady ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .foregroundColor(sessionManager.isTrackingReady ? .green : .orange)
                            Text(sessionManager.trackingStatus)
                                .font(.subheadline)
                                .fontWeight(.medium)
                                .foregroundColor(.white)
                        }
                        .padding(.vertical, 8)
                        .padding(.horizontal, 16)
                        .background(Color.black.opacity(0.7))
                        .cornerRadius(20)
                        .padding(.top, 8)
                    }
                }
                
                Spacer()
                
                // Controls
                HStack {
                    Spacer()
                    
                    if !isExporting && !photogrammetryEngine.isProcessing {
                        Button(action: {
                            if sessionManager.isScanning {
                                sessionManager.stopScanning()
                                if let _ = cacheManager?.endScan() {
                                    exportScan()
                                }
                            } else {
                                cacheManager?.startNewScan()
                                sessionManager.startScanning()
                            }
                        }) {
                            Text(sessionManager.isScanning ? "Stop Scan & Export" : (sessionManager.isTrackingReady ? "Start Scan" : "Initializing..."))
                                .font(.headline)
                                .foregroundColor(.white)
                                .padding()
                                .background(buttonColor())
                                .cornerRadius(10)
                        }
                        .disabled(!sessionManager.isScanning && !sessionManager.isTrackingReady)
                        .padding(.bottom, 40)
                    }
                    
                    Spacer()
                }
            }
            
            // Full Screen Loading / Processing Overlay
            if isExporting || photogrammetryEngine.isProcessing {
                VStack {
                    if photogrammetryEngine.isProcessing {
                        ProgressView(value: photogrammetryEngine.progress)
                            .progressViewStyle(LinearProgressViewStyle(tint: .blue))
                            .padding(.horizontal, 40)
                            .scaleEffect(x: 1, y: 4, anchor: .center)
                        
                        Text("Processing 3D Model: \(Int(photogrammetryEngine.progress * 100))%")
                            .font(.headline)
                            .foregroundColor(.white)
                            .padding(.top, 24)
                        
                        Text("Please do not close the app.")
                            .font(.subheadline)
                            .foregroundColor(.gray)
                            .padding(.top, 8)
                    } else {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                            .scaleEffect(2.0)
                        
                        Text("Exporting...")
                            .font(.headline)
                            .foregroundColor(.white)
                            .padding(.top, 24)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black.opacity(0.85))
                .edgesIgnoringSafeArea(.all)
            }
            
            // Error overlay
            if let error = sessionManager.sessionError {
                VStack {
                    Text("Error")
                        .font(.headline)
                        .foregroundColor(.red)
                    Text(error)
                        .multilineTextAlignment(.center)
                        .padding()
                    Button("Dismiss") {
                        sessionManager.sessionError = nil
                    }
                    .padding()
                }
                .background(Color.white.opacity(0.9))
                .cornerRadius(15)
                .padding()
            }
        }
        .onAppear {
            sessionManager.configureARSession(reset: true)
        }
        .onChange(of: sessionManager.scanningMode) { _ in
            sessionManager.configureARSession(reset: true)
        }
        .onDisappear {
            sessionManager.stopScanning()
        }
        .sheet(isPresented: $showPreview) {
            if let url = exportedURL {
                VStack {
                    HStack {
                        Button("Done") {
                            showPreview = false
                        }
                        .padding()
                        
                        Spacer()
                        
                        Button(action: {
                            showShareSheet = true
                        }) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.title2)
                        }
                        .padding()
                    }
                    
                    QuickLookPreview(url: url)
                        .edgesIgnoringSafeArea(.bottom)
                }
                .sheet(isPresented: $showShareSheet) {
                    ActivityViewController(activityItems: [url])
                }
            }
        }
    }
    
    private func exportScan() {
        guard let frame = sessionManager.session.currentFrame else { return }
        let transform = frame.camera.transform
        let mode = sessionManager.scanningMode
        
        if mode == .headAndNeck || mode == .entireBody {
            guard let folder = sessionManager.photogrammetryFolder else {
                sessionManager.sessionError = "No images captured for photogrammetry."
                return
            }
            
            photogrammetryEngine.process(inputFolder: folder, format: "usdz") { result in
                DispatchQueue.main.async {
                    switch result {
                    case .success(let url):
                        self.exportedURL = url
                        self.autoSaveFile(from: url)
                        self.showPreview = true
                    case .failure(let error):
                        self.sessionManager.sessionError = "Photogrammetry failed: \(error.localizedDescription)"
                    }
                }
            }
        } else if mode == .facialStructure {
            isExporting = true
            let faceAnchors = frame.anchors.compactMap { $0 as? ARFaceAnchor }
            guard !faceAnchors.isEmpty else {
                sessionManager.sessionError = "No face meshes found to export."
                isExporting = false
                return
            }
            
            exporter.exportFaceMeshes(faceAnchors, cameraTransform: transform, frame: frame, format: .usdz) { result in
                DispatchQueue.main.async {
                    self.isExporting = false
                    switch result {
                    case .success(let url):
                        self.exportedURL = url
                        self.autoSaveFile(from: url)
                        self.showPreview = true
                    case .failure(let error):
                        self.sessionManager.sessionError = "Export failed: \(error.localizedDescription)"
                    }
                }
            }
            
        } else {
            isExporting = true
            let anchors = frame.anchors.compactMap { $0 as? ARMeshAnchor }
            guard !anchors.isEmpty else {
                sessionManager.sessionError = "No meshes found to export."
                isExporting = false
                return
            }
            
            let startTransformInverse = sessionManager.startTransformInverse ?? simd_float4x4(1)
            let initialTargetDistance = sessionManager.initialTargetDistance
            exporter.exportMeshes(anchors, frame: frame, mode: mode, startTransformInverse: startTransformInverse, initialTargetDistance: initialTargetDistance, format: .usdz) { result in
                DispatchQueue.main.async {
                    self.isExporting = false
                    switch result {
                    case .success(let url):
                        self.exportedURL = url
                        self.autoSaveFile(from: url)
                        self.showPreview = true
                    case .failure(let error):
                        self.sessionManager.sessionError = "Export failed: \(error.localizedDescription)"
                    }
                }
            }
        }
    }
    
    /// Automatically copies the final exported scan file to the application's persistent Documents directory.
    private func autoSaveFile(from tempURL: URL) {
        let fileManager = FileManager.default
        let documentsURL = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first!
        
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        let dateString = formatter.string(from: Date())
        
        let prefix: String
        switch sessionManager.scanningMode {
        case .entireBody: prefix = "upperbody"
        case .headAndNeck: prefix = "headscan"
        case .facialStructure: prefix = "facescan"
        }
        
        let newFileName = "cliniboss_\(prefix)_\(dateString).\(tempURL.pathExtension)"
        let destinationURL = documentsURL.appendingPathComponent(newFileName)
        
        do {
            if fileManager.fileExists(atPath: destinationURL.path) {
                try fileManager.removeItem(at: destinationURL)
            }
            try fileManager.copyItem(at: tempURL, to: destinationURL)
            print("Auto-saved scan to Documents folder: \(destinationURL.path)")
        } catch {
            print("Auto-save failed: \(error.localizedDescription)")
        }
    }
    
    // UI Helpers
    private func colorForDistance(_ status: DistanceStatus) -> Color {
        switch status {
        case .tooClose, .tooFar:
            return Color.red.opacity(0.8)
        case .optimal:
            return Color.green.opacity(0.8)
        case .unknown:
            return Color.gray.opacity(0.8)
        }
    }
    
    private func buttonColor() -> Color {
        if !sessionManager.isScanning {
            return sessionManager.isTrackingReady ? .blue : .gray
        }
        // If scanning and 100% complete, make it green to encourage stopping
        if sessionManager.scanProgress >= 1.0 { return .green }
        return .red
    }
}

#Preview {
    ContentView()
}

struct ActivityViewController: UIViewControllerRepresentable {
    var activityItems: [Any]
    var applicationActivities: [UIActivity]? = nil

    func makeUIViewController(context: UIViewControllerRepresentableContext<ActivityViewController>) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: activityItems, applicationActivities: applicationActivities)
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: UIViewControllerRepresentableContext<ActivityViewController>) {}
}

struct QuickLookPreview: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: QLPreviewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(url: url)
    }

    class Coordinator: NSObject, QLPreviewControllerDataSource {
        let url: URL
        init(url: URL) { self.url = url }
        
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
            return url as QLPreviewItem
        }
    }
}

// MARK: - Photogrammetry Engine
class PhotogrammetryEngine: ObservableObject {
    @Published var isProcessing: Bool = false
    @Published var progress: Double = 0.0
    @Published var error: String? = nil
    
    #if !targetEnvironment(simulator)
    private var session: PhotogrammetrySession?
    #endif
    private var processingTask: Task<Void, Never>?
    
    func process(inputFolder: URL, format: String = "obj", completion: @escaping (Result<URL, Error>) -> Void) {
        #if targetEnvironment(simulator)
        completion(.failure(NSError(domain: "Photogrammetry", code: 1, userInfo: [NSLocalizedDescriptionKey: "Photogrammetry is not supported on the Simulator."])))
        #else
        guard PhotogrammetrySession.isSupported else {
            completion(.failure(NSError(domain: "Photogrammetry", code: 1, userInfo: [NSLocalizedDescriptionKey: "Photogrammetry is not supported on this device."])))
            return
        }
        
        var configuration = PhotogrammetrySession.Configuration()
        
        let outputURL = FileManager.default.temporaryDirectory.appendingPathComponent("cliniboss_headscan_\(UUID().uuidString).\(format)")
        
        do {
            let session = try PhotogrammetrySession(input: inputFolder, configuration: configuration)
            self.session = session
            let request = PhotogrammetrySession.Request.modelFile(url: outputURL, detail: .reduced)
            
            isProcessing = true
            progress = 0.0
            self.error = nil
            
            processingTask = Task {
                do {
                    for try await output in session.outputs {
                        switch output {
                        case .processingComplete:
                            DispatchQueue.main.async {
                                self.isProcessing = false
                                completion(.success(outputURL))
                            }
                        case .requestError(_, let requestError):
                            DispatchQueue.main.async {
                                self.isProcessing = false
                                self.error = "Processing failed: \(requestError.localizedDescription)"
                                completion(.failure(requestError))
                            }
                        case .requestProgress(_, let fractionComplete):
                            DispatchQueue.main.async {
                                self.progress = fractionComplete
                            }
                        default: break
                        }
                    }
                } catch {
                    DispatchQueue.main.async {
                        self.isProcessing = false
                        self.error = error.localizedDescription
                        completion(.failure(error))
                    }
                }
            }
            try session.process(requests: [request])
        } catch {
            isProcessing = false
            completion(.failure(error))
        }
        #endif
    }
    
    func cancel() {
        #if !targetEnvironment(simulator)
        session?.cancel()
        #endif
        processingTask?.cancel()
        isProcessing = false
    }
}
