import AppCore
import Combine
import DataTransport
import DomainServices
import Foundation
#if canImport(UIKit)
import UIKit
#endif

#if canImport(FoundationModels)
import FoundationModels
#endif

@MainActor
public final class LeadFlowViewModel: ObservableObject {
    public struct ScopeAgentChatMessage: Identifiable, Equatable {
        public let id: UUID
        public let text: String
        public let isUser: Bool
        public let createdAt: Date

        public init(id: UUID = UUID(), text: String, isUser: Bool, createdAt: Date = Date()) {
            self.id = id
            self.text = text
            self.isUser = isUser
            self.createdAt = createdAt
        }
    }

    public enum ScopeAgentConversationStage: String, Equatable, Sendable {
        case collectingScopeList
        case askingFollowUps
        case completed
    }

    public struct ScopeAgentSettings: Codable, Equatable, Sendable {
        public var maxFollowUpQuestions: Int
        public var requireLocation: Bool
        public var requireWorkType: Bool
        public var requireMaterial: Bool
        public var includeOccupationQuestion: Bool
        public var includeBudgetQuestion: Bool
        public var includeDesignerQuestion: Bool

        public init(
            maxFollowUpQuestions: Int,
            requireLocation: Bool,
            requireWorkType: Bool,
            requireMaterial: Bool,
            includeOccupationQuestion: Bool,
            includeBudgetQuestion: Bool,
            includeDesignerQuestion: Bool
        ) {
            self.maxFollowUpQuestions = maxFollowUpQuestions
            self.requireLocation = requireLocation
            self.requireWorkType = requireWorkType
            self.requireMaterial = requireMaterial
            self.includeOccupationQuestion = includeOccupationQuestion
            self.includeBudgetQuestion = includeBudgetQuestion
            self.includeDesignerQuestion = includeDesignerQuestion
        }

        public static let `default` = ScopeAgentSettings(
            maxFollowUpQuestions: 6,
            requireLocation: true,
            requireWorkType: true,
            requireMaterial: true,
            includeOccupationQuestion: true,
            includeBudgetQuestion: true,
            includeDesignerQuestion: true
        )

        private enum CodingKeys: String, CodingKey {
            case maxFollowUpQuestions
            case requireLocation
            case requireWorkType
            case requireMaterial
            case includeOccupationQuestion
            case includeBudgetQuestion
            case includeDesignerQuestion
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            maxFollowUpQuestions = try container.decodeIfPresent(Int.self, forKey: .maxFollowUpQuestions) ?? 6
            requireLocation = try container.decodeIfPresent(Bool.self, forKey: .requireLocation) ?? true
            requireWorkType = try container.decodeIfPresent(Bool.self, forKey: .requireWorkType) ?? true
            requireMaterial = try container.decodeIfPresent(Bool.self, forKey: .requireMaterial) ?? true
            includeOccupationQuestion = try container.decodeIfPresent(Bool.self, forKey: .includeOccupationQuestion) ?? true
            includeBudgetQuestion = try container.decodeIfPresent(Bool.self, forKey: .includeBudgetQuestion) ?? true
            includeDesignerQuestion = try container.decodeIfPresent(Bool.self, forKey: .includeDesignerQuestion) ?? true
        }
    }

