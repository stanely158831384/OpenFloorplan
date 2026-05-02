import AppCore
import SwiftUI

#if canImport(UIKit) && canImport(ARKit)
import ARKit
import SceneKit
import UIKit

private enum CameraFloorplanWorkflow: String, CaseIterable, Identifiable {
    case quick360Draft
    case walkLoopNoAnchor
    case photo360Capture
    case anchorCalibrated

    var id: String { rawValue }

    var title: String {
        switch self {
        case .quick360Draft:
            return "Quick 360 Draft"
        case .walkLoopNoAnchor:
            return "Walk Loop (No Anchor)"
        case .photo360Capture:
            return "360 Photography"
        case .anchorCalibrated:
            return "Anchor Calibrated"
        }
    }

    var subtitle: String {
        switch self {
        case .quick360Draft:
            return "Fast sketch from camera points for preview."
        case .walkLoopNoAnchor:
            return "Walk around room boundary once. App auto-builds outline from motion trace."
        case .photo360Capture:
            return "Standard flow uses 2 photos. If only 1 photo is captured, output auto-downgrades to draft."
        case .anchorCalibrated:
            return "Use one known distance anchor for deliverable dimensions."
        }
    }

    var metadataValue: String {
        switch self {
        case .quick360Draft:
            return "quick_360_draft"
        case .walkLoopNoAnchor:
            return "walk_loop_no_anchor"
        case .photo360Capture:
            return "photo_360_capture"
        case .anchorCalibrated:
            return "anchor_calibrated"
        }
    }

    var requiresCalibration: Bool {
        self == .anchorCalibrated
    }
}

public struct ARKitCameraFloorplanSheet: View {
    private let onFinished: (Result<ScanResult, Error>) -> Void

    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = ARKitFloorplanCaptureModel()
    @State private var workflow: CameraFloorplanWorkflow = .quick360Draft
    @State private var anchorStartIndex: Int = 0
    @State private var anchorEndIndex: Int = 1
    @State private var knownDistanceMetersText: String = ""
    @State private var isShowingPhoto360Camera = false
    @State private var isShowingPhotoAdjustmentSheet = false

    public init(onFinished: @escaping (Result<ScanResult, Error>) -> Void) {
        self.onFinished = onFinished
    }

    private var knownDistanceMeters: Double? {
        let raw = knownDistanceMetersText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        let normalized = raw.replacingOccurrences(of: ",", with: ".")
        guard let value = Double(normalized), value > 0 else { return nil }
        return value
    }

    private var calibration: ARKitFloorplanCaptureModel.AnchorCalibration? {
        guard workflow.requiresCalibration else { return nil }
        guard let knownDistanceMeters else { return nil }
        return model.makeCalibration(
            startIndex: anchorStartIndex,
            endIndex: anchorEndIndex,
            knownDistanceMeters: knownDistanceMeters
        )
    }

    private var canFinish: Bool {
        if workflow == .photo360Capture {
            return !model.photo360Attachments.isEmpty
        }
        if workflow == .walkLoopNoAnchor, model.isWalkLoopRecording {
            return false
        }
        guard model.floorPoints.count >= 3 else { return false }
        if workflow.requiresCalibration {
            return calibration != nil
        }
        return true
    }

    private var photo360StatusText: String {
        let count = model.photo360Attachments.count
        if count >= 2 {
            return "Standard quality ready (\(count) photos)."
        }
        if count == 1 {
            return "Auto-downgrade active: single-photo draft mode."
        }
        return "Capture at least 1 photo. 2 photos are recommended."
    }

    private var photo360StatusColor: Color {
        let count = model.photo360Attachments.count
        if count >= 2 { return .green }
        if count == 1 { return .orange }
        return .yellow
    }

    private var rotationProgressLabel: String {
        "\(model.rotationCoveragePercent)%"
    }

    private var areaLabel: String {
        model.areaLabel(using: calibration)
    }

    private var availablePointIndices: [Int] {
        Array(0..<max(model.floorPoints.count, 1))
    }

    private var calibrationStatusText: String {
        guard workflow.requiresCalibration else {
            return "Quick mode exports draft geometry without dimensional calibration."
        }
        guard model.floorPoints.count >= 2 else {
            return "Add at least 2 points to enable anchor calibration."
        }
        guard let calibration else {
            return "Choose two different points and enter known distance in meters."
        }
        return "Scale \(format(calibration.scaleFactor))x | measured \(format(calibration.measuredDistanceMeters)) m -> target \(format(calibration.knownDistanceMeters)) m"
    }

    public var body: some View {
        ZStack(alignment: .top) {
            ARKitFloorplanCameraView(model: model)
                .ignoresSafeArea()

            VStack(spacing: 10) {
                HStack {
                    Button("Cancel") {
                        onFinished(.failure(NSError(
                            domain: "ARKitFloorplan",
                            code: 0,
                            userInfo: [NSLocalizedDescriptionKey: "User cancelled camera floorplan capture."]
                        )))
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)

                    Spacer()

                    Text("Camera Floorplan")
                        .font(.headline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial)
                        .clipShape(Capsule())

                    Spacer()

                    Button("Done") {
                        finishCapture()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!canFinish)
                }

                Picker("Workflow", selection: $workflow) {
                    ForEach(CameraFloorplanWorkflow.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: workflow) { _, newValue in
                    model.setWorkflowHint(newValue)
                }

                HStack(spacing: 10) {
                    statChip(title: "Points", value: "\(model.floorPoints.count)")
                    statChip(title: "Walls", value: "\(model.wallSegmentCount(using: calibration))")
                    statChip(title: "Area", value: areaLabel)
                }

                if workflow == .photo360Capture {
                    statChip(title: "360 Photos", value: "\(model.photo360Attachments.count)")
                    statChip(title: "Rotation", value: rotationProgressLabel)
                }

                Text(workflow.subtitle)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.42))
                    .clipShape(Capsule())

                if workflow.requiresCalibration {
                    calibrationPanel
                }
                if workflow == .walkLoopNoAnchor {
                    walkLoopPanel
                }
                if workflow == .photo360Capture {
                    photo360Panel
                }

                Text(model.hintText)
                    .font(.footnote)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.black.opacity(0.45))
                    .clipShape(Capsule())
            }
            .padding(12)
        }
        .onAppear {
            model.setWorkflowHint(workflow)
            normalizeAnchorSelections()
            if workflow == .photo360Capture, model.canAdjustPhotoEstimate {
                model.preparePhotoAdjustmentSeed()
            }
        }
        .onChange(of: model.floorPoints.count) { _, _ in
            normalizeAnchorSelections()
        }
        .onChange(of: model.photo360Attachments.count) { _, newValue in
            if workflow == .photo360Capture, newValue >= 2 {
                model.preparePhotoAdjustmentSeed()
            }
        }
        .fullScreenCover(isPresented: $isShowingPhoto360Camera) {
            SinglePhotoCaptureSheet(
                onCaptured: { image in
                    do {
                        try model.addPhoto360(image)
                    } catch {
                        model.hintText = "Failed to save 360 photo: \(error.localizedDescription)"
                    }
                    isShowingPhoto360Camera = false
                },
                onCancel: {
                    isShowingPhoto360Camera = false
                }
            )
        }
        .sheet(isPresented: $isShowingPhotoAdjustmentSheet) {
            PhotoFloorplanAdjustmentSheet(model: model)
        }
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 10) {
                Button(workflow == .photo360Capture ? "Remove Last Photo" : "Undo Point") {
                    if workflow == .photo360Capture {
                        model.removeLastPhoto360()
                    } else {
                        model.removeLastPoint()
                    }
                }
                .buttonStyle(.bordered)
                .disabled(workflow == .photo360Capture ? model.photo360Attachments.isEmpty : model.floorPoints.isEmpty)

                Button(workflow == .photo360Capture ? "Clear Photos" : "Reset") {
                    if workflow == .photo360Capture {
                        model.clearPhoto360()
                    } else {
                        model.resetPoints()
                    }
                }
                .buttonStyle(.bordered)
                .disabled(workflow == .photo360Capture ? model.photo360Attachments.isEmpty : model.floorPoints.isEmpty)

                Spacer()

                Text(bottomHintText)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(.regularMaterial)
        }
    }

    @ViewBuilder
    private var walkLoopPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Walk Loop Capture")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .textCase(.uppercase)

            Text("Start capture, walk around wall boundary once, then stop to auto-generate floor corners.")
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.9))

            HStack(spacing: 10) {
                Button(model.isWalkLoopRecording ? "Stop & Build Outline" : "Start Walk Loop") {
                    if model.isWalkLoopRecording {
                        model.stopWalkLoopCapture()
                    } else {
                        model.startWalkLoopCapture()
                    }
                }
                .buttonStyle(.borderedProminent)

                Text("Samples: \(model.walkLoopSampleCount)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.95))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.35))
                    .clipShape(Capsule())
            }
        }
        .padding(10)
        .background(Color.black.opacity(0.42))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    @ViewBuilder
    private var photo360Panel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("360 Capture")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .textCase(.uppercase)

            Text("Step 1: tap Start Rotation Guide and rotate around once. Step 2: capture Photo A. Step 3: move to opposite side and repeat for Photo B.")
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.9))

            Text(photo360StatusText)
                .font(.caption.weight(.semibold))
                .foregroundStyle(photo360StatusColor)

            ProgressView(value: Double(model.rotationCoveragePercent), total: 100) {
                Text("Rotation Coverage: \(rotationProgressLabel)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
            }
            .tint(.mint)

            HStack(spacing: 8) {
                Button(model.isRotationGuideRunning ? "Restart Rotation" : "Start Rotation Guide") {
                    model.startRotationGuide()
                }
                .buttonStyle(.bordered)

                if model.rotationGuideCompleted {
                    Text("Rotation complete")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                } else {
                    Text("Rotate device slowly on the spot")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.85))
                }
            }

            Button("Capture 360 Photo") {
                isShowingPhoto360Camera = true
            }
            .buttonStyle(.borderedProminent)
            .disabled(!model.rotationGuideCompleted)

            if model.photo360Attachments.count >= 2 {
                HStack(spacing: 8) {
                    Button("Adjust Auto Floorplan") {
                        model.preparePhotoAdjustmentSeed()
                        isShowingPhotoAdjustmentSheet = true
                    }
                    .buttonStyle(.bordered)

                    Text("Confidence: \(model.photoAdjustmentConfidenceLabel.uppercased()) \(Int((model.photoAdjustmentConfidenceScore * 100).rounded()))%")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.mint)
                }
                Text("Ready for next step: tap Done (top-right) to return, then tap Continue to AI Interview.")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.green)
            }
        }
        .padding(10)
        .background(Color.black.opacity(0.42))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    @ViewBuilder
    private var calibrationPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Anchor Calibration")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .textCase(.uppercase)

            HStack(spacing: 8) {
                Picker("Anchor A", selection: $anchorStartIndex) {
                    ForEach(availablePointIndices, id: \.self) { idx in
                        Text("P\(idx + 1)").tag(idx)
                    }
                }
                .pickerStyle(.menu)
                .disabled(model.floorPoints.count < 2)

                Picker("Anchor B", selection: $anchorEndIndex) {
                    ForEach(availablePointIndices, id: \.self) { idx in
                        Text("P\(idx + 1)").tag(idx)
                    }
                }
                .pickerStyle(.menu)
                .disabled(model.floorPoints.count < 2)

                TextField("Known distance (m)", text: $knownDistanceMetersText)
                    .textFieldStyle(.roundedBorder)
                    .keyboardType(.decimalPad)
            }

            Text(calibrationStatusText)
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.88))
        }
        .padding(10)
        .background(Color.black.opacity(0.42))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    @ViewBuilder
    private func statChip(title: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.weight(.semibold))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.thinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func normalizeAnchorSelections() {
        let count = model.floorPoints.count
        guard count > 0 else {
            anchorStartIndex = 0
            anchorEndIndex = 1
            return
        }

        anchorStartIndex = min(max(anchorStartIndex, 0), count - 1)
        anchorEndIndex = min(max(anchorEndIndex, 0), count - 1)

        if count >= 2, anchorStartIndex == anchorEndIndex {
            anchorEndIndex = (anchorStartIndex + 1) % count
        }
    }

    private func format(_ value: Double) -> String {
        String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    private var bottomHintText: String {
        if workflow == .walkLoopNoAnchor {
            return "Walk around room boundary slowly"
        }
        if workflow == .photo360Capture {
            if model.photo360Attachments.count >= 2 {
                return "Two-photo standard ready, tap Done"
            }
            if model.rotationGuideCompleted {
                return "Now capture 360 photo"
            }
            return "Start guide and rotate device 360 degrees first"
        }
        return "Tap floor corners in order"
    }

    private func finishCapture() {
        do {
            let result = try model.finalizeScanResult(
                workflow: workflow,
                calibration: calibration
            )
            onFinished(.success(result))
            dismiss()
        } catch {
            onFinished(.failure(error))
            dismiss()
        }
    }
}

