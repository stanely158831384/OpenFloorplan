import XCTest
@testable import AppCore
@testable import DataTransport

private struct StubPDFCompiler: PDFCompiling {
    func compile(
        draft: LeadDraft,
        schema: UnifiedLeadSchema,
        floorPlanImageURL: URL?,
        roomTypePlanImageURL: URL?,
        destination: URL?
    ) throws -> URL {
        let url = destination ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("stub-\(schema.projectID).pdf")
        try "pdf".data(using: .utf8)?.write(to: url)
        return url
    }
}

final class LeadPackageBuilderTests: XCTestCase {
    func testBuilderCreatesSchemaAndPDFLink() throws {
        let draft = LeadDraft(
            id: UUID(),
            client: .init(name: "Jane", phone: "123", address: "Street"),
            context: .init(category: .residential, budgetRange: .under50k, timeline: .flexible),
            scanResult: .init(source: .videoCapture, squareFeet: 450, hasVideoAttachment: true)
        )

        let sut = LeadPackageBuilder(compiler: StubPDFCompiler())
        let package = try sut.buildPackage(from: draft)

        XCTAssertEqual(package.schema.projectID, draft.id.uuidString)
        XCTAssertEqual(package.schema.geometry.squareFeet, 450)
        XCTAssertEqual(package.schema.schemaVersion, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: package.pdfURL.path))
        XCTAssertNotNil(package.objURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: package.objURL?.path ?? ""))
        XCTAssertNotNil(package.ifcURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: package.ifcURL?.path ?? ""))
    }
}
