import AppCore
import Foundation

public actor InMemoryLeadRepository: LocalRepository {
    private var storage: [UUID: LeadDraft] = [:]

    public init(seed: [LeadDraft] = []) {
        for item in seed {
            storage[item.id] = item
        }
    }

    public func upsert(_ draft: LeadDraft) async throws {
        var updated = draft
        updated.updatedAt = Date()
        storage[draft.id] = updated
    }

    public func fetch(id: UUID) async throws -> LeadDraft? {
        storage[id]
    }

    public func fetchAll() async throws -> [LeadDraft] {
        storage.values.sorted(by: { $0.updatedAt > $1.updatedAt })
    }

    public func delete(id: UUID) async throws {
        storage[id] = nil
    }
}