private final class ARKitFloorplanCaptureModel: ObservableObject {
    struct AnchorCalibration {
        let startIndex: Int
        let endIndex: Int
        let knownDistanceMeters: Double
        let measuredDistanceMeters: Double
        let scaleFactor: Double
    }

    private struct EstimatedSegment2D {
        let x1: Double
        let y1: Double
        let x2: Double
        let y2: Double
    }

    private struct EstimatedPhotoFloorplan {
        let points: [SIMD3<Float>]
        let wallSegments: [EstimatedSegment2D]
        let doorSegments: [EstimatedSegment2D]
        let windowSegments: [EstimatedSegment2D]
        let openingSegments: [EstimatedSegment2D]
        let areaSquareMeters: Double
        let confidenceLabel: String
        let debugMetadata: [String: String]
    }

    private struct PoseSnapshot {
        let position: SIMD3<Float>
        let yawRadians: Float
        let timestamp: TimeInterval
    }

    private struct GrayscaleFrame {
        let width: Int
        let height: Int
        let pixels: [UInt8]
    }

    private struct FrameMetrics {
        let meanLuma: Double
        let edgeDensity: Double
        let verticalEdgeRatio: Double
        let horizontalEdgeRatio: Double
        let edgeSpreadRatio: Double
    }

    private struct PairMetrics {
        let similarity: Double
        let shiftXNorm: Double
        let shiftYNorm: Double
        let parallaxScore: Double
        let luminanceDelta: Double
        let edgeDelta: Double
        let baselineMeters: Double
        let yawDeltaNormalized: Double
        let hasPosePair: Bool
        let frameA: FrameMetrics
        let frameB: FrameMetrics
    }

    private struct PhotoEstimateSeed {
        let widthMeters: Double
        let depthMeters: Double
        let doorCenterRatio: Double
        let doorOnFrontWall: Bool
        let doorSpanMeters: Double
        let windowCenterRatio: Double
        let windowOnRightWall: Bool
        let windowSpanMeters: Double
        let pairMetrics: PairMetrics?
        let sourceTag: String
    }

    @Published var floorPoints: [SIMD3<Float>] = []
    @Published var hintText: String = "Move slowly, point at floor corners, and tap to place points."
    @Published var isWalkLoopRecording: Bool = false
    @Published var walkLoopSampleCount: Int = 0
    @Published var photo360Attachments: [ScanPhotoAttachment] = []
    @Published var isRotationGuideRunning: Bool = false
    @Published var rotationGuideCompleted: Bool = false
    @Published var rotationCoveragePercent: Int = 0

    private var currentWorkflow: CameraFloorplanWorkflow = .quick360Draft
    private var walkTracePoints: [SIMD3<Float>] = []
    private var lastWalkTracePoint: SIMD3<Float>?
    private var lastWalkSampleTime: TimeInterval = 0
    private let rotationSectorTarget: Int = 12
    private var rotationVisitedSectors: Set<Int> = []
    private var rotationStartYaw: Float?
    private var lastRotationSampleTime: TimeInterval = 0
    private var latestPoseSnapshot: PoseSnapshot?
    private var photoPoseSnapshots: [UUID: PoseSnapshot] = [:]
    private var seededPhotoAdjustmentFingerprint: String?

    @Published var photoAdjustmentsEnabled: Bool = false
    @Published var photoAdjustmentWidthMeters: Double = 4.8
    @Published var photoAdjustmentDepthMeters: Double = 3.6
    @Published var photoAdjustmentDoorCenterRatio: Double = 0
    @Published var photoAdjustmentDoorOnFrontWall: Bool = true
    @Published var photoAdjustmentDoorSpanMeters: Double = 0.9
    @Published var photoAdjustmentWindowCenterRatio: Double = 0
    @Published var photoAdjustmentWindowOnRightWall: Bool = true
    @Published var photoAdjustmentWindowSpanMeters: Double = 1.2
    @Published var photoAdjustmentConfidenceLabel: String = "medium"
    @Published var photoAdjustmentConfidenceScore: Double = 0

    private let minPhotoWidthMeters = 2.6
    private let maxPhotoWidthMeters = 9.5
    private let minPhotoDepthMeters = 2.4
    private let maxPhotoDepthMeters = 8.5

    func wallSegmentCount(using calibration: AnchorCalibration?) -> Int {
        wallSegments(from: calibratedPoints(using: calibration)).count
    }

    func areaSquareMeters(using calibration: AnchorCalibration?) -> Double {
        areaSquareMeters(for: calibratedPoints(using: calibration))
    }

    func areaSquareFeet(using calibration: AnchorCalibration?) -> Double {
        areaSquareMeters(using: calibration) * 10.7639
    }

    func areaLabel(using calibration: AnchorCalibration?) -> String {
        let value = areaSquareFeet(using: calibration)
        if value <= 0 { return "Pending" }
        return "\(Int(value.rounded())) sq ft"
    }

    func append(point: SIMD3<Float>) {
        floorPoints.append(point)
        hintText = "Point \(floorPoints.count) captured. Keep going along wall boundary."
    }

    var allowsTapCapture: Bool {
        currentWorkflow != .walkLoopNoAnchor
    }

    func notifyTapDisabledInWalkMode() {
        hintText = "Walk mode uses motion trace. Tap Start Walk Loop and walk around boundary."
    }

    func removeLastPoint() {
        guard !floorPoints.isEmpty else { return }
        _ = floorPoints.popLast()
        if floorPoints.isEmpty {
            hintText = "All points removed. Tap floor corners to start again."
        } else {
            hintText = "Removed last point. Remaining points: \(floorPoints.count)."
        }
    }

    func addPhoto360(_ image: UIImage) throws {
        guard let data = image.jpegData(compressionQuality: 0.92) else {
            throw NSError(
                domain: "ARKitFloorplan",
                code: 21,
                userInfo: [NSLocalizedDescriptionKey: "Unable to encode captured image."]
            )
        }
        let directory = try RenoDataPaths.photoScanImagesDirectoryURL()
        let fileName = "photo360-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(8)).jpg"
        let fileURL = directory.appendingPathComponent(fileName)
        try data.write(to: fileURL, options: .atomic)

        let index = photo360Attachments.count + 1
        let label: String
        let description: String
        switch index {
        case 1:
            label = "360 Photo A"
            description = "Primary 360 context shot"
        case 2:
            label = "360 Photo B"
            description = "Opposite-side 360 context shot"
        default:
            label = "360 Photo \(index)"
            description = "Supplemental 360 context shot"
        }
        let attachment = ScanPhotoAttachment(
            label: label,
            description: description,
            fileURL: fileURL
        )
        photo360Attachments.append(attachment)
        if let latestPoseSnapshot {
            photoPoseSnapshots[attachment.id] = latestPoseSnapshot
        }
        rotationGuideCompleted = false
        isRotationGuideRunning = false
        rotationCoveragePercent = 0
        rotationVisitedSectors.removeAll()
        rotationStartYaw = nil
        lastRotationSampleTime = 0
        if photo360Attachments.count >= 2 {
            preparePhotoAdjustmentSeed(force: true)
            hintText = "Captured \(photo360Attachments.count) 360 photo(s). Standard ready. Tap Done to continue."
        } else {
            hintText = "Captured first 360 photo. Rotate again and capture Photo B."
        }
    }

