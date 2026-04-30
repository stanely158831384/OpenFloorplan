import XCTest
@testable import AppCore
@testable import DomainServices

final class OnDeviceScopeServiceV1Tests: XCTestCase {
    private let sut = OnDeviceScopeServiceV1()

    func testGenerateQuestionsReturnsThreeQuestionsDeterministically() async {
        let context = LeadContext(
            category: .residential,
            budgetRange: .from50kTo100k,
            timeline: .asap
        )

        let first = await sut.generateQuestions(context: context)
        let second = await sut.generateQuestions(context: context)

        XCTAssertEqual(first.count, 3)
        XCTAssertEqual(first.map(\.prompt), second.map(\.prompt))
    }

    func testSummarizeContainsCategoryBudgetAndAnswerContent() async {
        let context = LeadContext(
            category: .commercial,
            budgetRange: .above250k,
            timeline: .oneToThreeMonths
        )

        let summary = await sut.summarize(
            answers: [.init(question: "Q", answer: "A")],
            context: context
        )

        XCTAssertTrue(summary.contains("Commercial scope"))
        XCTAssertTrue(summary.contains("above_250k"))
        XCTAssertTrue(summary.contains("Q: A"))
    }
}
