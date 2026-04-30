import AppCore
import Foundation

public actor FileLeadRepository: LocalRepository {
    private let fileManager: FileManager
    private let storeURL: URL
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(fileManager: FileManager = .default) throws {
        self.fileManager = fileManager
        self.storeURL = try RenoDataPaths.leadsFileURL(fileManager: fileManager)
    }

    public func upsert(_ draft: LeadDraft) async throws {
        var all = try readAll()
        var updated = draft
        updated.updatedAt = Date()

        if let index = all.firstIndex(where: { $0.id == updated.id }) {
            all[index] = updated
        } else {
            all.append(updated)
        }

        try writeAll(all)
    }

    public func fetch(id: UUID) async throws -> LeadDraft? {
        try readAll().first(where: { $0.id == id })
    }

    public func fetchAll() async throws -> [LeadDraft] {
        try readAll().sorted(by: { $0.updatedAt > $1.updatedAt })
    }

    public func delete(id: UUID) async throws {
        let filtered = try readAll().filter { $0.id != id }
        try writeAll(filtered)
    }

    public func isEmpty() async throws -> Bool {
        try readAll().isEmpty
    }

    private func readAll() throws -> [LeadDraft] {
        guard fileManager.fileExists(atPath: storeURL.path) else {
            return []
        }

        let data = try Data(contentsOf: storeURL)
        guard !data.isEmpty else { return [] }
        return try decoder.decode([LeadDraft].self, from: data)
    }

    private func writeAll(_ drafts: [LeadDraft]) throws {
        let data = try encoder.encode(drafts)
        try data.write(to: storeURL, options: .atomic)
    }
}