    func removeLastPhoto360() {
        guard let attachment = photo360Attachments.popLast() else { return }
        try? FileManager.default.removeItem(at: attachment.fileURL)
        photoPoseSnapshots.removeValue(forKey: attachment.id)
        if photo360Attachments.count < 2 {
            seededPhotoAdjustmentFingerprint = nil
            photoAdjustmentsEnabled = false
        } else {
            seededPhotoAdjustmentFingerprint = nil
            preparePhotoAdjustmentSeed(force: true)
        }
        if photo360Attachments.isEmpty {
            hintText = "All 360 photos removed."
        } else {
            hintText = "Removed last photo. Remaining \(photo360Attachments.count)."
        }
    }

    func clearPhoto360() {
        for attachment in photo360Attachments {
            try? FileManager.default.removeItem(at: attachment.fileURL)
        }
        photo360Attachments.removeAll()
        photoPoseSnapshots.removeAll()
        seededPhotoAdjustmentFingerprint = nil
        photoAdjustmentsEnabled = false
        rotationGuideCompleted = false
        isRotationGuideRunning = false
        rotationCoveragePercent = 0
        rotationVisitedSectors.removeAll()
        rotationStartYaw = nil
        lastRotationSampleTime = 0
        hintText = "Cleared all 360 photos."
    }

    func resetPoints() {
        floorPoints.removeAll()
        walkTracePoints.removeAll()
        walkLoopSampleCount = 0
        isWalkLoopRecording = false
        lastWalkTracePoint = nil
        lastWalkSampleTime = 0
        isRotationGuideRunning = false
        rotationGuideCompleted = false
        rotationCoveragePercent = 0
        rotationVisitedSectors.removeAll()
        rotationStartYaw = nil
        lastRotationSampleTime = 0
        photoPoseSnapshots.removeAll()
        seededPhotoAdjustmentFingerprint = nil
        photoAdjustmentsEnabled = false
        if currentWorkflow == .walkLoopNoAnchor {
            hintText = "Reset complete. Tap Start Walk Loop to capture again."
        } else {
            hintText = "Reset complete. Tap floor corners to capture again."
        }
    }

    func preparePhotoAdjustmentSeed(force: Bool = false) {
        guard let seed = computeAutoPhotoEstimateSeed() else { return }
        let fingerprint = photoEstimateFingerprint()
        let shouldSeed = force || seededPhotoAdjustmentFingerprint != fingerprint
        if shouldSeed {
            applySeedToAdjustments(seed)
            photoAdjustmentsEnabled = false
            seededPhotoAdjustmentFingerprint = fingerprint
        } else if let pair = seed.pairMetrics {
            let confidence = estimatePhotoConfidence(pair)
            photoAdjustmentConfidenceLabel = confidence.label
            photoAdjustmentConfidenceScore = confidence.score
        }
    }

    func resetPhotoAdjustmentsToAuto() {
        preparePhotoAdjustmentSeed(force: true)
        hintText = "Reset to auto-estimated floorplan."
    }

    var canAdjustPhotoEstimate: Bool {
        photo360Attachments.count >= 2
    }

    var photoAdjustmentWidthRange: ClosedRange<Double> {
        minPhotoWidthMeters...maxPhotoWidthMeters
    }

    var photoAdjustmentDepthRange: ClosedRange<Double> {
        minPhotoDepthMeters...maxPhotoDepthMeters
    }

    var photoAdjustmentDoorSpanRange: ClosedRange<Double> {
        0.6...1.8
    }

    var photoAdjustmentWindowSpanRange: ClosedRange<Double> {
        0.6...2.6
    }

    var photoAdjustmentAreaLabel: String {
        let areaSqFt = photoAdjustmentWidthMeters * photoAdjustmentDepthMeters * 10.7639
        return "\(Int(areaSqFt.rounded())) sq ft"
    }

    func setPhotoAdjustmentWidth(_ value: Double) {
        photoAdjustmentsEnabled = true
        photoAdjustmentWidthMeters = clamp(value, min: minPhotoWidthMeters, max: maxPhotoWidthMeters)
    }

    func setPhotoAdjustmentDepth(_ value: Double) {
        photoAdjustmentsEnabled = true
        photoAdjustmentDepthMeters = clamp(value, min: minPhotoDepthMeters, max: maxPhotoDepthMeters)
    }

    func setPhotoAdjustmentDoorCenterRatio(_ value: Double) {
        photoAdjustmentsEnabled = true
        photoAdjustmentDoorCenterRatio = clamp(value, min: -0.9, max: 0.9)
    }

    func setPhotoAdjustmentDoorWall(front: Bool) {
        photoAdjustmentsEnabled = true
        photoAdjustmentDoorOnFrontWall = front
    }

    func setPhotoAdjustmentDoorSpan(_ value: Double) {
        photoAdjustmentsEnabled = true
        photoAdjustmentDoorSpanMeters = clamp(value, min: 0.6, max: 1.8)
    }

    func setPhotoAdjustmentWindowCenterRatio(_ value: Double) {
        photoAdjustmentsEnabled = true
        photoAdjustmentWindowCenterRatio = clamp(value, min: -0.9, max: 0.9)
    }

    func setPhotoAdjustmentWindowWall(right: Bool) {
        photoAdjustmentsEnabled = true
        photoAdjustmentWindowOnRightWall = right
    }

    func setPhotoAdjustmentWindowSpan(_ value: Double) {
        photoAdjustmentsEnabled = true
        photoAdjustmentWindowSpanMeters = clamp(value, min: 0.6, max: 2.6)
    }

    func startWalkLoopCapture() {
        isWalkLoopRecording = true
        walkTracePoints.removeAll()
        walkLoopSampleCount = 0
        floorPoints.removeAll()
        lastWalkTracePoint = nil
        lastWalkSampleTime = 0
        hintText = "Walk capture started. Move slowly around wall boundary and return near start."
    }

    func stopWalkLoopCapture() {
        guard isWalkLoopRecording else { return }
        isWalkLoopRecording = false

        let points = buildOutlineFromWalkTrace()
        if points.count >= 3 {
            floorPoints = points
            hintText = "Walk loop complete. Generated \(points.count) outline points."
        } else {
            hintText = "Walk trace was too short. Try another loop with slower movement."
        }
    }

    func ingestWalkPose(point: SIMD3<Float>, timestamp: TimeInterval) {
        guard isWalkLoopRecording else { return }

        if lastWalkSampleTime > 0, timestamp - lastWalkSampleTime < 0.18 {
            return
        }

        if let lastWalkTracePoint {
            let distance = simd_length(point - lastWalkTracePoint)
            guard distance >= 0.14 else { return }
        }

        walkTracePoints.append(point)
        walkLoopSampleCount = walkTracePoints.count
        lastWalkTracePoint = point
        lastWalkSampleTime = timestamp

        if walkLoopSampleCount % 5 == 0 {
            hintText = "Walking capture: \(walkLoopSampleCount) samples. Keep tracing wall boundary."
        }
    }

    func setWorkflowHint(_ workflow: CameraFloorplanWorkflow) {
        currentWorkflow = workflow
        if workflow != .walkLoopNoAnchor, isWalkLoopRecording {
            isWalkLoopRecording = false
            hintText = "Walk capture stopped."
        }
        switch workflow {
        case .quick360Draft:
            hintText = "Quick draft mode. Capture points fast for approximate plan."
        case .walkLoopNoAnchor:
            hintText = "Walk loop mode. Start capture, walk around boundary once, then stop."
        case .photo360Capture:
            if photo360Attachments.count >= 2 {
                hintText = "360 photo mode. Two-photo standard is ready for export."
            } else {
                hintText = "360 photo mode. Start rotation guide, rotate once, then capture photo."
            }
        case .anchorCalibrated:
            hintText = "Anchor mode. Capture points, then set a known length for calibrated output."
        }
    }

    func startRotationGuide() {
        guard currentWorkflow == .photo360Capture else { return }
        isRotationGuideRunning = true
        rotationGuideCompleted = false
        rotationCoveragePercent = 0
        rotationVisitedSectors.removeAll()
        rotationStartYaw = nil
        lastRotationSampleTime = 0
        hintText = "Rotation guide started. Rotate 360° slowly on the spot."
    }

    func ingestRotationYaw(_ yawRadians: Float, timestamp: TimeInterval) {
        guard currentWorkflow == .photo360Capture else { return }
        guard isRotationGuideRunning else { return }
        if lastRotationSampleTime > 0, timestamp - lastRotationSampleTime < 0.07 {
            return
        }
        lastRotationSampleTime = timestamp

        if rotationStartYaw == nil {
            rotationStartYaw = yawRadians
            rotationVisitedSectors.insert(0)
            rotationCoveragePercent = Int((Double(rotationVisitedSectors.count) / Double(rotationSectorTarget) * 100).rounded())
            return
        }
        guard let startYaw = rotationStartYaw else { return }
        let normalized = normalizedAngleDelta(current: yawRadians, reference: startYaw)
        let unit = normalized / (Float.pi * 2)
        var sector = Int(floor(Double(unit) * Double(rotationSectorTarget)))
        if sector < 0 { sector = 0 }
        if sector >= rotationSectorTarget { sector = rotationSectorTarget - 1 }
        rotationVisitedSectors.insert(sector)

        let progress = Double(rotationVisitedSectors.count) / Double(rotationSectorTarget)
        rotationCoveragePercent = Int((progress * 100).rounded())
        if !rotationGuideCompleted, rotationVisitedSectors.count >= rotationSectorTarget {
            rotationGuideCompleted = true
            isRotationGuideRunning = false
            hintText = "360 rotation complete. Tap Capture 360 Photo."
        }
    }