    public enum AIScopeProvider: String, CaseIterable, Identifiable {
        case appleOnDevice
        case rulesEngine
        case geminiPlaceholder

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .appleOnDevice:
                return "Apple On-Device Model"
            case .rulesEngine:
                return "Rules Engine"
            case .geminiPlaceholder:
                return "Gemini Adapter (Placeholder)"
            }
        }
    }

    public enum LeadFlowError: LocalizedError {
        case draftUnavailable

        public var errorDescription: String? {
            switch self {
            case .draftUnavailable:
                return "Draft is unavailable. Please verify intake fields and retry."
            }
        }
    }

    public enum CRMStageFilter: String, CaseIterable, Identifiable {
        case all
        case newLead
        case contacted
        case onsiteScheduled
        case proposalSent
        case won
        case lost

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .all:
                return "All"
            case .newLead:
                return "New"
            case .contacted:
                return "Contacted"
            case .onsiteScheduled:
                return "On-site"
            case .proposalSent:
                return "Proposal"
            case .won:
                return "Won"
            case .lost:
                return "Lost"
            }
        }

        public var stage: CRMLeadStage? {
            switch self {
            case .all:
                return nil
            case .newLead:
                return .newLead
            case .contacted:
                return .contacted
            case .onsiteScheduled:
                return .onsiteScheduled
            case .proposalSent:
                return .proposalSent
            case .won:
                return .won
            case .lost:
                return .lost
            }
        }
    }

    fileprivate enum AppleModelStatus {
        case available
        case modelNotReady
        case appleIntelligenceNotEnabled
        case deviceNotEligible
        case unavailable
        case unsupportedOS
    }

    @Published public var selectedCategory: ProjectCategory = .commercial
    @Published public var selectedAIProvider: AIScopeProvider
    @Published public var clientName: String = ""
    @Published public var clientPhone: String = ""
    @Published public var clientAddress: String = ""
    @Published public var senderEmail: String = "" {
        didSet {
            UserDefaults.standard.set(senderEmail, forKey: Self.senderEmailDefaultsKey)
        }
    }
    @Published public var customerEmail: String = ""
    @Published public var budgetRange: BudgetRange = .from50kTo100k
    @Published public var timeline: TimelinePreference = .asap
    @Published public var crmSearchText: String = ""
    @Published public var crmStageFilter: CRMStageFilter = .all
    @Published public var archiveSearchText: String = ""
    @Published public var scopeListInput: String = ""
    @Published public var scopeAgentInputText: String = ""
    @Published public var scopeAgentSettings: ScopeAgentSettings = .default {
        didSet {
            persistScopeAgentSettings()
        }
    }
    @Published public var scanZoneName: String = ""
    @Published public var scanFloorLabel: String = ""
    @Published public var scanAreaNote: String = ""
    @Published public var enableColorReferenceCapture: Bool = false
    @Published public var preferCameraForIndoorCapture: Bool = false

    @Published public private(set) var draft: LeadDraft?
    @Published public private(set) var crmLeads: [LeadDraft] = []
    @Published public private(set) var crmStatusMessage: String?
    @Published public private(set) var questions: [ScopeQuestion] = []
    @Published public private(set) var answers: [ScopeAnswer] = []
    @Published public private(set) var scanRoute: ScanRoute = .videoWalkthrough
    @Published public private(set) var scanStatusMessage: String?
    @Published public private(set) var isGeneratingScope: Bool = false
    @Published public private(set) var aiModelAvailabilityDescription: String = "Unknown"
    @Published public private(set) var shouldRecommendRulesEngine: Bool = false
    @Published public private(set) var aiSettingsStatusMessage: String?
    @Published public private(set) var isInstallingAIModel: Bool = false
    @Published public private(set) var handoffStatusMessage: String?
    @Published public private(set) var manualSaveStatusMessage: String?
    @Published public private(set) var lastGeneratedPackage: LeadPackage? {
        didSet {
            if lastGeneratedPackage == nil {
                lastGeneratedPackageDraftUpdatedAt = nil
            }
        }
    }
    @Published public private(set) var isGeneratingPDFPackage: Bool = false
    @Published public private(set) var pdfGenerationProgress: Double = 0
    @Published public private(set) var pdfGenerationStatusText: String?
    @Published public private(set) var lastPDFGenerationEventAt: Date?
    @Published public private(set) var preparedBackupURL: URL?
    @Published public private(set) var backupStatusMessage: String?
    @Published public private(set) var normalizedScopeItems: [String] = []
    @Published public private(set) var isCleaningScopeList: Bool = false
    @Published public private(set) var scopeParseDebugRawInput: String = ""
    @Published public private(set) var scopeParseDebugSource: String = "-"
    @Published public private(set) var scopeParseDebugItems: [String] = []
    @Published public private(set) var scopeAgentChatMessages: [ScopeAgentChatMessage] = []
    @Published public private(set) var scopeAgentStage: ScopeAgentConversationStage = .collectingScopeList
    @Published public private(set) var scopeAgentWaitingHint: String?

    private var environment: AppEnvironment
    private let hardwareGuard: HardwareGuard
    private let capabilities: DeviceCapabilities
    private var lastGeneratedPackageDraftUpdatedAt: Date?
    private var currentFollowUpQuestionIndex: Int = 0
    private var scopeAgentWaitingTask: Task<Void, Never>?
    private let simpleInterviewQuestions: [String] = [
        "Where will this work be done? (room/area)",
        "What materials or finishes do you prefer?",
        "What is your job or occupation? (You can write \"Confidential\")",
        "What is your budget range?",
        "Do you need a designer? (yes/no)"
    ]
    private static let senderEmailDefaultsKey = "reno_scanner.sender_email"
    private static let scopeAgentSettingsDefaultsKey = "reno_scanner.scope_agent_settings"

    public init(
        environment: AppEnvironment,
        hardwareGuard: HardwareGuard = .init(),
        capabilities: DeviceCapabilities
    ) {
        self.environment = environment
        self.hardwareGuard = hardwareGuard
        self.capabilities = capabilities
        self.preferCameraForIndoorCapture = !(capabilities.hasLiDAR && capabilities.supportsRoomPlan)
        if environment.featureFlags.onDeviceLLMEnabled {
            self.selectedAIProvider = .appleOnDevice
        } else if environment.featureFlags.geminiNanoAdapterEnabled {
            self.selectedAIProvider = .geminiPlaceholder
        } else {
            self.selectedAIProvider = .rulesEngine
        }
        self.environment.scopeService = makeScopeService(for: selectedAIProvider)
        self.senderEmail = UserDefaults.standard.string(forKey: Self.senderEmailDefaultsKey) ?? ""
        if let stored = Self.readScopeAgentSettingsFromDefaults() {
            self.scopeAgentSettings = stored
        } else {
            self.scopeAgentSettings = .default
        }
        refreshAIModelAvailability()
        Task { [weak self] in
            await self?.refreshCRMLeads()
        }
    }

    public func cleanScopeWorkListWithAgent(inputOverride: String? = nil) async {
        let rawInput = (inputOverride ?? scopeListInput).trimmingCharacters(in: .whitespacesAndNewlines)
        scopeParseDebugRawInput = rawInput
        guard !rawInput.isEmpty else {
            normalizedScopeItems = []
            scopeListInput = ""
            syncScopeItemsIntoDraft([])
            scopeParseDebugSource = "empty"
            scopeParseDebugItems = []
            return
        }

        isCleaningScopeList = true
        defer { isCleaningScopeList = false }

        if let aiItems = await parseScopeListWithAI(rawInput), !aiItems.isEmpty {
            let normalizedAIItems = normalizeScopeItems(aiItems, originalInput: rawInput)
            if !normalizedAIItems.isEmpty {
                scopeParseDebugSource = "ai+normalize"
                scopeParseDebugItems = normalizedAIItems
                applyNormalizedScopeItems(normalizedAIItems)
                return
            }
        }

        let fallbackItems = parseScopeListWithRules(rawInput)
        if !fallbackItems.isEmpty {
            scopeParseDebugSource = "fallback_rules"
            scopeParseDebugItems = fallbackItems
            applyNormalizedScopeItems(fallbackItems)
            return
        }

        let sentenceItems = parseScopeListFromSentenceHeuristics(rawInput)
        scopeParseDebugSource = sentenceItems.isEmpty ? "empty" : "fallback_sentence"
        scopeParseDebugItems = sentenceItems
        applyNormalizedScopeItems(sentenceItems)
    }

    public func resetScopeAgentConversation() {
        clearScopeAgentWaitingHint()
        scopeAgentChatMessages = []
        scopeAgentInputText = ""
        scopeListInput = ""
        normalizedScopeItems = []
        questions = []
        answers = []
        currentFollowUpQuestionIndex = 0
        scopeAgentStage = .collectingScopeList
        appendAgentChatMessage("Before we continue, please provide your scope of work list.")
    }

    public func startScopeAgentConversationIfNeeded() {
        guard scopeAgentChatMessages.isEmpty else { return }
        appendAgentChatMessage("Before we continue, please provide your scope of work list.")
    }

    public func submitScopeAgentInput() async {
        let text = scopeAgentInputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        scopeAgentInputText = ""
        appendUserChatMessage(text)
        startScopeAgentWaitingHintCountdown()
        defer { clearScopeAgentWaitingHint() }

        if text.lowercased() == "restart" {
            resetScopeAgentConversation()
            return
        }

        switch scopeAgentStage {
        case .collectingScopeList:
            let workItems = parseScopeListWithRules(text)
            if workItems.isEmpty {
                normalizedScopeItems = [text]
                scopeListInput = text
            } else {
                applyNormalizedScopeItems(workItems)
            }
            syncScopeItemsIntoDraft(normalizedScopeItems)

            questions = simpleInterviewQuestions.map { ScopeQuestion(prompt: $0) }
            answers = questions.map { ScopeAnswer(question: $0.prompt, answer: "") }

            currentFollowUpQuestionIndex = 0
            scopeAgentStage = .askingFollowUps
            appendAgentChatMessage("Got it. I just need a few required details.")
            appendAgentChatMessage(answers[currentFollowUpQuestionIndex].question)

        case .askingFollowUps:
            guard currentFollowUpQuestionIndex < answers.count else {
                await finishScopeAgentConversation()
                return
            }

            let currentQuestion = answers[currentFollowUpQuestionIndex].question
            if let error = validationError(for: currentQuestion, answer: text) {
                appendAgentChatMessage(error)
                appendAgentChatMessage(currentQuestion)
                return
            }

            let currentQuestionID = answers[currentFollowUpQuestionIndex].id
            updateAnswer(questionID: currentQuestionID, answer: text)
            applyBudgetInferenceIfNeeded(question: currentQuestion, answer: text)

            currentFollowUpQuestionIndex += 1
            if currentFollowUpQuestionIndex < answers.count {
                appendAgentChatMessage(answers[currentFollowUpQuestionIndex].question)
            } else {
                await finishScopeAgentConversation()
            }

        case .completed:
            persistScopeInterviewDraftSnapshot()
            appendAgentChatMessage("Noted. If there is anything else to add, keep typing and I will continue recording until you tap Review & Send.")
        }
    }

    public func applyAIProvider(_ provider: AIScopeProvider) {
        selectedAIProvider = provider
        environment.scopeService = makeScopeService(for: provider)
        refreshAIModelAvailability()
        if provider == .appleOnDevice, shouldRecommendRulesEngine {
            aiSettingsStatusMessage = "Apple on-device model is unavailable here. Use Rules Engine for full offline flow."
        } else {
            aiSettingsStatusMessage = "Scope engine switched to \(provider.title)."
        }
    }

    public func refreshAIModelAvailability() {
        let status = resolveFoundationModelStatus()
        aiModelAvailabilityDescription = description(for: status)
        shouldRecommendRulesEngine = selectedAIProvider == .appleOnDevice && status.requiresRulesFallback
    }

    public func switchToRulesEngineForCompatibility() {
        applyAIProvider(.rulesEngine)
        aiSettingsStatusMessage = "Switched to Rules Engine. It works fully offline on this device."
    }

    public var localDataDirectoryPath: String {
        (try? RenoDataPaths.dataRootURL().path) ?? "Unavailable"
    }

    public func prepareDataBackup() async {
        do {
            backupStatusMessage = "Preparing backup..."
            preparedBackupURL = nil

            let leads = try await environment.localRepository.fetchAll()
            let fileManager = FileManager.default
            let modelsDirectory = try RenoDataPaths.roomPlanModelsDirectoryURL(fileManager: fileManager)
            let modelURLs = (try? fileManager.contentsOfDirectory(
                at: modelsDirectory,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )) ?? []

            let modelFiles: [BackupModelFile] = modelURLs.compactMap { modelURL in
                guard let data = try? Data(contentsOf: modelURL) else { return nil }
                return BackupModelFile(
                    fileName: modelURL.lastPathComponent,
                    dataBase64: data.base64EncodedString()
                )
            }

            let backup = BackupPayload(
                schemaVersion: 1,
                exportedAt: Date(),
                leads: leads,
                lidarModels: modelFiles
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let backupData = try encoder.encode(backup)

            let formatter = DateFormatter()
            formatter.dateFormat = "yyyyMMdd-HHmmss"
            let filename = "RenoScannerProBackup-\(formatter.string(from: Date())).json"
            let targetURL = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
            try backupData.write(to: targetURL, options: .atomic)

            preparedBackupURL = targetURL
            backupStatusMessage = "Backup ready. Share this file to migrate."
        } catch {
            backupStatusMessage = "Backup export failed: \(error.localizedDescription)"
        }
    }

    public func importDataBackup(from sourceURL: URL) async {
        let accessGranted = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if accessGranted {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }

        do {
            backupStatusMessage = "Importing backup..."

            let data = try Data(contentsOf: sourceURL)
            let decoder = JSONDecoder()
            let backup = try decoder.decode(BackupPayload.self, from: data)

            let fileManager = FileManager.default
            let modelsDirectory = try RenoDataPaths.roomPlanModelsDirectoryURL(fileManager: fileManager)

            let existingModels = (try? fileManager.contentsOfDirectory(
                at: modelsDirectory,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )) ?? []
            for fileURL in existingModels {
                try? fileManager.removeItem(at: fileURL)
            }

            var restoredModelPaths: [String: URL] = [:]
            for model in backup.lidarModels {
                let safeName = URL(fileURLWithPath: model.fileName).lastPathComponent
                guard let binary = Data(base64Encoded: model.dataBase64) else { continue }
                let targetURL = modelsDirectory.appendingPathComponent(safeName)
                try binary.write(to: targetURL, options: .atomic)
                restoredModelPaths[safeName] = targetURL
            }

            let existingLeads = try await environment.localRepository.fetchAll()
            for lead in existingLeads {
                try await environment.localRepository.delete(id: lead.id)
            }

            for var lead in backup.leads {
                if var scan = lead.scanResult {
                    let modelName = scan.lidarModelURL?.lastPathComponent ?? scan.metadata["lidar_model_file"]
                    if let modelName, let resolvedURL = restoredModelPaths[modelName] {
                        scan.lidarModelURL = resolvedURL
                    }
                    lead.scanResult = scan
                }
                try await environment.localRepository.upsert(lead)
            }

            await refreshCRMLeads()
            backupStatusMessage = "Backup imported successfully."
        } catch {
            backupStatusMessage = "Backup import failed: \(error.localizedDescription)"
        }
    }

    public var crmVisibleLeads: [LeadDraft] {
        crmLeads.filter { draft in
            guard matchesStageFilter(draft.crmStage) else { return false }
            guard !crmSearchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return true }
            let needle = crmSearchText.lowercased()
            let haystack = [
                draft.client.name,
                draft.client.phone,
                draft.client.address,
                draft.context.category.rawValue,
                draft.scopeSummary ?? ""
            ]
                .joined(separator: " ")
                .lowercased()
            return haystack.contains(needle)
        }
    }

    public var archiveVisibleLeads: [LeadDraft] {
        let trimmed = archiveSearchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return crmLeads
            .filter { draft in
                guard !trimmed.isEmpty else { return true }
                let haystack = [
                    draft.client.name,
                    draft.client.phone,
                    draft.client.address,
                    draft.context.category.rawValue,
                    draft.scanResult?.source.rawValue ?? "",
                    draft.scopeSummary ?? ""
                ]
                    .joined(separator: " ")
                    .lowercased()
                return haystack.contains(trimmed)
            }
            .sorted(by: { $0.updatedAt > $1.updatedAt })
    }

    public func beginNewProject(category: ProjectCategory) {
        // Force a new draft so each scan is archived as an independent record.
        draft = nil
        selectedCategory = category
        clientName = ""
        clientPhone = ""
        clientAddress = ""
        scopeListInput = ""
        normalizedScopeItems = []
        customerEmail = ""
        scanZoneName = ""
        scanFloorLabel = ""
        scanAreaNote = ""
        enableColorReferenceCapture = false
        questions = []
        answers = []
        scanStatusMessage = nil
        handoffStatusMessage = nil
        lastGeneratedPackage = nil
        pdfGenerationProgress = 0
        pdfGenerationStatusText = nil
        lastPDFGenerationEventAt = nil
        refreshScanRoute()
    }

    public func refreshCRMLeads() async {
        do {
            crmLeads = try await environment.localRepository.fetchAll()
            crmStatusMessage = crmLeads.isEmpty ? "No scan archives yet. Complete one scan flow to create your first archive." : nil
        } catch {
            crmStatusMessage = "Failed to load scan archives: \(error.localizedDescription)"
        }
    }

    public func deleteCRMLead(id: UUID) async {
        do {
            try await environment.localRepository.delete(id: id)
            if draft?.id == id {
                draft = nil
            }
            await refreshCRMLeads()
            crmStatusMessage = "Archive record deleted."
        } catch {
            crmStatusMessage = "Delete failed: \(error.localizedDescription)"
        }
    }

    @discardableResult
    public func loadLeadForWorkflow(id: UUID) async -> Bool {
        do {
            let lead = try await environment.localRepository.fetch(id: id) ?? crmLeads.first(where: { $0.id == id })
            guard let lead else {
                crmStatusMessage = "Archive record not found."
                return false
            }
            let normalizedLead = normalizeLeadScanFiles(in: lead)
            applyLeadToForm(normalizedLead)
            if normalizedLead != lead {
                try? await environment.localRepository.upsert(normalizedLead)
            }
            crmStatusMessage = "Loaded \(normalizedLead.client.name) into workflow."
            return true
        } catch {
            crmStatusMessage = "Load failed: \(error.localizedDescription)"
            return false
        }
    }

    public func updateCRMLead(id: UUID, stage: CRMLeadStage, notes: String) async {
        do {
            guard var lead = try await environment.localRepository.fetch(id: id) ?? crmLeads.first(where: { $0.id == id }) else {
                crmStatusMessage = "Client not found."
                return
            }

            lead.crmStage = stage
            lead.crmNotes = notes
            lead.lastContactedAt = Date()
            lead.updatedAt = Date()
            try await environment.localRepository.upsert(lead)

            if draft?.id == id {
                draft = lead
                applyLeadToForm(lead)
            }

            await refreshCRMLeads()
            crmStatusMessage = "CRM record updated."
        } catch {
            crmStatusMessage = "Update failed: \(error.localizedDescription)"
        }
    }

    public func installSelectedAIProvider() async {
        isInstallingAIModel = true
        defer { isInstallingAIModel = false }

        switch selectedAIProvider {
        case .appleOnDevice:
            let status = resolveFoundationModelStatus()
            aiModelAvailabilityDescription = description(for: status)
            shouldRecommendRulesEngine = selectedAIProvider == .appleOnDevice && status.requiresRulesFallback
            switch status {
            case .available:
                aiSettingsStatusMessage = "Apple on-device model is already installed and ready."
            case .modelNotReady:
                aiSettingsStatusMessage = "Model download is pending. Keep device on Wi-Fi and power, then retry."
            case .appleIntelligenceNotEnabled:
                aiSettingsStatusMessage = "Enable Apple Intelligence in Settings, then return and tap Check."
            case .deviceNotEligible, .unsupportedOS:
                switchToRulesEngineForCompatibility()
            case .unavailable:
                aiSettingsStatusMessage = "Apple on-device model is currently unavailable. You can use Rules Engine now."
            }
        case .rulesEngine:
            aiSettingsStatusMessage = "Rules Engine does not require model installation."
        case .geminiPlaceholder:
            aiSettingsStatusMessage = "Gemini adapter is a placeholder in this MVP and has no installer yet."
        }
    }

    public func buildOrUpdateDraft() {
        let context = LeadContext(
            category: selectedCategory,
            budgetRange: budgetRange,
            timeline: timeline
        )

        let client = ClientInfo(
            name: clientName,
            phone: clientPhone,
            address: clientAddress
        )

        if var existing = draft {
            existing.client = client
            existing.context = context
            existing.scopeWorkList = normalizedScopeItems
            existing.updatedAt = Date()
            draft = existing
        } else {
            draft = LeadDraft(client: client, context: context, scopeWorkList: normalizedScopeItems)
        }

        refreshScanRoute()
    }

    public func prepareForScanningStep() {
        if draft == nil {
            buildOrUpdateDraft()
            scanStatusMessage = "Draft auto-prepared from your current intake values."
            return
        }

        refreshScanRoute()
    }

    public func persistDraft() async throws {
        guard let draft else { return }
        try await environment.localRepository.upsert(draft)
        crmLeads = try await environment.localRepository.fetchAll()
        crmStatusMessage = nil
    }

    public func saveDraftManually() async {
        do {
            if draft == nil {
                buildOrUpdateDraft()
            }
            try await persistDraft()
            manualSaveStatusMessage = "Saved successfully."
        } catch {
            manualSaveStatusMessage = "Save failed: \(error.localizedDescription)"
        }
    }

    public func runScanSimulation() throws {
        if draft == nil {
            buildOrUpdateDraft()
        }

        guard draft != nil else {
            throw LeadFlowError.draftUnavailable
        }

        let provider = environment.measurementProviderFactory(selectedCategory)
        provider.startScan(in: MockScanHostView())

        do {
            let scanResult = try provider.finalizeScan()
            try applyScanResult(scanResult)
        } catch {
            // Demo resilience: if RoomPlan path is unavailable on this hardware, degrade gracefully.
            if scanRoute == .roomPlan {
                let fallbackProvider = VideoCaptureProvider(estimatedSquareFeet: 500)
                fallbackProvider.startScan(in: MockScanHostView())
                let scanResult = try fallbackProvider.finalizeScan()
                try applyScanResult(scanResult)
                scanRoute = .videoWalkthrough
                scanStatusMessage = "LiDAR scan unavailable on this device. Switched to camera photo capture."
            } else {
                scanStatusMessage = "Scan failed: \(error.localizedDescription)"
                throw error
            }
        }
    }

    public func runInstantDemoScan() {
        if draft == nil {
            buildOrUpdateDraft()
        }

        let squareFeet: Double
        switch selectedCategory {
        case .commercial:
            squareFeet = 1200
        case .residential:
            squareFeet = 780
        case .landscaping:
            squareFeet = 1650
        }

        let result = ScanResult(
            source: .simulated,
            squareFeet: squareFeet,
            hasVideoAttachment: false,
            metadata: [
                "provider": "InstantDemo",
                "demo_mode": "true"
            ]
        )

        do {
            try applyScanResult(result)
            scanStatusMessage = "Demo scan generated instantly."
        } catch {
            recordScanFailure(error)
        }
    }

    public func applyScanResult(_ scanResult: ScanResult) throws {
        if draft == nil {
            buildOrUpdateDraft()
        }

        guard var draft else {
            throw LeadFlowError.draftUnavailable
        }

        var updatedScanResult = scanResult
        for (key, value) in currentScanContextMetadata() {
            updatedScanResult.metadata[key] = value
        }
        draft.scanResult = updatedScanResult
        draft.updatedAt = Date()
        self.draft = draft
        if updatedScanResult.metadata["camera_floorplan_workflow"] == "photo_360_capture" {
            let photoCount = Int(updatedScanResult.metadata["photo_count"] ?? "0") ?? 0
            let downgraded = updatedScanResult.metadata["camera_floorplan_downgraded"] == "true"
            if photoCount >= 2, !downgraded {
                let confidence = updatedScanResult.metadata["camera_floorplan_confidence"] ?? "medium"
                if confidence == "low" {
                    scanStatusMessage = "360 two-photo capture complete (low confidence). You can continue, or retake from opposite positions for better geometry."
                } else {
                    scanStatusMessage = "360 two-photo capture complete. Next: tap Continue to AI Interview."
                }
            } else {
                scanStatusMessage = "360 single-photo draft saved. Add a second photo for better quality, or continue to AI Interview."
            }
        } else {
            scanStatusMessage = "Scan complete via \(updatedScanResult.source.rawValue)."
        }
    }

    public func recordScanFailure(_ error: Error) {
        scanStatusMessage = "Scan failed: \(error.localizedDescription)"
    }

    public func updateCameraSketchMetadata(strokeCount: Int, pointCount: Int) {
        guard var draft, var scan = draft.scanResult else { return }
        scan.metadata["camera_sketch_strokes"] = String(strokeCount)
        scan.metadata["camera_sketch_points"] = String(pointCount)
        scan.metadata["camera_sketch_enabled"] = strokeCount > 0 ? "true" : "false"
        draft.scanResult = scan
        draft.updatedAt = Date()
        self.draft = draft
    }

    public func updateScanContextMetadata() {
        guard var draft, var scan = draft.scanResult else { return }
        for (key, value) in currentScanContextMetadata() {
            scan.metadata[key] = value
        }
        draft.scanResult = scan
        draft.updatedAt = Date()
        self.draft = draft
    }

    public func updateColorReferenceModeMetadata() {
        guard var draft, var scan = draft.scanResult else { return }
        scan.metadata["color_reference_enabled"] = enableColorReferenceCapture ? "true" : "false"
        draft.scanResult = scan
        draft.updatedAt = Date()
        self.draft = draft
    }

    public var supportsLiDARCapture: Bool {
        capabilities.hasLiDAR && capabilities.supportsRoomPlan
    }

    public var canChooseIndoorCaptureMode: Bool {
        selectedCategory != .landscaping && supportsLiDARCapture
    }

    public func setIndoorCaptureMode(useCamera: Bool) {
        guard canChooseIndoorCaptureMode else { return }
        preferCameraForIndoorCapture = useCamera
        refreshScanRoute()
    }

    #if canImport(UIKit)
    public func addCameraPhoto(_ image: UIImage, named rawName: String, description rawDescription: String) throws {
        if draft == nil {
            buildOrUpdateDraft()
        }
        guard var draft else {
            throw LeadFlowError.draftUnavailable
        }

        let trimmedName = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = trimmedName.isEmpty ? "Untitled Photo" : trimmedName
        let description = rawDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let imageData = image.jpegData(compressionQuality: 0.92) else {
            throw NSError(domain: "LeadFlow", code: 2, userInfo: [NSLocalizedDescriptionKey: "Unable to encode captured photo."])
        }

        let directory = try RenoDataPaths.photoScanImagesDirectoryURL()
        let safeName = sanitizeFileComponent(label)
        let fileName = "photo-\(draft.id.uuidString)-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(6))-\(safeName).jpg"
        let photoURL = directory.appendingPathComponent(fileName)
        try imageData.write(to: photoURL, options: .atomic)

        var scan = draft.scanResult ?? ScanResult(source: .photoCapture, squareFeet: 0, hasVideoAttachment: false)
        var attachments = scan.photoAttachments ?? []
        attachments.append(.init(label: label, description: description, fileURL: photoURL))
        scan.photoAttachments = attachments
        let hasRoomPlanGeometry =
            scan.metadata["wall_segment_count"] != nil ||
            scan.metadata["object_rect_count"] != nil
        let isLidarBacked =
            scan.source == .appleRoomPlan ||
            scan.lidarModelURL != nil ||
            hasRoomPlanGeometry
        if isLidarBacked {
            // Keep LiDAR pipeline active when user adds color reference photos.
            if scan.source == .photoCapture {
                scan.source = .appleRoomPlan
            }
            scan.metadata["color_reference_enabled"] = "true"
            scan.metadata["color_reference_count"] = String(attachments.count)
            scan.metadata["photo_capture_mode"] = "color_reference"
        } else {
            scan.source = .photoCapture
            scan.hasVideoAttachment = false
            scan.videoFileURL = nil
            scan.metadata["photo_capture_mode"] = "named_photos"
        }
        scan.metadata["photo_count"] = String(attachments.count)

        draft.scanResult = scan
        draft.updatedAt = Date()
        self.draft = draft
        scanStatusMessage = isLidarBacked
            ? "Captured \(attachments.count) color reference photo(s) for LiDAR scan."
            : "Captured \(attachments.count) photo(s) for camera-based scan."
    }
    #endif

    public func prepareScopeQuestions() async {
        guard let draft else { return }
        isGeneratingScope = true
        defer { isGeneratingScope = false }

        let localQuestions = makeLocalFollowUpQuestions(from: draft)
        if localQuestions.isEmpty {
            questions = await environment.scopeService.generateQuestions(context: draft.context)
        } else {
            questions = localQuestions
        }
        answers = questions.map { ScopeAnswer(question: $0.prompt, answer: "") }
    }

    public func updateAnswer(questionID: UUID, answer: String) {
        guard let index = answers.firstIndex(where: { $0.id == questionID }) else { return }
        answers[index].answer = answer
    }

    public func finalizeScopeSummary() async {
        guard var draft else { return }
        isGeneratingScope = true
        defer { isGeneratingScope = false }

        draft.scopeAnswers = answers
        draft.scopeSummary = await environment.scopeService.summarize(answers: answers, context: draft.context)
        draft.updatedAt = Date()
        self.draft = draft
    }

    public func buildPackage() throws -> LeadPackage {
        guard let draft else {
            throw NSError(domain: "LeadFlow", code: 1, userInfo: [NSLocalizedDescriptionKey: "Draft not available"])
        }

        let normalizedDraft = normalizeLeadScanFiles(in: draft)
        if normalizedDraft != draft {
            self.draft = normalizedDraft
        }

        let builder = LeadPackageBuilder(compiler: environment.pdfCompiler)
        return try builder.buildPackage(from: normalizedDraft)
    }

    public func sendPackage(
        _ package: LeadPackage,
        recipient: String,
        ccRecipients: [String] = [],
        presenter: HandoffPresenter
    ) {
        environment.handoffService.presentMailComposer(
            package: package,
            recipient: recipient,
            ccRecipients: ccRecipients,
            presenter: presenter
        ) { [weak self] result in
            Task { @MainActor in
                switch result {
                case .sent:
                    self?.handoffStatusMessage = "Lead package sent successfully"
                case .cancelled:
                    self?.handoffStatusMessage = "Send cancelled"
                case let .failed(error):
                    self?.handoffStatusMessage = "Send failed: \(error)"
                }
            }
        }
    }

    public func sendLastGeneratedPackage(presenter: HandoffPresenter) async {
        let recipient = customerEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        let sender = senderEmail.trimmingCharacters(in: .whitespacesAndNewlines)

        guard Self.isValidEmail(recipient) else {
            handoffStatusMessage = "Please enter a valid customer email."
            return
        }

        if !hasUpToDateGeneratedPackage() {
            handoffStatusMessage = "Preparing latest PDF package before sending..."
            await generatePDFPackage()
        }

        guard let package = lastGeneratedPackage else {
            handoffStatusMessage = "Failed to prepare PDF package. Please try again."
            return
        }

        if !hasUsableDeliveryFiles(in: package) {
            handoffStatusMessage = "Package files were expired. Rebuilding..."
            await generatePDFPackage()
        }

        guard let refreshedPackage = lastGeneratedPackage else {
            handoffStatusMessage = "Failed to rebuild package."
            return
        }

        let compressedPackage: LeadPackage
        do {
            handoffStatusMessage = "Compressing package for email..."
            compressedPackage = try makeCompressedDeliveryPackage(from: refreshedPackage)
            lastGeneratedPackage = compressedPackage
        } catch {
            handoffStatusMessage = "Compression failed: \(error.localizedDescription)"
            return
        }

        // Personal email is used for CC only. If invalid, do not block outbound delivery.
        if sender.isEmpty {
            sendPackage(compressedPackage, recipient: recipient, ccRecipients: [], presenter: presenter)
            return
        }

        if Self.isValidEmail(sender) {
            sendPackage(compressedPackage, recipient: recipient, ccRecipients: [sender], presenter: presenter)
        } else {
            handoffStatusMessage = "Personal email format is invalid. Sending without CC."
            sendPackage(compressedPackage, recipient: recipient, ccRecipients: [], presenter: presenter)
        }
    }

    #if canImport(UIKit)
    public func shareLastGeneratedPackageViaAirDrop(presenter: HandoffPresenter) async {
        guard let presenter = presenter as? UIViewController else {
            handoffStatusMessage = "Invalid presenter for AirDrop."
            return
        }

        if !hasUpToDateGeneratedPackage() {
            handoffStatusMessage = "Preparing latest package before AirDrop..."
            await generatePDFPackage()
        }

        guard let package = lastGeneratedPackage else {
            handoffStatusMessage = "Failed to prepare package for AirDrop."
            return
        }

        if !hasUsableDeliveryFiles(in: package) {
            handoffStatusMessage = "Package files were expired. Rebuilding..."
            await generatePDFPackage()
        }

        guard let refreshedPackage = lastGeneratedPackage else {
            handoffStatusMessage = "Failed to rebuild package."
            return
        }

        do {
            handoffStatusMessage = "Compressing package for AirDrop..."
            let compressedPackage = try makeCompressedDeliveryPackage(from: refreshedPackage)
            lastGeneratedPackage = compressedPackage
            guard let zipURL = compressedPackage.compressedArchiveURL else {
                handoffStatusMessage = "Compressed archive is missing."
                return
            }

            let activity = UIActivityViewController(activityItems: [zipURL], applicationActivities: nil)
            if let popover = activity.popoverPresentationController {
                popover.sourceView = presenter.view
                popover.sourceRect = CGRect(
                    x: presenter.view.bounds.midX,
                    y: presenter.view.bounds.maxY - 1,
                    width: 1,
                    height: 1
                )
            }
            presenter.present(activity, animated: true)
            handoffStatusMessage = "AirDrop/share sheet ready."
        } catch {
            handoffStatusMessage = "Compression failed: \(error.localizedDescription)"
        }
    }
    #endif

    public func generatePDFPackage() async {
        guard !isGeneratingPDFPackage else { return }
        isGeneratingPDFPackage = true
        pdfGenerationProgress = 0.05
        pdfGenerationStatusText = "Preparing lead data..."
        handoffStatusMessage = "Generate button tapped."
        lastPDFGenerationEventAt = Date()

        // Give SwiftUI one render cycle so progress/status become visible immediately.
        await Task.yield()

        defer {
            isGeneratingPDFPackage = false
        }

        if draft == nil {
            buildOrUpdateDraft()
        }

        guard draft != nil else {
            pdfGenerationProgress = 0
            pdfGenerationStatusText = nil
            handoffStatusMessage = "Generate PDF failed: Draft not available."
            lastPDFGenerationEventAt = Date()
            return
        }

        do {
            pdfGenerationProgress = 0.35
            pdfGenerationStatusText = "Compiling PDF document..."
            handoffStatusMessage = "Generating PDF package..."
            lastPDFGenerationEventAt = Date()
            try await Task.sleep(nanoseconds: 120_000_000)

            let package = try buildPackage()

            pdfGenerationProgress = 0.8
            pdfGenerationStatusText = "Finalizing package..."
            lastPDFGenerationEventAt = Date()
            try await Task.sleep(nanoseconds: 80_000_000)

            lastGeneratedPackage = package
            lastGeneratedPackageDraftUpdatedAt = draft?.updatedAt
            pdfGenerationProgress = 1
            pdfGenerationStatusText = "PDF package ready."
            handoffStatusMessage = "PDF generated: \(package.pdfURL.lastPathComponent)"
            lastPDFGenerationEventAt = Date()
        } catch {
            pdfGenerationProgress = 0
            pdfGenerationStatusText = "Generation failed."
            handoffStatusMessage = "Generate PDF failed: \(error.localizedDescription)"
            lastPDFGenerationEventAt = Date()
        }
    }

    private func makeLocalFollowUpQuestions(from draft: LeadDraft) -> [ScopeQuestion] {
        let items = draft.scopeWorkList
        guard !items.isEmpty else { return [] }

        var itemPrompts: [String] = []
        var mandatoryPrompts: [String] = []

        for item in items {
            if scopeAgentSettings.requireLocation {
                itemPrompts.append("For \"\(item)\", where exactly is this work located?")
            }
            if scopeAgentSettings.requireWorkType {
                itemPrompts.append("For \"\(item)\", what exact work should be done?")
            }
            if scopeAgentSettings.requireMaterial {
                itemPrompts.append("For \"\(item)\", what material or finish do you want?")
            }
        }

        if scopeAgentSettings.includeOccupationQuestion {
            mandatoryPrompts.append("What is your current job or occupation? (You can write \"Confidential\" if preferred.)")
        }

        if scopeAgentSettings.includeBudgetQuestion {
            mandatoryPrompts.append("What is your rough budget range for this project?")
        }

        if scopeAgentSettings.includeDesignerQuestion {
            mandatoryPrompts.append("Do you want us to include an interior designer in this scope?")
        }

        let uniqueMandatoryPrompts = uniquePrompts(from: mandatoryPrompts)
        let uniqueItemPrompts = uniquePrompts(from: itemPrompts)
        let maxQuestionCount = max(1, scopeAgentSettings.maxFollowUpQuestions)
        let allowedItemPromptCount = max(0, maxQuestionCount - uniqueMandatoryPrompts.count)
        let selectedItemPrompts = Array(uniqueItemPrompts.prefix(allowedItemPromptCount))
        let finalPrompts = selectedItemPrompts + uniqueMandatoryPrompts
        return finalPrompts.map { ScopeQuestion(prompt: $0) }
    }

    private func uniquePrompts(from prompts: [String]) -> [String] {
        var seen = Set<String>()
        return prompts.compactMap { prompt in
            let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            let key = trimmed.lowercased()
            guard !seen.contains(key) else { return nil }
            seen.insert(key)
            return trimmed
        }
    }

    private func refreshScanRoute() {
        if selectedCategory == .landscaping {
            scanRoute = .outdoorVideoWithGPS
            return
        }
        if supportsLiDARCapture {
            scanRoute = preferCameraForIndoorCapture ? .videoWalkthrough : .roomPlan
            return
        }
        scanRoute = .videoWalkthrough
    }

    public func resolveLidarModelURL(for scan: ScanResult) -> URL? {
        let fileManager = FileManager.default

        if let directURL = scan.lidarModelURL, fileManager.fileExists(atPath: directURL.path) {
            return directURL
        }

        let candidateFileName = scan.lidarModelURL?.lastPathComponent ?? scan.metadata["lidar_model_file"]
        guard let candidateFileName, !candidateFileName.isEmpty else { return nil }

        let searchBases: [URL] = [
            try? RenoDataPaths.dataRootURL(fileManager: fileManager),
            fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first,
            fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first
        ].compactMap { $0 }

        for base in searchBases {
            let candidate = base
                .appendingPathComponent(RenoDataPaths.roomPlanModelsFolderName, isDirectory: true)
                .appendingPathComponent(candidateFileName)
            if fileManager.fileExists(atPath: candidate.path) {
                return candidate
            }
        }

        return nil
    }

    private func normalizeLeadScanFiles(in lead: LeadDraft) -> LeadDraft {
        guard var scan = lead.scanResult else { return lead }
        var normalizedLead = lead

        if let resolvedModelURL = resolveLidarModelURL(for: scan) {
            if scan.lidarModelURL != resolvedModelURL {
                scan.lidarModelURL = resolvedModelURL
            }
            if scan.metadata["lidar_model_file"] != resolvedModelURL.lastPathComponent {
                scan.metadata["lidar_model_file"] = resolvedModelURL.lastPathComponent
            }
        } else if scan.metadata["lidar_model_file"] == nil,
                  let fallbackFileName = scan.lidarModelURL?.lastPathComponent,
                  !fallbackFileName.isEmpty {
            scan.metadata["lidar_model_file"] = fallbackFileName
        }

        normalizedLead.scanResult = scan
        return normalizedLead
    }

    private func sanitizeFileComponent(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(.init(charactersIn: "-_"))
        let mapped = raw.unicodeScalars.map { scalar -> Character in
            if allowed.contains(scalar) {
                return Character(scalar)
            }
            if scalar == " " {
                return "_"
            }
            return "-"
        }
        let value = String(mapped).trimmingCharacters(in: CharacterSet(charactersIn: "-_"))
        return value.isEmpty ? "photo" : value
    }

    private func syncScopeItemsIntoDraft(_ items: [String]) {
        if draft == nil {
            buildOrUpdateDraft()
        }

        guard var draft else { return }
        draft.scopeWorkList = items
        draft.updatedAt = Date()
        self.draft = draft
    }

    private func finishScopeAgentConversation() async {
        if let firstMissingQuestionIndex = firstMissingRequiredQuestionIndex() {
            scopeAgentStage = .askingFollowUps
            currentFollowUpQuestionIndex = firstMissingQuestionIndex
            appendAgentChatMessage("Before finishing, I still need one missing detail.")
            appendAgentChatMessage(answers[firstMissingQuestionIndex].question)
            return
        }

        if normalizedScopeItems.isEmpty && scopeListInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            scopeAgentStage = .collectingScopeList
            appendAgentChatMessage("Before finishing, please provide your scope of work list.")
            return
        }

        if draft == nil {
            buildOrUpdateDraft()
        }
        guard draft != nil else { return }
        persistScopeInterviewDraftSnapshot()
        scopeAgentStage = .completed

        if let summary = self.draft?.scopeSummary, !summary.isEmpty {
            appendAgentChatMessage("Scope summary ready:\n\(summary)")
        } else {
            appendAgentChatMessage("Scope summary is ready.")
        }

        appendAgentChatMessage("All required info is collected. If the client wants to add anything else, type it now and I will keep recording. Tap Review & Send when finished.")
    }

    private func appendAgentChatMessage(_ text: String) {
        let message = ScopeAgentChatMessage(text: text, isUser: false)
        scopeAgentChatMessages.append(message)
    }

    private func appendUserChatMessage(_ text: String) {
        let message = ScopeAgentChatMessage(text: text, isUser: true)
        scopeAgentChatMessages.append(message)
    }

    private func applyNormalizedScopeItems(_ items: [String]) {
        normalizedScopeItems = items
        scopeListInput = items.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
        syncScopeItemsIntoDraft(items)
    }

    private func validationError(for question: String, answer: String) -> String? {
        let trimmed = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "This field is required. Please provide the information." : nil
    }

    private func makeScopeInterviewTranscript() -> String {
        var lines: [String] = []
        lines.append("Client scope interview transcript:")
        for message in scopeAgentChatMessages {
            let prefix = message.isUser ? "Client" : "Agent"
            lines.append("\(prefix): \(message.text)")
        }
        return lines.joined(separator: "\n")
    }

    private func firstMissingRequiredQuestionIndex() -> Int? {
        answers.firstIndex {
            $0.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private func persistScopeInterviewDraftSnapshot() {
        if draft == nil {
            buildOrUpdateDraft()
        }

        guard var draft else { return }
        draft.scopeAnswers = answers
        let transcript = makeScopeInterviewTranscript()
        draft.scopeSummary = transcript
        draft.crmNotes = transcript
        draft.updatedAt = Date()
        self.draft = draft
        lastGeneratedPackage = nil
    }

    private func hasUpToDateGeneratedPackage() -> Bool {
        guard lastGeneratedPackage != nil else { return false }
        guard let draft else { return false }
        guard let generatedDraftUpdatedAt = lastGeneratedPackageDraftUpdatedAt else { return false }
        return generatedDraftUpdatedAt == draft.updatedAt
    }

    private func startScopeAgentWaitingHintCountdown() {
        clearScopeAgentWaitingHint()
        scopeAgentWaitingTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 900_000_000)
            guard !Task.isCancelled else { return }
            self?.scopeAgentWaitingHint = "AI is thinking, please wait..."
        }
    }

    private func clearScopeAgentWaitingHint() {
        scopeAgentWaitingTask?.cancel()
        scopeAgentWaitingTask = nil
        scopeAgentWaitingHint = nil
    }

    private func parseScopeListWithRules(_ input: String) -> [String] {
        let normalized = normalizePunctuation(input)
            .replacingOccurrences(of: #"\r\n?"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\b(and|&)\b"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\b(also|plus|then)\b"#, with: "\n", options: .regularExpression)
        let rawParts = normalized.components(separatedBy: CharacterSet(charactersIn: "\n,;，；、/"))
        return normalizeScopeItems(rawParts, originalInput: input)
    }

    private func parseScopeListFromSentenceHeuristics(_ input: String) -> [String] {
        let normalizedInput = normalizePunctuation(input)
        let roomWords = [
            "bathroom", "washroom", "bedroom", "kitchen", "living room", "hallway", "garage", "basement"
        ]
        let actionWords = [
            "renovat", "remodel", "replace", "install", "paint", "tile", "floor", "cabinet", "countertop"
        ]

        let lower = normalizedInput.lowercased()
        let mentionsRoom = roomWords.contains(where: { lower.contains($0) })
        let mentionsAction = actionWords.contains(where: { lower.contains($0) })

        guard mentionsRoom || mentionsAction else { return [] }

        // As a resilience fallback, keep the user sentence as a single work item candidate.
        return normalizeScopeItems([normalizedInput], originalInput: normalizedInput)
    }

    private func detectGlobalAction(in text: String) -> String? {
        let lower = text.lowercased()
        if lower.contains("renovat") || lower.contains("remodel") || lower.contains("upgrade") {
            return "Renovate"
        }
        if lower.contains("replace") {
            return "Replace"
        }
        if lower.contains("install") {
            return "Install"
        }
        if lower.contains("paint") {
            return "Paint"
        }
        return nil
    }

    private func isLikelyPureLocation(_ text: String) -> Bool {
        let keywords = [
            "bedroom", "washroom", "bathroom", "kitchen", "living room", "hallway", "garage", "basement"
        ]
        if keywords.contains(where: { text.contains($0) }) {
            let actionWords = ["renovat", "remodel", "replace", "install", "paint", "fix", "upgrade", "tile", "floor"]
            return !actionWords.contains(where: { text.contains($0) })
        }
        return false
    }

    private func parseScopeListWithAI(_ input: String) async -> [String]? {
        #if canImport(FoundationModels)
        if selectedAIProvider == .appleOnDevice,
           #available(iOS 26.0, macOS 26.0, visionOS 26.0, *) {
            let model = SystemLanguageModel.default
            guard model.isAvailable else { return nil }

            let session = LanguageModelSession(model: model) {
                """
                You convert renovation user messages into clean scope list items.
                Ignore filler words and acknowledgements.
                """
            }

            let prompt = """
            User input:
            \(input)

            Task:
            - Return only renovation scope items.
            - Remove filler tokens like yes/ok/thanks.
            - Split combined locations into separate items when needed.
            - Keep each item concise and practical.

            Output format:
            Return a JSON array of strings only.
            """

            do {
                let response = try await session.respond(to: prompt, generating: [String].self)
                return response.content
            } catch {
                return nil
            }
        }
        #endif

        return nil
    }

    private func normalizeScopeItems(_ rawItems: [String], originalInput: String) -> [String] {
        let fillerWords = Set([
            "yes", "yeah", "yep", "ok", "okay", "sure", "please", "thanks", "thank you", "no"
        ])

        let globalAction = detectGlobalAction(in: originalInput)
        var seen = Set<String>()
        var output: [String] = []

        for raw in rawItems {
            let splitCandidates = normalizePunctuation(raw)
                .replacingOccurrences(of: #"(?i)\b(and|&)\b"#, with: "\n", options: .regularExpression)
                .components(separatedBy: CharacterSet(charactersIn: "\n,;，；、/"))

            for candidate in splitCandidates {
                var cleaned = candidate
                    .replacingOccurrences(
                        of: #"(?i)^\s*(yes|yeah|yep|ok|okay|sure|please|thanks|thank you)\s*[,，.。!！:：-]*\s*"#,
                        with: "",
                        options: .regularExpression
                    )
                    .replacingOccurrences(
                        of: #"(?i)^\s*(here is|here are|my list is|scope list|work list|job list)\s*[:：-]*\s*"#,
                        with: "",
                        options: .regularExpression
                    )
                    .replacingOccurrences(of: #"^\s*[\-\*\d\.\)\(]+\s*"#, with: "", options: .regularExpression)
                    .replacingOccurrences(of: #"(?i)^\b(i|we)\b\s+(need|want|would like|like)\s+"#, with: "", options: .regularExpression)
                    .replacingOccurrences(of: #"(?i)^\b(my|the|our|a|an)\b\s+"#, with: "", options: .regularExpression)
                    .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)

                cleaned = cleaned.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!，。；：！"))

                let lower = cleaned.lowercased()
                guard !cleaned.isEmpty else { continue }
                guard !fillerWords.contains(lower) else { continue }
                guard cleaned.count > 2 else { continue }

                if isLikelyPureLocation(lower) {
                    let action = globalAction ?? "Renovate"
                    cleaned = "\(action) \(cleaned)"
                }

                let title = cleaned.prefix(1).uppercased() + cleaned.dropFirst()
                let dedupeKey = title.lowercased()
                guard !seen.contains(dedupeKey) else { continue }
                seen.insert(dedupeKey)
                output.append(title)
            }
        }

        return output
    }

    private func normalizePunctuation(_ text: String) -> String {
        text
            .replacingOccurrences(of: "，", with: ",")
            .replacingOccurrences(of: "。", with: ".")
            .replacingOccurrences(of: "；", with: ";")
            .replacingOccurrences(of: "：", with: ":")
            .replacingOccurrences(of: "！", with: "!")
            .replacingOccurrences(of: "？", with: "?")
            .replacingOccurrences(of: "、", with: ",")
    }

    private func applyBudgetInferenceIfNeeded(question: String, answer: String) {
        guard question.lowercased().contains("budget") else { return }
        guard let inferred = inferBudgetRange(from: answer) else { return }

        budgetRange = inferred

        if draft == nil {
            buildOrUpdateDraft()
        }
        guard var draft else { return }
        draft.context.budgetRange = inferred
        draft.updatedAt = Date()
        self.draft = draft
    }

    private func inferBudgetRange(from input: String) -> BudgetRange? {
        let lower = input.lowercased()
        let numberPattern = #"(\\d+(?:\\.\\d+)?)\\s*([kKmM万]?)"#
        let regex = try? NSRegularExpression(pattern: numberPattern)
        let matches = regex?.matches(in: input, range: NSRange(input.startIndex..., in: input)) ?? []

        var values: [Double] = []
        values.reserveCapacity(matches.count)

        for match in matches {
            guard
                match.numberOfRanges >= 3,
                let numberRange = Range(match.range(at: 1), in: input)
            else { continue }

            let rawNumber = input[numberRange].replacingOccurrences(of: ",", with: "")
            guard let baseValue = Double(rawNumber) else { continue }

            let unitRange = Range(match.range(at: 2), in: input)
            let unit = unitRange.map { String(input[$0]) } ?? ""
            let multiplier: Double
            switch unit.lowercased() {
            case "k":
                multiplier = 1_000
            case "m":
                multiplier = 1_000_000
            case "万":
                multiplier = 10_000
            default:
                multiplier = 1
            }
            values.append(baseValue * multiplier)
        }

        if values.isEmpty {
            if lower.contains("low") || lower.contains("small") {
                return .under50k
            }
            if lower.contains("high") || lower.contains("premium") || lower.contains("large") {
                return .above250k
            }
            return nil
        }

        let comparativeLowerWords = ["under", "below", "less than", "up to", "<=", "at most", "max"]
        let comparativeUpperWords = ["over", "above", "more than", ">=", "at least", "minimum", "min"]

        let referenceValue: Double
        if comparativeLowerWords.contains(where: { lower.contains($0) }) {
            referenceValue = values.min() ?? values[0]
        } else if comparativeUpperWords.contains(where: { lower.contains($0) }) {
            referenceValue = values.max() ?? values[0]
        } else {
            referenceValue = values.max() ?? values[0]
        }

        switch referenceValue {
        case ..<50_000:
            return .under50k
        case 50_000 ... 100_000:
            return .from50kTo100k
        case 100_000 ... 250_000:
            return .from100kTo250k
        default:
            return .above250k
        }
    }

    private static func readScopeAgentSettingsFromDefaults() -> ScopeAgentSettings? {
        guard let data = UserDefaults.standard.data(forKey: scopeAgentSettingsDefaultsKey) else { return nil }
        return try? JSONDecoder().decode(ScopeAgentSettings.self, from: data)
    }

    private func persistScopeAgentSettings() {
        guard let data = try? JSONEncoder().encode(scopeAgentSettings) else { return }
        UserDefaults.standard.set(data, forKey: Self.scopeAgentSettingsDefaultsKey)
    }

    private func makeScopeService(for provider: AIScopeProvider) -> ScopeIntelligenceService {
        switch provider {
        case .appleOnDevice:
            return AppleFoundationModelsScopeService()
        case .rulesEngine:
            return OnDeviceScopeServiceV1()
        case .geminiPlaceholder:
            return GeminiNanoAdapter()
        }
    }

    private func resolveFoundationModelStatus() -> AppleModelStatus {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, visionOS 26.0, *) {
            let availability = SystemLanguageModel.default.availability
            switch availability {
            case .available:
                return .available
            case .unavailable(.modelNotReady):
                return .modelNotReady
            case .unavailable(.appleIntelligenceNotEnabled):
                return .appleIntelligenceNotEnabled
            case .unavailable(.deviceNotEligible):
                return .deviceNotEligible
            case .unavailable(_):
                return .unavailable
            }
        }
        #endif

        return .unsupportedOS
    }

    private func description(for status: AppleModelStatus) -> String {
        switch status {
        case .available:
            return "Installed and available on this device."
        case .modelNotReady:
            return "Model assets are not ready yet."
        case .appleIntelligenceNotEnabled:
            return "Apple Intelligence is not enabled."
        case .deviceNotEligible:
            return "This device does not support Apple on-device model."
        case .unavailable:
            return "Apple on-device model is currently unavailable."
        case .unsupportedOS:
            return "Unsupported on current OS (requires iOS 26+)."
        }
    }

    private func matchesStageFilter(_ stage: CRMLeadStage) -> Bool {
        guard let selectedStage = crmStageFilter.stage else { return true }
        return stage == selectedStage
    }

    private static func isValidEmail(_ value: String) -> Bool {
        // Keep validation permissive to avoid blocking valid real-world addresses.
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return false }
        guard !parts[0].isEmpty, !parts[1].isEmpty else { return false }
        return parts[1].contains(".")
    }

    private func applyLeadToForm(_ lead: LeadDraft) {
        draft = lead
        selectedCategory = lead.context.category
        budgetRange = lead.context.budgetRange
        timeline = lead.context.timeline
        clientName = lead.client.name
        clientPhone = lead.client.phone
        clientAddress = lead.client.address
        normalizedScopeItems = lead.scopeWorkList
        scopeListInput = lead.scopeWorkList.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
        refreshScanRoute()
        scanZoneName = lead.scanResult?.metadata["zone_name"] ?? ""
        scanFloorLabel = lead.scanResult?.metadata["floor_label"] ?? ""
        scanAreaNote = lead.scanResult?.metadata["area_note"] ?? ""
        enableColorReferenceCapture = (lead.scanResult?.metadata["color_reference_enabled"] == "true")
        answers = lead.scopeAnswers
        questions = lead.scopeAnswers.map { ScopeQuestion(id: $0.id, prompt: $0.question) }
    }

    private func currentScanContextMetadata() -> [String: String] {
        var metadata: [String: String] = [:]
        let zone = scanZoneName.trimmingCharacters(in: .whitespacesAndNewlines)
        let floor = scanFloorLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = scanAreaNote.trimmingCharacters(in: .whitespacesAndNewlines)
        if !zone.isEmpty { metadata["zone_name"] = zone }
        if !floor.isEmpty { metadata["floor_label"] = floor }
        if !note.isEmpty { metadata["area_note"] = note }
        metadata["captured_at_iso8601"] = ISO8601DateFormatter().string(from: Date())
        return metadata
    }

    private func makeCompressedDeliveryPackage(from package: LeadPackage) throws -> LeadPackage {
        var updated = package
        updated.compressedArchiveURL = try createDeliveryArchive(for: package)
        return updated
    }

    private func createDeliveryArchive(for package: LeadPackage) throws -> URL {
        let fileManager = FileManager.default
        let stagingDirectory = fileManager.temporaryDirectory
            .appendingPathComponent("lead-\(package.schema.projectID)-staging-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: stagingDirectory, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: stagingDirectory) }

        let sourceURLs = deliverySourceURLs(for: package)

        var usedFileNames: Set<String> = []
        for (index, sourceURL) in sourceURLs.enumerated() {
            guard fileManager.fileExists(atPath: sourceURL.path) else { continue }
            var targetName = sourceURL.lastPathComponent
            if usedFileNames.contains(targetName) {
                targetName = "\(index + 1)-\(targetName)"
            }
            usedFileNames.insert(targetName)
            let destinationURL = stagingDirectory.appendingPathComponent(targetName)
            if fileManager.fileExists(atPath: destinationURL.path) {
                try? fileManager.removeItem(at: destinationURL)
            }
            try fileManager.copyItem(at: sourceURL, to: destinationURL)
        }

        let manifestURL = stagingDirectory.appendingPathComponent("manifest.json")
        let manifest = makeDeliveryManifest(for: package)
        let manifestData = try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
        try manifestData.write(to: manifestURL, options: .atomic)

        let stagedFiles = try fileManager.contentsOfDirectory(
            at: stagingDirectory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )
        guard !stagedFiles.isEmpty else {
            throw NSError(
                domain: "LeadFlow",
                code: 4,
                userInfo: [NSLocalizedDescriptionKey: "No package files available to compress."]
            )
        }

        let zipURL = fileManager.temporaryDirectory
            .appendingPathComponent("lead-\(package.schema.projectID)-delivery.zip")
        if fileManager.fileExists(atPath: zipURL.path) {
            try? fileManager.removeItem(at: zipURL)
        }

        try SimpleZipArchive.createArchive(from: stagedFiles, to: zipURL)
        return zipURL
    }

    private func hasUsableDeliveryFiles(in package: LeadPackage) -> Bool {
        let fileManager = FileManager.default
        return deliverySourceURLs(for: package).contains { fileManager.fileExists(atPath: $0.path) }
    }

    private func makeDeliveryManifest(for package: LeadPackage) -> [String: Any] {
        let metadata = draft?.scanResult?.metadata ?? [:]
        return [
            "project_id": package.schema.projectID,
            "generated_at": ISO8601DateFormatter().string(from: Date()),
            "zone_name": metadata["zone_name"] ?? "",
            "floor_label": metadata["floor_label"] ?? "",
            "area_note": metadata["area_note"] ?? "",
            "measurement_source": package.schema.geometry.source.rawValue
        ]
    }

    private func deliverySourceURLs(for package: LeadPackage) -> [URL] {
        var urls: [URL] = [
            package.pdfURL
        ]
        urls.append(contentsOf: [
            package.dxfURL,
            package.objURL,
            package.ifcURL,
            package.e57URL,
            package.floorPlanImageURL,
            package.roomTypePlanImageURL,
            package.floorPlanSummaryURL,
            package.sourceModelURL,
            package.videoAttachmentURL
        ].compactMap { $0 })
        urls.append(contentsOf: package.photoAttachmentURLs)
        return urls
    }
}

private struct BackupPayload: Codable {
    let schemaVersion: Int
    let exportedAt: Date
    let leads: [LeadDraft]
    let lidarModels: [BackupModelFile]
}

private struct BackupModelFile: Codable {
    let fileName: String
    let dataBase64: String
}

fileprivate extension LeadFlowViewModel.AppleModelStatus {
    var requiresRulesFallback: Bool {
        switch self {
        case .deviceNotEligible, .unsupportedOS:
            return true
        default:
            return false
        }
    }
}

#if !canImport(UIKit)
public final class MockScanHostView: ScanHostView {}
#else
import UIKit
public final class MockScanHostView: UIView {}
#endif
