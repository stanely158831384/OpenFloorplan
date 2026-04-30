import Foundation

public enum MeasurementError: Error, Equatable {
    case unsupportedOnDevice
    case scanNotStarted
    case scanFailed
}
