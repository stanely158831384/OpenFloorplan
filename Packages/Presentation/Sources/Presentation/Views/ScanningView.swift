import AppCore
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

public struct ScanningView: View {
    @ObservedObject private var viewModel: LeadFlowViewModel
    @State private var isShowingRoomPlanSheet = false
    @State private var isShowingPhotoCaptureSheet = false
    @State private var isShowingCameraFloorplanSheet = false
    @State private var isNavigatingToInterview = false
    @State private var sketchStrokes: [CameraSketchStroke] = []
    @State private var activeSketchPoints: [CGPoint] = []
    #if canImport(UIKit)
    @State private var pendingCapturedImage: UIImage?
    #endif
    @State private var pendingPhotoName: String = ""
    @State private var pendingPhotoDescription: String = ""
    @State private var isPromptingPhotoMetadata = false

    public init(viewModel: LeadFlowViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                previewPanel
                scanControls
                statusPanel

                NavigationLink(isActive: $isNavigatingToInterview) {
                    AIInterviewView(viewModel: viewModel)
                } label: {
                    EmptyView()
                }
                .hidden()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 20)
        }
        .background(PrototypeDesignSystem.bg.ignoresSafeArea())
        .navigationTitle("Scan")
        .inlineNavigationBarTitleDisplayModeIfSupported()
        .onAppear {
            viewModel.prepareForScanningStep()
        }
        #if os(iOS)
        .fullScreenCover(isPresented: $isShowingRoomPlanSheet) {
            roomPlanSheet
        }
        #else
        .sheet(isPresented: $isShowingRoomPlanSheet) {
            roomPlanSheet
        }
        #endif
        .fullScreenCover(isPresented: $isShowingCameraFloorplanSheet) {
            cameraFloorplanSheet
        }
        #if canImport(UIKit)
        .fullScreenCover(isPresented: $isShowingPhotoCaptureSheet) {
            CameraPhotoCaptureSheet(
                onCaptured: { image in
                    pendingCapturedImage = image
                    pendingPhotoName = ""
                    pendingPhotoDescription = ""
                    isShowingPhotoCaptureSheet = false
                    DispatchQueue.main.async {
                        isPromptingPhotoMetadata = true
                    }
                },
                onCancel: {
                    isShowingPhotoCaptureSheet = false
                }
            )
        }
        #endif
        .sheet(isPresented: $isPromptingPhotoMetadata) {
            photoMetadataSheet
        }
    }

    private var previewPanel: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.black)

            if usesCameraSketchMode {
                cameraPreviewWithSketch
            } else {
                VStack(spacing: 10) {
                    Image(systemName: routeIconName)
                        .font(.system(size: 38))
                        .foregroundStyle(.white)
                    Text(routeTitle)
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text(routeSubtitle)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.75))
                }
                .padding(.horizontal, 16)
                .multilineTextAlignment(.center)
            }
        }
        .frame(height: 280)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(alignment: .topLeading) {
            Text(routeBadge)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(PrototypeDesignSystem.brand)
                .clipShape(Capsule())
                .padding(14)
        }
    }

    private var scanControls: some View {
        VStack(spacing: 10) {
            if viewModel.canChooseIndoorCaptureMode {
                Picker("Capture Mode", selection: Binding(
                    get: { viewModel.preferCameraForIndoorCapture ? 1 : 0 },
                    set: { viewModel.setIndoorCaptureMode(useCamera: $0 == 1) }
                )) {
                    Text("LiDAR").tag(0)
                    Text("Camera Floorplan").tag(1)
                }
                .pickerStyle(.segmented)
            }

            if viewModel.scanRoute == .roomPlan {
                Toggle(isOn: $viewModel.enableColorReferenceCapture) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Enable Color Reference Capture")
                            .font(.subheadline.weight(.semibold))
                        Text("After LiDAR scan, capture color photos for better room context.")
                            .font(.caption)
                            .foregroundStyle(PrototypeDesignSystem.textSecondary)
                    }
                }
                .onChange(of: viewModel.enableColorReferenceCapture) { _, _ in
                    viewModel.updateColorReferenceModeMetadata()
                }
            } else if viewModel.canChooseIndoorCaptureMode {
                Text("Color scan is available in LiDAR mode. Switch Capture Mode to LiDAR to enable it.")
                    .font(.caption)
                    .foregroundStyle(PrototypeDesignSystem.textSecondary)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Area Context")
                    .font(.caption)
                    .foregroundStyle(PrototypeDesignSystem.textSecondary)
                    .textCase(.uppercase)

                TextField("Zone / Area (e.g. Master Bathroom)", text: $viewModel.scanZoneName)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(PrototypeDesignSystem.field)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                TextField("Floor (e.g. 2F / Basement)", text: $viewModel.scanFloorLabel)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(PrototypeDesignSystem.field)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                TextField("Area note", text: $viewModel.scanAreaNote, axis: .vertical)
                    .lineLimit(2 ... 4)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(PrototypeDesignSystem.field)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .onChange(of: viewModel.scanZoneName) { _, _ in viewModel.updateScanContextMetadata() }
            .onChange(of: viewModel.scanFloorLabel) { _, _ in viewModel.updateScanContextMetadata() }
            .onChange(of: viewModel.scanAreaNote) { _, _ in viewModel.updateScanContextMetadata() }

            Button(primaryButtonTitle) {
                startScan()
            }
            .buttonStyle(.borderedProminent)
            .tint(PrototypeDesignSystem.brand)
            .frame(maxWidth: .infinity)

            if viewModel.scanRoute == .roomPlan,
               viewModel.enableColorReferenceCapture,
               viewModel.draft?.scanResult?.source == .appleRoomPlan {
                Button("Capture Color Reference Photo") {
                    #if canImport(UIKit)
                    isShowingPhotoCaptureSheet = true
                    #endif
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity)
            }

            Button("Save Archive") {
                Task {
                    await viewModel.saveDraftManually()
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(PrototypeDesignSystem.brand)
            .frame(maxWidth: .infinity)

            if let message = viewModel.manualSaveStatusMessage {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if usesCameraSketchMode {
                HStack(spacing: 10) {
                    Button("Undo Sketch") {
                        guard !sketchStrokes.isEmpty else { return }
                        _ = sketchStrokes.removeLast()
                    }
                    .buttonStyle(.bordered)
                    .disabled(sketchStrokes.isEmpty)

                    Button("Clear Sketch") {
                        sketchStrokes.removeAll()
                        activeSketchPoints.removeAll()
                    }
                    .buttonStyle(.bordered)
                    .disabled(sketchStrokes.isEmpty && activeSketchPoints.isEmpty)
                }

                Text("Sketch paths: \(sketchStrokes.count)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Button("Continue to AI Interview") {
                isNavigatingToInterview = true
                Task {
                    await viewModel.prepareScopeQuestions()
                }
            }
            .buttonStyle(.plain)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(PrototypeDesignSystem.brand)
            .padding(.top, 2)
        }
        .prototypeCard()
    }

    private var statusPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Status")
                .font(.caption)
                .foregroundStyle(PrototypeDesignSystem.textSecondary)
                .textCase(.uppercase)

            if let status = viewModel.scanStatusMessage {
                Text(status)
                    .font(.footnote)
                    .foregroundStyle(.primary)
            } else {
                Text("Ready to capture. Start scan when you are positioned at the project site.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Divider()

            statusRow(label: "Source", value: viewModel.draft?.scanResult?.source.rawValue ?? "Pending")
            statusRow(label: "Estimated Area", value: areaText)

            if let workflow = scanMetadata["camera_floorplan_workflow"], !workflow.isEmpty {
                statusRow(label: "Camera Workflow", value: workflow)
            }
            if let quality = scanMetadata["camera_floorplan_quality"], !quality.isEmpty {
                statusRow(label: "Camera Quality", value: quality)
            }
            if let confidence = scanMetadata["camera_floorplan_confidence"], !confidence.isEmpty {
                statusRow(label: "Camera Confidence", value: confidence)
            }
            if let photoCount = scanMetadata["photo_count"], !photoCount.isEmpty {
                statusRow(label: "Photo Count", value: photoCount)
            }
            if scanMetadata["camera_floorplan_downgraded"] == "true" {
                Text("Single-photo draft mode is active. Capture a second 360 photo to improve geometry quality.")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }

            if let photoCount = viewModel.draft?.scanResult?.photoAttachments?.count, photoCount > 0 {
                HStack(alignment: .top) {
                    Text("Captured Photos")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(photoCount)")
                        .font(.footnote.weight(.semibold))
                }

                ForEach(viewModel.draft?.scanResult?.photoAttachments ?? []) { photo in
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("• \(photo.label)")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            if !photo.description.isEmpty {
                                Text(photo.description)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                    }
                }
            }

            if usesCameraSketchMode {
                HStack {
                    Text("Sketch Paths")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(sketchStrokes.count)")
                        .font(.footnote.weight(.semibold))
                }
            }

            if let modelURL = viewModel.draft?.scanResult?.lidarModelURL {
                HStack(alignment: .top) {
                    Text("LiDAR Model")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(modelURL.lastPathComponent)
                        .font(.footnote)
                        .multilineTextAlignment(.trailing)
                }
            }
        }
        .prototypeCard()
    }

    @ViewBuilder
    private var roomPlanSheet: some View {
        if #available(iOS 16.0, *) {
            RoomPlanScannerSheet { result in
                switch result {
                case let .success(scanResult):
                    try? viewModel.applyScanResult(scanResult)
                case let .failure(error):
                    viewModel.recordScanFailure(error)
                }
                isShowingRoomPlanSheet = false
            }
        } else {
            VStack(spacing: 12) {
                Text("RoomPlan requires iOS 16+")
                Button("Close") {
                    isShowingRoomPlanSheet = false
                }
            }
            .padding()
        }
    }

    @ViewBuilder
    private var photoMetadataSheet: some View {
        NavigationStack {
            Form {
                Section("Photo Info") {
                    TextField("Photo name", text: $pendingPhotoName)
                    TextField("Description (optional)", text: $pendingPhotoDescription, axis: .vertical)
                        .lineLimit(3, reservesSpace: true)
                }
            }
            .navigationTitle("Add Photo Details")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        #if canImport(UIKit)
                        pendingCapturedImage = nil
                        #endif
                        pendingPhotoName = ""
                        pendingPhotoDescription = ""
                        isPromptingPhotoMetadata = false
                        isShowingPhotoCaptureSheet = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        #if canImport(UIKit)
                        guard let image = pendingCapturedImage else { return }
                        do {
                            try viewModel.addCameraPhoto(
                                image,
                                named: pendingPhotoName,
                                description: pendingPhotoDescription
                            )
                        } catch {
                            viewModel.recordScanFailure(error)
                        }
                        pendingCapturedImage = nil
                        #endif
                        pendingPhotoName = ""
                        pendingPhotoDescription = ""
                        isPromptingPhotoMetadata = false
                        isShowingPhotoCaptureSheet = false
                    }
                }
            }
        }
    }

    private var primaryButtonTitle: String {
        switch viewModel.scanRoute {
        case .roomPlan:
            return "Start LiDAR Scan"
        case .videoWalkthrough:
            return "Start Camera Floorplan"
        case .outdoorVideoWithGPS:
            return "Start Outdoor Capture"
        }
    }

    private var routeBadge: String {
        switch viewModel.scanRoute {
        case .roomPlan:
            return "LiDAR"
        case .videoWalkthrough:
            return "Camera"
        case .outdoorVideoWithGPS:
            return "Outdoor + GPS"
        }
    }

    private var routeTitle: String {
        switch viewModel.scanRoute {
        case .roomPlan:
            return "RoomPlan LiDAR Capture"
        case .videoWalkthrough:
            return "ARKit Camera Floorplan"
        case .outdoorVideoWithGPS:
            return "Outdoor Video with GPS"
        }
    }

    private var routeSubtitle: String {
        switch viewModel.scanRoute {
        case .roomPlan:
            return "Walk slowly and capture all walls, doors and major objects."
        case .videoWalkthrough:
            return "Open camera floorplan and choose your workflow (360 photos, walk-loop, or anchor-calibrated)."
        case .outdoorVideoWithGPS:
            return "Record outdoor boundary video with location metadata."
        }
    }

    private var routeIconName: String {
        switch viewModel.scanRoute {
        case .roomPlan:
            return "sensor.fill"
        case .videoWalkthrough:
            return "camera.fill"
        case .outdoorVideoWithGPS:
            return "location.north.line.fill"
        }
    }

    private var areaText: String {
        if let squareFeet = viewModel.draft?.scanResult?.squareFeet, squareFeet > 0 {
            return "\(Int(squareFeet.rounded())) sq ft"
        }
        if let estimated = scanMetadata["camera_floorplan_area_sqft"], let value = Double(estimated), value > 0 {
            return "\(Int(value.rounded())) sq ft"
        }
        return "Pending"
    }

    private var usesCameraSketchMode: Bool {
        viewModel.scanRoute == .outdoorVideoWithGPS
    }

    private var scanMetadata: [String: String] {
        viewModel.draft?.scanResult?.metadata ?? [:]
    }

    private var sketchPointCount: Int {
        sketchStrokes.reduce(0) { $0 + $1.points.count }
    }

    @ViewBuilder
    private var cameraPreviewWithSketch: some View {
        ZStack {
            CameraPreviewContainerView()

            GeometryReader { proxy in
                ZStack {
                    ForEach(sketchStrokes) { stroke in
                        cameraSketchPath(for: stroke.points)
                            .stroke(.yellow, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    }

                    cameraSketchPath(for: activeSketchPoints)
                        .stroke(.yellow.opacity(0.8), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .local)
                        .onChanged { value in
                            let clamped = CGPoint(
                                x: min(max(value.location.x, 0), proxy.size.width),
                                y: min(max(value.location.y, 0), proxy.size.height)
                            )
                            activeSketchPoints.append(clamped)
                        }
                        .onEnded { _ in
                            guard activeSketchPoints.count > 1 else {
                                activeSketchPoints.removeAll()
                                return
                            }
                            sketchStrokes.append(CameraSketchStroke(points: activeSketchPoints))
                            activeSketchPoints.removeAll()
                        }
                )
            }
        }
    }

    private func cameraSketchPath(for points: [CGPoint]) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        for point in points.dropFirst() {
            path.addLine(to: point)
        }
        return path
    }

    private func statusRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.footnote.weight(.semibold))
                .multilineTextAlignment(.trailing)
        }
    }

    private func startScan() {
        switch viewModel.scanRoute {
        case .roomPlan:
            isShowingRoomPlanSheet = true
        case .videoWalkthrough:
            isShowingCameraFloorplanSheet = true
        case .outdoorVideoWithGPS:
            do {
                try viewModel.runScanSimulation()
                viewModel.updateCameraSketchMetadata(
                    strokeCount: sketchStrokes.count,
                    pointCount: sketchPointCount
                )
            } catch {
                viewModel.recordScanFailure(error)
            }
        }
    }
}

