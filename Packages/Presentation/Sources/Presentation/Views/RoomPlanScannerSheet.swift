import AppCore
import Foundation
import SwiftUI

#if canImport(RoomPlan) && canImport(UIKit)
import RoomPlan
import simd
import UIKit

@available(iOS 16.0, *)
public struct RoomPlanScannerSheet: View {
    private let onFinished: (Result<ScanResult, Error>) -> Void
    @StateObject private var controller = RoomPlanScannerController()

    public init(onFinished: @escaping (Result<ScanResult, Error>) -> Void) {
        self.onFinished = onFinished
    }

    public var body: some View {
        ZStack {
            RoomCaptureViewRepresentable(captureView: controller.captureView)
                .ignoresSafeArea()

            VStack(spacing: 12) {
                Text("LiDAR Scan")
                    .font(.headline)
                Text(controller.instructionText)
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
            }
            .padding(12)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
            .padding(.top, 20)
            .padding(.horizontal, 16)
            .frame(maxHeight: .infinity, alignment: .top)

            VStack(spacing: 12) {
                Spacer()
                HStack(spacing: 12) {
                    Button("Cancel") {
                        controller.cancelScan { result in
                            onFinished(result)
                        }
                    }
                    .buttonStyle(.bordered)

                    Button(controller.isFinishing ? "Finalizing..." : "Finish Scan") {
                        controller.finishScan { result in
                            onFinished(result)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(controller.isFinishing)
                }
                .padding(16)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal, 16)
                .padding(.bottom, 20)
            }
        }
        .onAppear {
            controller.startScanIfPossible { result in
                onFinished(result)
            }
        }
        .onDisappear {
            controller.stopIfNeeded()
        }
    }
}

@available(iOS 16.0, *)
private struct RoomCaptureViewRepresentable: UIViewRepresentable {
    let captureView: RoomCaptureView

    func makeUIView(context: Context) -> RoomCaptureView {
        captureView
    }

    func updateUIView(_ uiView: RoomCaptureView, context: Context) {}
}

@available(iOS 16.0, *)
private final class RoomPlanScannerController: NSObject, ObservableObject {
    @Published var instructionText = "Move slowly and capture all walls."
    @Published var isFinishing = false

    let captureView = RoomCaptureView(frame: .zero)

    private var didStart = false
    private var shouldIgnoreNextSessionEnd = false
    private var pendingCompletion: ((Result<ScanResult, Error>) -> Void)?

    override init() {
        super.init()
        captureView.captureSession.delegate = self
    }

    func startScanIfPossible(onUnsupported: @escaping (Result<ScanResult, Error>) -> Void) {
        guard !didStart else { return }
        guard RoomCaptureSession.isSupported else {
            onUnsupported(.failure(RoomPlanScannerError.unsupportedOnDevice))
            return
        }

        var config = RoomCaptureSession.Configuration()
        config.isCoachingEnabled = true
        captureView.captureSession.run(configuration: config)
        didStart = true
    }

    func finishScan(completion: @escaping (Result<ScanResult, Error>) -> Void) {
        guard didStart else {
            completion(.failure(RoomPlanScannerError.scanNotStarted))
            return
        }
        guard pendingCompletion == nil else { return }

        pendingCompletion = completion
        isFinishing = true
        shouldIgnoreNextSessionEnd = false
        captureView.captureSession.stop()
    }

    func cancelScan(completion: @escaping (Result<ScanResult, Error>) -> Void) {
        shouldIgnoreNextSessionEnd = true
        pendingCompletion = nil
        isFinishing = false
        stopIfNeeded()
        completion(.failure(RoomPlanScannerError.cancelled))
    }

    func stopIfNeeded() {
        guard didStart else { return }
        captureView.captureSession.stop()
        didStart = false
    }

    private func finalize(result: Result<ScanResult, Error>) {
        updateOnMain {
            self.didStart = false
            self.isFinishing = false
            guard let completion = self.pendingCompletion else { return }
            self.pendingCompletion = nil
            completion(result)
        }
    }