    func ingestLivePose(position: SIMD3<Float>, yawRadians: Float, timestamp: TimeInterval) {
        latestPoseSnapshot = PoseSnapshot(
            position: position,
            yawRadians: yawRadians,
            timestamp: timestamp
        )
    }

    private func normalizedAngleDelta(current: Float, reference: Float) -> Float {
        let twoPi = Float.pi * 2
        var delta = current - reference
        delta = fmod(delta, twoPi)
        if delta < 0 { delta += twoPi }
        return delta
    }

    private func smallestAngleDistanceRadians(from a: Float, to b: Float) -> Float {
        let twoPi = Float.pi * 2
        var delta = fmod(b - a, twoPi)
        if delta > Float.pi { delta -= twoPi }
        if delta < -Float.pi { delta += twoPi }
        return abs(delta)
    }

    func notifyTrackingIssue() {
        hintText = "Cannot lock floor point. Move slower and point at floor texture/corner."
    }

    func makeCalibration(startIndex: Int, endIndex: Int, knownDistanceMeters: Double) -> AnchorCalibration? {
        guard floorPoints.count >= 2 else { return nil }
        guard startIndex >= 0, startIndex < floorPoints.count else { return nil }
        guard endIndex >= 0, endIndex < floorPoints.count else { return nil }
        guard startIndex != endIndex else { return nil }
        guard knownDistanceMeters > 0 else { return nil }

        let start = floorPoints[startIndex]
        let end = floorPoints[endIndex]
        let measured = Double(simd_length(end - start))
        guard measured > 0.05 else { return nil }

        let scale = knownDistanceMeters / measured
        guard scale.isFinite, scale > 0.1, scale < 20 else { return nil }

        return AnchorCalibration(
            startIndex: startIndex,
            endIndex: endIndex,
            knownDistanceMeters: knownDistanceMeters,
            measuredDistanceMeters: measured,
            scaleFactor: scale
        )
    }

    func finalizeScanResult(
        workflow: CameraFloorplanWorkflow,
        calibration: AnchorCalibration?
    ) throws -> ScanResult {
        if workflow == .photo360Capture {
            guard !photo360Attachments.isEmpty else {
                throw NSError(
                    domain: "ARKitFloorplan",
                    code: 22,
                    userInfo: [NSLocalizedDescriptionKey: "Capture at least one 360 photo before finishing."]
                )
            }
            let photoCount = photo360Attachments.count
            let isDowngraded = photoCount < 2
            var metadata: [String: String] = [
                "provider": "ARKitCameraFloorplanProvider",
                "capture_mode": "camera_floorplan_arkit",
                "camera_floorplan_workflow": workflow.metadataValue,
                "camera_floorplan_quality": isDowngraded ? "single_shot_draft" : "two_shot_standard",
                "camera_floorplan_confidence": isDowngraded ? "low" : "medium",
                "camera_floorplan_effective_mode": isDowngraded ? "auto_degraded_single_shot" : "auto_two_shot_standard",
                "camera_floorplan_downgraded": isDowngraded ? "true" : "false",
                "camera_floorplan_recommended_photo_count": "2",
                "photo_capture_mode": "360_context",
                "photo_count": String(photoCount)
            ]

            var squareFeet: Double = 0
            if !isDowngraded {
                let estimate = estimateFloorplanFromTwoPhotos()
                squareFeet = estimate.areaSquareMeters * 10.7639
                metadata["camera_floorplan_quality"] = "two_shot_estimated_geometry"
                metadata["camera_floorplan_confidence"] = estimate.confidenceLabel
                metadata["camera_floorplan_effective_mode"] = "auto_two_shot_estimated_geometry"
                metadata["camera_floorplan_area_m2"] = formatNumber(estimate.areaSquareMeters)
                metadata["camera_floorplan_area_sqft"] = formatNumber(squareFeet)
                metadata["camera_floorplan_has_geometry"] = "true"

                for (index, point) in estimate.points.enumerated() {
                    metadata["floor_point_\(index)"] = pointString(point)
                }

                writeLinearSegments(estimate.wallSegments, rootKey: "wall_segment", metadata: &metadata)
                writeLinearSegments(estimate.doorSegments, rootKey: "door_segment", metadata: &metadata)
                writeLinearSegments(estimate.windowSegments, rootKey: "window_segment", metadata: &metadata)
                writeLinearSegments(estimate.openingSegments, rootKey: "opening_segment", metadata: &metadata)
                for (key, value) in estimate.debugMetadata {
                    metadata[key] = value
                }
            } else {
                metadata["camera_floorplan_has_geometry"] = "false"
            }

            return ScanResult(
                source: .photoCapture,
                squareFeet: squareFeet,
                hasVideoAttachment: false,
                photoAttachments: photo360Attachments,
                metadata: metadata
            )
        }

        guard floorPoints.count >= 3 else {
            throw NSError(
                domain: "ARKitFloorplan",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "Need at least 3 floor points to generate floorplan."]
            )
        }

        if workflow.requiresCalibration, calibration == nil {
            throw NSError(
                domain: "ARKitFloorplan",
                code: 4,
                userInfo: [NSLocalizedDescriptionKey: "Anchor workflow requires valid known-distance calibration."]
            )
        }

        let outputPoints = calibratedPoints(using: calibration)
        let segments = wallSegments(from: outputPoints)
        guard !segments.isEmpty else {
            throw NSError(
                domain: "ARKitFloorplan",
                code: 3,
                userInfo: [NSLocalizedDescriptionKey: "No valid wall segments were detected."]
            )
        }

        let areaSqM = areaSquareMeters(for: outputPoints)
        let areaSqFt = areaSqM * 10.7639

        let qualityLabel: String
        switch workflow {
        case .quick360Draft:
            qualityLabel = "draft_preview"
        case .walkLoopNoAnchor:
            qualityLabel = "walk_loop_estimate"
        case .photo360Capture:
            qualityLabel = "photo_reference_only"
        case .anchorCalibrated:
            qualityLabel = "calibrated_deliverable"
        }

        var metadata: [String: String] = [
            "provider": "ARKitCameraFloorplanProvider",
            "camera_floorplan_points": String(outputPoints.count),
            "wall_segment_count": String(segments.count),
            "capture_mode": "camera_floorplan_arkit",
            "camera_floorplan_workflow": workflow.metadataValue,
            "camera_floorplan_quality": qualityLabel,
            "camera_floorplan_closed": "true",
            "camera_floorplan_area_m2": formatNumber(areaSqM),
            "camera_floorplan_area_sqft": formatNumber(areaSqFt)
        ]

        for (index, point) in outputPoints.enumerated() {
            metadata["floor_point_\(index)"] = pointString(point)
        }

        for (index, rawPoint) in floorPoints.enumerated() {
            metadata["raw_floor_point_\(index)"] = pointString(rawPoint)
        }

        for (index, segment) in segments.enumerated() {
            let prefix = "wall_segment_\(index)_"
            metadata["\(prefix)x1"] = formatNumber(Double(segment.start.x))
            metadata["\(prefix)y1"] = formatNumber(Double(segment.start.z))
            metadata["\(prefix)x2"] = formatNumber(Double(segment.end.x))
            metadata["\(prefix)y2"] = formatNumber(Double(segment.end.z))
        }

        if let calibration {
            metadata["anchor_start_index"] = String(calibration.startIndex)
            metadata["anchor_end_index"] = String(calibration.endIndex)
            metadata["anchor_known_distance_m"] = formatNumber(calibration.knownDistanceMeters)
            metadata["anchor_measured_distance_m"] = formatNumber(calibration.measuredDistanceMeters)
            metadata["anchor_scale_factor"] = formatNumber(calibration.scaleFactor)
        }

        if workflow == .walkLoopNoAnchor {
            metadata["walk_trace_sample_count"] = String(walkLoopSampleCount)
        }

