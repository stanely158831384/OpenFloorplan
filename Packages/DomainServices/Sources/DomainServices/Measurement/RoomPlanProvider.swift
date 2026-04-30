import AppCore
import Foundation

#if canImport(RoomPlan)
import RoomPlan
#endif

public final class RoomPlanProvider: @unchecked Sendable, MeasurementProvider {
    private var didStart = false

    public init() {}

    public var isSupportedByDevice: Bool {
        #if canImport(RoomPlan)
        if #available(iOS 16.0, *) {
            return RoomCaptureSession.isSupported
        }
        return false
        #else
        return false
        #endif
    }

    public func startScan(in view: ScanHostView) {
        didStart = true
    }

    public func finalizeScan() throws -> ScanResult {
        guard didStart else { throw MeasurementError.scanNotStarted }
        guard isSupportedByDevice else { throw MeasurementError.unsupportedOnDevice }

        // Placeholder for RoomPlan extraction pipeline.
        return ScanResult(
            source: .appleRoomPlan,
            squareFeet: 850,
            hasVideoAttachment: false,
            metadata: ["provider": "RoomPlanProvider"]
        )
    }
}
