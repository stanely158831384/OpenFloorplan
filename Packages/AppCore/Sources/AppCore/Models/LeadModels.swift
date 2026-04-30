import Foundation

public enum ProjectCategory: String, Codable, CaseIterable, Sendable {
    case commercial
    case residential
    case landscaping
}

public enum BudgetRange: String, Codable, CaseIterable, Sendable {
    case under50k = "under_50k"
    case from50kTo100k = "50k_100k"
    case from100kTo250k = "100k_250k"
    case above250k = "above_250k"
}

public enum TimelinePreference: String, Codable, CaseIterable, Sendable {
    case asap = "ASAP"
    case oneToThreeMonths = "1_3_months"
    case threeToSixMonths = "3_6_months"
    case flexible
}

public struct ClientInfo: Codable, Equatable, Sendable {
    public var name: String
    public var phone: String
    public var address: String

    public init(name: String, phone: String, address: String) {
        self.name = name
        self.phone = phone
        self.address = address
    }
}

public struct LeadContext: Codable, Equatable, Sendable {
    public var category: ProjectCategory
    public var budgetRange: BudgetRange
    public var timeline: TimelinePreference

    public init(category: ProjectCategory, budgetRange: BudgetRange, timeline: TimelinePreference) {
        self.category = category
        self.budgetRange = budgetRange
        self.timeline = timeline
    }
}

public enum MeasurementSource: String, Codable, Sendable {
    case appleRoomPlan = "Apple_RoomPlan"
    case videoCapture = "Video_Capture"
    case outdoorVideoGPS = "Outdoor_Video_GPS"
    case photoCapture = "Photo_Capture"
    case simulated = "Simulated"
}

public struct ScanPhotoAttachment: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var label: String
    public var description: String
    public var fileURL: URL

    enum CodingKeys: String, CodingKey {
        case id
        case label
        case description
        case fileURL
    }

    public init(id: UUID = UUID(), label: String, description: String = "", fileURL: URL) {
        self.id = id
        self.label = label
        self.description = description
        self.fileURL = fileURL
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        label = try container.decode(String.self, forKey: .label)
        description = try container.decodeIfPresent(String.self, forKey: .description) ?? ""
        fileURL = try container.decode(URL.self, forKey: .fileURL)
    }
}

public struct ScanResult: Codable, Equatable, Sendable {
    public var source: MeasurementSource
    public var squareFeet: Double
    public var hasVideoAttachment: Bool
    public var videoFileURL: URL?
    public var lidarModelURL: URL?
    public var photoAttachments: [ScanPhotoAttachment]?
    public var metadata: [String: String]

    public init(
        source: MeasurementSource,
        squareFeet: Double,
        hasVideoAttachment: Bool,
        videoFileURL: URL? = nil,
        lidarModelURL: URL? = nil,
        photoAttachments: [ScanPhotoAttachment]? = nil,
        metadata: [String: String] = [:]
    ) {
        self.source = source
        self.squareFeet = squareFeet
        self.hasVideoAttachment = hasVideoAttachment
        self.videoFileURL = videoFileURL
        self.lidarModelURL = lidarModelURL
        self.photoAttachments = photoAttachments
        self.metadata = metadata
    }
}

public struct ScopeQuestion: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var prompt: String

    public init(id: UUID = UUID(), prompt: String) {
        self.id = id
        self.prompt = prompt
    }
}

public struct ScopeAnswer: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var question: String
    public var answer: String

    public init(id: UUID = UUID(), question: String, answer: String) {
        self.id = id
        self.question = question
        self.answer = answer
    }
}

public enum CRMLeadStage: String, Codable, CaseIterable, Sendable {
    case newLead = "new_lead"
    case contacted = "contacted"
    case onsiteScheduled = "onsite_scheduled"
    case proposalSent = "proposal_sent"
    case won = "won"
    case lost = "lost"

    public var title: String {
        switch self {
        case .newLead:
            return "New"
        case .contacted:
            return "Contacted"
        case .onsiteScheduled:
            return "On-site Scheduled"
        case .proposalSent:
            return "Proposal Sent"
        case .won:
            return "Won"
        case .lost:
            return "Lost"
        }
    }
}

public struct UnifiedLeadSchema: Codable, Equatable, Sendable {
    public struct ClientPayload: Codable, Equatable, Sendable {
        public var name: String
        public var phone: String
        public var address: String

        public init(name: String, phone: String, address: String) {
            self.name = name
            self.phone = phone
            self.address = address
        }
    }

    public struct ContextPayload: Codable, Equatable, Sendable {
        public var category: ProjectCategory
        public var budgetRange: BudgetRange
        public var timeline: TimelinePreference

        enum CodingKeys: String, CodingKey {
            case category
            case budgetRange = "budget_range"
            case timeline
        }

        public init(category: ProjectCategory, budgetRange: BudgetRange, timeline: TimelinePreference) {
            self.category = category
            self.budgetRange = budgetRange
            self.timeline = timeline
        }
    }

