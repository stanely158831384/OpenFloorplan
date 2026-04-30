import AppCore
import Foundation

/// Placeholder adapter that keeps the same interface for future on-device model integration.
public struct GeminiNanoAdapter: ScopeIntelligenceService {
    private let fallback: OnDeviceScopeServiceV1

    public init(fallback: OnDeviceScopeServiceV1 = .init()) {
        self.fallback = fallback
    }

    public func generateQuestions(context: LeadContext) async -> [ScopeQuestion] {
        await fallback.generateQuestions(context: context)
    }

    public func summarize(answers: [ScopeAnswer], context: LeadContext) async -> String {
        await fallback.summarize(answers: answers, context: context)
    }
}
