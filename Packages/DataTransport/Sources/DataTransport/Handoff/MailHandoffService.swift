import AppCore
import Foundation

#if canImport(MessageUI) && canImport(UIKit)
import MessageUI
import UIKit

@MainActor
public final class MailHandoffService: NSObject, @unchecked Sendable, HandoffServing {
    private let cleaner: TemporaryFileCleaner
    private var completionByComposerID: [ObjectIdentifier: @Sendable (HandoffResult) -> Void] = [:]
    private var packageByComposerID: [ObjectIdentifier: LeadPackage] = [:]

    public init(cleaner: TemporaryFileCleaner = .init()) {
        self.cleaner = cleaner
    }

    public func presentMailComposer(
        package: LeadPackage,
        recipient: String,
        ccRecipients: [String],
        presenter: HandoffPresenter,
        completion: @escaping @Sendable (HandoffResult) -> Void
    ) {
        guard let presenter = presenter as? UIViewController else {
            completion(.failed("Invalid presenter"))
            return
        }

        guard MFMailComposeViewController.canSendMail() else {
            completion(.failed("Mail services are not available on this device"))
            return
        }

        let composer = MFMailComposeViewController()
        composer.mailComposeDelegate = self
        composer.setToRecipients([recipient])
        if !ccRecipients.isEmpty {
            composer.setCcRecipients(ccRecipients)
        }
        let hasPhotoPackage = !package.photoAttachmentURLs.isEmpty
        composer.setSubject(hasPhotoPackage ? "Reno-Scanner Pro Photo Package" : "Reno-Scanner Pro Lead Brief")

        if let zipURL = package.compressedArchiveURL,
           let zipData = try? Data(contentsOf: zipURL) {
            composer.addAttachmentData(zipData, mimeType: "application/zip", fileName: zipURL.lastPathComponent)
            let key = ObjectIdentifier(composer)
            completionByComposerID[key] = completion
            packageByComposerID[key] = package
            presenter.present(composer, animated: true)
            return
        }

        if let pdfData = try? Data(contentsOf: package.pdfURL) {
            composer.addAttachmentData(pdfData, mimeType: "application/pdf", fileName: package.pdfURL.lastPathComponent)
        }

        if let dxfURL = package.dxfURL,
           let dxfData = try? Data(contentsOf: dxfURL) {
            composer.addAttachmentData(dxfData, mimeType: "application/dxf", fileName: dxfURL.lastPathComponent)
        }

        if let objURL = package.objURL,
           let objData = try? Data(contentsOf: objURL) {
            composer.addAttachmentData(objData, mimeType: "text/plain", fileName: objURL.lastPathComponent)
        }

        if let ifcURL = package.ifcURL,
           let ifcData = try? Data(contentsOf: ifcURL) {
            composer.addAttachmentData(ifcData, mimeType: "application/octet-stream", fileName: ifcURL.lastPathComponent)
        }

        if let sourceModelURL = package.sourceModelURL,
           let sourceModelData = try? Data(contentsOf: sourceModelURL) {
            composer.addAttachmentData(
                sourceModelData,
                mimeType: mimeType(for: sourceModelURL),
                fileName: sourceModelURL.lastPathComponent
            )
        }

        if let e57URL = package.e57URL,
           let e57Data = try? Data(contentsOf: e57URL) {
            composer.addAttachmentData(e57Data, mimeType: "application/octet-stream", fileName: e57URL.lastPathComponent)
        }

        if let floorPlanURL = package.floorPlanImageURL,
           let floorPlanData = try? Data(contentsOf: floorPlanURL) {
            composer.addAttachmentData(floorPlanData, mimeType: mimeType(for: floorPlanURL), fileName: floorPlanURL.lastPathComponent)
        }
        if let roomTypePlanURL = package.roomTypePlanImageURL,
           let roomTypePlanData = try? Data(contentsOf: roomTypePlanURL) {
            composer.addAttachmentData(roomTypePlanData, mimeType: mimeType(for: roomTypePlanURL), fileName: roomTypePlanURL.lastPathComponent)
        }
        if let floorPlanSummaryURL = package.floorPlanSummaryURL,
           let floorPlanSummaryData = try? Data(contentsOf: floorPlanSummaryURL) {
            composer.addAttachmentData(
                floorPlanSummaryData,
                mimeType: "application/json",
                fileName: floorPlanSummaryURL.lastPathComponent
            )
        }

        if let videoURL = package.videoAttachmentURL,
           let videoData = try? Data(contentsOf: videoURL) {
            composer.addAttachmentData(videoData, mimeType: "video/mp4", fileName: videoURL.lastPathComponent)
        }

        for photoURL in package.photoAttachmentURLs {
            guard let photoData = try? Data(contentsOf: photoURL) else { continue }
            composer.addAttachmentData(
                photoData,
                mimeType: mimeType(for: photoURL),
                fileName: photoURL.lastPathComponent
            )
        }

        let key = ObjectIdentifier(composer)
        completionByComposerID[key] = completion
        packageByComposerID[key] = package

        presenter.present(composer, animated: true)
    }

    private func mimeType(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "usdz":
            return "model/vnd.usdz+zip"
        case "obj":
            return "text/plain"
        case "e57":
            return "application/octet-stream"
        case "ply":
            return "application/octet-stream"
        case "jpg", "jpeg":
            return "image/jpeg"
        case "png":
            return "image/png"
        case "svg":
            return "image/svg+xml"
        case "json":
            return "application/json"
        default:
            return "application/octet-stream"
        }
    }
}

extension MailHandoffService: MFMailComposeViewControllerDelegate {
    public func mailComposeController(
        _ controller: MFMailComposeViewController,
        didFinishWith result: MFMailComposeResult,
        error: Error?
    ) {
        let key = ObjectIdentifier(controller)
        let completion = completionByComposerID.removeValue(forKey: key)
        let package = packageByComposerID.removeValue(forKey: key)

        defer {
            controller.dismiss(animated: true)
        }

        if let error {
            completion?(.failed(error.localizedDescription))
            return
        }

        switch result {
        case .sent:
            if let package {
                cleaner.cleanTemporaryAssets(of: package)
            }
            completion?(.sent)
        case .saved, .cancelled:
            completion?(.cancelled)
        case .failed:
            completion?(.failed("Mail composer failed"))
        @unknown default:
            completion?(.failed("Unknown mail result"))
        }
    }
}
#else
public struct MailHandoffService: HandoffServing {
    public init(cleaner: TemporaryFileCleaner = .init()) {}

    public func presentMailComposer(
        package: LeadPackage,
        recipient: String,
        ccRecipients: [String],
        presenter: HandoffPresenter,
        completion: @escaping @Sendable (HandoffResult) -> Void
    ) {
        completion(.failed("MFMailComposeViewController is unavailable on this platform"))
    }
}
#endif
