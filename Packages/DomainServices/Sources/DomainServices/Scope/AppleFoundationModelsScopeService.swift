import AppCore
import Foundation

#if canImport(FoundationModels)
import FoundationModels
#endif

/// Uses Apple's on-device Foundation Models when available.
/// Falls back to deterministic rule-based generation on unsupported devices.
public struct AppleFoundationModelsScopeService: ScopeIntelligenceService {
    private let fallback: OnDeviceScopeServiceV1
    private let localeIdentifier: String

    public init(
        fallback: OnDeviceScopeServiceV1 = .init(),
        locale: Locale = .current
    ) {
        self.fallback = fallback
        self.localeIdentifier = locale.identifier
    }

    public func generateQuestions(context: LeadContext) async -> [ScopeQuestion] {
        let fallbackQuestions = await fallback.generateQuestions(context: context)
        guard let prompts = await generateQuestionPrompts(context: context), prompts.count >= 3 else {
            return fallbackQuestions
        }

        return Array(prompts.prefix(3)).map { ScopeQuestion(prompt: $0) }
    }

    public func summarize(answers: [ScopeAnswer], context: LeadContext) async -> String {
        let fallbackSummary = await fallback.summarize(answers: answers, context: context)
        guard !answers.isEmpty else { return fallbackSummary }
        guard let summary = await generateSummary(answers: answers, context: context), !summary.isEmpty else {
            return fallbackSummary
        }
        return summary
    }
}

private extension AppleFoundationModelsScopeService {
    func generateQuestionPrompts(context: LeadContext) async -> [String]? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, visionOS 26.0, *) {
            let model = SystemLanguageModel.default
            guard model.isAvailable else { return nil }

            let session = LanguageModelSession(model: model) {
                """
                You are an on-device scope assistant for renovation estimates.
                Generate concise, concrete, contractor-friendly output.
                """
            }

            let prompt = """
            You are preparing a renovation discovery interview.
            Project category: \(context.category.rawValue).
            Budget range: \(context.budgetRange.rawValue).
            Timeline: \(context.timeline.rawValue).
            Preferred locale: \(localeIdentifier).

            Return exactly 3 concise, practical questions as a JSON array of strings.
            Keep each question under 20 words. No markdown. No extra keys.
            """

            do {
                let response = try await session.respond(to: prompt, generating: [String].self)
                let cleaned = sanitizeQuestions(response.content)
                return cleaned.count >= 3 ? cleaned : nil
            } catch {
                return nil
            }
        }
        #endif

        return nil
    }

    func generateSummary(answers: [ScopeAnswer], context: LeadContext) async -> String? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, visionOS 26.0, *) {
            let model = SystemLanguageModel.default
            guard model.isAvailable else { return nil }

            let session = LanguageModelSession(model: model) {
                """
                You are an on-device scope assistant for renovation estimates.
                Generate concise, concrete, contractor-friendly output.
                """
            }

            let answerBlock = answers
                .map { "\($0.question): \($0.answer)" }
                .joined(separator: "\n")

            let prompt = """
            Create one concise scope summary paragraph.
            Category: \(context.category.rawValue)
            Budget: \(context.budgetRange.rawValue)
            Timeline: \(context.timeline.rawValue)
            Preferred locale: \(localeIdentifier)

            Interview answers:
            \(answerBlock)

            Requirements:
            - 70 to 120 words
            - Include deliverables, major constraints, and one recommended next step
            - Plain text only
            """

            do {
                let response = try await session.respond(to: prompt)
                let summary = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
                return summary.isEmpty ? nil : summary
            } catch {
                return nil
            }
        }
        #endif

        return nil
    }

    func sanitizeQuestions(_ prompts: [String]) -> [String] {
        var seen = Set<String>()
        var output: [String] = []

        for prompt in prompts {
            let trimmed = prompt
                .replacingOccurrences(of: #"^\s*[\-\*\d\.\)]\s*"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)

            guard !trimmed.isEmpty else { continue }
            let dedupeKey = trimmed.lowercased()
            guard !seen.contains(dedupeKey) else { continue }
            seen.insert(dedupeKey)
            output.append(trimmed)
        }

        return output
    }
}