    private func makeScanResult(from room: CapturedRoom) throws -> ScanResult {
        let squareMeters = estimateAreaInSquareMeters(room: room)
        let squareFeet = max(1, squareMeters * 10.7639)
        let modelURL = try exportRoomModel(from: room)
        var metadata: [String: String] = [
            "provider": "RoomPlanCapture",
            "room_identifier": room.identifier.uuidString,
            "wall_count": "\(room.walls.count)",
            "object_count": "\(room.objects.count)",
            "lidar_model_file": modelURL.lastPathComponent
        ]
        metadata.merge(makeElementCountMetadata(from: room)) { _, new in new }
        metadata.merge(makeWallSegmentMetadata(from: room)) { _, new in new }
        metadata.merge(makeDoorSegmentMetadata(from: room)) { _, new in new }
        metadata.merge(makeWindowSegmentMetadata(from: room)) { _, new in new }
        metadata.merge(makeOpeningSegmentMetadata(from: room)) { _, new in new }
        metadata.merge(makeObjectRectMetadata(from: room)) { _, new in new }

        return ScanResult(
            source: .appleRoomPlan,
            squareFeet: squareFeet,
            hasVideoAttachment: false,
            lidarModelURL: modelURL,
            metadata: metadata
        )
    }

    private func exportRoomModel(from room: CapturedRoom) throws -> URL {
        let fileManager = FileManager.default
        let directory = try RenoDataPaths.roomPlanModelsDirectoryURL(fileManager: fileManager)

        let filename = "room-\(room.identifier.uuidString)-\(Int(Date().timeIntervalSince1970)).usdz"
        let exportURL = directory.appendingPathComponent(filename)
        if fileManager.fileExists(atPath: exportURL.path) {
            try fileManager.removeItem(at: exportURL)
        }

        try room.export(to: exportURL)
        return exportURL
    }

    private func makeElementCountMetadata(from room: CapturedRoom) -> [String: String] {
        var counts: [String: Int] = [
            "count_walls": room.walls.count,
            "count_doors": room.doors.count,
            "count_windows": room.windows.count,
            "count_openings": room.openings.count,
            "count_objects_total": room.objects.count
        ]

        if #available(iOS 17.0, *) {
            counts["count_floors"] = room.floors.count
            counts["count_sections"] = room.sections.count
        }

        var openDoors = 0
        var closedDoors = 0
        for door in room.doors {
            if case let .door(isOpen) = door.category {
                if isOpen {
                    openDoors += 1
                } else {
                    closedDoors += 1
                }
            }
        }
        counts["count_doors_open"] = openDoors
        counts["count_doors_closed"] = closedDoors

        for object in room.objects {
            let key = objectCountKey(for: object.category)
            counts[key, default: 0] += 1
        }

        return counts.reduce(into: [:]) { partial, entry in
            partial[entry.key] = String(entry.value)
        }
    }

    private func makeWallSegmentMetadata(from room: CapturedRoom) -> [String: String] {
        var metadata: [String: String] = [:]
        var segments: [(Double, Double, Double, Double)] = []
        segments.reserveCapacity(room.walls.count)

        for wall in room.walls {
            let transform = wall.transform
            let centerX = Double(transform.columns.3.x)
            let centerY = Double(transform.columns.3.z)

            let axis = simd_double2(Double(transform.columns.0.x), Double(transform.columns.0.z))
            let axisLength = simd_length(axis)
            guard axisLength > 0.0001 else { continue }
            let direction = axis / axisLength

            let lengthX = abs(Double(wall.dimensions.x))
            let lengthZ = abs(Double(wall.dimensions.z))
            let wallLength = max(lengthX, lengthZ)
            guard wallLength > 0.05 else { continue }

            let half = wallLength / 2
            let start = simd_double2(centerX, centerY) - direction * half
            let end = simd_double2(centerX, centerY) + direction * half
            segments.append((start.x, start.y, end.x, end.y))
        }

        metadata["wall_segment_count"] = String(segments.count)
        for (index, segment) in segments.enumerated() {
            let prefix = "wall_segment_\(index)_"
            metadata["\(prefix)x1"] = coordinateString(segment.0)
            metadata["\(prefix)y1"] = coordinateString(segment.1)
            metadata["\(prefix)x2"] = coordinateString(segment.2)
            metadata["\(prefix)y2"] = coordinateString(segment.3)
        }

        return metadata
    }

