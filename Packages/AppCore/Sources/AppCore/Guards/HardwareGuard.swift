import Foundation

public struct DeviceCapabilities: Equatable, Sendable {
    public var hasLiDAR: Bool
    public var supportsRoomPlan: Bool

    public init(hasLiDAR: Bool, supportsRoomPlan: Bool) {
        self.hasLiDAR = hasLiDAR
        self.supportsRoomPlan = supportsRoomPlan
    }
}

public enum ScanRoute: Equatable, Sendable {
    case roomPlan
    case videoWalkthrough
    case outdoorVideoWithGPS
}

public struct HardwareGuard: Sendable {
    public init() {}

    public func route(for category: ProjectCategory, capabilities: DeviceCapabilities) -> ScanRoute {
        switch category {
        case .landscaping:
            return .outdoorVideoWithGPS
        case .commercial, .residential:
            if capabilities.hasLiDAR && capabilities.supportsRoomPlan {
                return .roomPlan
            }
            return .videoWalkthrough
        }
    }
}
