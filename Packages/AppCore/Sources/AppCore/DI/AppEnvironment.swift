import Foundation

public struct AppEnvironment: Sendable {
    public var measurementProviderFactory: @Sendable (_ category: ProjectCategory) -> MeasurementProvider
    public var scopeService: ScopeIntelligenceService
    public var financialService: FinancialService
    public var localRepository: LocalRepository
    public var pdfCompiler: PDFCompiling
    public var handoffService: HandoffServing
    public var featureFlags: FeatureFlags

    public init(
        measurementProviderFactory: @escaping @Sendable (_ category: ProjectCategory) -> MeasurementProvider,
        scopeService: ScopeIntelligenceService,
        financialService: FinancialService,
        localRepository: LocalRepository,
        pdfCompiler: PDFCompiling,
        handoffService: HandoffServing,
        featureFlags: FeatureFlags
    ) {
        self.measurementProviderFactory = measurementProviderFactory
        self.scopeService = scopeService
        self.financialService = financialService
        self.localRepository = localRepository
        self.pdfCompiler = pdfCompiler
        self.handoffService = handoffService
        self.featureFlags = featureFlags
    }
}
