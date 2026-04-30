import XCTest
@testable import AppCore
@testable import DataTransport
@testable import DomainServices
@testable import Presentation

private struct StubPDFCompiler: PDFCompiling {
    func compile(
        draft: LeadDraft,
        schema: UnifiedLeadSchema,
        floorPlanImageURL: URL?,
        roomTypePlanImageURL: URL?,
        destination: URL?
    ) throws -> URL {
        let url = destination ?? FileManager.default.temporaryDirectory.appendingPathComponent("\(schema.projectID).pdf")
        try Data("pdf".utf8).write(to: url)
        return url
    }
}

private struct StubHandoffService: HandoffServing {
    func presentMailComposer(
        package: LeadPackage,
        recipient: String,
        ccRecipients: [String],
        presenter: HandoffPresenter,
        completion: @escaping @Sendable (HandoffResult) -> Void
    ) {
        completion(.sent)
    }
}

private struct StubMeasurementProvider: MeasurementProvider {
    var isSupportedByDevice: Bool { true }
    func startScan(in view: ScanHostView) {}
    func finalizeScan() throws -> ScanResult {
        .init(source: .videoCapture, squareFeet: 321, hasVideoAttachment: true)
    }
}

private struct StubScopeService: ScopeIntelligenceService {
    func generateQuestions(context: LeadContext) async -> [ScopeQuestion] {
        [
            .init(prompt: "Q1"),
            .init(prompt: "Q2"),
            .init(prompt: "Q3")
        ]
    }

    func summarize(answers: [ScopeAnswer], context: LeadContext) async -> String {
        "Summary"
    }
}

@MainActor
final class LeadFlowViewModelTests: XCTestCase {
    func testPrepareQuestionsProducesThreeItems() async {
        let env = AppEnvironment(
            measurementProviderFactory: { _ in StubMeasurementProvider() },
            scopeService: StubScopeService(),
            financialService: NullFinancialService(),
            localRepository: InMemoryLeadRepository(),
            pdfCompiler: StubPDFCompiler(),
            handoffService: StubHandoffService(),
            featureFlags: .init()
        )

        let vm = LeadFlowViewModel(
            environment: env,
            capabilities: .init(hasLiDAR: false, supportsRoomPlan: false)
        )

        vm.clientName = "Client"
        vm.clientPhone = "123"
        vm.clientAddress = "Address"
        vm.buildOrUpdateDraft()
        await vm.prepareScopeQuestions()

        XCTAssertEqual(vm.questions.count, 3)
        XCTAssertEqual(vm.answers.count, 3)
    }

    func testApplyScanResultWritesDraftGeometry() throws {
        let env = AppEnvironment(
            measurementProviderFactory: { _ in StubMeasurementProvider() },
            scopeService: OnDeviceScopeServiceV1(),
            financialService: NullFinancialService(),
            localRepository: InMemoryLeadRepository(),
            pdfCompiler: StubPDFCompiler(),
            handoffService: StubHandoffService(),
            featureFlags: .init()
        )

        let vm = LeadFlowViewModel(
            environment: env,
            capabilities: .init(hasLiDAR: true, supportsRoomPlan: true)
        )
        vm.clientName = "Client"
        vm.clientPhone = "123"
        vm.clientAddress = "Address"
        vm.buildOrUpdateDraft()

        try vm.applyScanResult(
            .init(source: .appleRoomPlan, squareFeet: 912, hasVideoAttachment: false)
        )

        XCTAssertEqual(vm.draft?.scanResult?.source, .appleRoomPlan)
        XCTAssertEqual(vm.draft?.scanResult?.squareFeet, 912)
    }

    func testCRMFilteringAndLoadLeadForWorkflow() async {
        let first = LeadDraft(
            client: .init(name: "Alice", phone: "111", address: "A St"),
            context: .init(category: .residential, budgetRange: .under50k, timeline: .flexible),
            crmStage: .newLead
        )
        let second = LeadDraft(
            client: .init(name: "Bob", phone: "222", address: "B St"),
            context: .init(category: .commercial, budgetRange: .above250k, timeline: .asap),
            crmStage: .won
        )

        let env = AppEnvironment(
            measurementProviderFactory: { _ in StubMeasurementProvider() },
            scopeService: StubScopeService(),
            financialService: NullFinancialService(),
            localRepository: InMemoryLeadRepository(seed: [first, second]),
            pdfCompiler: StubPDFCompiler(),
            handoffService: StubHandoffService(),
            featureFlags: .init()
        )

        let vm = LeadFlowViewModel(
            environment: env,
            capabilities: .init(hasLiDAR: false, supportsRoomPlan: false)
        )

        await vm.refreshCRMLeads()
        XCTAssertEqual(vm.crmLeads.count, 2)

        vm.crmStageFilter = .won
        XCTAssertEqual(vm.crmVisibleLeads.count, 1)
        XCTAssertEqual(vm.crmVisibleLeads.first?.client.name, "Bob")

        vm.crmStageFilter = .all
        vm.crmSearchText = "alice"
        XCTAssertEqual(vm.crmVisibleLeads.count, 1)
        XCTAssertEqual(vm.crmVisibleLeads.first?.client.name, "Alice")

        let loaded = await vm.loadLeadForWorkflow(id: second.id)
        XCTAssertTrue(loaded)
        XCTAssertEqual(vm.clientName, "Bob")
        XCTAssertEqual(vm.selectedCategory, .commercial)
    }
}
