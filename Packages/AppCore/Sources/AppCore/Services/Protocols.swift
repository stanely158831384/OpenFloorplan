import Foundation

#if canImport(UIKit)
import UIKit
public typealias ScanHostView = UIView
public typealias HandoffPresenter = UIViewController
#else
public protocol ScanHostView: AnyObject {}
public protocol HandoffPresenter: AnyObject {}
#endif

public struct LeadPackage: Sendable {
    public var schema: UnifiedLeadSchema
    public var pdfURL: URL
    public var dxfURL: URL?
    public var objURL: URL?
    public var ifcURL: URL?
    public var e57URL: URL?
    public var sourceModelURL: URL?
    public var videoAttachmentURL: URL?
    public var photoAttachmentURLs: [URL]
    public var compressedArchiveURL: URL?
    public var floorPlanImageURL: URL?
    public var roomTypePlanImageURL: URL?
    public var floorPlanSummaryURL: URL?

    public init(
        schema: UnifiedLeadSchema,
        pdfURL: URL,
        dxfURL: URL? = nil,
        objURL: URL? = nil,
        ifcURL: URL? = nil,
        e57URL: URL? = nil,
        sourceModelURL: URL? = nil,
        videoAttachmentURL: URL? = nil,
        photoAttachmentURLs: [URL] = [],
        compressedArchiveURL: URL? = nil,
        floorPlanImageURL: URL? = nil,
        roomTypePlanImageURL: URL? = nil,
        floorPlanSummaryURL: URL? = nil
    ) {
        self.schema = schema
        self.pdfURL = pdfURL
        self.dxfURL = dxfURL
        self.objURL = objURL
        self.ifcURL = ifcURL
        self.e57URL = e57URL
        self.sourceModelURL = sourceModelURL
        self.videoAttachmentURL = videoAttachmentURL
        self.photoAttachmentURLs = photoAttachmentURLs
        self.compressedArchiveURL = compressedArchiveURL
        self.floorPlanImageURL = floorPlanImageURL
        self.roomTypePlanImageURL = roomTypePlanImageURL
        self.floorPlanSummaryURL = floorPlanSummaryURL
    }
}

public enum HandoffResult: Sendable {
    case sent
    case cancelled
    case failed(String)
}

public protocol MeasurementProvider: Sendable {
    var isSupportedByDevice: Bool { get }
    func startScan(in view: ScanHostView)
    func finalizeScan() throws -> ScanResult
}

public protocol ScopeIntelligenceService: Sendable {
    func generateQuestions(context: LeadContext) async -> [ScopeQuestion]
    func summarize(answers: [ScopeAnswer], context: LeadContext) async -> String
}

public protocol FinancialService: Sendable {
    func createDraftInvoice(projectID: String, schema: UnifiedLeadSchema) async throws -> URL?
}

public protocol LocalRepository: Sendable {
    func upsert(_ draft: LeadDraft) async throws
    func fetch(id: UUID) async throws -> LeadDraft?
    func fetchAll() async throws -> [LeadDraft]
    func delete(id: UUID) async throws
}

public protocol PDFCompiling: Sendable {
    func compile(
        draft: LeadDraft,
        schema: UnifiedLeadSchema,
        floorPlanImageURL: URL?,
        roomTypePlanImageURL: URL?,
        destination: URL?
    ) throws -> URL
}

public protocol HandoffServing: Sendable {
    func presentMailComposer(
        package: LeadPackage,
        recipient: String,
        ccRecipients: [String],
        presenter: HandoffPresenter,
        completion: @escaping @Sendable (HandoffResult) -> Void
    )
}
