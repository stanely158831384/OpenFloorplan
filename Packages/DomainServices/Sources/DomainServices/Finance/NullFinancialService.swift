import AppCore
import Foundation

public struct NullFinancialService: FinancialService {
    public init() {}

    public func createDraftInvoice(projectID: String, schema: UnifiedLeadSchema) async throws -> URL? {
        nil
    }
}