    private func makeDoorSegmentMetadata(from room: CapturedRoom) -> [String: String] {
        var metadata: [String: String] = [:]
        var segments: [(Double, Double, Double, Double)] = []
        segments.reserveCapacity(room.doors.count)

        for door in room.doors {
            let transform = door.transform
            let centerX = Double(transform.columns.3.x)
            let centerY = Double(transform.columns.3.z)

            let axis = simd_double2(Double(transform.columns.0.x), Double(transform.columns.0.z))
            let axisLength = simd_length(axis)
            guard axisLength > 0.0001 else { continue }
            let direction = axis / axisLength

            let lengthX = abs(Double(door.dimensions.x))
            let lengthZ = abs(Double(door.dimensions.z))
            let doorWidth = max(lengthX, lengthZ)
            guard doorWidth > 0.05 else { continue }

            let half = doorWidth / 2
            let start = simd_double2(centerX, centerY) - direction * half
            let end = simd_double2(centerX, centerY) + direction * half
            segments.append((start.x, start.y, end.x, end.y))
        }

        metadata["door_segment_count"] = String(segments.count)
        for (index, segment) in segments.enumerated() {
            let prefix = "door_segment_\(index)_"
            metadata["\(prefix)x1"] = coordinateString(segment.0)
            metadata["\(prefix)y1"] = coordinateString(segment.1)
            metadata["\(prefix)x2"] = coordinateString(segment.2)
            metadata["\(prefix)y2"] = coordinateString(segment.3)
        }

        return metadata
    }

    private func makeWindowSegmentMetadata(from room: CapturedRoom) -> [String: String] {
        var metadata: [String: String] = [:]
        var segments: [(Double, Double, Double, Double)] = []
        segments.reserveCapacity(room.windows.count)

        for window in room.windows {
            guard let segment = linearSegment(
                transform: window.transform,
                dimensions: window.dimensions
            ) else { continue }
            segments.append(segment)
        }

        metadata["window_segment_count"] = String(segments.count)
        for (index, segment) in segments.enumerated() {
            let prefix = "window_segment_\(index)_"
            metadata["\(prefix)x1"] = coordinateString(segment.0)
            metadata["\(prefix)y1"] = coordinateString(segment.1)
            metadata["\(prefix)x2"] = coordinateString(segment.2)
            metadata["\(prefix)y2"] = coordinateString(segment.3)
        }
        return metadata
    }

    private func makeOpeningSegmentMetadata(from room: CapturedRoom) -> [String: String] {
        var metadata: [String: String] = [:]
        var segments: [(Double, Double, Double, Double)] = []
        segments.reserveCapacity(room.openings.count)

        for opening in room.openings {
            guard let segment = linearSegment(
                transform: opening.transform,
                dimensions: opening.dimensions
            ) else { continue }
            segments.append(segment)
        }

        metadata["opening_segment_count"] = String(segments.count)
        for (index, segment) in segments.enumerated() {
            let prefix = "opening_segment_\(index)_"
            metadata["\(prefix)x1"] = coordinateString(segment.0)
            metadata["\(prefix)y1"] = coordinateString(segment.1)
            metadata["\(prefix)x2"] = coordinateString(segment.2)
            metadata["\(prefix)y2"] = coordinateString(segment.3)
        }
        return metadata
    }

