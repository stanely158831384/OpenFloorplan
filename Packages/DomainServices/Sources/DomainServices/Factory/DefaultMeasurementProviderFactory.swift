import AppCore
import Foundation

public struct DefaultMeasurementProviderFactory: Sendable {
    private let capabilities: DeviceCapabilities
    private let hardwareGuard: HardwareGuard

    public init(capabilities: DeviceCapabilities, hardwareGuard: HardwareGuard = .init()) {
        self.capabilities = capabilities
        self.hardwareGuard = hardwareGuard
    }

    public func makeProvider(for category: ProjectCategory) -> MeasurementProvider {
        let route = hardwareGuard.route(for: category, capabilities: capabilities)
        switch route {
        case .roomPlan:
            return RoomPlanProvider()
        case .videoWalkthrough:
            return VideoCaptureProvider()
        case .outdoorVideoWithGPS:
            return OutdoorVideoProvider()
        }
    }
}