        return ScanResult(
            source: .videoCapture,
            squareFeet: max(1, areaSqFt),
            hasVideoAttachment: false,
            metadata: metadata
        )
    }

    private func calibratedPoints(using calibration: AnchorCalibration?) -> [SIMD3<Float>] {
        guard let calibration else { return floorPoints }
        guard calibration.startIndex >= 0, calibration.startIndex < floorPoints.count else { return floorPoints }

        let anchor = floorPoints[calibration.startIndex]
        let scale = Float(calibration.scaleFactor)
        return floorPoints.map { point in
            let delta = point - anchor
            return anchor + delta * scale
        }
    }

    private func areaSquareMeters(for points: [SIMD3<Float>]) -> Double {
        guard points.count >= 3 else { return 0 }
        var area: Float = 0
        for index in points.indices {
            let p1 = points[index]
            let p2 = points[(index + 1) % points.count]
            area += p1.x * p2.z - p2.x * p1.z
        }
        return abs(Double(area)) * 0.5
    }

    private func wallSegments(from points: [SIMD3<Float>]) -> [(start: SIMD3<Float>, end: SIMD3<Float>)] {
        guard points.count >= 2 else { return [] }

        var segments: [(start: SIMD3<Float>, end: SIMD3<Float>)] = []
        for index in 0..<(points.count - 1) {
            segments.append((points[index], points[index + 1]))
        }

        if points.count >= 3 {
            segments.append((points[points.count - 1], points[0]))
        }

        return segments.filter { segment in
            simd_length(segment.end - segment.start) > 0.02
        }
    }

    private func buildOutlineFromWalkTrace() -> [SIMD3<Float>] {
        guard walkTracePoints.count >= 6 else { return [] }

        let simplified = simplifyWalkTrace(walkTracePoints, minDistance: 0.26)
        guard simplified.count >= 4 else {
            return deduplicatePoints(simplified, minimumDistance: 0.30)
        }

        var corners: [SIMD3<Float>] = []
        if let first = simplified.first {
            corners.append(first)
        }

        for index in 1..<(simplified.count - 1) {
            let prev = simplified[index - 1]
            let current = simplified[index]
            let next = simplified[index + 1]

            let inVector = simd_float2(current.x - prev.x, current.z - prev.z)
            let outVector = simd_float2(next.x - current.x, next.z - current.z)
            let inLength = simd_length(inVector)
            let outLength = simd_length(outVector)
            guard inLength > 0.24, outLength > 0.24 else { continue }

            let inDir = inVector / inLength
            let outDir = outVector / outLength
            let dotValue = max(-1.0, min(1.0, simd_dot(inDir, outDir)))
            let angleDegrees = Double(acos(dotValue) * 180 / .pi)

            if angleDegrees >= 24, angleDegrees <= 165 {
                corners.append(current)
            }
        }

        if let last = simplified.last {
            corners.append(last)
        }

        var deduped = deduplicatePoints(corners, minimumDistance: 0.32)
        guard deduped.count >= 3 else { return deduped }

        if let first = deduped.first, let last = deduped.last, simd_length(last - first) < 0.9 {
            deduped.removeLast()
        }

        return deduped
    }

    private func simplifyWalkTrace(_ points: [SIMD3<Float>], minDistance: Float) -> [SIMD3<Float>] {
        guard !points.isEmpty else { return [] }
        var result: [SIMD3<Float>] = [points[0]]
        var anchor = points[0]
        for point in points.dropFirst() {
            if simd_length(point - anchor) >= minDistance {
                result.append(point)
                anchor = point
            }
        }
        if let last = points.last, let existingLast = result.last, simd_length(last - existingLast) > 0.01 {
            result.append(last)
        }
        return result
    }

    private func deduplicatePoints(_ points: [SIMD3<Float>], minimumDistance: Float) -> [SIMD3<Float>] {
        guard !points.isEmpty else { return [] }
        var deduped: [SIMD3<Float>] = [points[0]]
        for point in points.dropFirst() {
            guard let last = deduped.last else {
                deduped.append(point)
                continue
            }
            if simd_length(point - last) >= minimumDistance {
                deduped.append(point)
            }
        }
        return deduped
    }

    private func estimateFloorplanFromTwoPhotos() -> EstimatedPhotoFloorplan {
        let seed = computeAutoPhotoEstimateSeed() ?? PhotoEstimateSeed(
            widthMeters: 4.8,
            depthMeters: 3.6,
            doorCenterRatio: 0,
            doorOnFrontWall: true,
            doorSpanMeters: 0.9,
            windowCenterRatio: 0,
            windowOnRightWall: true,
            windowSpanMeters: 1.2,
            pairMetrics: nil,
            sourceTag: "dual_photo_fallback_insufficient_inputs"
        )
        let resolvedSeed = resolvedPhotoEstimateSeed(from: seed)
        return buildRectangularFloorplan(seed: resolvedSeed)
    }

    private func computeAutoPhotoEstimateSeed() -> PhotoEstimateSeed? {
        guard photo360Attachments.count >= 2 else { return nil }
        let photoA = photo360Attachments[0]
        let photoB = photo360Attachments[1]
        let poseA = photoPoseSnapshots[photoA.id]
        let poseB = photoPoseSnapshots[photoB.id]
        guard
            let frameA = loadGrayscaleFrame(from: photoA.fileURL),
            let frameB = loadGrayscaleFrame(from: photoB.fileURL)
        else {
            return PhotoEstimateSeed(
                widthMeters: 4.8,
                depthMeters: 3.6,
                doorCenterRatio: 0,
                doorOnFrontWall: true,
                doorSpanMeters: 0.9,
                windowCenterRatio: 0,
                windowOnRightWall: true,
                windowSpanMeters: 1.2,
                pairMetrics: nil,
                sourceTag: "dual_photo_fallback_decode_failed"
            )
        }
        let metricsA = analyzeFrame(frameA)
        let metricsB = analyzeFrame(frameB)
        let pairMetrics = compareFrames(
            frameA,
            frameB,
            metricsA: metricsA,
            metricsB: metricsB,
            poseA: poseA,
            poseB: poseB
        )
        let (width, depth) = estimateRoomDimensions(from: pairMetrics)
        let doorCenterRatio = clamp(pairMetrics.shiftXNorm * 0.35, min: -0.85, max: 0.85)
        let doorOnFrontWall = pairMetrics.shiftYNorm >= 0
        let doorSpanMeters = clamp(0.78 + pairMetrics.parallaxScore * 0.34 + (1 - pairMetrics.similarity) * 0.15, min: 0.76, max: 1.28)
        let windowCenterRatio = clamp(pairMetrics.shiftYNorm * 0.45, min: -0.85, max: 0.85)
        let windowOnRightWall = pairMetrics.shiftXNorm >= 0
        let averageEdgeDensity = (pairMetrics.frameA.edgeDensity + pairMetrics.frameB.edgeDensity) * 0.5
        let windowSpanMeters = clamp(0.92 + averageEdgeDensity * 0.95, min: 0.85, max: 2.20)
        return PhotoEstimateSeed(
            widthMeters: width,
            depthMeters: depth,
            doorCenterRatio: doorCenterRatio,
            doorOnFrontWall: doorOnFrontWall,
            doorSpanMeters: doorSpanMeters,
            windowCenterRatio: windowCenterRatio,
            windowOnRightWall: windowOnRightWall,
            windowSpanMeters: windowSpanMeters,
            pairMetrics: pairMetrics,
            sourceTag: "dual_photo_vision_heuristic_v2"
        )
    }

    private func resolvedPhotoEstimateSeed(from seed: PhotoEstimateSeed) -> PhotoEstimateSeed {
        if !photoAdjustmentsEnabled {
            return seed
        }
        return PhotoEstimateSeed(
            widthMeters: photoAdjustmentWidthMeters,
            depthMeters: photoAdjustmentDepthMeters,
            doorCenterRatio: photoAdjustmentDoorCenterRatio,
            doorOnFrontWall: photoAdjustmentDoorOnFrontWall,
            doorSpanMeters: photoAdjustmentDoorSpanMeters,
            windowCenterRatio: photoAdjustmentWindowCenterRatio,
            windowOnRightWall: photoAdjustmentWindowOnRightWall,
            windowSpanMeters: photoAdjustmentWindowSpanMeters,
            pairMetrics: seed.pairMetrics,
            sourceTag: "\(seed.sourceTag)_manual_adjusted"
        )
    }

    private func applySeedToAdjustments(_ seed: PhotoEstimateSeed) {
        photoAdjustmentWidthMeters = clamp(seed.widthMeters, min: minPhotoWidthMeters, max: maxPhotoWidthMeters)
        photoAdjustmentDepthMeters = clamp(seed.depthMeters, min: minPhotoDepthMeters, max: maxPhotoDepthMeters)
        photoAdjustmentDoorCenterRatio = clamp(seed.doorCenterRatio, min: -0.9, max: 0.9)
        photoAdjustmentDoorOnFrontWall = seed.doorOnFrontWall
        photoAdjustmentDoorSpanMeters = clamp(seed.doorSpanMeters, min: 0.6, max: 1.8)
        photoAdjustmentWindowCenterRatio = clamp(seed.windowCenterRatio, min: -0.9, max: 0.9)
        photoAdjustmentWindowOnRightWall = seed.windowOnRightWall
        photoAdjustmentWindowSpanMeters = clamp(seed.windowSpanMeters, min: 0.6, max: 2.6)
        let confidence = estimatePhotoConfidence(seed.pairMetrics)
        photoAdjustmentConfidenceLabel = confidence.label
        photoAdjustmentConfidenceScore = confidence.score
    }

    private func photoEstimateFingerprint() -> String {
        photo360Attachments.prefix(2).map { $0.id.uuidString }.joined(separator: "|")
    }

    private func buildRectangularFloorplan(seed: PhotoEstimateSeed) -> EstimatedPhotoFloorplan {
        let safeWidth = clamp(seed.widthMeters, min: minPhotoWidthMeters, max: maxPhotoWidthMeters)
        let safeDepth = clamp(seed.depthMeters, min: minPhotoDepthMeters, max: maxPhotoDepthMeters)
        let halfWidth = safeWidth * 0.5
        let halfDepth = safeDepth * 0.5

        let points: [SIMD3<Float>] = [
            SIMD3<Float>(Float(-halfWidth), 0, Float(-halfDepth)),
            SIMD3<Float>(Float(halfWidth), 0, Float(-halfDepth)),
            SIMD3<Float>(Float(halfWidth), 0, Float(halfDepth)),
            SIMD3<Float>(Float(-halfWidth), 0, Float(halfDepth))
        ]
        let walls = wallSegments(from: points).map {
            EstimatedSegment2D(
                x1: Double($0.start.x),
                y1: Double($0.start.z),
                x2: Double($0.end.x),
                y2: Double($0.end.z)
            )
        }

        let doorSpan = clamp(seed.doorSpanMeters, min: 0.6, max: max(0.8, safeWidth - 0.4))
        let doorCenterX = clamp(
            seed.doorCenterRatio * halfWidth,
            min: -halfWidth + doorSpan * 0.5 + 0.12,
            max: halfWidth - doorSpan * 0.5 - 0.12
        )
        let doorY = seed.doorOnFrontWall ? -halfDepth : halfDepth
        let door = EstimatedSegment2D(
            x1: doorCenterX - doorSpan * 0.5,
            y1: doorY,
            x2: doorCenterX + doorSpan * 0.5,
            y2: doorY
        )

        let windowSpan = clamp(seed.windowSpanMeters, min: 0.6, max: max(0.8, safeDepth - 0.4))
        let windowCenterY = clamp(
            seed.windowCenterRatio * halfDepth,
            min: -halfDepth + windowSpan * 0.5 + 0.12,
            max: halfDepth - windowSpan * 0.5 - 0.12
        )
        let windowX = seed.windowOnRightWall ? halfWidth : -halfWidth
        let window = EstimatedSegment2D(
            x1: windowX,
            y1: windowCenterY - windowSpan * 0.5,
            x2: windowX,
            y2: windowCenterY + windowSpan * 0.5
        )

        let areaSqM = areaSquareMeters(for: points)
        let confidence = estimatePhotoConfidence(seed.pairMetrics)
        var debugMetadata: [String: String] = [
            "camera_floorplan_generated_from": seed.sourceTag,
            "camera_floorplan_estimated_width_m": formatNumber(safeWidth),
            "camera_floorplan_estimated_depth_m": formatNumber(safeDepth),
            "camera_floorplan_confidence_score": formatNumber(confidence.score),
            "camera_floorplan_manual_adjustments_enabled": photoAdjustmentsEnabled ? "true" : "false",
            "camera_floorplan_manual_door_ratio": formatNumber(seed.doorCenterRatio),
            "camera_floorplan_manual_window_ratio": formatNumber(seed.windowCenterRatio)
        ]
        if let pairMetrics = seed.pairMetrics {
            debugMetadata["camera_floorplan_pair_similarity"] = formatNumber(pairMetrics.similarity)
            debugMetadata["camera_floorplan_pair_parallax"] = formatNumber(pairMetrics.parallaxScore)
            debugMetadata["camera_floorplan_pair_shift_x"] = formatNumber(pairMetrics.shiftXNorm)
            debugMetadata["camera_floorplan_pair_shift_y"] = formatNumber(pairMetrics.shiftYNorm)
            debugMetadata["camera_floorplan_pair_luma_delta"] = formatNumber(pairMetrics.luminanceDelta)
            debugMetadata["camera_floorplan_pair_edge_delta"] = formatNumber(pairMetrics.edgeDelta)
            debugMetadata["camera_floorplan_pair_baseline_m"] = formatNumber(pairMetrics.baselineMeters)
            debugMetadata["camera_floorplan_pair_yaw_delta_norm"] = formatNumber(pairMetrics.yawDeltaNormalized)
            debugMetadata["camera_floorplan_pair_has_pose"] = pairMetrics.hasPosePair ? "true" : "false"
            debugMetadata["camera_floorplan_photo_a_edge_density"] = formatNumber(pairMetrics.frameA.edgeDensity)
            debugMetadata["camera_floorplan_photo_b_edge_density"] = formatNumber(pairMetrics.frameB.edgeDensity)
        }

        return EstimatedPhotoFloorplan(
            points: points,
            wallSegments: walls,
            doorSegments: [door],
            windowSegments: [window],
            openingSegments: [door, window],
            areaSquareMeters: areaSqM,
            confidenceLabel: confidence.label,
            debugMetadata: debugMetadata
        )
    }

    private func estimateRoomDimensions(from pair: PairMetrics) -> (width: Double, depth: Double) {
        let avgEdgeDensity = (pair.frameA.edgeDensity + pair.frameB.edgeDensity) * 0.5
        let avgHorizontal = (pair.frameA.horizontalEdgeRatio + pair.frameB.horizontalEdgeRatio) * 0.5
        let avgVertical = (pair.frameA.verticalEdgeRatio + pair.frameB.verticalEdgeRatio) * 0.5
        let avgSpread = (pair.frameA.edgeSpreadRatio + pair.frameB.edgeSpreadRatio) * 0.5
        let poseBaselineScore = clamp(pair.baselineMeters / 2.2, min: 0, max: 1)
        let yawContribution = pair.yawDeltaNormalized

        let orientationBias = avgHorizontal - avgVertical
        var width = 3.1
            + (1 - pair.similarity) * 2.7
            + pair.parallaxScore * 1.5
            + avgSpread * 1.0
            + max(0, orientationBias) * 0.9
            + avgEdgeDensity * 0.4
            + poseBaselineScore * 1.1
            + yawContribution * 0.45
        var depth = 2.9
            + pair.parallaxScore * 2.2
            + avgEdgeDensity * 1.5
            + max(0, -orientationBias) * 0.9
            + (1 - pair.similarity) * 0.8
            + avgSpread * 0.7
            + poseBaselineScore * 0.95
            + yawContribution * 0.35

        width = clamp(width, min: 2.6, max: 9.5)
        depth = clamp(depth, min: 2.4, max: 8.5)
        if width / depth > 2.3 {
            width = depth * 2.1
        }
        if depth / width > 2.3 {
            depth = width * 2.1
        }
        return (width, depth)
    }

    private func compareFrames(
        _ frameA: GrayscaleFrame,
        _ frameB: GrayscaleFrame,
        metricsA: FrameMetrics,
        metricsB: FrameMetrics,
        poseA: PoseSnapshot?,
        poseB: PoseSnapshot?
    ) -> PairMetrics {
        let maxShiftX = max(4, frameA.width / 4)
        let maxShiftY = max(4, frameA.height / 4)
        let bestHorizontal = bestShiftSAD(frameA, frameB, axis: .horizontal, maxShift: maxShiftX)
        let bestVertical = bestShiftSAD(frameA, frameB, axis: .vertical, maxShift: maxShiftY)
        let alignedSAD = (bestHorizontal.sad + bestVertical.sad) * 0.5
        let similarity = clamp((255 - alignedSAD) / 255, min: 0, max: 1)
        let shiftXNorm = clamp(Double(bestHorizontal.shift) / Double(maxShiftX), min: -1, max: 1)
        let shiftYNorm = clamp(Double(bestVertical.shift) / Double(maxShiftY), min: -1, max: 1)
        let parallaxScore = clamp((abs(shiftXNorm) + abs(shiftYNorm)) * 0.5, min: 0, max: 1)
        let luminanceDelta = clamp(abs(metricsA.meanLuma - metricsB.meanLuma) / 255, min: 0, max: 1)
        let edgeDelta = clamp(abs(metricsA.edgeDensity - metricsB.edgeDensity), min: 0, max: 1)
        var baselineMeters: Double = 0
        var yawDeltaNormalized: Double = 0
        var hasPosePair = false
        if let poseA, let poseB {
            hasPosePair = true
            baselineMeters = Double(simd_length(poseB.position - poseA.position))
            let yawDelta = smallestAngleDistanceRadians(from: poseA.yawRadians, to: poseB.yawRadians)
            yawDeltaNormalized = clamp(Double(yawDelta) / Double.pi, min: 0, max: 1)
        }
        return PairMetrics(
            similarity: similarity,
            shiftXNorm: shiftXNorm,
            shiftYNorm: shiftYNorm,
            parallaxScore: parallaxScore,
            luminanceDelta: luminanceDelta,
            edgeDelta: edgeDelta,
            baselineMeters: baselineMeters,
            yawDeltaNormalized: yawDeltaNormalized,
            hasPosePair: hasPosePair,
            frameA: metricsA,
            frameB: metricsB
        )
    }

    private enum ShiftAxis {
        case horizontal
        case vertical
    }

    private func bestShiftSAD(
        _ frameA: GrayscaleFrame,
        _ frameB: GrayscaleFrame,
        axis: ShiftAxis,
        maxShift: Int
    ) -> (shift: Int, sad: Double) {
        var bestShift = 0
        var bestSAD = Double.greatestFiniteMagnitude

        for shift in (-maxShift)...maxShift {
            let sad = shiftedMeanAbsoluteDifference(frameA, frameB, axis: axis, shift: shift)
            if sad < bestSAD {
                bestSAD = sad
                bestShift = shift
            }
        }

        return (bestShift, bestSAD)
    }

    private func shiftedMeanAbsoluteDifference(
        _ frameA: GrayscaleFrame,
        _ frameB: GrayscaleFrame,
        axis: ShiftAxis,
        shift: Int
    ) -> Double {
        let width = min(frameA.width, frameB.width)
        let height = min(frameA.height, frameB.height)
        guard width > 0, height > 0 else { return 255 }

        var total: Double = 0
        var count = 0
        for y in 0..<height {
            for x in 0..<width {
                let ax: Int
                let ay: Int
                let bx: Int
                let by: Int
                switch axis {
                case .horizontal:
                    ax = x
                    ay = y
                    bx = x + shift
                    by = y
                case .vertical:
                    ax = x
                    ay = y
                    bx = x
                    by = y + shift
                }
                guard
                    ax >= 0, ay >= 0, bx >= 0, by >= 0,
                    ax < width, ay < height, bx < width, by < height
                else { continue }
                let a = Int(frameA.pixels[ay * frameA.width + ax])
                let b = Int(frameB.pixels[by * frameB.width + bx])
                total += Double(abs(a - b))
                count += 1
            }
        }
        guard count > 0 else { return 255 }
        return total / Double(count)
    }

    private func loadGrayscaleFrame(from url: URL) -> GrayscaleFrame? {
        guard let image = UIImage(contentsOfFile: url.path), let cgImage = image.cgImage else { return nil }
        let targetWidth = 160
        let targetHeight = 120
        var pixels = [UInt8](repeating: 0, count: targetWidth * targetHeight)
        let drawSucceeded = pixels.withUnsafeMutableBytes { rawBuffer -> Bool in
            guard let baseAddress = rawBuffer.baseAddress else { return false }
            guard
                let context = CGContext(
                    data: baseAddress,
                    width: targetWidth,
                    height: targetHeight,
                    bitsPerComponent: 8,
                    bytesPerRow: targetWidth,
                    space: CGColorSpaceCreateDeviceGray(),
                    bitmapInfo: CGImageAlphaInfo.none.rawValue
                )
            else { return false }
            context.interpolationQuality = .medium
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: targetWidth, height: targetHeight))
            return true
        }
        guard drawSucceeded else { return nil }
        return GrayscaleFrame(width: targetWidth, height: targetHeight, pixels: pixels)
    }

    private func analyzeFrame(_ frame: GrayscaleFrame) -> FrameMetrics {
        let width = frame.width
        let height = frame.height
        guard width > 2, height > 2 else {
            return FrameMetrics(
                meanLuma: 128,
                edgeDensity: 0,
                verticalEdgeRatio: 0,
                horizontalEdgeRatio: 0,
                edgeSpreadRatio: 0
            )
        }

        let pixelCount = width * height
        let lumaSum = frame.pixels.reduce(0) { $0 + Int($1) }
        let meanLuma = Double(lumaSum) / Double(pixelCount)

        var edgeCount = 0
        var verticalCount = 0
        var horizontalCount = 0
        var minX = width
        var minY = height
        var maxX = 0
        var maxY = 0

        for y in 1..<(height - 1) {
            for x in 1..<(width - 1) {
                let left = Int(frame.pixels[y * width + (x - 1)])
                let right = Int(frame.pixels[y * width + (x + 1)])
                let up = Int(frame.pixels[(y - 1) * width + x])
                let down = Int(frame.pixels[(y + 1) * width + x])
                let gx = right - left
                let gy = down - up
                let magnitude = abs(gx) + abs(gy)
                if magnitude < 34 { continue }

                edgeCount += 1
                if abs(gx) > (abs(gy) * 5 / 4) {
                    verticalCount += 1
                } else if abs(gy) > (abs(gx) * 5 / 4) {
                    horizontalCount += 1
                }

                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
            }
        }

        guard edgeCount > 0 else {
            return FrameMetrics(
                meanLuma: meanLuma,
                edgeDensity: 0,
                verticalEdgeRatio: 0,
                horizontalEdgeRatio: 0,
                edgeSpreadRatio: 0
            )
        }

        let edgeDensity = Double(edgeCount) / Double(pixelCount)
        let verticalRatio = Double(verticalCount) / Double(edgeCount)
        let horizontalRatio = Double(horizontalCount) / Double(edgeCount)
        let spreadWidth = max(1, maxX - minX + 1)
        let spreadHeight = max(1, maxY - minY + 1)
        let spreadRatio = Double(spreadWidth * spreadHeight) / Double(pixelCount)

        return FrameMetrics(
            meanLuma: meanLuma,
            edgeDensity: edgeDensity,
            verticalEdgeRatio: verticalRatio,
            horizontalEdgeRatio: horizontalRatio,
            edgeSpreadRatio: spreadRatio
        )
    }

    private func estimatePhotoConfidence(_ pair: PairMetrics?) -> (label: String, score: Double) {
        guard let pair else { return ("low", 0.22) }
        let baselineScore = clamp(pair.baselineMeters / 2.2, min: 0, max: 1)
        let edgeScore = clamp((pair.frameA.edgeDensity + pair.frameB.edgeDensity) * 0.5 / 0.35, min: 0, max: 1)
        let score = clamp(
            pair.similarity * 0.35 +
            pair.parallaxScore * 0.35 +
            baselineScore * 0.20 +
            edgeScore * 0.10,
            min: 0,
            max: 1
        )
        if score >= 0.72 { return ("high", score) }
        if score >= 0.48 { return ("medium", score) }
        return ("low", score)
    }

    private func clamp(_ value: Double, min lower: Double, max upper: Double) -> Double {
        Swift.min(upper, Swift.max(lower, value))
    }

    private func writeLinearSegments(
        _ segments: [EstimatedSegment2D],
        rootKey: String,
        metadata: inout [String: String]
    ) {
        metadata["\(rootKey)_count"] = String(segments.count)
        for (index, segment) in segments.enumerated() {
            let prefix = "\(rootKey)_\(index)_"
            metadata["\(prefix)x1"] = formatNumber(segment.x1)
            metadata["\(prefix)y1"] = formatNumber(segment.y1)
            metadata["\(prefix)x2"] = formatNumber(segment.x2)
            metadata["\(prefix)y2"] = formatNumber(segment.y2)
        }
    }

    private func pointString(_ point: SIMD3<Float>) -> String {
        "\(formatNumber(Double(point.x))),\(formatNumber(Double(point.y))),\(formatNumber(Double(point.z)))"
    }

    private func formatNumber(_ value: Double) -> String {
        String(format: "%.4f", locale: Locale(identifier: "en_US_POSIX"), value)
    }
}

