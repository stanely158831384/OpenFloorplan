import AppCore
import Foundation

public struct TemporaryFileCleaner: Sendable {
    public init() {}

    public func cleanTemporaryAssets(of package: LeadPackage) {
        removeIfExists(package.pdfURL)
        if let dxf = package.dxfURL {
            removeIfExists(dxf)
        }
        if let obj = package.objURL {
            removeIfExists(obj)
        }
        if let ifc = package.ifcURL {
            removeIfExists(ifc)
        }
        if let e57 = package.e57URL {
            removeIfExists(e57)
        }
        if let sourceModel = package.sourceModelURL {
            removeIfExists(sourceModel)
        }
        if let video = package.videoAttachmentURL {
            removeIfExists(video)
        }
        for photoURL in package.photoAttachmentURLs {
            removeIfExists(photoURL)
        }
        if let compressedArchiveURL = package.compressedArchiveURL {
            removeIfExists(compressedArchiveURL)
        }
        if let floorPlanImageURL = package.floorPlanImageURL {
            removeIfExists(floorPlanImageURL)
        }
        if let roomTypePlanImageURL = package.roomTypePlanImageURL {
            removeIfExists(roomTypePlanImageURL)
        }
        if let floorPlanSummaryURL = package.floorPlanSummaryURL {
            removeIfExists(floorPlanSummaryURL)
        }
    }

    private func removeIfExists(_ url: URL) {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try? FileManager.default.removeItem(at: url)
    }
}
