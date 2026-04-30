import AppCore
import Foundation

public struct OnDeviceScopeServiceV1: ScopeIntelligenceService {
    public init() {}

    public func generateQuestions(context: LeadContext) async -> [ScopeQuestion] {
        var questions: [ScopeQuestion] = []

        switch context.category {
        case .commercial:
            questions.append(.init(prompt: "Will this renovation impact business operations during weekdays?"))
            questions.append(.init(prompt: "Are there any code-compliance upgrades required by your lease?"))
        case .residential:
            questions.append(.init(prompt: "Are we moving plumbing or electrical points?"))
            questions.append(.init(prompt: "What finish level are you targeting (standard, premium, luxury)?"))
        case .landscaping:
            questions.append(.init(prompt: "Do you prefer hardscaping, softscaping, or a mix of both?"))
            questions.append(.init(prompt: "Do we need drainage or irrigation changes?"))
        }

        if context.budgetRange == .under50k {
            questions.append(.init(prompt: "What are your top two must-have outcomes within the current budget?"))
        } else {
            questions.append(.init(prompt: "Which upgrades are non-negotiable for this budget range?"))
        }

        return Array(questions.prefix(3))
    }

    public func summarize(answers: [ScopeAnswer], context: LeadContext) async -> String {
        let highlights = answers
            .map { "\($0.question): \($0.answer)" }
            .joined(separator: " ")

        let categoryPrefix: String
        switch context.category {
        case .commercial:
            categoryPrefix = "Commercial scope"
        case .residential:
            categoryPrefix = "Residential scope"
        case .landscaping:
            categoryPrefix = "Landscaping scope"
        }

        return "\(categoryPrefix) with budget \(context.budgetRange.rawValue) and timeline \(context.timeline.rawValue). \(highlights)"
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
