import SwiftUI

#if canImport(UIKit)
import UIKit
#endif
#if canImport(PDFKit)
import PDFKit
#endif

public struct ReviewAndSendView: View {
    @ObservedObject private var viewModel: LeadFlowViewModel
    @State private var previewPDFURL: URL?
    #if canImport(UIKit)
    @State private var handoffPresenter: UIViewController?
    #endif

    private static let eventTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.timeStyle = .medium
        formatter.dateStyle = .none
        return formatter
    }()

    public init(viewModel: LeadFlowViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                cameraQualityWarningCard
                summaryCard
                packageActionsCard
                emailCard
                readinessCard
                generatedFileCard
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 20)
        }
        .background(PrototypeDesignSystem.bg.ignoresSafeArea())
        .navigationTitle("Review & Send")
        .inlineNavigationBarTitleDisplayModeIfSupported()
        .onAppear {
            triggerAutoGenerationIfNeeded()
        }
        .sheet(item: $previewPDFURL) { url in
            PDFPreviewSheet(url: url)
        }
        #if canImport(UIKit)
        .background(HandoffPresenterResolver { handoffPresenter = $0 })
        #endif
    }

    private func triggerAutoGenerationIfNeeded() {
        Task {
            await viewModel.generatePDFPackage()
        }
    }

    private var scanMetadata: [String: String] {
        viewModel.draft?.scanResult?.metadata ?? [:]
    }

    private var cameraQualityWarningText: String? {
        guard scanMetadata["camera_floorplan_workflow"] == "photo_360_capture" else { return nil }
        if scanMetadata["camera_floorplan_downgraded"] == "true" {
            return "Current scan is single-photo draft mode. For customer delivery, recapture a second 360 photo from the opposite side."
        }
        let confidence = scanMetadata["camera_floorplan_confidence"]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        if confidence == "low" {
            return "Current scan confidence is LOW. Recommended: retake the two 360 photos before sending to customer."
        }
        return nil
    }

    @ViewBuilder
    private var cameraQualityWarningCard: some View {
        if let warning = cameraQualityWarningText {
            VStack(alignment: .leading, spacing: 8) {
                Text("Scan Quality Notice")
                    .font(.caption.weight(.semibold))
                    .textCase(.uppercase)
                    .foregroundStyle(Color.orange)
                Text(warning)
                    .font(.footnote)
                    .foregroundStyle(.primary)
            }
            .padding(12)
            .background(Color.orange.opacity(0.14))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.orange.opacity(0.5), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Scope Summary")
                .font(.caption)
                .foregroundStyle(PrototypeDesignSystem.textSecondary)
                .textCase(.uppercase)

            Text(viewModel.draft?.scopeSummary ?? "No summary yet")
                .font(.body)
                .foregroundStyle(.primary)
        }
        .prototypeCard()
    }

    private var packageActionsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button("Generate PDF Package") {
                Task {
                    await viewModel.generatePDFPackage()
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(PrototypeDesignSystem.brand)

            Button("Save Archive") {
                Task {
                    await viewModel.saveDraftManually()
                }
            }
            .buttonStyle(.bordered)

            if let package = viewModel.lastGeneratedPackage {
                Button("Preview PDF") {
                    previewPDFURL = package.pdfURL
                }
                .buttonStyle(.bordered)
                .disabled(viewModel.isGeneratingPDFPackage)
            }

            if viewModel.isGeneratingPDFPackage || viewModel.pdfGenerationProgress > 0 {
                VStack(alignment: .leading, spacing: 8) {
                    ProgressView(value: viewModel.pdfGenerationProgress)
                    Text(viewModel.pdfGenerationStatusText ?? "Working...")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            if let message = viewModel.handoffStatusMessage {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if let message = viewModel.manualSaveStatusMessage {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if let eventAt = viewModel.lastPDFGenerationEventAt {
                Text("Last event: \(Self.eventTimeFormatter.string(from: eventAt))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .prototypeCard()
    }

    private var emailCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Email Delivery")
                .font(.caption)
                .foregroundStyle(PrototypeDesignSystem.textSecondary)
                .textCase(.uppercase)

            TextField("Customer Email", text: $viewModel.customerEmail)
                .textFieldStyle(.plain)
                .padding(12)
                .background(PrototypeDesignSystem.field)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            if let warning = cameraQualityWarningText {
                Text(warning)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange)
            }

            #if canImport(UIKit)
            Button("Send PDF To Customer") {
                guard let handoffPresenter else { return }
                Task {
                    await viewModel.sendLastGeneratedPackage(presenter: handoffPresenter)
                }
            }
            .buttonStyle(.bordered)
            .disabled(handoffPresenter == nil || viewModel.isGeneratingPDFPackage)

            Button("AirDrop Compressed Package") {
                guard let handoffPresenter else { return }
                Task {
                    await viewModel.shareLastGeneratedPackageViaAirDrop(presenter: handoffPresenter)
                }
            }
            .buttonStyle(.bordered)
            .disabled(handoffPresenter == nil || viewModel.isGeneratingPDFPackage)
            #else
            Text("Email handoff is unavailable on this platform.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            #endif
        }
        .prototypeCard()
    }

    private var readinessCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Readiness")
                .font(.caption)
                .foregroundStyle(PrototypeDesignSystem.textSecondary)
                .textCase(.uppercase)
            readinessRow(label: "Draft", value: viewModel.draft == nil ? "Missing" : "Ready")
            readinessRow(label: "Scan Result", value: viewModel.draft?.scanResult == nil ? "Optional / Missing" : "Captured")
            readinessRow(label: "Scope Summary", value: (viewModel.draft?.scopeSummary?.isEmpty == false) ? "Ready" : "Optional / Pending")
        }
        .prototypeCard()
    }

    @ViewBuilder
    private var generatedFileCard: some View {
        if let package = viewModel.lastGeneratedPackage {
            let metadata = viewModel.draft?.scanResult?.metadata ?? [:]
            VStack(alignment: .leading, spacing: 8) {
                Text("Generated Package")
                    .font(.caption)
                    .foregroundStyle(PrototypeDesignSystem.textSecondary)
                    .textCase(.uppercase)

                generatedFileRow(label: "PDF", url: package.pdfURL)
                generatedFileRow(label: "ZIP", url: package.compressedArchiveURL)
                generatedFileRow(label: "Floor Plan", url: package.floorPlanImageURL)
                generatedFileRow(label: "Room Type Plan", url: package.roomTypePlanImageURL)
                generatedFileRow(label: "FloorPlan Summary", url: package.floorPlanSummaryURL)
                generatedFileRow(label: "DXF", url: package.dxfURL)
                generatedFileRow(label: "OBJ", url: package.objURL)
                generatedFileRow(label: "IFC", url: package.ifcURL)
                generatedFileRow(label: "E57", url: package.e57URL)
                generatedFileRow(label: "Source Model", url: package.sourceModelURL)

                if !package.photoAttachmentURLs.isEmpty {
                    Text("Photo Attachments: \(package.photoAttachmentURLs.count)")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                if let workflow = metadata["camera_floorplan_workflow"], !workflow.isEmpty {
                    Text("Camera Workflow: \(workflow)")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                if let quality = metadata["camera_floorplan_quality"], !quality.isEmpty {
                    Text("Camera Quality: \(quality)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if let confidence = metadata["camera_floorplan_confidence"], !confidence.isEmpty {
                    Text("Camera Confidence: \(confidence)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if metadata["camera_floorplan_downgraded"] == "true" {
                    Text("Camera Mode: auto-downgraded single-photo draft")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .prototypeCard()
        }
    }

    @ViewBuilder
    private func generatedFileRow(label: String, url: URL?) -> some View {
        if let url {
            Text("\(label): \(url.lastPathComponent)")
                .font(.subheadline.weight(.semibold))
            Text(url.path)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private func readinessRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.footnote.weight(.semibold))
        }
    }
}

extension URL: @retroactive Identifiable {
    public var id: String { absoluteString }
}

#if canImport(UIKit)
private struct HandoffPresenterResolver: UIViewControllerRepresentable {
    let onResolve: (UIViewController) -> Void

    func makeUIViewController(context: Context) -> ResolverController {
        ResolverController(onResolve: onResolve)
    }

    func updateUIViewController(_ uiViewController: ResolverController, context: Context) {}

    final class ResolverController: UIViewController {
        private let onResolve: (UIViewController) -> Void

        init(onResolve: @escaping (UIViewController) -> Void) {
            self.onResolve = onResolve
            super.init(nibName: nil, bundle: nil)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            onResolve(self)
        }
    }
}
#endif

#if canImport(PDFKit) && canImport(UIKit)
private struct PDFPreviewSheet: View {
    let url: URL

    var body: some View {
        NavigationStack {
            PDFKitView(url: url)
                .navigationTitle("PDF Preview")
                .navigationBarTitleDisplayMode(.inline)
        }
    }
}

private struct PDFKitView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.backgroundColor = .secondarySystemBackground
        return view
    }

    func updateUIView(_ uiView: PDFView, context: Context) {
        if uiView.document?.documentURL != url {
            uiView.document = PDFDocument(url: url)
        }
    }
}
#else
private struct PDFPreviewSheet: View {
    let url: URL

    var body: some View {
        VStack(spacing: 12) {
            Text("PDF preview is unavailable on this platform.")
                .font(.headline)
            Text(url.path)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
    }
}
#endif