private struct ARKitFloorplanCameraView: UIViewRepresentable {
    @ObservedObject var model: ARKitFloorplanCaptureModel

    func makeUIView(context: Context) -> ARSCNView {
        let view = ARSCNView(frame: .zero)
        view.delegate = context.coordinator
        view.scene = SCNScene()
        view.automaticallyUpdatesLighting = true

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        view.addGestureRecognizer(tap)

        let configuration = ARWorldTrackingConfiguration()
        configuration.planeDetection = [.horizontal]
        if ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) {
            configuration.sceneReconstruction = .mesh
        }
        view.session.run(configuration, options: [.resetTracking, .removeExistingAnchors])
        context.coordinator.sceneView = view
        return view
    }

    func updateUIView(_ uiView: ARSCNView, context: Context) {
        context.coordinator.syncScene(with: model.floorPoints)
    }

    static func dismantleUIView(_ uiView: ARSCNView, coordinator: Coordinator) {
        uiView.session.pause()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(model: model)
    }

    final class Coordinator: NSObject, ARSCNViewDelegate {
        private enum NodeName {
            static let marker = "capture_marker"
            static let edge = "capture_boundary"
            static let closure = "capture_closure"
        }

        weak var sceneView: ARSCNView?
        private let model: ARKitFloorplanCaptureModel
        private var renderedPoints: [SIMD3<Float>] = []

        init(model: ARKitFloorplanCaptureModel) {
            self.model = model
        }

        @objc
        func handleTap(_ recognizer: UITapGestureRecognizer) {
            if !model.allowsTapCapture {
                model.notifyTapDisabledInWalkMode()
                return
            }
            guard let view = sceneView else { return }
            let location = recognizer.location(in: view)

            if let point = floorPoint(from: location, in: view) {
                model.append(point: point)
            } else {
                model.notifyTrackingIssue()
            }
        }

        func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
            guard let pov = sceneView?.pointOfView else { return }
            let position = pov.simdWorldPosition
            let yaw = pov.simdEulerAngles.y
            DispatchQueue.main.async { [weak self] in
                self?.model.ingestLivePose(position: position, yawRadians: yaw, timestamp: time)
                if self?.model.isWalkLoopRecording == true {
                    self?.model.ingestWalkPose(point: position, timestamp: time)
                }
                self?.model.ingestRotationYaw(yaw, timestamp: time)
            }
        }

        func syncScene(with points: [SIMD3<Float>]) {
            guard points != renderedPoints else { return }
            renderedPoints = points

            guard let root = sceneView?.scene.rootNode else { return }
            root.childNodes
                .filter {
                    $0.name == NodeName.marker ||
                    $0.name == NodeName.edge ||
                    $0.name == NodeName.closure
                }
                .forEach { $0.removeFromParentNode() }

            for point in points {
                root.addChildNode(markerNode(at: point))
            }

            guard points.count >= 2 else { return }

            for index in 0..<(points.count - 1) {
                if let edgeNode = lineNode(from: points[index], to: points[index + 1], color: .systemTeal) {
                    edgeNode.name = NodeName.edge
                    root.addChildNode(edgeNode)
                }
            }

            if points.count >= 3,
               let closureNode = lineNode(from: points[points.count - 1], to: points[0], color: .systemOrange) {
                closureNode.name = NodeName.closure
                root.addChildNode(closureNode)
            }
        }

        private func floorPoint(from screenPoint: CGPoint, in view: ARSCNView) -> SIMD3<Float>? {
            if let query = view.raycastQuery(from: screenPoint, allowing: .existingPlaneGeometry, alignment: .horizontal),
               let result = view.session.raycast(query).first {
                return position(from: result.worldTransform)
            }

            if let query = view.raycastQuery(from: screenPoint, allowing: .existingPlaneInfinite, alignment: .horizontal),
               let result = view.session.raycast(query).first {
                return position(from: result.worldTransform)
            }

            if let query = view.raycastQuery(from: screenPoint, allowing: .estimatedPlane, alignment: .horizontal),
               let result = view.session.raycast(query).first {
                return position(from: result.worldTransform)
            }

            if let result = view.hitTest(screenPoint, types: [.featurePoint, .estimatedHorizontalPlane]).first {
                return position(from: result.worldTransform)
            }

            return nil
        }

        private func position(from transform: simd_float4x4) -> SIMD3<Float> {
            SIMD3<Float>(transform.columns.3.x, transform.columns.3.y, transform.columns.3.z)
        }

        private func markerNode(at position: SIMD3<Float>) -> SCNNode {
            let sphere = SCNSphere(radius: 0.02)
            sphere.firstMaterial?.diffuse.contents = UIColor.systemGreen
            let node = SCNNode(geometry: sphere)
            node.position = SCNVector3(position.x, position.y, position.z)
            node.name = NodeName.marker
            return node
        }

        private func lineNode(from start: SIMD3<Float>, to end: SIMD3<Float>, color: UIColor) -> SCNNode? {
            let length = simd_length(end - start)
            guard length > 0.001 else { return nil }

            let vertices = [
                SCNVector3(start.x, start.y, start.z),
                SCNVector3(end.x, end.y, end.z)
            ]
            let source = SCNGeometrySource(vertices: vertices)
            let element = SCNGeometryElement(indices: [UInt32(0), UInt32(1)], primitiveType: .line)
            let geometry = SCNGeometry(sources: [source], elements: [element])
            geometry.firstMaterial?.diffuse.contents = color
            geometry.firstMaterial?.isDoubleSided = true
            geometry.firstMaterial?.lightingModel = .constant

            let node = SCNNode(geometry: geometry)
            node.geometry?.firstMaterial?.transparency = 0.96
            node.renderingOrder = 300
            return node
        }
    }
}

