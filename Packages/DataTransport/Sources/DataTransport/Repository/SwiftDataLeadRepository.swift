import AppCore
import Foundation

#if canImport(SwiftData)
import SwiftData

@Model
public final class LeadDraftRecord {
    @Attribute(.unique) public var id: UUID
    public var payload: Data
    public var updatedAt: Date

    public init(id: UUID, payload: Data, updatedAt: Date) {
        self.id = id
        self.payload = payload
        self.updatedAt = updatedAt
    }
}

@MainActor
public final class SwiftDataLeadRepository: @unchecked Sendable, LocalRepository {
    private let context: ModelContext
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(container: ModelContainer? = nil) throws {
        if let container {
            self.context = ModelContext(container)
        } else {
            let config = ModelConfiguration("RenoScannerPro", schema: Schema([LeadDraftRecord.self]))
            let container = try ModelContainer(for: LeadDraftRecord.self, configurations: config)
            self.context = ModelContext(container)
        }
    }

    public func upsert(_ draft: LeadDraft) async throws {
        let descriptor = FetchDescriptor<LeadDraftRecord>(
            predicate: #Predicate { $0.id == draft.id }
        )

        if let existing = try context.fetch(descriptor).first {
            existing.payload = try encoder.encode(draft)
            existing.updatedAt = Date()
        } else {
            let record = LeadDraftRecord(
                id: draft.id,
                payload: try encoder.encode(draft),
                updatedAt: Date()
            )
            context.insert(record)
        }

        try context.save()
    }

    public func fetch(id: UUID) async throws -> LeadDraft? {
        let descriptor = FetchDescriptor<LeadDraftRecord>(
            predicate: #Predicate { $0.id == id }
        )

        guard let record = try context.fetch(descriptor).first else {
            return nil
        }

        return try decoder.decode(LeadDraft.self, from: record.payload)
    }

    public func fetchAll() async throws -> [LeadDraft] {
        var descriptor = FetchDescriptor<LeadDraftRecord>()
        descriptor.sortBy = [SortDescriptor(\LeadDraftRecord.updatedAt, order: .reverse)]

        return try context.fetch(descriptor).compactMap { try decoder.decode(LeadDraft.self, from: $0.payload) }
    }

    public func delete(id: UUID) async throws {
        let descriptor = FetchDescriptor<LeadDraftRecord>(
            predicate: #Predicate { $0.id == id }
        )

        for record in try context.fetch(descriptor) {
            context.delete(record)
        }

        try context.save()
    }
}
#endif