private struct CameraSketchStroke: Identifiable {
    let id = UUID()
    let points: [CGPoint]
}

extension ScanningView {
    @ViewBuilder
    private var cameraFloorplanSheet: some View {
        ARKitCameraFloorplanSheet { result in
            switch result {
            case let .success(scanResult):
                try? viewModel.applyScanResult(scanResult)
            case let .failure(error):
                viewModel.recordScanFailure(error)
            }
            isShowingCameraFloorplanSheet = false
        }
    }
}

#if canImport(UIKit) && canImport(AVFoundation)
import AVFoundation
import UIKit

private struct CameraPreviewContainerView: UIViewRepresentable {
    func makeUIView(context: Context) -> CameraPreviewUIView {
        let view = CameraPreviewUIView()
        view.startSession()
        return view
    }

    func updateUIView(_ uiView: CameraPreviewUIView, context: Context) {}
}

private final class CameraPreviewUIView: UIView {
    private let session = AVCaptureSession()
    private let previewLayer = AVCaptureVideoPreviewLayer()
    private var configured = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        previewLayer.videoGravity = .resizeAspectFill
        layer.addSublayer(previewLayer)
        backgroundColor = .black
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        previewLayer.frame = bounds
    }

    func startSession() {
        guard !configured else {
            if !session.isRunning { session.startRunning() }
            return
        }

        AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
            guard let self else { return }
            guard granted else { return }
            self.configureIfNeeded()
            if !self.session.isRunning {
                self.session.startRunning()
            }
        }
    }

    private func configureIfNeeded() {
        guard !configured else { return }
        session.beginConfiguration()
        session.sessionPreset = .high

        defer {
            session.commitConfiguration()
            configured = true
            previewLayer.session = session
        }

        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            return
        }

        session.addInput(input)
    }
}

private struct CameraPhotoCaptureSheet: UIViewControllerRepresentable {
    let onCaptured: (UIImage) -> Void
    let onCancel: () -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        picker.modalPresentationStyle = .fullScreen
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onCaptured: onCaptured, onCancel: onCancel)
    }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let onCaptured: (UIImage) -> Void
        private let onCancel: () -> Void

        init(onCaptured: @escaping (UIImage) -> Void, onCancel: @escaping () -> Void) {
            self.onCaptured = onCaptured
            self.onCancel = onCancel
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onCancel()
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let image = info[.originalImage] as? UIImage {
                onCaptured(image)
            } else {
                onCancel()
            }
        }
    }
}
#else
private struct CameraPreviewContainerView: View {
    var body: some View {
        ZStack {
            Color.black
            Text("Camera preview unavailable")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.7))
        }
    }
}
#endif
