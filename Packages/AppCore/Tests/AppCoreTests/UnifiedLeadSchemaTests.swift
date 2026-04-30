import XCTest
@testable import AppCore

final class UnifiedLeadSchemaTests: XCTestCase {
    func testEncodingAndDecodingPreservesSchemaVersionAndFields() throws {
        let schema = UnifiedLeadSchema(
            projectID: "UUID-1234-5678",
            client: .init(name: "Jane Doe", phone: "555-0199", address: "123 Main St"),
            context: .init(category: .commercial, budgetRange: .from50kTo100k, timeline: .asap),
            geometry: .init(source: .appleRoomPlan, squareFeet: 850, hasVideoAttachment: false),
            scopeSummary: "Client needs new flooring and high-end fixtures.",
            scopeAnswers: [.init(question: "Are we moving plumbing?", answer: "No")]
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = try encoder.encode(schema)

        let decoded = try JSONDecoder().decode(UnifiedLeadSchema.self, from: data)

        XCTAssertEqual(decoded.schemaVersion, 1)
        XCTAssertEqual(decoded.projectID, "UUID-1234-5678")
        XCTAssertEqual(decoded.geometry.squareFeet, 850)
        XCTAssertEqual(decoded.context.budgetRange, .from50kTo100k)
    }

    func testDraftToSchemaMappingUsesFallbackWhenScanMissing() {
        let draft = LeadDraft(
            client: .init(name: "A", phone: "B", address: "C"),
            context: .init(category: .residential, budgetRange: .under50k, timeline: .flexible)
        )

        let schema = UnifiedLeadSchema(from: draft)

        XCTAssertEqual(schema.geometry.source, .simulated)
        XCTAssertEqual(schema.geometry.squareFeet, 0)
        XCTAssertEqual(schema.scopeSummary, "Scope summary pending")
    }

    func testLeadDraftLegacyPayloadDecodesWithCRMDefaults() throws {
        struct LegacyLeadDraft: Codable {
            var id: UUID
            var client: ClientInfo
            var context: LeadContext
            var scanResult: ScanResult?
            var scopeSummary: String?
            var scopeAnswers: [ScopeAnswer]
            var updatedAt: Date
        }

        let legacyPayload = LegacyLeadDraft(
            id: UUID(),
            client: .init(name: "Legacy", phone: "100", address: "Old Street"),
            context: .init(category: .commercial, budgetRange: .above250k, timeline: .asap),
            scanResult: nil,
            scopeSummary: nil,
            scopeAnswers: [],
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )

        let encoded = try JSONEncoder().encode(legacyPayload)
        let decoded = try JSONDecoder().decode(LeadDraft.self, from: encoded)

        XCTAssertEqual(decoded.crmStage, .newLead)
        XCTAssertEqual(decoded.crmNotes, "")
        XCTAssertNil(decoded.lastContactedAt)
        XCTAssertEqual(decoded.createdAt, decoded.updatedAt)
    }
}