private struct PhotoFloorplanAdjustmentSheet: View {
    @ObservedObject var model: ARKitFloorplanCaptureModel
    @Environment(\.dismiss) private var dismiss

    private var manualBinding: Binding<Bool> {
        Binding(
            get: { model.photoAdjustmentsEnabled },
            set: { model.photoAdjustmentsEnabled = $0 }
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Drag corner and openings to refine the auto-estimated floorplan before export.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    editorCanvas
                        .frame(height: 300)

                    HStack(spacing: 10) {
                        statBadge(title: "Width", value: String(format: "%.2f m", model.photoAdjustmentWidthMeters))
                        statBadge(title: "Depth", value: String(format: "%.2f m", model.photoAdjustmentDepthMeters))
                        statBadge(title: "Area", value: model.photoAdjustmentAreaLabel)
                    }

                    Toggle("Enable manual adjustment", isOn: manualBinding)
                        .tint(.mint)

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Room Size")
                            .font(.subheadline.weight(.semibold))
                        sliderRow(
                            title: "Width",
                            value: model.photoAdjustmentWidthMeters,
                            range: model.photoAdjustmentWidthRange
                        ) { model.setPhotoAdjustmentWidth($0) }
                        sliderRow(
                            title: "Depth",
                            value: model.photoAdjustmentDepthMeters,
                            range: model.photoAdjustmentDepthRange
                        ) { model.setPhotoAdjustmentDepth($0) }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Door")
                            .font(.subheadline.weight(.semibold))
                        Picker("Door Wall", selection: Binding(
                            get: { model.photoAdjustmentDoorOnFrontWall ? 0 : 1 },
                            set: { model.setPhotoAdjustmentDoorWall(front: $0 == 0) }
                        )) {
                            Text("Front").tag(0)
                            Text("Back").tag(1)
                        }
                        .pickerStyle(.segmented)
                        sliderRow(
                            title: "Door Width",
                            value: model.photoAdjustmentDoorSpanMeters,
                            range: model.photoAdjustmentDoorSpanRange
                        ) { model.setPhotoAdjustmentDoorSpan($0) }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Window")
                            .font(.subheadline.weight(.semibold))
                        Picker("Window Wall", selection: Binding(
                            get: { model.photoAdjustmentWindowOnRightWall ? 0 : 1 },
                            set: { model.setPhotoAdjustmentWindowWall(right: $0 == 0) }
                        )) {
                            Text("Right").tag(0)
                            Text("Left").tag(1)
                        }
                        .pickerStyle(.segmented)
                        sliderRow(
                            title: "Window Width",
                            value: model.photoAdjustmentWindowSpanMeters,
                            range: model.photoAdjustmentWindowSpanRange
                        ) { model.setPhotoAdjustmentWindowSpan($0) }
                    }

                    Button("Reset To Auto Estimate") {
                        model.resetPhotoAdjustmentsToAuto()
                    }
                    .buttonStyle(.bordered)

                    Text("Confidence \(model.photoAdjustmentConfidenceLabel.uppercased()) · \(Int((model.photoAdjustmentConfidenceScore * 100).rounded()))%")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.mint)
                }
                .padding(16)
            }
            .navigationTitle("Adjust Floorplan")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Apply") {
                        model.photoAdjustmentsEnabled = true
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                model.preparePhotoAdjustmentSeed()
            }
        }
    }

    private var editorCanvas: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let height = max(1, geo.size.height)
            let padding: CGFloat = 34
            let center = CGPoint(x: width / 2, y: height / 2)
            let pixelsPerMeter = max(18, min((width - padding * 2) / 10, (height - padding * 2) / 10))
            let halfW = CGFloat(model.photoAdjustmentWidthMeters) * 0.5 * pixelsPerMeter
            let halfD = CGFloat(model.photoAdjustmentDepthMeters) * 0.5 * pixelsPerMeter
            let roomRect = CGRect(
                x: center.x - halfW,
                y: center.y - halfD,
                width: halfW * 2,
                height: halfD * 2
            )
            let doorY = model.photoAdjustmentDoorOnFrontWall ? roomRect.minY : roomRect.maxY
            let doorCenterX = center.x + CGFloat(model.photoAdjustmentDoorCenterRatio) * halfW
            let doorHalfSpan = CGFloat(model.photoAdjustmentDoorSpanMeters) * 0.5 * pixelsPerMeter
            let windowX = model.photoAdjustmentWindowOnRightWall ? roomRect.maxX : roomRect.minX
            let windowCenterY = center.y + CGFloat(model.photoAdjustmentWindowCenterRatio) * halfD
            let windowHalfSpan = CGFloat(model.photoAdjustmentWindowSpanMeters) * 0.5 * pixelsPerMeter

            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.black.opacity(0.34))

                Path { path in
                    path.addRect(roomRect)
                }
                .stroke(Color.white.opacity(0.95), style: StrokeStyle(lineWidth: 3, lineCap: .round))

                Path { path in
                    path.move(to: CGPoint(x: doorCenterX - doorHalfSpan, y: doorY))
                    path.addLine(to: CGPoint(x: doorCenterX + doorHalfSpan, y: doorY))
                }
                .stroke(Color.green, style: StrokeStyle(lineWidth: 6, lineCap: .round))

                Path { path in
                    path.move(to: CGPoint(x: windowX, y: windowCenterY - windowHalfSpan))
                    path.addLine(to: CGPoint(x: windowX, y: windowCenterY + windowHalfSpan))
                }
                .stroke(Color.blue, style: StrokeStyle(lineWidth: 6, lineCap: .round))

                Text("Drag corner")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.86))
                    .position(x: roomRect.maxX - 30, y: roomRect.minY - 16)

                Circle()
                    .fill(Color.orange)
                    .frame(width: 20, height: 20)
                    .position(x: roomRect.maxX, y: roomRect.minY)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                let dx = max(12, value.location.x - center.x)
                                let dy = max(12, center.y - value.location.y)
                                model.setPhotoAdjustmentWidth(Double(dx * 2 / pixelsPerMeter))
                                model.setPhotoAdjustmentDepth(Double(dy * 2 / pixelsPerMeter))
                            }
                    )

                Circle()
                    .fill(Color.green)
                    .frame(width: 18, height: 18)
                    .position(x: doorCenterX, y: doorY)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                if value.location.y > center.y {
                                    model.setPhotoAdjustmentDoorWall(front: false)
                                } else {
                                    model.setPhotoAdjustmentDoorWall(front: true)
                                }
                                let ratio = Double((value.location.x - center.x) / max(8, halfW))
                                model.setPhotoAdjustmentDoorCenterRatio(ratio)
                            }
                    )

                Circle()
                    .fill(Color.blue)
                    .frame(width: 18, height: 18)
                    .position(x: windowX, y: windowCenterY)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                if value.location.x >= center.x {
                                    model.setPhotoAdjustmentWindowWall(right: true)
                                } else {
                                    model.setPhotoAdjustmentWindowWall(right: false)
                                }
                                let ratio = Double((value.location.y - center.y) / max(8, halfD))
                                model.setPhotoAdjustmentWindowCenterRatio(ratio)
                            }
                    )

                Text("Door")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.green)
                    .position(x: doorCenterX, y: doorY + (model.photoAdjustmentDoorOnFrontWall ? -16 : 16))

                Text("Window")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.blue)
                    .position(x: windowX + (model.photoAdjustmentWindowOnRightWall ? -34 : 34), y: windowCenterY)
            }
        }
    }

    private func statBadge(title: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption.weight(.semibold))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.thinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func sliderRow(
        title: String,
        value: Double,
        range: ClosedRange<Double>,
        onChange: @escaping (Double) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.caption.weight(.semibold))
                Spacer()
                Text(String(format: "%.2f", value))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Slider(value: Binding(get: { value }, set: onChange), in: range)
                .tint(.mint)
        }
    }
}

private struct SinglePhotoCaptureSheet: UIViewControllerRepresentable {
    let onCaptured: (UIImage) -> Void
    let onCancel: () -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.allowsEditing = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onCaptured: onCaptured, onCancel: onCancel)
    }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onCaptured: (UIImage) -> Void
        let onCancel: () -> Void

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

private func -(lhs: SIMD3<Float>, rhs: SIMD3<Float>) -> SIMD3<Float> {
    SIMD3<Float>(lhs.x - rhs.x, lhs.y - rhs.y, lhs.z - rhs.z)
}

#else

public struct ARKitCameraFloorplanSheet: View {
    private let onFinished: (Result<ScanResult, Error>) -> Void

    public init(onFinished: @escaping (Result<ScanResult, Error>) -> Void) {
        self.onFinished = onFinished
    }

    public var body: some View {
        VStack(spacing: 12) {
            Text("ARKit camera floorplan is unavailable on this platform.")
                .multilineTextAlignment(.center)
            Button("Close") {
                onFinished(.failure(NSError(
                    domain: "ARKitFloorplan",
                    code: 100,
                    userInfo: [NSLocalizedDescriptionKey: "ARKit unavailable."]
                )))
            }
        }
        .padding(20)
    }
}

#endif
