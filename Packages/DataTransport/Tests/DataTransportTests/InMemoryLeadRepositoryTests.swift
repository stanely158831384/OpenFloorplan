import XCTest
@testable import AppCore
@testable import DataTransport

final class InMemoryLeadRepositoryTests: XCTestCase {
    func testCRUDLifecycle() async throws {
        let repo = InMemoryLeadRepository()
        let draft = LeadDraft(
            id: UUID(),
            client: .init(name: "Jane", phone: "123", address: "Street"),
            context: .init(category: .commercial, budgetRange: .from50kTo100k, timeline: .asap)
        )

        try await repo.upsert(draft)
        let fetched = try await repo.fetch(id: draft.id)

        XCTAssertEqual(fetched?.id, draft.id)

        try await repo.delete(id: draft.id)
        let afterDelete = try await repo.fetch(id: draft.id)

        XCTAssertNil(afterDelete)
    }
}