    public struct GeometryPayload: Codable, Equatable, Sendable {
        public var source: MeasurementSource
        public var squareFeet: Double
        public var hasVideoAttachment: Bool

        enum CodingKeys: String, CodingKey {
            case source
            case squareFeet = "sq_ft"
            case hasVideoAttachment = "has_video_attachment"
        }

        public init(source: MeasurementSource, squareFeet: Double, hasVideoAttachment: Bool) {
            self.source = source
            self.squareFeet = squareFeet
            self.hasVideoAttachment = hasVideoAttachment
        }
    }

    public var schemaVersion: Int
    public var projectID: String
    public var client: ClientPayload
    public var context: ContextPayload
    public var geometry: GeometryPayload
    public var scopeSummary: String
    public var scopeAnswers: [ScopeAnswer]

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case projectID = "project_id"
        case client
        case context
        case geometry
        case scopeSummary = "scope_summary"
        case scopeAnswers = "scope_answers"
    }

    public init(
        schemaVersion: Int = 1,
        projectID: String,
        client: ClientPayload,
        context: ContextPayload,
        geometry: GeometryPayload,
        scopeSummary: String,
        scopeAnswers: [ScopeAnswer]
    ) {
        self.schemaVersion = schemaVersion
        self.projectID = projectID
        self.client = client
        self.context = context
        self.geometry = geometry
        self.scopeSummary = scopeSummary
        self.scopeAnswers = scopeAnswers
    }
}

public struct LeadDraft: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var client: ClientInfo
    public var context: LeadContext
    public var scopeWorkList: [String]
    public var scanResult: ScanResult?
    public var scopeSummary: String?
    public var scopeAnswers: [ScopeAnswer]
    public var crmStage: CRMLeadStage
    public var crmNotes: String
    public var lastContactedAt: Date?
    public var createdAt: Date
    public var updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case client
        case context
        case scopeWorkList
        case scanResult
        case scopeSummary
        case scopeAnswers
        case crmStage
        case crmNotes
        case lastContactedAt
        case createdAt
        case updatedAt
    }

    public init(
        id: UUID = UUID(),
        client: ClientInfo,
        context: LeadContext,
        scopeWorkList: [String] = [],
        scanResult: ScanResult? = nil,
        scopeSummary: String? = nil,
        scopeAnswers: [ScopeAnswer] = [],
        crmStage: CRMLeadStage = .newLead,
        crmNotes: String = "",
        lastContactedAt: Date? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.client = client
        self.context = context
        self.scopeWorkList = scopeWorkList
        self.scanResult = scanResult
        self.scopeSummary = scopeSummary
        self.scopeAnswers = scopeAnswers
        self.crmStage = crmStage
        self.crmNotes = crmNotes
        self.lastContactedAt = lastContactedAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        client = try container.decode(ClientInfo.self, forKey: .client)
        context = try container.decode(LeadContext.self, forKey: .context)
        scopeWorkList = try container.decodeIfPresent([String].self, forKey: .scopeWorkList) ?? []
        scanResult = try container.decodeIfPresent(ScanResult.self, forKey: .scanResult)
        scopeSummary = try container.decodeIfPresent(String.self, forKey: .scopeSummary)
        scopeAnswers = try container.decodeIfPresent([ScopeAnswer].self, forKey: .scopeAnswers) ?? []
        crmStage = try container.decodeIfPresent(CRMLeadStage.self, forKey: .crmStage) ?? .newLead
        crmNotes = try container.decodeIfPresent(String.self, forKey: .crmNotes) ?? ""
        lastContactedAt = try container.decodeIfPresent(Date.self, forKey: .lastContactedAt)

        let updated = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
        updatedAt = updated
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? updated
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(client, forKey: .client)
        try container.encode(context, forKey: .context)
        try container.encode(scopeWorkList, forKey: .scopeWorkList)
        try container.encodeIfPresent(scanResult, forKey: .scanResult)
        try container.encodeIfPresent(scopeSummary, forKey: .scopeSummary)
        try container.encode(scopeAnswers, forKey: .scopeAnswers)
        try container.encode(crmStage, forKey: .crmStage)
        try container.encode(crmNotes, forKey: .crmNotes)
        try container.encodeIfPresent(lastContactedAt, forKey: .lastContactedAt)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(updatedAt, forKey: .updatedAt)
    }
}

public extension UnifiedLeadSchema {
    init(from draft: LeadDraft) {
        let scan = draft.scanResult ?? ScanResult(source: .simulated, squareFeet: 0, hasVideoAttachment: false)
        self.init(
            projectID: draft.id.uuidString,
            client: .init(name: draft.client.name, phone: draft.client.phone, address: draft.client.address),
            context: .init(
                category: draft.context.category,
                budgetRange: draft.context.budgetRange,
                timeline: draft.context.timeline
            ),
            geometry: .init(
                source: scan.source,
                squareFeet: scan.squareFeet,
                hasVideoAttachment: scan.hasVideoAttachment
            ),
            scopeSummary: draft.scopeSummary ?? "Scope summary pending",
            scopeAnswers: draft.scopeAnswers
        )
    }
}