    private func makeObjectRectMetadata(from room: CapturedRoom) -> [String: String] {
        var metadata: [String: String] = [:]
        var index = 0
        for object in room.objects {
            let transform = object.transform
            let centerX = Double(transform.columns.3.x)
            let centerY = Double(transform.columns.3.z)
            let axisX = simd_double2(Double(transform.columns.0.x), Double(transform.columns.0.z))
            let axisLength = simd_length(axisX)
            guard axisLength > 0.0001 else { continue }
            let rotation = atan2(axisX.y, axisX.x)
            let width = max(abs(Double(object.dimensions.x)), abs(Double(object.dimensions.z)))
            let depth = min(abs(Double(object.dimensions.x)), abs(Double(object.dimensions.z)))
            guard width > 0.05, depth > 0.05 else { continue }

            let prefix = "object_rect_\(index)_"
            metadata["\(prefix)cx"] = coordinateString(centerX)
            metadata["\(prefix)cy"] = coordinateString(centerY)
            metadata["\(prefix)w"] = coordinateString(width)
            metadata["\(prefix)d"] = coordinateString(depth)
            metadata["\(prefix)rot"] = coordinateString(rotation)
            metadata["\(prefix)label"] = objectCategoryLabel(for: object.category)
            index += 1
        }
        metadata["object_rect_count"] = String(index)
        return metadata
    }

    private func linearSegment(transform: simd_float4x4, dimensions: simd_float3) -> (Double, Double, Double, Double)? {
        let centerX = Double(transform.columns.3.x)
        let centerY = Double(transform.columns.3.z)
        let axis = simd_double2(Double(transform.columns.0.x), Double(transform.columns.0.z))
        let axisLength = simd_length(axis)
        guard axisLength > 0.0001 else { return nil }
        let direction = axis / axisLength
        let lengthX = abs(Double(dimensions.x))
        let lengthZ = abs(Double(dimensions.z))
        let elementLength = max(lengthX, lengthZ)
        guard elementLength > 0.05 else { return nil }
        let half = elementLength / 2
        let start = simd_double2(centerX, centerY) - direction * half
        let end = simd_double2(centerX, centerY) + direction * half
        return (start.x, start.y, end.x, end.y)
    }

    private func objectCategoryLabel(for category: CapturedRoom.Object.Category) -> String {
        switch category {
        case .storage: return "Storage"
        case .refrigerator: return "Appliance"
        case .stove: return "Appliance"
        case .bed: return "Bed"
        case .sink: return "Sink"
        case .washerDryer: return "Washer/Dryer"
        case .toilet: return "Toilet"
        case .bathtub: return "Bathtub"
        case .table: return "Table"
        case .sofa: return "Sofa"
        case .chair: return "Chair"
        case .fireplace: return "Fireplace"
        case .oven: return "Appliance"
        case .dishwasher: return "Appliance"
        case .television: return "Television"
        case .stairs: return "Stairs"
        @unknown default: return "Object"
        }
    }

    private func objectCountKey(for category: CapturedRoom.Object.Category) -> String {
        switch category {
        case .storage:
            return "count_object_storage"
        case .refrigerator:
            return "count_object_refrigerator"
        case .stove:
            return "count_object_stove"
        case .bed:
            return "count_object_bed"
        case .sink:
            return "count_object_sink"
        case .washerDryer:
            return "count_object_washer_dryer"
        case .toilet:
            return "count_object_toilet"
        case .bathtub:
            return "count_object_bathtub"
        case .table:
            return "count_object_table"
        case .sofa:
            return "count_object_sofa"
        case .chair:
            return "count_object_chair"
        case .fireplace:
            return "count_object_fireplace"
        case .oven:
            return "count_object_oven"
        case .dishwasher:
            return "count_object_dishwasher"
        case .television:
            return "count_object_television"
        case .stairs:
            return "count_object_stairs"
        @unknown default:
            return "count_object_other"
        }
    }

