import AppCore
import SwiftUI

#if canImport(UIKit) && canImport(ARKit)
import ARKit
import SceneKit
import UIKit

public struct ARKitCameraFloorplanSheet: View {
    private let onFinished: (Result<ScanResult, Error>) -> Void
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = ARKitFloorplanCaptureModel()

    public init(onFinished: @escaping (Result<ScanResult, Error>) -> Void) {
        self.onFinished = onFinished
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
                            let result = try model.finalizeScanResult()
                            onFinished(.success(result))
                            dismiss()
                        } catch {
                            onFinished(.failure(error))
                            dismiss()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.floorPoints.count < 3)
                }

                HStack(spacing: 10) {
                    statChip(title: "Points", value: "\(model.floorPoints.count)")
                    statChip(title: "Walls", value: "\(model.wallSegmentCount)")
                    statChip(title: "Area", value: model.areaLabel)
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

                Text("Tap floor corners in order")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(.regularMaterial)
        }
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
}

private final class ARKitFloorplanCaptureModel: ObservableObject {
    @Published var floorPoints: [SIMD3<Float>] = []
    @Published var hintText: String = "Move slowly, point at floor corners, and tap to place points."

    var wallSegmentCount: Int {
        wallSegments.count
    }

    var areaSquareMeters: Double {
        guard floorPoints.count >= 3 else { return 0 }
        var area: Float = 0
        for index in floorPoints.indices {
            let p1 = floorPoints[index]
            let p2 = floorPoints[(index + 1) % floorPoints.count]
            area += p1.x * p2.z - p2.x * p1.z
        }
        return abs(Double(area)) * 0.5
    }

    var areaSquareFeet: Double {
        areaSquareMeters * 10.7639
    }

    var areaLabel: String {
        if areaSquareFeet <= 0 { return "Pending" }
        return "\(Int(areaSquareFeet.rounded())) sq ft"
    }

    private var wallSegments: [(start: SIMD3<Float>, end: SIMD3<Float>)] {
        guard floorPoints.count >= 2 else { return [] }

        var segments: [(start: SIMD3<Float>, end: SIMD3<Float>)] = []
        for index in 0..<(floorPoints.count - 1) {
            segments.append((floorPoints[index], floorPoints[index + 1]))
        }

        if floorPoints.count >= 3 {
            segments.append((floorPoints[floorPoints.count - 1], floorPoints[0]))
        }

        return segments.filter { segment in
            simd_length(segment.end - segment.start) > 0.02
        }
    }

    func append(point: SIMD3<Float>) {
        floorPoints.append(point)
        hintText = "Point \(floorPoints.count) captured. Keep going along wall boundary."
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
        hintText = "Reset complete. Tap floor corners to capture again."
    }

    func notifyTrackingIssue() {
        hintText = "Cannot lock floor point. Move slower and point at floor texture/corner."
    }

    func finalizeScanResult() throws -> ScanResult {
        guard floorPoints.count >= 3 else {
            throw NSError(
                domain: "ARKitFloorplan",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "Need at least 3 floor points to generate floorplan."]
            )
        }

        let segments = wallSegments
        guard !segments.isEmpty else {
            throw NSError(
                domain: "ARKitFloorplan",
                code: 3,
                userInfo: [NSLocalizedDescriptionKey: "No valid wall segments were detected."]
            )
        }

        var metadata: [String: String] = [
            "provider": "ARKitCameraFloorplanProvider",
            "camera_floorplan_points": String(floorPoints.count),
            "wall_segment_count": String(segments.count),
            "capture_mode": "camera_floorplan_arkit",
            "camera_floorplan_closed": "true",
            "camera_floorplan_area_m2": formatNumber(areaSquareMeters),
            "camera_floorplan_area_sqft": formatNumber(areaSquareFeet)
        ]

        for (index, point) in floorPoints.enumerated() {
            metadata["floor_point_\(index)"] = pointString(point)
        }

        for (index, segment) in segments.enumerated() {
            let prefix = "wall_segment_\(index)_"
            metadata["\(prefix)x1"] = formatNumber(Double(segment.start.x))
            metadata["\(prefix)y1"] = formatNumber(Double(segment.start.z))
            metadata["\(prefix)x2"] = formatNumber(Double(segment.end.x))
            metadata["\(prefix)y2"] = formatNumber(Double(segment.end.z))
        }

        return ScanResult(
            source: .videoCapture,
            squareFeet: max(1, areaSquareFeet),
            hasVideoAttachment: false,
            metadata: metadata
        )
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
            guard let view = sceneView else { return }
            let location = recognizer.location(in: view)

            if let point = floorPoint(from: location, in: view) {
                model.append(point: point)
            } else {
                model.notifyTrackingIssue()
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
                if let edgeNode = lineNode(from: points[index], to: points[index + 1], color: .systemTeal, width: 2.4) {
                    edgeNode.name = NodeName.edge
                    root.addChildNode(edgeNode)
                }
            }

            if points.count >= 3,
               let closureNode = lineNode(from: points[points.count - 1], to: points[0], color: .systemOrange, width: 2.2) {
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

        private func lineNode(from start: SIMD3<Float>, to end: SIMD3<Float>, color: UIColor, width: CGFloat) -> SCNNode? {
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

            // SceneKit line width is controlled via lineShader/layer in many contexts;
            // this keeps intent explicit even if some devices clamp visual thickness.
            node.geometry?.firstMaterial?.setValue(width, forKey: "lineWidth")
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
