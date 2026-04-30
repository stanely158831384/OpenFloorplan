import AppCore
import Foundation

public final class VideoCaptureProvider: @unchecked Sendable, MeasurementProvider {
    private var didStart = false
    private var estimatedSquareFeet: Double

    public init(estimatedSquareFeet: Double = 0) {
        self.estimatedSquareFeet = estimatedSquareFeet
    }

    public var isSupportedByDevice: Bool { true }

    public func startScan(in view: ScanHostView) {
        didStart = true
    }

    public func finalizeScan() throws -> ScanResult {
        guard didStart else { throw MeasurementError.scanNotStarted }

        return ScanResult(
            source: .videoCapture,
            squareFeet: estimatedSquareFeet,
            hasVideoAttachment: true,
            metadata: ["provider": "VideoCaptureProvider"]
        )
    }
}