    private func estimateAreaInSquareMeters(room: CapturedRoom) -> Double {
        if #available(iOS 17.0, *) {
            let floorArea = room.floors.reduce(0.0) { partial, floor in
                partial + surfaceArea(squareDimension: floor.dimensions)
            }
            if floorArea > 0 {
                return floorArea
            }
        }

        return room.walls.reduce(0.0) { partial, wall in
            partial + surfaceArea(squareDimension: wall.dimensions)
        } * 0.35
    }

    private func surfaceArea(squareDimension dimensions: simd_float3) -> Double {
        let values = [
            abs(Double(dimensions.x)),
            abs(Double(dimensions.y)),
            abs(Double(dimensions.z))
        ].sorted(by: >)

        guard values.count == 3 else { return 0 }
        return values[0] * values[1]
    }

    private func updateOnMain(_ updates: @escaping () -> Void) {
        if Thread.isMainThread {
            updates()
        } else {
            DispatchQueue.main.async(execute: updates)
        }
    }

    private func coordinateString(_ value: Double) -> String {
        String(format: "%.6f", locale: Locale(identifier: "en_US_POSIX"), value)
    }
}

@available(iOS 16.0, *)
extension RoomPlanScannerController: RoomCaptureSessionDelegate {
    func captureSession(_ session: RoomCaptureSession, didProvide instruction: RoomCaptureSession.Instruction) {
        updateOnMain {
            self.instructionText = instruction.userFacingText
        }
    }

    func captureSession(_ session: RoomCaptureSession, didEndWith data: CapturedRoomData, error: Error?) {
        guard pendingCompletion != nil else { return }
        guard !shouldIgnoreNextSessionEnd else {
            shouldIgnoreNextSessionEnd = false
            return
        }

        if let error {
            finalize(result: .failure(error))
            return
        }

        Task {
            do {
                let builder = RoomBuilder(options: [.beautifyObjects])
                let room = try await builder.capturedRoom(from: data)
                let scanResult = try makeScanResult(from: room)
                finalize(result: .success(scanResult))
            } catch {
                finalize(result: .failure(error))
            }
        }
    }
}

@available(iOS 16.0, *)
private enum RoomPlanScannerError: LocalizedError {
    case unsupportedOnDevice
    case scanNotStarted
    case cancelled

    var errorDescription: String? {
        switch self {
        case .unsupportedOnDevice:
            return "This device does not support RoomPlan LiDAR scanning."
        case .scanNotStarted:
            return "RoomPlan scan has not started."
        case .cancelled:
            return "Scan was cancelled."
        }
    }
}

@available(iOS 16.0, *)
private extension RoomCaptureSession.Instruction {
    var userFacingText: String {
        switch self {
        case .moveCloseToWall:
            return "Move closer to the wall."
        case .moveAwayFromWall:
            return "Move away from the wall."
        case .slowDown:
            return "Move more slowly for better capture."
        case .turnOnLight:
            return "Increase room lighting for better results."
        case .normal:
            return "Good capture quality. Continue scanning."
        case .lowTexture:
            return "Aim at more textured surfaces to improve tracking."
        @unknown default:
            return "Continue scanning the room."
        }
    }
}

#else

public struct RoomPlanScannerSheet: View {
    private let onFinished: (Result<ScanResult, Error>) -> Void

    public init(onFinished: @escaping (Result<ScanResult, Error>) -> Void) {
        self.onFinished = onFinished
    }

    public var body: some View {
        VStack(spacing: 16) {
            Text("RoomPlan is unavailable on this platform.")
                .font(.headline)
            Button("Close") {
                onFinished(
                    .failure(
                        NSError(
                            domain: "RoomPlan",
                            code: 1,
                            userInfo: [NSLocalizedDescriptionKey: "RoomPlan is unavailable on this platform."]
                        )
                    )
                )
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(24)
    }
}

#endif
