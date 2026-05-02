import AppCore
import SwiftUI

#if canImport(QuickLook) && canImport(UIKit)
import QuickLook
import UIKit
#endif

public struct ScanArchiveDetailView: View {
    @ObservedObject private var viewModel: LeadFlowViewModel
    private let leadID: UUID

    @State private var isShowingModelPreview = false
    @State private var isNavigatingToWorkflow = false
    @State private var isLoadingWorkflow = false

    public init(viewModel: LeadFlowViewModel, leadID: UUID) {
        self.viewModel = viewModel
        self.leadID = leadID
    }

    public var body: some View {
        Form {
            if let lead = currentLead {
                Section("Client") {
                    Text("Name: \(lead.client.name)")
                    Text("Phone: \(lead.client.phone)")
                    Text("Address: \(lead.client.address)")
                }

                Section("Project") {
                    Text("Category: \(lead.context.category.rawValue.capitalized)")
                    Text("Budget: \(budgetTitle(lead.context.budgetRange))")
                    if let budgetInput = budgetInput(from: lead) {
                        Text("Budget Input: \(budgetInput)")
                    }
                    Text("Timeline: \(lead.context.timeline.rawValue)")
                    Text("Last Updated: \(lead.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                }

                Section("Scan Data") {
                    if let scan = lead.scanResult {
                        let resolvedLidarURL = viewModel.resolveLidarModelURL(for: scan)
                        Text("Source: \(scan.source.rawValue)")
                        Text("Square Feet: \(Int(scan.squareFeet))")
                        Text("Video Attachment: " + (scan.hasVideoAttachment ? "Yes" : "No"))
                        if let lidarURL = resolvedLidarURL {
                            Text("LiDAR Model File: \(lidarURL.lastPathComponent)")
                            #if canImport(QuickLook) && canImport(UIKit)
                            Button("Preview LiDAR Model") {
                                isShowingModelPreview = true
                            }
                            #else
                            Text("Model Path: \(lidarURL.path)")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            #endif
                        } else {
                            Text("LiDAR Model: Not available in this record")
                                .foregroundStyle(.secondary)
                        }
                        if let photos = scan.photoAttachments, !photos.isEmpty {
                            Text("Photo Backup Count: \(photos.count)")
                            ForEach(photos) { photo in
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack {
                                        Text("Photo")
                                        Spacer()
                                        Text(photo.label)
                                            .lineLimit(1)
                                    }
                                    if !photo.description.isEmpty {
                                        Text(photo.description)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                        if let workflow = scan.metadata["camera_floorplan_workflow"], !workflow.isEmpty {
                            Text("Camera Workflow: \(workflow)")
                        }
                        if let quality = scan.metadata["camera_floorplan_quality"], !quality.isEmpty {
                            Text("Camera Quality: \(quality)")
                        }
                        if let confidence = scan.metadata["camera_floorplan_confidence"], !confidence.isEmpty {
                            Text("Camera Confidence: \(confidence)")
                        }
                        if scan.metadata["camera_floorplan_downgraded"] == "true" {
                            Text("Camera Mode: Auto-downgraded single-photo draft")
                                .foregroundStyle(.orange)
                        }
                        if let wallCount = scan.metadata["wall_segment_count"], !wallCount.isEmpty {
                            Text("Wall Segments: \(wallCount)")
                        }
                        if !scan.metadata.isEmpty {
                            ForEach(scan.metadata.keys.sorted(), id: \.self) { key in
                                if let value = scan.metadata[key] {
                                    HStack {
                                        Text(formatLabel(key))
                                        Spacer()
                                        Text(value)
                                            .monospacedDigit()
                                    }
                                }
                            }
                        }
                    } else {
                        Text("No scan captured for this record yet.")
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Scope Summary") {
                    Text(lead.scopeSummary ?? "Scope summary pending")
                }

                Section("Actions") {
                    Button(isLoadingWorkflow ? "Loading..." : "Continue Workflow") {
                        guard !isLoadingWorkflow else { return }
                        isLoadingWorkflow = true
                        Task {
                            let loaded = await viewModel.loadLeadForWorkflow(id: leadID)
                            await MainActor.run {
                                isLoadingWorkflow = false
                                if loaded {
                                    isNavigatingToWorkflow = true
                                }
                            }
                        }
                    }
                    .disabled(isLoadingWorkflow)
                }
            } else {
                Section {
                    Text("Archive record not found.")
                        .foregroundStyle(.secondary)
                    Button("Reload") {
                        Task {
                            await viewModel.refreshCRMLeads()
                        }
                    }
                }
            }
        }
        .navigationTitle("Archive Detail")
        .task {
            await viewModel.refreshCRMLeads()
        }
        .navigationDestination(isPresented: $isNavigatingToWorkflow) {
            IntakeFormView(viewModel: viewModel)
        }
        #if canImport(QuickLook) && canImport(UIKit)
        .sheet(isPresented: $isShowingModelPreview) {
            if let scan = currentLead?.scanResult, let url = viewModel.resolveLidarModelURL(for: scan) {
                QuickLookPreviewSheet(fileURL: url)
            } else {
                VStack(spacing: 12) {
                    Text("LiDAR model file is missing.")
                        .font(.headline)
                    Text("Please run a new LiDAR scan to regenerate the model.")
                        .font(.subheadline)
                        .multilineTextAlignment(.center)
                }
                .padding(24)
            }
        }
        #endif
    }

    private var currentLead: LeadDraft? {
        if let local = viewModel.crmLeads.first(where: { $0.id == leadID }) {
            return local
        }
        if viewModel.draft?.id == leadID {
            return viewModel.draft
        }
        return nil
    }

    private func formatLabel(_ key: String) -> String {
        key.replacingOccurrences(of: "_", with: " ")
            .split(separator: " ")
            .map { $0.capitalized }
            .joined(separator: " ")
    }

    private func budgetInput(from lead: LeadDraft) -> String? {
        let answer = lead.scopeAnswers.last { $0.question.lowercased().contains("budget") }?.answer
        let trimmed = answer?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    private func budgetTitle(_ range: BudgetRange) -> String {
        switch range {
        case .under50k:
            return "Under $50K"
        case .from50kTo100k:
            return "$50K–$100K"
        case .from100kTo250k:
            return "$100K–$250K"
        case .above250k:
            return "Over $250K"
        }
    }
}

#if canImport(QuickLook) && canImport(UIKit)
private struct QuickLookPreviewSheet: UIViewControllerRepresentable {
    let fileURL: URL

    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: QLPreviewController, context: Context) {
        context.coordinator.fileURL = fileURL
        uiViewController.reloadData()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(fileURL: fileURL)
    }

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        var fileURL: URL

        init(fileURL: URL) {
            self.fileURL = fileURL
        }

        func numberOfPreviewItems(in controller: QLPreviewController) -> Int {
            1
        }

        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
            fileURL as NSURL
        }
    }
}
#endif
