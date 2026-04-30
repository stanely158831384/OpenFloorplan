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
            let isPhotoMode = viewModel.draft?.scanResult?.source == .photoCapture
            VStack(alignment: .leading, spacing: 8) {
                Text("Generated Package")
                    .font(.caption)
                    .foregroundStyle(PrototypeDesignSystem.textSecondary)
                    .textCase(.uppercase)
                Text("PDF: \(package.pdfURL.lastPathComponent)")
                    .font(.subheadline.weight(.semibold))
                Text(package.pdfURL.path)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if let zipURL = package.compressedArchiveURL {
                    Text("ZIP: \(zipURL.lastPathComponent)")
                        .font(.subheadline.weight(.semibold))
                    Text(zipURL.path)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if isPhotoMode {
                    Text("Mode: Camera photo package")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text("Photo Attachments: \(package.photoAttachmentURLs.count)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    if let dxfURL = package.dxfURL {
                        Text("DXF: \(dxfURL.lastPathComponent)")
                            .font(.subheadline.weight(.semibold))
                        Text(dxfURL.path)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if let objURL = package.objURL {
                        Text("OBJ: \(objURL.lastPathComponent)")
                            .font(.subheadline.weight(.semibold))
                        Text(objURL.path)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if let ifcURL = package.ifcURL {
                        Text("IFC: \(ifcURL.lastPathComponent)")
                            .font(.subheadline.weight(.semibold))
                        Text(ifcURL.path)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if let e57URL = package.e57URL {
                        Text("E57: \(e57URL.lastPathComponent)")
                            .font(.subheadline.weight(.semibold))
                        Text(e57URL.path)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if let floorPlanURL = package.floorPlanImageURL {
                        Text("Floor Plan: \(floorPlanURL.lastPathComponent)")
                            .font(.subheadline.weight(.semibold))
                        Text(floorPlanURL.path)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if let roomTypePlanURL = package.roomTypePlanImageURL {
                        Text("Room Type Plan: \(roomTypePlanURL.lastPathComponent)")
                            .font(.subheadline.weight(.semibold))
                        Text(roomTypePlanURL.path)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if let floorPlanSummaryURL = package.floorPlanSummaryURL {
                        Text("FloorPlan Summary: \(floorPlanSummaryURL.lastPathComponent)")
                            .font(.subheadline.weight(.semibold))
                        Text(floorPlanSummaryURL.path)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if let sourceModelURL = package.sourceModelURL {
                        Text("Source Model: \(sourceModelURL.lastPathComponent)")
                            .font(.subheadline.weight(.semibold))
                        Text(sourceModelURL.path)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .prototypeCard()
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
