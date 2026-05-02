import AppCore
import SwiftUI

#if canImport(UIKit) && canImport(ARKit)
import ARKit
import SceneKit
import UIKit

private enum CameraFloorplanWorkflow: String, CaseIterable, Identifiable {
    case quick360Draft
    case walkLoopNoAnchor
    case anchorCalibrated

    var id: String { rawValue }

    var title: String {
        switch self {
        case .quick360Draft:
            return "Quick 360 Draft"
        case .walkLoopNoAnchor:
            return "Walk Loop (No Anchor)"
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
        if workflow == .walkLoopNoAnchor, model.isWalkLoopRecording {
            return false
        }
        guard model.floorPoints.count >= 3 else { return false }
        if workflow.requiresCalibration {
            return calibration != nil
        }
        return true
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
        }
        .onChange(of: model.floorPoints.count) { _, _ in
            normalizeAnchorSelections()
        }
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 10) {
                Button("Undo Point") {
                    model.removeLastPoint()
                }
                .buttonStyle(.bordered)
                .disabled(model.floorPoints.isEmpty)

                Button("Reset") {
                    model.resetPoints()
                }
                .buttonStyle(.bordered)
                .disabled(model.floorPoints.isEmpty)

                Spacer()

                Text(workflow == .walkLoopNoAnchor ? "Walk around room boundary slowly" : "Tap floor corners in order")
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
}

private final class ARKitFloorplanCaptureModel: ObservableObject {
    struct AnchorCalibration {
        let startIndex: Int
        let endIndex: Int
        let knownDistanceMeters: Double
        let measuredDistanceMeters: Double
        let scaleFactor: Double
    }

    @Published var floorPoints: [SIMD3<Float>] = []
    @Published var hintText: String = "Move slowly, point at floor corners, and tap to place points."
    @Published var isWalkLoopRecording: Bool = false
    @Published var walkLoopSampleCount: Int = 0

    private var currentWorkflow: CameraFloorplanWorkflow = .quick360Draft
    private var walkTracePoints: [SIMD3<Float>] = []
    private var lastWalkTracePoint: SIMD3<Float>?
    private var lastWalkSampleTime: TimeInterval = 0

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

    func resetPoints() {
        floorPoints.removeAll()
        walkTracePoints.removeAll()
        walkLoopSampleCount = 0
        isWalkLoopRecording = false
        lastWalkTracePoint = nil
        lastWalkSampleTime = 0
        if currentWorkflow == .walkLoopNoAnchor {
            hintText = "Reset complete. Tap Start Walk Loop to capture again."
        } else {
            hintText = "Reset complete. Tap floor corners to capture again."
        }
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
        case .anchorCalibrated:
            hintText = "Anchor mode. Capture points, then set a known length for calibrated output."
        }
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
            guard model.isWalkLoopRecording else { return }
            guard let position = sceneView?.pointOfView?.simdWorldPosition else { return }
            DispatchQueue.main.async { [weak self] in
                self?.model.ingestWalkPose(point: position, timestamp: time)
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
