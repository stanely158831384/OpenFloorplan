import XCTest
@testable import AppCore
@testable import DataTransport

final class TemporaryFileCleanerTests: XCTestCase {
    func testCleanerRemovesPDFAndVideoArtifacts() throws {
        let temp = FileManager.default.temporaryDirectory
        let pdfURL = temp.appendingPathComponent("cleaner-test.pdf")
        let objURL = temp.appendingPathComponent("cleaner-test.obj")
        let ifcURL = temp.appendingPathComponent("cleaner-test.ifc")
        let e57URL = temp.appendingPathComponent("cleaner-test.e57")
        let videoURL = temp.appendingPathComponent("cleaner-test.mov")

        try Data("pdf".utf8).write(to: pdfURL)
        try Data("obj".utf8).write(to: objURL)
        try Data("ifc".utf8).write(to: ifcURL)
        try Data("e57".utf8).write(to: e57URL)
        try Data("video".utf8).write(to: videoURL)

        let package = LeadPackage(
            schema: UnifiedLeadSchema(
                projectID: UUID().uuidString,
                client: .init(name: "A", phone: "B", address: "C"),
                context: .init(category: .commercial, budgetRange: .under50k, timeline: .asap),
                geometry: .init(source: .videoCapture, squareFeet: 12, hasVideoAttachment: true),
                scopeSummary: "summary",
                scopeAnswers: []
            ),
            pdfURL: pdfURL,
            objURL: objURL,
            ifcURL: ifcURL,
            e57URL: e57URL,
            videoAttachmentURL: videoURL
        )

        TemporaryFileCleaner().cleanTemporaryAssets(of: package)

        XCTAssertFalse(FileManager.default.fileExists(atPath: pdfURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: objURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: ifcURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: e57URL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: videoURL.path))
    }
}
