import AppCore
import DataTransport
import DomainServices
import Foundation
import Presentation

#if canImport(ARKit)
import ARKit
#endif
#if canImport(RoomPlan)
import RoomPlan
#endif

public enum AppBootstrap {
    @MainActor
    public static func makeLeadFlowViewModel() -> LeadFlowViewModel {
        let capabilities = detectCapabilities()
        let measurementFactory = DefaultMeasurementProviderFactory(capabilities: capabilities)

        let repository: LocalRepository
        if let fileRepo = try? FileLeadRepository() {
            repository = fileRepo
            #if canImport(SwiftData)
            if let legacySwiftDataRepo = try? SwiftDataLeadRepository() {
                Task {
                    await migrateLegacySwiftDataIfNeeded(from: legacySwiftDataRepo, to: fileRepo)
                }
            }
            #endif
        } else {
            repository = InMemoryLeadRepository()
        }

        let featureFlags = FeatureFlags(
            cloudIntegrationsEnabled: false,
            onDeviceLLMEnabled: true,
            geminiNanoAdapterEnabled: false
        )

        let scopeService: ScopeIntelligenceService
        if featureFlags.onDeviceLLMEnabled {
            scopeService = AppleFoundationModelsScopeService()
        } else if featureFlags.geminiNanoAdapterEnabled {
            scopeService = GeminiNanoAdapter()
        } else {
            scopeService = OnDeviceScopeServiceV1()
        }

        let environment = AppEnvironment(
            measurementProviderFactory: { category in
                measurementFactory.makeProvider(for: category)
            },
            scopeService: scopeService,
            financialService: NullFinancialService(),
            localRepository: repository,
            pdfCompiler: PDFCompiler(),
            handoffService: MailHandoffService(),
            featureFlags: featureFlags
        )

        return LeadFlowViewModel(
            environment: environment,
            capabilities: capabilities
        )
    }

    #if canImport(SwiftData)
    private static func migrateLegacySwiftDataIfNeeded(
        from legacyRepository: SwiftDataLeadRepository,
        to fileRepository: FileLeadRepository
    ) async {
        do {
            guard try await fileRepository.isEmpty() else { return }
            let legacyDrafts = try await legacyRepository.fetchAll()
            guard !legacyDrafts.isEmpty else { return }
            for draft in legacyDrafts {
                try await fileRepository.upsert(draft)
            }
        } catch {
            // Keep startup resilient; migration is best-effort.
        }
    }
    #endif

    private static func detectCapabilities() -> DeviceCapabilities {
        #if canImport(ARKit)
        let hasLiDAR: Bool
        if #available(iOS 13.4, *) {
            hasLiDAR = ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh)
        } else {
            hasLiDAR = false
        }
        #else
        let hasLiDAR = false
        #endif

        #if canImport(RoomPlan)
        let supportsRoomPlan: Bool
        if #available(iOS 16.0, *) {
            supportsRoomPlan = RoomCaptureSession.isSupported
        } else {
            supportsRoomPlan = false
        }
        #else
        let supportsRoomPlan = false
        #endif

        return DeviceCapabilities(hasLiDAR: hasLiDAR, supportsRoomPlan: supportsRoomPlan)
    }
}
