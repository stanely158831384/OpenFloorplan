import AppCore
import Foundation

public struct OutdoorVideoCapture {
    public var fileURL: URL?
    public var latitude: Double?
    public var longitude: Double?
    public var estimatedSquareFeet: Double

    public init(fileURL: URL?, latitude: Double?, longitude: Double?, estimatedSquareFeet: Double) {
        self.fileURL = fileURL
        self.latitude = latitude
        self.longitude = longitude
        self.estimatedSquareFeet = estimatedSquareFeet
    }
}

public final class OutdoorVideoProvider: @unchecked Sendable, MeasurementProvider {
    private var didStart = false
    private var capture: OutdoorVideoCapture?

    public init() {}

    public var isSupportedByDevice: Bool { true }

    public func startScan(in view: ScanHostView) {
        didStart = true
    }

    public func setCapture(_ capture: OutdoorVideoCapture) {
        self.capture = capture
    }

    public func finalizeScan() throws -> ScanResult {
        guard didStart else { throw MeasurementError.scanNotStarted }

        let squareFeet = capture?.estimatedSquareFeet ?? 0
        let metadata: [String: String] = [
            "provider": "OutdoorVideoProvider",
            "latitude": capture?.latitude.map { String($0) } ?? "unknown",
            "longitude": capture?.longitude.map { String($0) } ?? "unknown"
        ]

        return ScanResult(
            source: .outdoorVideoGPS,
            squareFeet: squareFeet,
            hasVideoAttachment: true,
            videoFileURL: capture?.fileURL,
            metadata: metadata
        )
    }
}
