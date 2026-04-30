import Foundation

public struct FeatureFlags: Sendable {
    public var cloudIntegrationsEnabled: Bool
    public var onDeviceLLMEnabled: Bool
    public var geminiNanoAdapterEnabled: Bool

    public init(
        cloudIntegrationsEnabled: Bool = false,
        onDeviceLLMEnabled: Bool = true,
        geminiNanoAdapterEnabled: Bool = false
    ) {
        self.cloudIntegrationsEnabled = cloudIntegrationsEnabled
        self.onDeviceLLMEnabled = onDeviceLLMEnabled
        self.geminiNanoAdapterEnabled = geminiNanoAdapterEnabled
    }
}
