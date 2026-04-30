import AppCore
import SwiftUI
import UniformTypeIdentifiers

public struct LandingView: View {
    @ObservedObject private var viewModel: LeadFlowViewModel
    @State private var isPresentingBackupImporter = false

    public init(viewModel: LeadFlowViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                heroSection
                categoryCards
                quickSettings
                migrationTools
                archiveEntry
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 20)
        }
        .background(PrototypeDesignSystem.bg.ignoresSafeArea())
        .navigationTitle("Reno-Scanner Pro")
        .onAppear {
            viewModel.refreshAIModelAvailability()
            Task {
                await viewModel.refreshCRMLeads()
            }
        }
        .fileImporter(
            isPresented: $isPresentingBackupImporter,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { result in
            guard case let .success(urls) = result, let url = urls.first else { return }
            Task {
                await viewModel.importDataBackup(from: url)
            }
        }
    }

    private var heroSection: some View {
        VStack(spacing: 8) {
            Text("🏗️")
                .font(.system(size: 64))
            Text("Reno-Scanner Pro")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(.white)
            Text("Select your project type to begin")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.75))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .background(PrototypeDesignSystem.brand)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var categoryCards: some View {
        VStack(spacing: 10) {
            categoryCard(
                title: "Commercial",
                subtitle: "Office, retail, restaurant",
                icon: "🏢",
                category: .commercial
            )
            categoryCard(
                title: "Residential",
                subtitle: "Homes, condos, apartments",
                icon: "🏠",
                category: .residential
            )
            categoryCard(
                title: "Landscaping",
                subtitle: "Outdoor, gardens, hardscaping",
                icon: "🌿",
                category: .landscaping
            )
        }
    }

    private func categoryCard(title: String, subtitle: String, icon: String, category: ProjectCategory) -> some View {
        NavigationLink {
            IntakeFormView(viewModel: viewModel)
                .onAppear {
                    viewModel.beginNewProject(category: category)
                }
        } label: {
            HStack(spacing: 12) {
                Text(icon)
                    .font(.title3)
                    .frame(width: 42, height: 42)
                    .background(PrototypeDesignSystem.brandLight)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(PrototypeDesignSystem.textSecondary)
                }

                Spacer()
                Text("›")
                    .font(.headline)
                    .foregroundStyle(.secondary)
            }
            .prototypeCard()
        }
        .buttonStyle(.plain)
    }

    private var quickSettings: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Quick Settings")
                .font(.caption)
                .foregroundStyle(PrototypeDesignSystem.textSecondary)
                .textCase(.uppercase)

            VStack(spacing: 12) {
                TextField("Your Email (CC)", text: $viewModel.senderEmail)
                    .textFieldStyle(.plain)
                    .padding(14)
                    .background(PrototypeDesignSystem.field)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                NavigationLink {
                    AISettingsView(viewModel: viewModel)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("AI Engine")
                                .font(.subheadline.weight(.semibold))
                            Text(viewModel.selectedAIProvider.title)
                                .font(.caption)
                                .foregroundStyle(PrototypeDesignSystem.textSecondary)
                        }
                        Spacer()
                        Text("›")
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
            }
            .prototypeCard()
        }
    }

    private var migrationTools: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Data Migration")
                .font(.caption)
                .foregroundStyle(PrototypeDesignSystem.textSecondary)
                .textCase(.uppercase)

            VStack(spacing: 10) {
                Button("Prepare Export Backup") {
                    Task {
                        await viewModel.prepareDataBackup()
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(PrototypeDesignSystem.brand)

                if let backupURL = viewModel.preparedBackupURL {
                    ShareLink(item: backupURL) {
                        Text("Share Backup File")
                            .frame(maxWidth: .infinity)
                    }
                    .padding(.vertical, 12)
                    .background(PrototypeDesignSystem.brandLight)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                Button("Import Backup") {
                    isPresentingBackupImporter = true
                }
                .buttonStyle(.bordered)

                Text("Local data folder: \(viewModel.localDataDirectoryPath)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                if let message = viewModel.backupStatusMessage {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .prototypeCard()
        }
    }

    private var archiveEntry: some View {
        NavigationLink {
            ScanArchiveDashboardView(viewModel: viewModel)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Scan Archives")
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text("Total Archives: \(viewModel.crmLeads.count)")
                        .font(.caption)
                        .foregroundStyle(PrototypeDesignSystem.textSecondary)
                }
                Spacer()
                Text("›")
                    .foregroundStyle(.secondary)
            }
            .prototypeCard()
        }
        .buttonStyle(.plain)
    }
}
