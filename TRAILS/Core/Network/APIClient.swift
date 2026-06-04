import Foundation

enum APIError: LocalizedError {
    case unauthorized
    case notFound
    case serverError(Int)
    case decodingError(Error)
    case networkError(Error)

    var errorDescription: String? {
        switch self {
        case .unauthorized:        return "Unauthorized — check your API token in Keychain."
        case .notFound:            return "Resource not found."
        case .serverError(let c):  return "Server error (\(c))."
        case .decodingError(let e):return "Decoding failed: \(e.localizedDescription)"
        case .networkError(let e): return "Network error: \(e.localizedDescription)"
        }
    }
}

actor APIClient {
    static let shared = APIClient()

    private let session: URLSession
    private let decoder: JSONDecoder
    private let encoder: JSONEncoder

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        session = URLSession(configuration: config)

        decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        decoder.keyDecodingStrategy = .convertFromSnakeCase

        encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
    }

    func fetch<T: Decodable>(_ path: String, from app: AppTag) async throws -> T {
        try await request(path, from: app, method: "GET", body: nil)
    }

    // ── Health / Version ──────────────────────────────────────────────────────

    func getHealth(for app: AppTag) async throws -> ApiHealthResponse {
        try await fetch("/health", from: app)
    }

    func getReadyHealth(for app: AppTag) async throws -> ApiHealthResponse {
        try await fetch("/health/ready", from: app)
    }

    func getDeepHealth(for app: AppTag) async throws -> ApiHealthResponse {
        try await fetch("/health/deep", from: app)
    }

    func getApiVersion(for app: AppTag) async throws -> ApiVersionResponse {
        try await fetch("/version", from: app)
    }

    func listTriageRuns(for app: AppTag, take: Int = 50) async throws -> [AiTriageRunRecord] {
        try await fetch("/api/admin/support/triage-runs?take=\(take)", from: app)
    }

    func createSupportTicket(_ request: SupportTicketRequest, for app: AppTag) async throws -> SupportIntakeResponse {
        try await post("/api/support/tickets", body: request, to: app)
    }

    func createBugReport(_ request: BugReportRequest, for app: AppTag) async throws -> SupportIntakeResponse {
        try await post("/api/support/bug-reports", body: request, to: app)
    }

    func sendClientDiagnosticEvent(
        _ request: ClientDiagnosticEventRequest,
        for app: AppTag
    ) async throws -> SupportIntakeResponse {
        try await post("/api/support/client-events", body: request, to: app)
    }

    func sendClientEvent(
        _ request: ClientDiagnosticEventRequest,
        for app: AppTag
    ) async throws -> SupportIntakeResponse {
        try await sendClientDiagnosticEvent(request, for: app)
    }

    func sendFeedback(_ request: UserFeedbackRequest, for app: AppTag) async throws -> SupportIntakeResponse {
        try await post("/api/support/feedback", body: request, to: app)
    }

    func listSupportTickets(for app: AppTag) async throws -> [SupportTicketListItem] {
        try await fetch("/api/admin/support/tickets", from: app)
    }

    func getSupportTicket(_ id: UUID, for app: AppTag) async throws -> SupportTicketDetail {
        try await fetch("/api/admin/support/tickets/\(id.uuidString)", from: app)
    }

    func updateSupportTicketStatus(_ id: UUID, status: String, for app: AppTag) async throws -> SupportTicketListItem {
        try await patch("/api/admin/support/tickets/\(id.uuidString)/status", body: SupportStatusUpdate(status: status), to: app)
    }

    func listBugReports(for app: AppTag) async throws -> [BugReportListItem] {
        try await fetch("/api/admin/support/bug-reports", from: app)
    }

    func getBugReport(_ id: UUID, for app: AppTag) async throws -> BugReportDetail {
        try await fetch("/api/admin/support/bug-reports/\(id.uuidString)", from: app)
    }

    func updateBugReportStatus(_ id: UUID, status: String, for app: AppTag) async throws -> BugReportListItem {
        try await patch("/api/admin/support/bug-reports/\(id.uuidString)/status", body: SupportStatusUpdate(status: status), to: app)
    }

    func listClientDiagnosticEvents(for app: AppTag) async throws -> [ClientDiagnosticEventRecord] {
        try await fetch("/api/admin/support/client-events", from: app)
    }

    func createSupportTicketTriageDraft(_ id: UUID, for app: AppTag) async throws -> AiTriageRunRecord {
        try await request("/api/admin/support/tickets/\(id.uuidString)/triage-draft", from: app, method: "POST", body: Data())
    }

    func generateTicketTriageRun(_ id: UUID, for app: AppTag) async throws -> AiTriageRunRecord {
        try await request("/api/admin/support/tickets/\(id.uuidString)/triage-run", from: app, method: "POST", body: Data())
    }

    func createBugReportTriageDraft(_ id: UUID, for app: AppTag) async throws -> AiTriageRunRecord {
        try await request("/api/admin/support/bug-reports/\(id.uuidString)/triage-draft", from: app, method: "POST", body: Data())
    }

    func generateBugReportTriageRun(_ id: UUID, for app: AppTag) async throws -> AiTriageRunRecord {
        try await request("/api/admin/support/bug-reports/\(id.uuidString)/triage-run", from: app, method: "POST", body: Data())
    }

    func getTriageRun(_ id: UUID, for app: AppTag) async throws -> AiTriageRunRecord {
        try await fetch("/api/admin/support/triage-runs/\(id.uuidString)", from: app)
    }

    func getTriageRunContext(_ id: UUID, for app: AppTag) async throws -> TriageContextRecord {
        try await fetch("/api/admin/support/triage-runs/\(id.uuidString)/context", from: app)
    }

    func getGitHubIssueMarkdown(_ id: UUID, for app: AppTag) async throws -> String {
        let data = try await requestData("/api/admin/support/triage-runs/\(id.uuidString)/github-issue-markdown", from: app, method: "GET", body: nil)
        return String(data: data, encoding: .utf8) ?? ""
    }

    func createGitHubIssue(_ id: UUID, for app: AppTag) async throws -> GitHubIssueCreateResult {
        try await request("/api/admin/support/triage-runs/\(id.uuidString)/github-issue-create", from: app, method: "POST", body: Data())
    }

    func getSupportEmailDraft(_ id: UUID, for app: AppTag) async throws -> SupportEmailDraftRecord {
        try await fetch("/api/admin/support/triage-runs/\(id.uuidString)/support-email-draft", from: app)
    }

    private func post<T: Decodable, Body: Encodable>(
        _ path: String,
        body: Body,
        to app: AppTag
    ) async throws -> T {
        let data: Data
        do {
            data = try encoder.encode(body)
        } catch {
            throw APIError.networkError(error)
        }

        return try await request(path, from: app, method: "POST", body: data)
    }

    private func patch<T: Decodable, Body: Encodable>(
        _ path: String,
        body: Body,
        to app: AppTag
    ) async throws -> T {
        let data: Data
        do {
            data = try encoder.encode(body)
        } catch {
            throw APIError.networkError(error)
        }

        return try await request(path, from: app, method: "PATCH", body: data)
    }

    // ── Billing Admin ─────────────────────────────────────────────────────────

    func listBillingIssues(for app: AppTag, status: String? = nil, issueType: String? = nil, take: Int = 50) async throws -> [BillingIssueRecord] {
        var path = "/api/admin/billing/issues?take=\(take)"
        if let s = status    { path += "&status=\(s)" }
        if let t = issueType { path += "&issueType=\(t)" }
        return try await fetch(path, from: app)
    }

    func getBillingIssue(for app: AppTag, id: UUID) async throws -> BillingIssueRecord {
        try await fetch("/api/admin/billing/issues/\(id)", from: app)
    }

    func updateBillingIssueStatus(for app: AppTag, id: UUID, status: String, adminNote: String? = nil) async throws -> BillingIssueRecord {
        struct Body: Encodable { let status: String; let adminNote: String? }
        return try await patch("/api/admin/billing/issues/\(id)/status", body: Body(status: status, adminNote: adminNote), to: app)
    }

    func listWebhookEventLog(for app: AppTag, eventType: String? = nil, status: String? = nil, take: Int = 100) async throws -> [StripeWebhookEventLogRecord] {
        var path = "/api/admin/billing/webhook-event-log?take=\(take)"
        if let e = eventType { path += "&eventType=\(e)" }
        if let s = status    { path += "&status=\(s)" }
        return try await fetch(path, from: app)
    }

    func listSubscriptionSyncIssues(for app: AppTag, includeResolved: Bool = false, take: Int = 50) async throws -> [SubscriptionSyncIssueRecord] {
        try await fetch("/api/admin/billing/subscription-sync-issues?includeResolved=\(includeResolved)&take=\(take)", from: app)
    }

    func listTrialExpirationIssues(for app: AppTag, status: String? = nil, take: Int = 50) async throws -> [TrialExpirationIssueRecord] {
        var path = "/api/admin/billing/trial-expiration-issues?take=\(take)"
        if let s = status { path += "&status=\(s)" }
        return try await fetch(path, from: app)
    }

    func listCheckoutSessionIssues(for app: AppTag, status: String? = nil, take: Int = 50) async throws -> [CheckoutSessionIssueRecord] {
        var path = "/api/admin/billing/checkout-session-issues?take=\(take)"
        if let s = status { path += "&status=\(s)" }
        return try await fetch(path, from: app)
    }

    func getLatestBillingDiagnosticSnapshot(for app: AppTag) async throws -> BillingDiagnosticSnapshotRecord {
        try await fetch("/api/admin/billing/diagnostic-snapshot", from: app)
    }

    func runBillingDiagnostic(for app: AppTag) async throws -> BillingDiagnosticSnapshotRecord {
        struct Empty: Encodable {}
        return try await post("/api/admin/billing/run-diagnostic", body: Empty(), to: app)
    }

    func getBillingSummary(for app: AppTag) async throws -> BillingSummaryRecord {
        try await fetch("/api/admin/billing/summary", from: app)
    }

    func listBillingDiagnosticSnapshots(for app: AppTag, take: Int = 20) async throws -> [BillingDiagnosticSnapshotRecord] {
        try await fetch("/api/admin/billing/diagnostics?take=\(take)", from: app)
    }

    func runBillingDiagnosticForUser(_ userId: String, for app: AppTag) async throws -> UserBillingDiagnosticRecord {
        struct Body: Encodable {}
        return try await post("/api/admin/billing/diagnostics/user/\(userId)", body: Body(), to: app)
    }

    func createBillingIssueTriage(for app: AppTag, issueId: UUID) async throws -> BillingTriageDraftRecord {
        struct Body: Encodable {}
        return try await post("/api/admin/billing/issues/\(issueId)/create-support-triage", body: Body(), to: app)
    }

    private func request<T: Decodable>(
        _ path: String,
        from app: AppTag,
        method: String,
        body: Data?
    ) async throws -> T {
        let data = try await requestData(path, from: app, method: method, body: body)
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw APIError.decodingError(error)
        }
    }

    private func requestData(
        _ path: String,
        from app: AppTag,
        method: String,
        body: Data?
    ) async throws -> Data {
        let base = app == .musicTrails ? AppConfig.musicTrailsAPIURL : AppConfig.sceneTrailsAPIURL
        let url = base.appendingPathComponent(path)

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if body != nil {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let token = KeychainHelper.token(for: app) {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw APIError.networkError(error)
        }

        guard let http = response as? HTTPURLResponse else {
            throw APIError.serverError(0)
        }

        switch http.statusCode {
        case 200...299: break
        case 401: throw APIError.unauthorized
        case 404: throw APIError.notFound
        default:  throw APIError.serverError(http.statusCode)
        }

        return data
    }

}

typealias SupportMetadata = [String: String?]

struct SupportTicketRequest: Codable {
    let category: String
    let subject: String
    let description: String
    let email: String?
    let userId: String?
    let accountId: String?
    let platform: String?
    let appVersion: String?
    let screen: String?
    let severity: String?
    let lastRequestId: String?
    let metadata: SupportMetadata?
}

struct BugReportRequest: Codable {
    let title: String
    let description: String
    let stepsToReproduce: String?
    let expectedResult: String?
    let actualResult: String?
    let userId: String?
    let accountId: String?
    let platform: String?
    let appVersion: String?
    let screen: String?
    let severity: String?
    let lastRequestId: String?
    let metadata: SupportMetadata?
}

struct ClientDiagnosticEventRequest: Codable {
    let eventType: String
    let message: String
    let level: String?
    let errorCode: String?
    let stack: String?
    let userId: String?
    let accountId: String?
    let platform: String?
    let appVersion: String?
    let screen: String?
    let route: String?
    let lastRequestId: String?
    let metadata: SupportMetadata?
}

struct UserFeedbackRequest: Codable {
    let feedbackType: String
    let message: String
    let userId: String?
    let accountId: String?
    let platform: String?
    let appVersion: String?
    let screen: String?
    let rating: String?
    let lastRequestId: String?
    let metadata: SupportMetadata?
}

struct SupportIntakeResponse: Codable {
    let id: String
    let status: String
    let supportCode: String
    let receivedAtUtc: Date
    let message: String
    let publicId: String?
    let ticketNumber: String?
    let bugReportNumber: String?
}

struct SupportStatusUpdate: Codable {
    let status: String
}

struct SupportTicketListItem: Codable, Identifiable, Hashable {
    let id: UUID
    let ticketNumber: String
    let appName: String
    let category: String
    let subject: String
    let severity: String
    let status: String
    let userId: String?
    let email: String?
    let createdAtUtc: Date
}

struct SupportTicketDetail: Codable, Identifiable, Hashable {
    let id: UUID
    let ticketNumber: String
    let appName: String
    let userId: String?
    let email: String?
    let category: String
    let subject: String
    let message: String
    let severity: String
    let status: String
    let source: String
    let appVersion: String?
    let platform: String?
    let deviceInfo: String?
    let createdAtUtc: Date
    let updatedAtUtc: Date?
    let closedAtUtc: Date?
}

struct BugReportListItem: Codable, Identifiable, Hashable {
    let id: UUID
    let bugReportNumber: String
    let appName: String
    let title: String
    let severity: String
    let status: String
    let userId: String?
    let email: String?
    let screenName: String?
    let createdAtUtc: Date
}

struct BugReportDetail: Codable, Identifiable, Hashable {
    let id: UUID
    let bugReportNumber: String
    let appName: String
    let userId: String?
    let email: String?
    let title: String
    let description: String
    let reproductionSteps: String?
    let expectedBehavior: String?
    let actualBehavior: String?
    let severity: String
    let status: String
    let screenName: String?
    let appVersion: String?
    let platform: String?
    let deviceInfo: String?
    let createdAtUtc: Date
    let updatedAtUtc: Date?
}

struct ClientDiagnosticEventRecord: Codable, Identifiable, Hashable {
    let id: UUID
    let appName: String
    let userId: String?
    let eventType: String
    let severity: String
    let message: String
    let screenName: String?
    let route: String?
    let requestId: String?
    let traceId: String?
    let appVersion: String?
    let platform: String?
    let deviceInfo: String?
    let metadataJson: String?
    let createdAtUtc: Date
}

struct AiTriageRunRecord: Codable, Identifiable, Hashable {
    let id: UUID
    let appName: String
    let supportTicketId: UUID?
    let bugReportId: UUID?
    let status: String
    let summary: String
    let suspectedArea: String?
    let suggestedPriority: String?
    let recommendedAction: String?
    let githubIssueTitle: String?
    let githubIssueBody: String?
    let evidenceJson: String?
    let integrationWarningsJson: String?
    let supportEmailSubject: String?
    let supportEmailBody: String?
    let githubIssueUrl: String?
    let githubIssueNumber: Int?
    let confidenceScore: Double?
    let modelName: String?
    let createdAtUtc: Date
    let completedAtUtc: Date?
    let lastContextRefreshAtUtc: Date?
}

struct TriageEvidenceRecord: Codable, Hashable {
    let source: String
    let title: String
    let summary: String
    let raw: String?
    let status: String
    let observedAtUtc: Date
}

struct TriageWarningRecord: Codable, Hashable {
    let integration: String
    let message: String
}

struct TriageContextRecord: Codable, Hashable {
    let appName: String
    let sourceType: String
    let sourceId: UUID
    let publicNumber: String?
    let recipientEmail: String?
    let subject: String
    let description: String
    let severity: String
    let suspectedArea: String
    let clientDiagnostics: [ClientDiagnosticEventRecord]
    let lokiLogs: [TriageEvidenceRecord]
    let prometheusTargets: [TriageEvidenceRecord]
    let uptimeKumaMonitors: [TriageEvidenceRecord]
    let warnings: [TriageWarningRecord]
}

struct GitHubIssueCreateResult: Codable, Hashable {
    let created: Bool
    let dryRun: Bool
    let url: String?
    let number: Int?
    let message: String
}

struct SupportEmailDraftRecord: Codable, Hashable {
    let subject: String
    let body: String
    let tone: String
    let ticketNumber: String?
    let recipientEmail: String?
}

// ── Health / Version Models ───────────────────────────────────────────────────

struct ApiHealthResponse: Codable, Hashable {
    let status: String
    let duration: String?
    let entries: [String: ApiHealthEntry]?
}

struct ApiHealthEntry: Codable, Hashable {
    let status: String
    let duration: String?
    let description: String?
}

struct ApiVersionResponse: Codable, Hashable {
    let version: String?
    let environment: String?
    let appName: String?
    let commit: String?
    let builtAt: String?
}

// ── Support Ops Models ───────────────────────────────────────────────────────

struct SupportOpsDashboardRecord: Codable, Hashable {
    let appName: String
    let openTicketCount: Int
    let highCriticalTicketCount: Int
    let openBugReportCount: Int
    let unresolvedTriageRunCount: Int
    let activeAlertCount: Int
    let slaBreachedCount: Int
    let stripeWebhookIssueCount: Int
    let recentIncidentCount: Int
    let backupFreshnessStatus: String
    let computedAtUtc: Date
}

struct SupportSlaStateRecord: Codable, Identifiable, Hashable {
    let ticketId: UUID
    let ticketNumber: String
    let appName: String
    let severity: String
    let status: String
    let createdAtUtc: Date
    let firstResponseDueAtUtc: Date
    let resolutionTargetAtUtc: Date
    let isBreached: Bool
    let timeRemainingSeconds: Double
    let slaLabel: String

    var id: UUID { ticketId }
}

struct IncidentTimelineRecord: Codable, Identifiable, Hashable {
    let id: UUID
    let appName: String
    let incidentKey: String
    let eventType: String
    let severity: String
    let title: String
    let description: String
    let source: String
    let relatedTicketId: UUID?
    let relatedBugReportId: UUID?
    let relatedTriageRunId: UUID?
    let createdAtUtc: Date
}

struct SupportAlertCardRecord: Codable, Identifiable, Hashable {
    let id: UUID
    let appName: String
    let title: String
    let severity: String
    let category: String
    let status: String
    let source: String
    let relatedTicketId: UUID?
    let relatedBugReportId: UUID?
    let relatedTriageRunId: UUID?
    let relatedMonitorName: String?
    let relatedServiceRole: String?
    let summary: String
    let recommendedAction: String?
    let createdAtUtc: Date
    let updatedAtUtc: Date?
}

struct ObservabilityDeepLinkRecord: Codable, Hashable {
    let name: String
    let role: String
    let url: String
    let type: String
}

struct RunbookLinkRecord: Codable, Hashable {
    let name: String
    let role: String
    let url: String
}

struct StripeWebhookIssueCardRecord: Codable, Identifiable, Hashable {
    let id: String
    let appName: String
    let eventType: String
    let severity: String
    let status: String
    let message: String
    let createdAtUtc: Date
}

struct BackupFreshnessCardRecord: Codable, Hashable {
    let backupName: String
    let sourceVm: String
    let lastSuccessfulBackupAtUtc: Date?
    let lastFailedBackupAtUtc: Date?
    let status: String
    let ageHours: Double?
    let recommendedAction: String
}

struct StoreReviewIssueTagRecord: Codable, Identifiable, Hashable {
    let id: UUID
    let appName: String
    let store: String
    let rating: Int?
    let reviewId: String?
    let reviewText: String
    let suggestedCategory: String
    let suggestedSeverity: String
    let suggestedSupportAction: String
    let relatedTicketId: UUID?
    let createdAtUtc: Date
}

struct CreateStoreReviewTagRequest: Codable {
    let appName: String
    let store: String
    let rating: Int?
    let reviewId: String?
    let reviewText: String
    let suggestedCategory: String
    let suggestedSeverity: String
    let suggestedSupportAction: String
    let relatedTicketId: UUID?
}

// ── Support Ops APIClient extension ─────────────────────────────────────────

extension APIClient {

    func getSupportOpsDashboard(for app: AppTag) async throws -> SupportOpsDashboardRecord {
        let appName = app == .musicTrails ? "music-trails" : "scene-trails"
        return try await fetch("/api/admin/support/ops/dashboard?appName=\(appName)", from: app)
    }

    func getSupportOpsAlerts(for app: AppTag) async throws -> [SupportAlertCardRecord] {
        let appName = app == .musicTrails ? "music-trails" : "scene-trails"
        return try await fetch("/api/admin/support/ops/alerts?appName=\(appName)", from: app)
    }

    func acknowledgeSupportAlert(_ id: UUID, for app: AppTag) async throws -> SupportAlertCardRecord {
        try await request("/api/admin/support/ops/alerts/\(id.uuidString)/acknowledge", from: app, method: "POST", body: Data())
    }

    func resolveSupportAlert(_ id: UUID, for app: AppTag) async throws -> SupportAlertCardRecord {
        try await request("/api/admin/support/ops/alerts/\(id.uuidString)/resolve", from: app, method: "POST", body: Data())
    }

    func getIncidentTimeline(for app: AppTag, take: Int = 50) async throws -> [IncidentTimelineRecord] {
        let appName = app == .musicTrails ? "music-trails" : "scene-trails"
        return try await fetch("/api/admin/support/ops/timeline?appName=\(appName)&take=\(take)", from: app)
    }

    func getSupportSlaStates(for app: AppTag) async throws -> [SupportSlaStateRecord] {
        let appName = app == .musicTrails ? "music-trails" : "scene-trails"
        return try await fetch("/api/admin/support/ops/sla?appName=\(appName)", from: app)
    }

    func getObservabilityDeepLinks(for app: AppTag) async throws -> [ObservabilityDeepLinkRecord] {
        try await fetch("/api/admin/support/ops/deep-links", from: app)
    }

    func getRunbookLinks(for app: AppTag) async throws -> [RunbookLinkRecord] {
        try await fetch("/api/admin/support/ops/runbooks", from: app)
    }

    func getStoreReviewIssueTags(for app: AppTag) async throws -> [StoreReviewIssueTagRecord] {
        let appName = app == .musicTrails ? "music-trails" : "scene-trails"
        return try await fetch("/api/admin/support/ops/store-review-tags?appName=\(appName)", from: app)
    }

    func createStoreReviewIssueTag(_ request: CreateStoreReviewTagRequest, for app: AppTag) async throws -> StoreReviewIssueTagRecord {
        try await post("/api/admin/support/ops/store-review-tags", body: request, to: app)
    }

    func getStripeWebhookIssueCards(for app: AppTag) async throws -> [StripeWebhookIssueCardRecord] {
        let appName = app == .musicTrails ? "music-trails" : "scene-trails"
        return try await fetch("/api/admin/support/ops/stripe-webhook-issues?appName=\(appName)", from: app)
    }

    func getBackupFreshnessCards(for app: AppTag) async throws -> [BackupFreshnessCardRecord] {
        try await fetch("/api/admin/support/ops/backup-freshness", from: app)
    }
}

// ── Support Automation APIClient extension ───────────────────────────────────

extension APIClient {

    private func appName(for app: AppTag) -> String {
        app == .musicTrails ? "music-trails" : "scene-trails"
    }

    func getNotificationRoutes(for app: AppTag) async throws -> [NotificationRouteRecord] {
        try await fetch("/api/admin/support/automation/routes?appName=\(appName(for: app))", from: app)
    }

    func createNotificationRoute(_ request: CreateNotificationRouteRequest, for app: AppTag) async throws -> NotificationRouteRecord {
        try await post("/api/admin/support/automation/routes", body: request, to: app)
    }

    func updateNotificationRoute(_ id: UUID, _ body: UpdateNotificationRouteRequest, for app: AppTag) async throws -> NotificationRouteRecord {
        try await patch("/api/admin/support/automation/routes/\(id.uuidString)", body: body, to: app)
    }

    func getNotificationAttempts(for app: AppTag, take: Int = 50) async throws -> [NotificationAttemptRecord] {
        try await fetch("/api/admin/support/automation/notification-attempts?appName=\(appName(for: app))&take=\(take)", from: app)
    }

    func retryNotificationAttempt(_ id: UUID, for app: AppTag) async throws -> NotificationAttemptRecord {
        try await self.request("/api/admin/support/automation/notification-attempts/\(id.uuidString)/retry", from: app, method: "POST", body: Data())
    }

    func getEscalationPolicies(for app: AppTag) async throws -> [EscalationPolicyRecord] {
        try await fetch("/api/admin/support/automation/escalation-policies?appName=\(appName(for: app))", from: app)
    }

    func createEscalationPolicy(_ request: CreateEscalationPolicyRequest, for app: AppTag) async throws -> EscalationPolicyRecord {
        try await post("/api/admin/support/automation/escalation-policies", body: request, to: app)
    }

    func getEscalationTimers(for app: AppTag) async throws -> [EscalationTimerRecord] {
        try await fetch("/api/admin/support/automation/escalation-timers?appName=\(appName(for: app))", from: app)
    }

    func processEscalationTimers(for app: AppTag) async throws -> EscalationTimerProcessResultRecord {
        try await self.request("/api/admin/support/automation/escalation-timers/process?appName=\(appName(for: app))", from: app, method: "POST", body: Data())
    }

    func getAssignmentRules(for app: AppTag) async throws -> [SupportAssignmentRuleRecord] {
        try await fetch("/api/admin/support/automation/assignment-rules?appName=\(appName(for: app))", from: app)
    }

    func createAssignmentRule(_ request: CreateAssignmentRuleRequest, for app: AppTag) async throws -> SupportAssignmentRuleRecord {
        try await post("/api/admin/support/automation/assignment-rules", body: request, to: app)
    }

    func assignSupportTicket(_ ticketId: UUID, for app: AppTag) async throws -> SupportAssignmentResultRecord {
        try await self.request("/api/admin/support/automation/assign-ticket/\(ticketId.uuidString)?appName=\(appName(for: app))", from: app, method: "POST", body: Data())
    }

    func generateDailySupportDigest(for app: AppTag) async throws -> DailySupportDigestRecord {
        try await self.request("/api/admin/support/automation/daily-digest/generate?appName=\(appName(for: app))", from: app, method: "POST", body: Data())
    }

    func listDailySupportDigests(for app: AppTag, take: Int = 30) async throws -> [DailySupportDigestRecord] {
        try await fetch("/api/admin/support/automation/daily-digests?appName=\(appName(for: app))&take=\(take)", from: app)
    }

    func generateWeeklyReliabilityReport(for app: AppTag) async throws -> WeeklyReliabilityReportRecord {
        try await self.request("/api/admin/support/automation/weekly-report/generate?appName=\(appName(for: app))", from: app, method: "POST", body: Data())
    }

    func listWeeklyReliabilityReports(for app: AppTag, take: Int = 12) async throws -> [WeeklyReliabilityReportRecord] {
        try await fetch("/api/admin/support/automation/weekly-reports?appName=\(appName(for: app))&take=\(take)", from: app)
    }

    func notifyBackupFailure(appName: String, backupName: String, reason: String, for app: AppTag) async throws -> NotificationAttemptRecord {
        try await self.request("/api/admin/support/automation/backup-failure/notify?appName=\(appName)&backupName=\(backupName)&reason=\(reason)", from: app, method: "POST", body: Data())
    }

    func routeStripeFailedPaymentIncident(_ request: RouteStripeIncidentRequest, for app: AppTag) async throws -> NotificationAttemptRecord {
        try await post("/api/admin/support/automation/stripe-failed-payment/route", body: request, to: app)
    }

    func importStoreReviews(_ request: ImportStoreReviewsRequest, for app: AppTag) async throws -> StoreReviewImportResultRecord {
        try await post("/api/admin/support/automation/store-reviews/import", body: request, to: app)
    }

    func getKumaNotificationPolicyNotes(for app: AppTag) async throws -> KumaNotificationPolicyNotesRecord {
        try await fetch("/api/admin/support/automation/kuma-notification-policy-notes?appName=\(appName(for: app))", from: app)
    }
}

// ── Automation Models ────────────────────────────────────────────────────────

struct NotificationRouteRecord: Codable, Identifiable {
    let id: UUID
    let appName: String
    let routeName: String
    let channel: String
    let severity: String
    let category: String?
    let role: String?
    let destination: String
    let isEnabled: Bool
    let dryRun: Bool
    let createdAtUtc: Date
    let updatedAtUtc: Date?
}

struct NotificationAttemptRecord: Codable, Identifiable {
    let id: UUID
    let appName: String
    let routeName: String
    let channel: String
    let subject: String
    let bodyPreview: String
    let destination: String
    let status: String
    let relatedAlertId: UUID?
    let relatedTicketId: UUID?
    let relatedIncidentKey: String?
    let errorMessage: String?
    let createdAtUtc: Date
    let sentAtUtc: Date?
}

struct EscalationPolicyRecord: Codable, Identifiable {
    let id: UUID
    let appName: String
    let severity: String
    let firstEscalationMinutes: Double
    let secondEscalationMinutes: Double?
    let notifyPrimary: Bool
    let notifySecondary: Bool
    let createIncidentTimelineItem: Bool
    let isEnabled: Bool
}

struct EscalationTimerRecord: Codable, Identifiable {
    let id: UUID
    let appName: String
    let relatedTicketId: UUID?
    let relatedAlertId: UUID?
    let severity: String
    let status: String
    let dueAtUtc: Date
    let escalatedAtUtc: Date?
    let createdAtUtc: Date
}

struct EscalationTimerProcessResultRecord: Codable {
    let processed: Int
    let dryRun: Int
    let skipped: Int
}

struct SupportAssignmentRuleRecord: Codable, Identifiable {
    let id: UUID
    let appName: String
    let category: String
    let severity: String?
    let assignedTeam: String
    let assignedUserId: UUID?
    let assignedUserEmail: String?
    let isEnabled: Bool
    let priorityOrder: Int
}

struct SupportAssignmentResultRecord: Codable {
    let appName: String
    let category: String
    let severity: String?
    let assignedTeam: String
    let assignedUserId: UUID?
    let assignedUserEmail: String?
    let ruleMatched: Bool
}

struct DailySupportDigestRecord: Codable, Identifiable {
    let id: UUID
    let appName: String
    let periodStartUtc: Date
    let periodEndUtc: Date
    let openTickets: Int
    let criticalTickets: Int
    let newBugReports: Int
    let resolvedTickets: Int
    let activeIncidents: Int
    let backupFailures: Int
    let stripeIssues: Int
    let storeReviewIssues: Int
    let summaryMarkdown: String
    let createdAtUtc: Date
}

struct WeeklyReliabilityReportRecord: Codable, Identifiable {
    let id: UUID
    let appName: String
    let weekStartUtc: Date
    let weekEndUtc: Date
    let uptimeSummary: String
    let incidentSummary: String
    let topFailureAreas: String
    let supportVolumeSummary: String
    let backupSummary: String
    let stripeSummary: String
    let storeReviewSummary: String
    let recommendationsMarkdown: String
    let createdAtUtc: Date
}

struct KumaNotificationPolicyNotesRecord: Codable {
    let appName: String
    let policies: [KumaMonitorPolicyRecord]
    let manualSetupSteps: [String]
}

struct KumaMonitorPolicyRecord: Codable {
    let monitorTag: String
    let description: String
    let severity: String
    let notificationChannels: [String]
    let escalationNote: String
}

struct StoreReviewImportResultRecord: Codable {
    let imported: Int
    let skipped: Int
    let dryRun: Bool
    let appName: String
    let notes: [String]
}

// ── Automation Request Bodies ─────────────────────────────────────────────────

struct CreateNotificationRouteRequest: Encodable {
    let appName: String
    let routeName: String
    let channel: String
    let severity: String
    let category: String?
    let role: String?
    let destination: String
    let isEnabled: Bool
    let dryRun: Bool
}

struct UpdateNotificationRouteRequest: Encodable {
    let routeName: String?
    let channel: String?
    let severity: String?
    let category: String?
    let role: String?
    let destination: String?
    let isEnabled: Bool?
    let dryRun: Bool?
}

struct CreateEscalationPolicyRequest: Encodable {
    let appName: String
    let severity: String
    let firstEscalationMinutes: Double
    let secondEscalationMinutes: Double?
    let notifyPrimary: Bool
    let notifySecondary: Bool
    let isEnabled: Bool
}

struct CreateAssignmentRuleRequest: Encodable {
    let appName: String
    let category: String
    let severity: String?
    let assignedTeam: String
    let isEnabled: Bool
    let priorityOrder: Int
}

struct RouteStripeIncidentRequest: Encodable {
    let appName: String
    let stripeEventId: String
    let customerId: String?
    let subscriptionId: String?
    let eventType: String
    let message: String
}

struct ImportStoreReviewsRequest: Encodable {
    let appName: String
    let store: String
    let reviews: [AppStoreReviewItemRequest]
}

struct AppStoreReviewItemRequest: Encodable {
    let reviewText: String
    let reviewId: String?
    let rating: Int?
    let authorName: String?
    let appVersion: String?
    let country: String?
    let createdAtUtc: Date?
}

// ── Release Ops Extension ────────────────────────────────────────────────────

extension APIClient {

    // Deployment Status
    func getDeploymentStatus(for app: AppTag) async throws -> [DeploymentStatusCardRecord] {
        try await fetch("/api/admin/release-ops/deployment-status?appName=\(releaseOpsAppName(for: app))", from: app)
    }

    func upsertDeploymentStatus(_ body: UpsertDeploymentStatusRequest, for app: AppTag) async throws -> DeploymentStatusCardRecord {
        try await post("/api/admin/release-ops/deployment-status", body: body, to: app)
    }

    // GitHub Workflows
    func getGitHubWorkflows(for app: AppTag) async throws -> [GitHubWorkflowStatusCardRecord] {
        try await fetch("/api/admin/release-ops/github-workflows?appName=\(releaseOpsAppName(for: app))", from: app)
    }

    func recordGitHubWorkflow(workflowName: String, branch: String, for app: AppTag) async throws -> GitHubWorkflowStatusCardRecord {
        try await request(
            "/api/admin/release-ops/github-workflows/record?appName=\(releaseOpsAppName(for: app))&workflowName=\(workflowName)&branch=\(branch)",
            from: app, method: "POST", body: Data())
    }

    // Version Snapshots
    func takeVersionSnapshot(for app: AppTag) async throws -> ReleaseVersionSnapshotRecord {
        try await request("/api/admin/release-ops/version-snapshot?appName=\(releaseOpsAppName(for: app))", from: app, method: "POST", body: Data())
    }

    func getVersionSnapshots(for app: AppTag, take: Int = 20) async throws -> [ReleaseVersionSnapshotRecord] {
        try await fetch("/api/admin/release-ops/version-snapshots?appName=\(releaseOpsAppName(for: app))&take=\(take)", from: app)
    }

    // Smoke Tests
    func getSmokeTests(for app: AppTag) async throws -> [PostDeploySmokeTestRecord] {
        try await fetch("/api/admin/release-ops/smoke-tests?appName=\(releaseOpsAppName(for: app))", from: app)
    }

    func createSmokeTest(_ body: CreateSmokeTestRequest, for app: AppTag) async throws -> PostDeploySmokeTestRecord {
        try await post("/api/admin/release-ops/smoke-tests", body: body, to: app)
    }

    func runSmokeTests(dryRun: Bool = true, for app: AppTag) async throws -> SmokeTestRunResultRecord {
        try await request(
            "/api/admin/release-ops/smoke-tests/run?appName=\(releaseOpsAppName(for: app))&dryRun=\(dryRun)",
            from: app, method: "POST", body: Data())
    }

    func getSmokeTestResults(for app: AppTag, take: Int = 50) async throws -> [PostDeploySmokeTestResultRecord] {
        try await fetch("/api/admin/release-ops/smoke-test-results?appName=\(releaseOpsAppName(for: app))&take=\(take)", from: app)
    }

    // DB Migration Verification
    func verifyMigrations(for app: AppTag) async throws -> DatabaseMigrationVerificationRecord {
        try await request("/api/admin/release-ops/migration-verification?appName=\(releaseOpsAppName(for: app))", from: app, method: "POST", body: Data())
    }

    func getMigrationHistory(for app: AppTag, take: Int = 20) async throws -> [DatabaseMigrationVerificationRecord] {
        try await fetch("/api/admin/release-ops/migration-verifications?appName=\(releaseOpsAppName(for: app))&take=\(take)", from: app)
    }

    // Rollback Checklists
    func generateRollbackChecklist(_ body: GenerateRollbackChecklistRequest, for app: AppTag) async throws -> RollbackChecklistRecord {
        try await post("/api/admin/release-ops/rollback-checklists/generate", body: body, to: app)
    }

    func getRollbackChecklists(for app: AppTag, take: Int = 20) async throws -> [RollbackChecklistRecord] {
        try await fetch("/api/admin/release-ops/rollback-checklists?appName=\(releaseOpsAppName(for: app))&take=\(take)", from: app)
    }

    func updateRollbackChecklistStatus(_ id: UUID, status: String, executedBy: String? = nil, for app: AppTag) async throws -> RollbackChecklistRecord {
        var path = "/api/admin/release-ops/rollback-checklists/\(id.uuidString)/status?status=\(status)"
        if let executedBy { path += "&executedBy=\(executedBy)" }
        return try await request(path, from: app, method: "PATCH", body: Data())
    }

    // Release Notes
    func generateReleaseNotes(_ body: GenerateReleaseNotesRequest, for app: AppTag) async throws -> ReleaseNotesDraftRecord {
        try await post("/api/admin/release-ops/release-notes/generate", body: body, to: app)
    }

    func getReleaseNotes(for app: AppTag, take: Int = 20) async throws -> [ReleaseNotesDraftRecord] {
        try await fetch("/api/admin/release-ops/release-notes?appName=\(releaseOpsAppName(for: app))&take=\(take)", from: app)
    }

    func approveReleaseNotes(_ id: UUID, for app: AppTag) async throws -> ReleaseNotesDraftRecord {
        try await request("/api/admin/release-ops/release-notes/\(id.uuidString)/approve", from: app, method: "POST", body: Data())
    }

    // Store Submission Checklists
    func generateStoreSubmissionChecklist(_ body: GenerateStoreChecklistRequest, for app: AppTag) async throws -> StoreSubmissionChecklistRecord {
        try await post("/api/admin/release-ops/store-submission-checklists/generate", body: body, to: app)
    }

    func getStoreSubmissionChecklists(for app: AppTag, take: Int = 20) async throws -> [StoreSubmissionChecklistRecord] {
        try await fetch("/api/admin/release-ops/store-submission-checklists?appName=\(releaseOpsAppName(for: app))&take=\(take)", from: app)
    }

    // Go / No-Go Gates
    func createGoNoGoGate(_ body: CreateGoNoGoGateRequest, for app: AppTag) async throws -> GoNoGoGateRecord {
        try await post("/api/admin/release-ops/go-no-go-gates", body: body, to: app)
    }

    func getGoNoGoGates(for app: AppTag, take: Int = 10) async throws -> [GoNoGoGateRecord] {
        try await fetch("/api/admin/release-ops/go-no-go-gates?appName=\(releaseOpsAppName(for: app))&take=\(take)", from: app)
    }

    func getGoNoGoChecks(gateId: UUID, for app: AppTag) async throws -> [GoNoGoCheckRecord] {
        try await fetch("/api/admin/release-ops/go-no-go-gates/\(gateId.uuidString)/checks", from: app)
    }

    func updateGoNoGoCheck(_ checkId: UUID, body: UpdateGoNoGoCheckRequest, for app: AppTag) async throws -> GoNoGoCheckRecord {
        try await patch("/api/admin/release-ops/go-no-go-checks/\(checkId.uuidString)", body: body, to: app)
    }

    func decideGoNoGo(gateId: UUID, decision: String, notes: String? = nil, decidedBy: String? = nil, for app: AppTag) async throws -> GoNoGoGateRecord {
        var path = "/api/admin/release-ops/go-no-go-gates/\(gateId.uuidString)/decide?decision=\(decision)"
        if let notes { path += "&notes=\(notes)" }
        if let decidedBy { path += "&decidedBy=\(decidedBy)" }
        return try await request(path, from: app, method: "POST", body: Data())
    }

    // Incident Rollback Triggers
    func createIncidentRollbackTrigger(_ body: CreateIncidentRollbackTriggerRequest, for app: AppTag) async throws -> IncidentRollbackTriggerRecord {
        try await post("/api/admin/release-ops/incident-rollback-triggers", body: body, to: app)
    }

    func getIncidentRollbackTriggers(for app: AppTag, take: Int = 20) async throws -> [IncidentRollbackTriggerRecord] {
        try await fetch("/api/admin/release-ops/incident-rollback-triggers?appName=\(releaseOpsAppName(for: app))&take=\(take)", from: app)
    }

    private func releaseOpsAppName(for app: AppTag) -> String {
        app == .musicTrails ? "music-trails" : "scene-trails"
    }
}

// ── Release Ops Models ───────────────────────────────────────────────────────

struct DeploymentStatusCardRecord: Codable, Identifiable {
    let id: UUID
    let appName: String
    let serviceName: String
    let environment: String
    let deployedVersion: String?
    let expectedVersion: String?
    let status: String
    let deployedBy: String?
    let notes: String?
    let createdAtUtc: Date
    let updatedAtUtc: Date?
}

struct GitHubWorkflowStatusCardRecord: Codable, Identifiable {
    let id: UUID
    let appName: String
    let workflowName: String
    let branch: String
    let status: String
    let runId: String?
    let runUrl: String?
    let triggeredBy: String?
    let isDryRun: Bool
    let createdAtUtc: Date
}

struct ReleaseVersionSnapshotRecord: Codable, Identifiable {
    let id: UUID
    let appName: String
    let apiVersion: String?
    let mobileVersion: String?
    let portalVersion: String?
    let dbSchemaVersion: String?
    let notes: String?
    let createdAtUtc: Date
}

struct PostDeploySmokeTestRecord: Codable, Identifiable {
    let id: UUID
    let appName: String
    let testName: String
    let endpointUrl: String
    let expectedHttpStatus: String
    let timeoutSeconds: Int
    let isEnabled: Bool
    let notes: String?
    let createdAtUtc: Date
}

struct PostDeploySmokeTestResultRecord: Codable, Identifiable {
    let id: UUID
    let smokeTestId: UUID
    let appName: String
    let status: String
    let actualHttpStatus: String?
    let errorMessage: String?
    let durationMs: Int?
    let dryRun: Bool
    let createdAtUtc: Date
}

struct SmokeTestRunResultRecord: Codable {
    let passed: Int
    let failed: Int
    let skipped: Int
    let dryRun: Int
    let appName: String
}

struct DatabaseMigrationVerificationRecord: Codable, Identifiable {
    let id: UUID
    let appName: String
    let status: String
    let appliedMigrationsCount: Int
    let pendingMigrationsCount: Int
    let pendingMigrationNamesJson: String
    let errorMessage: String?
    let createdAtUtc: Date
}

struct RollbackChecklistRecord: Codable, Identifiable {
    let id: UUID
    let appName: String
    let targetService: String
    let fromVersion: String
    let toVersion: String
    let reason: String
    let status: String
    let checklistMarkdown: String
    let dryRun: Bool
    let executedBy: String?
    let executedAtUtc: Date?
    let createdAtUtc: Date
}

struct ReleaseNotesDraftRecord: Codable, Identifiable {
    let id: UUID
    let appName: String
    let version: String
    let platform: String
    let notesMarkdown: String
    let status: String
    let approvedBy: String?
    let approvedAtUtc: Date?
    let createdAtUtc: Date
}

struct StoreSubmissionChecklistRecord: Codable, Identifiable {
    let id: UUID
    let appName: String
    let store: String
    let version: String
    let checklistMarkdown: String
    let status: String
    let dryRun: Bool
    let createdAtUtc: Date
}

struct GoNoGoGateRecord: Codable, Identifiable {
    let id: UUID
    let appName: String
    let releaseVersion: String
    let status: String
    let decision: String?
    let decisionNotes: String?
    let decidedBy: String?
    let decidedAtUtc: Date?
    let dryRun: Bool
    let createdAtUtc: Date
}

struct GoNoGoCheckRecord: Codable, Identifiable {
    let id: UUID
    let gateId: UUID
    let checkName: String
    let status: String
    let notes: String?
    let checkedBy: String?
    let checkedAtUtc: Date?
}

struct IncidentRollbackTriggerRecord: Codable, Identifiable {
    let id: UUID
    let appName: String
    let serviceName: String?
    let fromVersion: String?
    let triggerReason: String
    let status: String
    let dryRun: Bool
    let approvedBy: String?
    let approvedAtUtc: Date?
    let executedAtUtc: Date?
    let notes: String?
    let createdAtUtc: Date
}

// ── Release Ops Request Bodies ───────────────────────────────────────────────

struct UpsertDeploymentStatusRequest: Encodable {
    let appName: String
    let serviceName: String
    let environment: String
    let deployedVersion: String?
    let expectedVersion: String?
    let status: String
    let deployedBy: String?
    let notes: String?
}

struct CreateSmokeTestRequest: Encodable {
    let appName: String
    let testName: String
    let endpointUrl: String
    let expectedHttpStatus: String
    let timeoutSeconds: Int
    let isEnabled: Bool
    let notes: String?
}

struct GenerateRollbackChecklistRequest: Encodable {
    let appName: String
    let targetService: String
    let fromVersion: String
    let toVersion: String
    let reason: String
    let notes: String?
    let dryRun: Bool
}

struct GenerateReleaseNotesRequest: Encodable {
    let appName: String
    let version: String
    let platform: String
    let notesMarkdown: String
}

struct GenerateStoreChecklistRequest: Encodable {
    let appName: String
    let store: String
    let version: String
    let dryRun: Bool
}

struct CreateGoNoGoGateRequest: Encodable {
    let appName: String
    let releaseVersion: String
    let dryRun: Bool
}

struct UpdateGoNoGoCheckRequest: Encodable {
    let status: String
    let notes: String?
    let checkedBy: String?
}

struct CreateIncidentRollbackTriggerRequest: Encodable {
    let appName: String
    let serviceName: String?
    let fromVersion: String?
    let triggerReason: String
    let dryRun: Bool
}

// ── Release Execution / Evidence API ─────────────────────────────────────────

extension APIClient {
    func listDeploymentPlans(for app: AppTag) async throws -> [DeploymentExecutionPlanRecord] {
        try await fetch("/api/admin/release-execution/plans?appName=\(releaseExecutionAppName(for: app))", from: app)
    }

    func createDeploymentPlan(_ body: CreateDeploymentPlanRequest, for app: AppTag) async throws -> DeploymentExecutionPlanRecord {
        try await post("/api/admin/release-execution/plans", body: body, to: app)
    }

    func getDeploymentPlan(_ id: UUID, for app: AppTag) async throws -> DeploymentExecutionPlanDetailRecord {
        try await fetch("/api/admin/release-execution/plans/\(id.uuidString)", from: app)
    }

    func approveDeploymentPlan(_ id: UUID, _ body: ApproveDeploymentPlanRequest, for app: AppTag) async throws -> DeploymentExecutionPlanRecord {
        try await post("/api/admin/release-execution/plans/\(id.uuidString)/approve", body: body, to: app)
    }

    func dryRunDeploymentPlan(_ id: UUID, triggeredBy: String = "console", for app: AppTag) async throws -> DeploymentExecutionRunRecord {
        try await request("/api/admin/release-execution/plans/\(id.uuidString)/dry-run?triggeredBy=\(triggeredBy)", from: app, method: "POST", body: Data())
    }

    func executeDeploymentPlan(_ id: UUID, confirmation: ExecuteDeploymentPlanRequest, for app: AppTag) async throws -> DeploymentExecutionRunRecord {
        try await post("/api/admin/release-execution/plans/\(id.uuidString)/execute", body: confirmation, to: app)
    }

    func cancelDeploymentPlan(_ id: UUID, for app: AppTag) async throws -> DeploymentExecutionPlanRecord {
        try await request("/api/admin/release-execution/plans/\(id.uuidString)/cancel", from: app, method: "POST", body: Data())
    }

    func listDeploymentRuns(for app: AppTag) async throws -> [DeploymentExecutionRunRecord] {
        try await fetch("/api/admin/release-execution/runs?appName=\(releaseExecutionAppName(for: app))", from: app)
    }

    func getDeploymentRun(_ id: UUID, for app: AppTag) async throws -> DeploymentExecutionRunRecord {
        try await fetch("/api/admin/release-execution/runs/\(id.uuidString)", from: app)
    }

    func pinDeploymentArtifact(_ body: PinDeploymentArtifactRequest, for app: AppTag) async throws -> DeploymentArtifactPinRecord {
        try await post("/api/admin/release-execution/artifacts/pin", body: body, to: app)
    }

    func listArtifactPins(for app: AppTag) async throws -> [DeploymentArtifactPinRecord] {
        try await fetch("/api/admin/release-execution/artifacts?appName=\(releaseExecutionAppName(for: app))", from: app)
    }

    func captureContainerDigest(_ body: CaptureContainerDigestRequest, for app: AppTag) async throws -> ContainerImageDigestRecord {
        try await post("/api/admin/release-execution/container-digests/capture", body: body, to: app)
    }

    func listContainerDigests(for app: AppTag) async throws -> [ContainerImageDigestRecord] {
        try await fetch("/api/admin/release-execution/container-digests?appName=\(releaseExecutionAppName(for: app))", from: app)
    }

    func createReleaseApproval(_ body: CreateReleaseApprovalRequest, for app: AppTag) async throws -> ReleaseApprovalSignatureRecord {
        try await post("/api/admin/release-execution/approvals", body: body, to: app)
    }

    func listReleaseApprovals(for app: AppTag) async throws -> [ReleaseApprovalSignatureRecord] {
        try await fetch("/api/admin/release-execution/approvals?appName=\(releaseExecutionAppName(for: app))", from: app)
    }

    func startObservationWindow(_ body: StartObservationWindowRequest, for app: AppTag) async throws -> PostDeployObservationWindowRecord {
        try await post("/api/admin/release-execution/observation-windows/start", body: body, to: app)
    }

    func listObservationWindows(for app: AppTag) async throws -> [PostDeployObservationWindowRecord] {
        try await fetch("/api/admin/release-execution/observation-windows?appName=\(releaseExecutionAppName(for: app))", from: app)
    }

    func getObservationWindow(_ id: UUID, for app: AppTag) async throws -> PostDeployObservationWindowRecord {
        try await fetch("/api/admin/release-execution/observation-windows/\(id.uuidString)", from: app)
    }

    func captureObservationSnapshot(_ id: UUID, for app: AppTag) async throws -> PostDeployObservationSnapshotRecord {
        try await request("/api/admin/release-execution/observation-windows/\(id.uuidString)/snapshot", from: app, method: "POST", body: Data())
    }

    func generateReleaseEvidencePacket(_ body: GenerateEvidencePacketRequest, for app: AppTag) async throws -> ReleaseEvidencePacketRecord {
        try await post("/api/admin/release-execution/evidence/release/generate", body: body, to: app)
    }

    func generateStoreSubmissionEvidencePacket(_ body: GenerateEvidencePacketRequest, for app: AppTag) async throws -> ReleaseEvidencePacketRecord {
        try await post("/api/admin/release-execution/evidence/store-submission/generate", body: body, to: app)
    }

    func generateRollbackEvidencePacket(_ body: GenerateEvidencePacketRequest, for app: AppTag) async throws -> ReleaseEvidencePacketRecord {
        try await post("/api/admin/release-execution/evidence/rollback/generate", body: body, to: app)
    }

    func generateProductionLaunchEvidencePacket(_ body: GenerateEvidencePacketRequest, for app: AppTag) async throws -> ReleaseEvidencePacketRecord {
        try await post("/api/admin/release-execution/evidence/production-launch/generate", body: body, to: app)
    }

    func listEvidencePackets(for app: AppTag) async throws -> [ReleaseEvidencePacketRecord] {
        try await fetch("/api/admin/release-execution/evidence-packets?appName=\(releaseExecutionAppName(for: app))", from: app)
    }

    func getEvidencePacket(_ id: UUID, for app: AppTag) async throws -> ReleaseEvidencePacketRecord {
        try await fetch("/api/admin/release-execution/evidence-packets/\(id.uuidString)", from: app)
    }

    func getEvidencePacketMarkdown(_ id: UUID, for app: AppTag) async throws -> String {
        let data = try await requestData("/api/admin/release-execution/evidence-packets/\(id.uuidString)/markdown", from: app, method: "GET", body: nil)
        return String(data: data, encoding: .utf8) ?? ""
    }

    func finalizeEvidencePacket(_ id: UUID, for app: AppTag) async throws -> ReleaseEvidencePacketRecord {
        try await request("/api/admin/release-execution/evidence-packets/\(id.uuidString)/finalize", from: app, method: "POST", body: Data())
    }

    func generateProductionLaunchArchive(_ body: GenerateLaunchArchiveRequest, for app: AppTag) async throws -> ProductionLaunchArchiveRecord {
        try await post("/api/admin/release-execution/production-launch-archive/generate", body: body, to: app)
    }

    func getProductionLaunchArchive(for app: AppTag) async throws -> [ProductionLaunchArchiveRecord] {
        try await fetch("/api/admin/release-execution/production-launch-archive?appName=\(releaseExecutionAppName(for: app))", from: app)
    }

    private func releaseExecutionAppName(for app: AppTag) -> String {
        app == .musicTrails ? "music-trails" : "scene-trails"
    }
}

struct DeploymentExecutionPlanRecord: Codable, Identifiable {
    let id: UUID
    let appName: String
    let environmentName: String
    let releaseVersion: String
    let targetComponents: String
    let status: String
    let dryRun: Bool
    let requiresApproval: Bool
    let createdAtUtc: Date
    let approvedAtUtc: Date?
    let executedAtUtc: Date?
    let completedAtUtc: Date?
    let createdBy: String?
    let approvedBy: String?
}

struct DeploymentExecutionPlanDetailRecord: Codable {
    let plan: DeploymentExecutionPlanRecord
    let steps: [DeploymentExecutionStepRecord]
    let execution: ExecutionBlockedRecord
    let previews: [DeploymentCommandPreviewRecord]
}

struct DeploymentExecutionStepRecord: Codable, Identifiable {
    let id: UUID
    let planId: UUID
    let stepName: String
    let stepType: String
    let componentName: String
    let commandPreview: String?
    let status: String
    let sortOrder: Int
    let message: String?
}

struct DeploymentExecutionRunRecord: Codable, Identifiable {
    let id: UUID
    let planId: UUID
    let appName: String
    let environmentName: String
    let releaseVersion: String
    let status: String
    let startedAtUtc: Date
    let completedAtUtc: Date?
    let triggeredBy: String
    let dryRun: Bool
    let outputSummary: String
    let errorSummary: String?
}

struct DeploymentCommandPreviewRecord: Codable, Hashable {
    let stepName: String
    let stepType: String
    let componentName: String
    let command: String
    let dryRun: Bool
}

struct ExecutionBlockedRecord: Codable, Hashable {
    let blocked: Bool
    let reason: String
    let dryRunMode: Bool
    let executionEnabled: Bool
    let approvalRequired: Bool
}

struct DeploymentArtifactPinRecord: Codable, Identifiable {
    let id: UUID
    let appName: String
    let componentName: String
    let artifactType: String
    let version: String
    let commitSha: String?
    let artifactUri: String?
    let digest: String?
    let buildNumber: String?
    let pinnedAtUtc: Date
    let pinnedBy: String?
}

struct ContainerImageDigestRecord: Codable, Identifiable {
    let id: UUID
    let appName: String
    let componentName: String
    let registry: String
    let repository: String
    let tag: String
    let digest: String
    let commitSha: String?
    let capturedAtUtc: Date
}

struct ReleaseApprovalSignatureRecord: Codable, Identifiable {
    let id: UUID
    let appName: String
    let releaseVersion: String
    let environmentName: String
    let approvalType: String
    let approvedBy: String
    let approvedAtUtc: Date
    let decision: String
    let notes: String?
    let evidencePacketId: UUID?
}

struct PostDeployObservationWindowRecord: Codable, Identifiable {
    let id: UUID
    let appName: String
    let releaseVersion: String
    let environmentName: String
    let startedAtUtc: Date
    let endsAtUtc: Date
    let status: String
    let summary: String
    let createdBy: String?
}

struct PostDeployObservationSnapshotRecord: Codable, Identifiable {
    let id: UUID
    let observationWindowId: UUID
    let capturedAtUtc: Date
    let status: String
}

struct ReleaseEvidencePacketRecord: Codable, Identifiable {
    let id: UUID
    let appName: String
    let releaseVersion: String
    let environmentName: String
    let packetType: String
    let status: String
    let markdown: String
    let jsonSummary: String
    let createdAtUtc: Date
    let finalizedAtUtc: Date?
    let createdBy: String?
}

struct ProductionLaunchArchiveRecord: Codable, Identifiable {
    let id: UUID
    let appName: String
    let launchVersion: String
    let environmentName: String
    let releaseEvidencePacketId: UUID?
    let storeSubmissionEvidencePacketId: UUID?
    let rollbackEvidencePacketId: UUID?
    let archiveStatus: String
    let createdAtUtc: Date
    let archivedAtUtc: Date?
    let archivePath: String?
}

struct CreateDeploymentPlanRequest: Encodable {
    let appName: String
    let environmentName: String
    let releaseVersion: String
    let targetComponents: String
    let dryRun: Bool
    let requiresApproval: Bool
    let createdBy: String?
}

struct ApproveDeploymentPlanRequest: Encodable {
    let approvedBy: String
    let notes: String?
}

struct ExecuteDeploymentPlanRequest: Encodable {
    let triggeredBy: String
    let confirmationPhrase: String
}

struct PinDeploymentArtifactRequest: Encodable {
    let appName: String
    let componentName: String
    let artifactType: String
    let version: String
    let commitSha: String?
    let artifactUri: String?
    let digest: String?
    let buildNumber: String?
    let pinnedBy: String?
}

struct CaptureContainerDigestRequest: Encodable {
    let appName: String
    let componentName: String
    let registry: String
    let repository: String
    let tag: String
    let digest: String
    let commitSha: String?
}

struct CreateReleaseApprovalRequest: Encodable {
    let appName: String
    let releaseVersion: String
    let environmentName: String
    let approvalType: String
    let approvedBy: String
    let decision: String
    let notes: String?
    let evidencePacketId: UUID?
}

struct StartObservationWindowRequest: Encodable {
    let appName: String
    let releaseVersion: String
    let environmentName: String
    let observationWindowMinutes: Int
    let createdBy: String?
}

struct GenerateEvidencePacketRequest: Encodable {
    let appName: String
    let releaseVersion: String
    let environmentName: String
    let packetType: String
    let createdBy: String?
}

struct GenerateLaunchArchiveRequest: Encodable {
    let appName: String
    let launchVersion: String
    let environmentName: String
    let releaseEvidencePacketId: UUID?
    let storeSubmissionEvidencePacketId: UUID?
    let rollbackEvidencePacketId: UUID?
}

// ── Launch Ops API ───────────────────────────────────────────────────────────

extension APIClient {
    func getLaunchCommandCenter(for app: AppTag, version: String) async throws -> LaunchCommandCenterSummaryRecord {
        try await fetch("/api/admin/launch-ops/command-center?appName=\(launchOpsAppName(for: app))&launchVersion=\(version)", from: app)
    }

    func getLaunchTimeline(for app: AppTag, version: String) async throws -> [LaunchTimelineEventRecord] {
        try await fetch("/api/admin/launch-ops/timeline?appName=\(launchOpsAppName(for: app))&launchVersion=\(version)", from: app)
    }

    func addLaunchTimelineNote(_ body: LaunchTimelineNoteRequest, for app: AppTag) async throws -> LaunchTimelineEventRecord {
        try await post("/api/admin/launch-ops/timeline/manual-note", body: body, to: app)
    }

    func getStoreReviewStatus(for app: AppTag) async throws -> [StoreReviewStatusCardRecord] {
        try await fetch("/api/admin/launch-ops/store-status?appName=\(launchOpsAppName(for: app))", from: app)
    }

    func updateStoreReviewStatus(_ body: StoreReviewStatusUpdateRequest, for app: AppTag) async throws -> StoreReviewStatusCardRecord {
        try await post("/api/admin/launch-ops/store-status/manual-update", body: body, to: app)
    }

    func getBetaTestingStatus(for app: AppTag) async throws -> [BetaTestingStatusCardRecord] {
        try await fetch("/api/admin/launch-ops/beta-testing?appName=\(launchOpsAppName(for: app))", from: app)
    }

    func updateBetaTestingStatus(_ body: BetaTestingStatusUpdateRequest, for app: AppTag) async throws -> BetaTestingStatusCardRecord {
        try await post("/api/admin/launch-ops/beta-testing/manual-update", body: body, to: app)
    }

    func getStagedRolloutStatus(for app: AppTag) async throws -> [StagedRolloutStatusRecord] {
        try await fetch("/api/admin/launch-ops/rollout?appName=\(launchOpsAppName(for: app))", from: app)
    }

    func requestRolloutChange(_ body: RolloutChangeRequestBody, for app: AppTag) async throws -> StagedRolloutStatusRecord {
        try await post("/api/admin/launch-ops/rollout/request-change", body: body, to: app)
    }

    func approveRolloutChange(_ body: RolloutApprovalRequestBody, for app: AppTag) async throws -> StagedRolloutStatusRecord {
        try await post("/api/admin/launch-ops/rollout/approve-change", body: body, to: app)
    }

    func getLaunchChecklist(for app: AppTag, version: String) async throws -> LaunchChecklistResponseRecord {
        try await fetch("/api/admin/launch-ops/checklist?appName=\(launchOpsAppName(for: app))&launchVersion=\(version)", from: app)
    }

    func generateLaunchChecklist(_ body: GenerateLaunchChecklistRequestBody, for app: AppTag) async throws -> LaunchChecklistRecord {
        try await post("/api/admin/launch-ops/checklist/generate", body: body, to: app)
    }

    func updateLaunchChecklistItem(_ id: UUID, body: UpdateLaunchChecklistItemRequestBody, for app: AppTag) async throws -> LaunchChecklistItemRecord {
        try await patch("/api/admin/launch-ops/checklist/items/\(id.uuidString)", body: body, to: app)
    }

    func lockLaunchChecklist(_ id: UUID, body: LockLaunchChecklistRequestBody, for app: AppTag) async throws -> LaunchChecklistRecord {
        try await post("/api/admin/launch-ops/checklist/\(id.uuidString)/lock", body: body, to: app)
    }

    func getIncidentBridgeNotes(for app: AppTag, version: String) async throws -> [IncidentBridgeNoteRecord] {
        try await fetch("/api/admin/launch-ops/incident-bridge?appName=\(launchOpsAppName(for: app))&launchVersion=\(version)", from: app)
    }

    func addIncidentBridgeNote(_ body: IncidentBridgeNoteRequestBody, for app: AppTag) async throws -> IncidentBridgeNoteRecord {
        try await post("/api/admin/launch-ops/incident-bridge/notes", body: body, to: app)
    }

    func getSupportStaffing(for app: AppTag, version: String) async throws -> [SupportStaffingShiftRecord] {
        try await fetch("/api/admin/launch-ops/support-staffing?appName=\(launchOpsAppName(for: app))&launchVersion=\(version)", from: app)
    }

    func createSupportStaffingShift(_ body: SupportStaffingShiftRequestBody, for app: AppTag) async throws -> SupportStaffingShiftRecord {
        try await post("/api/admin/launch-ops/support-staffing/shifts", body: body, to: app)
    }

    func getMarketingReadiness(for app: AppTag, version: String) async throws -> [MarketingReadinessCardRecord] {
        try await fetch("/api/admin/launch-ops/marketing-readiness?appName=\(launchOpsAppName(for: app))&launchVersion=\(version)", from: app)
    }

    func createMarketingReadinessCard(_ body: MarketingReadinessCardRequestBody, for app: AppTag) async throws -> MarketingReadinessCardRecord {
        try await post("/api/admin/launch-ops/marketing-readiness/cards", body: body, to: app)
    }

    func updateMarketingReadinessCard(_ id: UUID, body: MarketingReadinessUpdateRequestBody, for app: AppTag) async throws -> MarketingReadinessCardRecord {
        try await patch("/api/admin/launch-ops/marketing-readiness/cards/\(id.uuidString)", body: body, to: app)
    }

    func generatePostLaunchReview(_ body: GeneratePostLaunchReviewRequestBody, for app: AppTag) async throws -> PostLaunchReviewDashboardRecord {
        try await post("/api/admin/launch-ops/post-launch-review/generate", body: body, to: app)
    }

    func listPostLaunchReviews(for app: AppTag, version: String) async throws -> [PostLaunchReviewDashboardRecord] {
        try await fetch("/api/admin/launch-ops/post-launch-review?appName=\(launchOpsAppName(for: app))&launchVersion=\(version)", from: app)
    }

    func generateFounderDigest(_ body: GenerateFounderDigestRequestBody, for app: AppTag) async throws -> FounderOperatorLaunchDigestRecord {
        try await post("/api/admin/launch-ops/founder-digest/generate", body: body, to: app)
    }

    func listFounderDigests(for app: AppTag, version: String) async throws -> [FounderOperatorLaunchDigestRecord] {
        try await fetch("/api/admin/launch-ops/founder-digests?appName=\(launchOpsAppName(for: app))&launchVersion=\(version)", from: app)
    }

    private func launchOpsAppName(for app: AppTag) -> String {
        app == .musicTrails ? "music-trails" : "scene-trails"
    }
}

struct LaunchCommandCenterSummaryRecord: Codable, Identifiable { let id: UUID; let appName: String; let environmentName: String; let launchVersion: String; let launchStatus: String; let goNoGoStatus: String; let storeStatusSummary: String; let rolloutPercentage: Int; let activeIncidentCount: Int; let criticalSupportTicketCount: Int; let backupFreshnessStatus: String; let smokeTestStatus: String; let observationWindowStatus: String; let marketingReadinessStatus: String; let supportStaffingStatus: String; let lastUpdatedAtUtc: Date }
struct LaunchTimelineEventRecord: Codable, Identifiable { let id: UUID; let appName: String; let launchVersion: String; let eventType: String; let severity: String; let title: String; let description: String; let source: String; let createdAtUtc: Date; let createdBy: String? }
struct StoreReviewStatusCardRecord: Codable, Identifiable { let id: UUID; let appName: String; let store: String; let version: String; let buildNumber: String?; let status: String; let reviewNotes: String?; let rejectionReason: String?; let lastCheckedAtUtc: Date?; let storeUrl: String?; let dryRun: Bool }
struct BetaTestingStatusCardRecord: Codable, Identifiable { let id: UUID; let appName: String; let platform: String; let version: String; let buildNumber: String; let testerCount: Int?; let activeTesterCount: Int?; let feedbackCount: Int?; let crashCount: Int?; let status: String; let lastCheckedAtUtc: Date? }
struct StagedRolloutStatusRecord: Codable, Identifiable { let id: UUID; let appName: String; let store: String; let version: String; let currentPercentage: Int; let targetPercentage: Int?; let status: String; let requiresApproval: Bool; let dryRun: Bool }
struct LaunchChecklistRecord: Codable, Identifiable { let id: UUID; let appName: String; let launchVersion: String; let status: String; let lockedAtUtc: Date?; let lockedBy: String?; let createdAtUtc: Date; let updatedAtUtc: Date? }
struct LaunchChecklistItemRecord: Codable, Identifiable { let id: UUID; let checklistId: UUID; let category: String; let title: String; let description: String?; let isRequired: Bool; let status: String; let evidenceUrl: String?; let completedAtUtc: Date?; let completedBy: String?; let sortOrder: Int }
struct LaunchChecklistResponseRecord: Codable { let checklist: LaunchChecklistRecord?; let items: [LaunchChecklistItemRecord] }
struct IncidentBridgeNoteRecord: Codable, Identifiable { let id: UUID; let appName: String; let launchVersion: String; let incidentKey: String?; let severity: String; let title: String; let noteMarkdown: String; let createdAtUtc: Date; let createdBy: String? }
struct SupportStaffingShiftRecord: Codable, Identifiable { let id: UUID; let appName: String; let launchVersion: String; let staffName: String; let staffRole: String; let contactMethod: String; let shiftStartUtc: Date; let shiftEndUtc: Date; let backupContact: String?; let status: String }
struct MarketingReadinessCardRecord: Codable, Identifiable { let id: UUID; let appName: String; let launchVersion: String; let channel: String; let status: String; let owner: String?; let url: String?; let notes: String?; let lastUpdatedAtUtc: Date }
struct PostLaunchReviewDashboardRecord: Codable, Identifiable { let id: UUID; let appName: String; let launchVersion: String; let window: String; let supportTicketCount: Int; let criticalTicketCount: Int; let bugReportCount: Int; let uptimeSummary: String; let incidentSummary: String; let recommendedActionsMarkdown: String; let createdAtUtc: Date }
struct FounderOperatorLaunchDigestRecord: Codable, Identifiable { let id: UUID; let appName: String; let launchVersion: String; let summaryMarkdown: String; let winsMarkdown: String?; let risksMarkdown: String?; let actionItemsMarkdown: String?; let createdAtUtc: Date }

struct LaunchTimelineNoteRequest: Encodable { let appName: String; let launchVersion: String; let title: String; let description: String; let severity: String; let createdBy: String? }
struct StoreReviewStatusUpdateRequest: Encodable { let appName: String; let store: String; let version: String; let buildNumber: String?; let status: String; let reviewNotes: String?; let rejectionReason: String?; let storeUrl: String?; let dryRun: Bool }
struct BetaTestingStatusUpdateRequest: Encodable { let appName: String; let platform: String; let version: String; let buildNumber: String; let testerCount: Int?; let activeTesterCount: Int?; let feedbackCount: Int?; let crashCount: Int?; let status: String }
struct RolloutChangeRequestBody: Encodable { let appName: String; let store: String; let version: String; let targetPercentage: Int; let requestedBy: String?; let notes: String? }
struct RolloutApprovalRequestBody: Encodable { let appName: String; let store: String; let version: String; let approvedBy: String; let notes: String? }
struct GenerateLaunchChecklistRequestBody: Encodable { let appName: String; let launchVersion: String }
struct UpdateLaunchChecklistItemRequestBody: Encodable { let status: String; let evidenceUrl: String?; let completedBy: String?; let description: String? }
struct LockLaunchChecklistRequestBody: Encodable { let lockedBy: String; let approvalNotes: String }
struct IncidentBridgeNoteRequestBody: Encodable { let appName: String; let launchVersion: String; let incidentKey: String?; let severity: String; let title: String; let noteMarkdown: String; let createdBy: String?; let relatedAlertId: UUID?; let relatedTicketId: UUID? }
struct SupportStaffingShiftRequestBody: Encodable { let appName: String; let launchVersion: String; let staffName: String; let staffRole: String; let contactMethod: String; let shiftStartUtc: Date; let shiftEndUtc: Date; let backupContact: String? }
struct MarketingReadinessCardRequestBody: Encodable { let appName: String; let launchVersion: String; let channel: String; let status: String; let owner: String?; let url: String?; let notes: String? }
struct MarketingReadinessUpdateRequestBody: Encodable { let status: String; let owner: String?; let url: String?; let notes: String? }
struct GeneratePostLaunchReviewRequestBody: Encodable { let appName: String; let launchVersion: String; let window: String }
struct GenerateFounderDigestRequestBody: Encodable { let appName: String; let launchVersion: String }

// ── Launch Music (api/admin/launch/music/) ────────────────────────────────────

extension APIClient {
    func getMusicLaunchSummary(version: String? = nil) async throws -> LaunchCommandCenterSummaryRecord {
        var path = "/api/admin/launch/music/summary"
        if let v = version { path += "?launchVersion=\(v)" }
        return try await fetch(path, from: .musicTrails)
    }

    func listMusicLaunchTimeline(version: String, take: Int = 100) async throws -> [LaunchTimelineEventRecord] {
        try await fetch("/api/admin/launch/music/timeline?launchVersion=\(version)&take=\(take)", from: .musicTrails)
    }

    func addMusicLaunchTimelineNote(_ body: LaunchTimelineNoteRequest) async throws -> LaunchTimelineEventRecord {
        try await post("/api/admin/launch/music/timeline/manual-note", body: body, to: .musicTrails)
    }

    func getMusicStoreStatus() async throws -> [StoreReviewStatusCardRecord] {
        try await fetch("/api/admin/launch/music/store-status", from: .musicTrails)
    }

    func updateMusicStoreStatus(_ body: StoreReviewStatusUpdateRequest) async throws -> StoreReviewStatusCardRecord {
        try await post("/api/admin/launch/music/store-status/manual-update", body: body, to: .musicTrails)
    }

    func getMusicBetaTestingStatus() async throws -> [BetaTestingStatusCardRecord] {
        try await fetch("/api/admin/launch/music/beta-testing", from: .musicTrails)
    }

    func updateMusicBetaTestingStatus(_ body: BetaTestingStatusUpdateRequest) async throws -> BetaTestingStatusCardRecord {
        try await post("/api/admin/launch/music/beta-testing/manual-update", body: body, to: .musicTrails)
    }

    func getMusicRolloutStatus() async throws -> [StagedRolloutStatusRecord] {
        try await fetch("/api/admin/launch/music/rollout", from: .musicTrails)
    }

    func updateMusicRolloutStatus(_ body: RolloutChangeRequestBody) async throws -> StagedRolloutStatusRecord {
        try await post("/api/admin/launch/music/rollout/manual-update", body: body, to: .musicTrails)
    }

    func getMusicLaunchChecklist(version: String) async throws -> LaunchChecklistResponseRecord {
        try await fetch("/api/admin/launch/music/checklist?launchVersion=\(version)", from: .musicTrails)
    }

    func generateMusicLaunchChecklist(_ body: GenerateLaunchChecklistRequestBody) async throws -> LaunchChecklistRecord {
        try await post("/api/admin/launch/music/checklist/generate", body: body, to: .musicTrails)
    }

    func updateMusicLaunchChecklistItem(_ id: UUID, body: UpdateLaunchChecklistItemRequestBody) async throws -> LaunchChecklistItemRecord {
        try await patch("/api/admin/launch/music/checklist/items/\(id.uuidString)", body: body, to: .musicTrails)
    }

    func lockMusicLaunchChecklist(_ id: UUID, body: LockLaunchChecklistRequestBody) async throws -> LaunchChecklistRecord {
        try await post("/api/admin/launch/music/checklist/\(id.uuidString)/lock", body: body, to: .musicTrails)
    }

    func listMusicLaunchIncidents(version: String, take: Int = 50) async throws -> [IncidentBridgeNoteRecord] {
        try await fetch("/api/admin/launch/music/incidents?launchVersion=\(version)&take=\(take)", from: .musicTrails)
    }

    func createMusicLaunchIncident(_ body: IncidentBridgeNoteRequestBody) async throws -> IncidentBridgeNoteRecord {
        try await post("/api/admin/launch/music/incidents", body: body, to: .musicTrails)
    }

    func captureMusicReliabilitySnapshot(releaseVersion: String = "unknown") async throws -> PostLaunchReliabilitySnapshotRecord {
        struct Empty: Encodable {}
        return try await post("/api/admin/launch/music/reliability-snapshots/capture?releaseVersion=\(releaseVersion)", body: Empty(), to: .musicTrails)
    }

    func listMusicReliabilitySnapshots(take: Int = 20) async throws -> [PostLaunchReliabilitySnapshotRecord] {
        try await fetch("/api/admin/launch/music/reliability-snapshots?take=\(take)", from: .musicTrails)
    }

    func generateMusicPostLaunchReview(_ body: GeneratePostLaunchReviewRequestBody) async throws -> PostLaunchReviewDashboardRecord {
        try await post("/api/admin/launch/music/post-launch-review/generate", body: body, to: .musicTrails)
    }

    func listMusicPostLaunchReviews(version: String) async throws -> [PostLaunchReviewDashboardRecord] {
        try await fetch("/api/admin/launch/music/post-launch-review?launchVersion=\(version)", from: .musicTrails)
    }

    func getMusicPostLaunchReview(_ id: UUID, version: String) async throws -> PostLaunchReviewDashboardRecord {
        try await fetch("/api/admin/launch/music/post-launch-review/\(id.uuidString)?launchVersion=\(version)", from: .musicTrails)
    }
}

struct PostLaunchReliabilitySnapshotRecord: Codable, Identifiable {
    let id: UUID
    let appName: String
    let releaseVersion: String
    let capturedAtUtc: Date
    let status: String
    let healthSummaryJson: String?
    let uptimeKumaSummaryJson: String?
    let prometheusSummaryJson: String?
    let lokiErrorSummaryJson: String?
    let supportTicketSummaryJson: String?
    let billingIssueSummaryJson: String?
}

// ── Post-Launch Optimization API ────────────────────────────────────────────

extension APIClient {
    func getPostLaunchDashboard(for app: AppTag, version: String) async throws -> PostLaunchOptimizationDashboardRecord {
        try await fetch("/api/admin/post-launch/dashboard?appName=\(postLaunchAppName(for: app))&launchVersion=\(version)", from: app)
    }

    func getCohortAnalytics(for app: AppTag) async throws -> [CohortAnalyticsSummaryRecord] {
        try await fetch("/api/admin/post-launch/cohorts?appName=\(postLaunchAppName(for: app))", from: app)
    }

    func getActivationFunnel(for app: AppTag) async throws -> ActivationFunnelSummaryRecord {
        try await fetch("/api/admin/post-launch/activation-funnel?appName=\(postLaunchAppName(for: app))", from: app)
    }

    func getRetentionDashboard(for app: AppTag) async throws -> RetentionDashboardSummaryRecord {
        try await fetch("/api/admin/post-launch/retention?appName=\(postLaunchAppName(for: app))", from: app)
    }

    func getConversionAnalytics(for app: AppTag) async throws -> ConversionAnalyticsSummaryRecord {
        try await fetch("/api/admin/post-launch/conversion?appName=\(postLaunchAppName(for: app))", from: app)
    }

    func getSubscriptionAnalytics(for app: AppTag) async throws -> SubscriptionAnalyticsSummaryRecord {
        try await fetch("/api/admin/post-launch/subscriptions?appName=\(postLaunchAppName(for: app))", from: app)
    }

    func getFeatureUsage(for app: AppTag) async throws -> [FeatureUsageSummaryRecord] {
        try await fetch("/api/admin/post-launch/features?appName=\(postLaunchAppName(for: app))", from: app)
    }

    func getSupportTrends(for app: AppTag) async throws -> SupportTrendSummaryRecord {
        try await fetch("/api/admin/post-launch/support-trends?appName=\(postLaunchAppName(for: app))", from: app)
    }

    func getCrashErrorThemes(for app: AppTag) async throws -> [CrashErrorThemeSummaryRecord] {
        try await fetch("/api/admin/post-launch/crash-error-themes?appName=\(postLaunchAppName(for: app))", from: app)
    }

    func getPerformanceBudgetReview(for app: AppTag) async throws -> [PerformanceBudgetReviewRecord] {
        try await fetch("/api/admin/post-launch/performance-budget?appName=\(postLaunchAppName(for: app))", from: app)
    }

    func getCostMonitoring(for app: AppTag) async throws -> CostMonitoringSummaryRecord {
        try await fetch("/api/admin/post-launch/costs?appName=\(postLaunchAppName(for: app))", from: app)
    }

    func getCapacityPlanning(for app: AppTag) async throws -> ServerCapacityPlanningSummaryRecord {
        try await fetch("/api/admin/post-launch/capacity-planning?appName=\(postLaunchAppName(for: app))", from: app)
    }

    func getStoreReviewTrends(for app: AppTag) async throws -> [StoreReviewTrendSummaryRecord] {
        try await fetch("/api/admin/post-launch/store-review-trends?appName=\(postLaunchAppName(for: app))", from: app)
    }

    func listRoadmapFeedback(for app: AppTag) async throws -> [RoadmapFeedbackItemRecord] {
        try await fetch("/api/admin/post-launch/roadmap-feedback?appName=\(postLaunchAppName(for: app))", from: app)
    }

    func createRoadmapFeedback(_ body: CreateRoadmapFeedbackRequestBody, for app: AppTag) async throws -> RoadmapFeedbackItemRecord {
        try await post("/api/admin/post-launch/roadmap-feedback", body: body, to: app)
    }

    func updateRoadmapFeedback(_ id: UUID, body: UpdateRoadmapFeedbackRequestBody, for app: AppTag) async throws -> RoadmapFeedbackItemRecord {
        try await patch("/api/admin/post-launch/roadmap-feedback/\(id.uuidString)", body: body, to: app)
    }

    func generatePostLaunchRecommendations(_ body: GeneratePostLaunchRecommendationsRequestBody, for app: AppTag) async throws -> [PostLaunchRecommendationRecord] {
        try await post("/api/admin/post-launch/recommendations/generate", body: body, to: app)
    }

    func listPostLaunchRecommendations(for app: AppTag, version: String) async throws -> [PostLaunchRecommendationRecord] {
        try await fetch("/api/admin/post-launch/recommendations?appName=\(postLaunchAppName(for: app))&launchVersion=\(version)", from: app)
    }

    func generate30DayRetrospective(_ body: Generate30DayRetrospectiveRequestBody, for app: AppTag) async throws -> LaunchRetrospective30DayRecord {
        try await post("/api/admin/post-launch/retrospective-30d/generate", body: body, to: app)
    }

    func get30DayRetrospective(for app: AppTag, version: String) async throws -> [LaunchRetrospective30DayRecord] {
        try await fetch("/api/admin/post-launch/retrospective-30d?appName=\(postLaunchAppName(for: app))&launchVersion=\(version)", from: app)
    }

    private func postLaunchAppName(for app: AppTag) -> String {
        app == .musicTrails ? "music-trails" : "scene-trails"
    }
}

struct PostLaunchOptimizationDashboardRecord: Codable, Identifiable { let id: UUID; let appName: String; let launchVersion: String; let windowStartUtc: Date; let windowEndUtc: Date; let activationRate: Decimal; let retentionSummary: String; let conversionSummary: String; let supportTrendSummary: String; let reliabilitySummary: String; let costSummary: String; let capacitySummary: String; let storeReviewSummary: String; let topRecommendations: String; let createdAtUtc: Date }
struct CohortAnalyticsSummaryRecord: Codable, Identifiable { let id: UUID; let appName: String; let cohortKey: String; let cohortStartUtc: Date; let cohortEndUtc: Date; let signupCount: Int; let activatedCount: Int; let retainedDay1Count: Int; let retainedDay7Count: Int; let retainedDay30Count: Int; let conversionCount: Int; let createdAtUtc: Date }
struct ActivationFunnelSummaryRecord: Codable, Identifiable { let id: UUID; let appName: String; let windowStartUtc: Date; let windowEndUtc: Date; let signupCount: Int; let emailVerifiedCount: Int; let profileStartedCount: Int; let profileCompletedCount: Int; let firstSearchCount: Int; let firstMessageCount: Int; let firstCircleJoinCount: Int?; let firstEventActionCount: Int?; let activatedCount: Int; let dropoffSummaryJson: String; let createdAtUtc: Date }
struct RetentionDashboardSummaryRecord: Codable, Identifiable { let id: UUID; let appName: String; let windowStartUtc: Date; let windowEndUtc: Date; let day1RetentionPercent: Decimal; let day7RetentionPercent: Decimal; let day30RetentionPercent: Decimal; let weeklyActiveUsers: Int; let monthlyActiveUsers: Int; let returningUserCount: Int; let churnRiskCount: Int?; let createdAtUtc: Date }
struct ConversionAnalyticsSummaryRecord: Codable, Identifiable { let id: UUID; let appName: String; let windowStartUtc: Date; let windowEndUtc: Date; let trialStartedCount: Int; let trialExpiredCount: Int; let trialConvertedCount: Int; let paidSubscriptionStartedCount: Int; let cancelledSubscriptionCount: Int; let conversionRatePercent: Decimal; let churnRatePercent: Decimal; let revenueEstimateUsd: Decimal?; let createdAtUtc: Date }
typealias SubscriptionAnalyticsSummaryRecord = ConversionAnalyticsSummaryRecord
struct FeatureUsageSummaryRecord: Codable, Identifiable { let id: UUID; let appName: String; let featureKey: String; let featureName: String; let usageCount: Int; let uniqueUserCount: Int; let adoptionPercent: Decimal?; let windowStartUtc: Date; let windowEndUtc: Date; let createdAtUtc: Date }
struct SupportTrendSummaryRecord: Codable, Identifiable { let id: UUID; let appName: String; let windowStartUtc: Date; let windowEndUtc: Date; let ticketCount: Int; let criticalTicketCount: Int; let bugReportCount: Int; let averageFirstResponseSeconds: Double?; let averageResolutionSeconds: Double?; let topCategoriesJson: String; let createdAtUtc: Date }
struct CrashErrorThemeSummaryRecord: Codable, Identifiable { let id: UUID; let appName: String; let windowStartUtc: Date; let windowEndUtc: Date; let themeKey: String; let themeTitle: String; let occurrenceCount: Int; let affectedUserCount: Int?; let severity: String; let suspectedArea: String; let recommendedAction: String; let evidenceJson: String?; let createdAtUtc: Date }
struct PerformanceBudgetReviewRecord: Codable, Identifiable { let id: UUID; let appName: String; let componentName: String; let windowStartUtc: Date; let windowEndUtc: Date; let p95LatencyMs: Decimal?; let errorRatePercent: Decimal?; let cpuAveragePercent: Decimal?; let memoryAveragePercent: Decimal?; let diskUsagePercent: Decimal?; let budgetStatus: String; let recommendedAction: String; let createdAtUtc: Date }
struct CostMonitoringSummaryRecord: Codable, Identifiable { let id: UUID; let appName: String; let windowStartUtc: Date; let windowEndUtc: Date; let estimatedCostUsd: Decimal; let budgetUsd: Decimal?; let budgetUsedPercent: Decimal?; let status: String; let costBreakdownJson: String?; let recommendedAction: String; let createdAtUtc: Date }
struct ServerCapacityPlanningSummaryRecord: Codable, Identifiable { let id: UUID; let appName: String; let windowStartUtc: Date; let windowEndUtc: Date; let cpuTrend: String; let memoryTrend: String; let diskTrend: String; let networkTrend: String; let projectedCapacityRiskDateUtc: Date?; let recommendedVmChanges: String; let recommendedStorageChanges: String; let createdAtUtc: Date }
struct StoreReviewTrendSummaryRecord: Codable, Identifiable { let id: UUID; let appName: String; let store: String; let windowStartUtc: Date; let windowEndUtc: Date; let reviewCount: Int; let averageRating: Decimal?; let positiveThemeJson: String?; let negativeThemeJson: String?; let topComplaintsJson: String?; let recommendedAction: String; let createdAtUtc: Date }
struct RoadmapFeedbackItemRecord: Codable, Identifiable { let id: UUID; let appName: String; let source: String; let userId: String?; let category: String; let title: String; let description: String; let impact: String; let effortEstimate: String?; let priorityScore: Decimal?; let status: String; let createdAtUtc: Date; let updatedAtUtc: Date? }
struct LaunchRetrospective30DayRecord: Codable, Identifiable { let id: UUID; let appName: String; let launchVersion: String; let periodStartUtc: Date; let periodEndUtc: Date; let summaryMarkdown: String; let winsMarkdown: String; let problemsMarkdown: String; let metricsMarkdown: String; let reliabilityMarkdown: String; let supportMarkdown: String; let growthMarkdown: String; let costMarkdown: String; let roadmapRecommendationsMarkdown: String; let createdAtUtc: Date }
struct PostLaunchRecommendationRecord: Codable, Identifiable { let id: UUID; let appName: String; let launchVersion: String; let category: String; let severity: String; let title: String; let recommendationMarkdown: String; let sourceSummary: String; let createdAtUtc: Date }

struct CreateRoadmapFeedbackRequestBody: Encodable { let appName: String; let source: String; let category: String; let title: String; let description: String; let impact: String; let effortEstimate: String?; let userId: String? }
struct UpdateRoadmapFeedbackRequestBody: Encodable { let status: String?; let impact: String?; let effortEstimate: String?; let category: String? }
struct GeneratePostLaunchRecommendationsRequestBody: Encodable { let appName: String; let launchVersion: String }
struct Generate30DayRetrospectiveRequestBody: Encodable { let appName: String; let launchVersion: String }

// ── Executive OS / Portfolio Intelligence API ──────────────────────────────

extension APIClient {
    private var executiveApp: AppTag { .musicTrails }

    func getExecutivePortfolioDashboard() async throws -> ExecutivePortfolioDashboardRecord { try await fetch("/api/admin/executive-ops/dashboard", from: executiveApp) }
    func listPortfolioAppSummaries() async throws -> [PortfolioAppSummaryRecord] { try await fetch("/api/admin/executive-ops/apps", from: executiveApp) }
    func createManualPortfolioAppSummary(_ body: ManualPortfolioAppSummaryRequestBody) async throws -> PortfolioAppSummaryRecord { try await post("/api/admin/executive-ops/apps/manual-summary", body: body, to: executiveApp) }
    func generateCrossAppKpiComparison(_ body: GenerateKpiComparisonRequestBody) async throws -> CrossAppKpiComparisonRecord { try await post("/api/admin/executive-ops/kpi-comparison/generate", body: body, to: executiveApp) }
    func listCrossAppKpiComparisons() async throws -> [CrossAppKpiComparisonRecord] { try await fetch("/api/admin/executive-ops/kpi-comparison", from: executiveApp) }
    func generateInfrastructureCostAllocation(_ body: GenerateCostAllocationRequestBody) async throws -> SharedInfrastructureCostAllocationRecord { try await post("/api/admin/executive-ops/infrastructure-costs/generate", body: body, to: executiveApp) }
    func listInfrastructureCostAllocations() async throws -> [SharedInfrastructureCostAllocationRecord] { try await fetch("/api/admin/executive-ops/infrastructure-costs", from: executiveApp) }
    func generateTeamWorkloadPlan() async throws -> TeamWorkloadPlanRecord { try await request("/api/admin/executive-ops/team-workload/generate", from: executiveApp, method: "POST", body: Data()) }
    func listTeamWorkloadPlans() async throws -> [TeamWorkloadPlanRecord] { try await fetch("/api/admin/executive-ops/team-workload", from: executiveApp) }
    func createTeamWorkloadItem(_ body: CreateTeamWorkloadItemRequestBody) async throws -> TeamWorkloadItemRecord { try await post("/api/admin/executive-ops/team-workload/items", body: body, to: executiveApp) }
    func updateTeamWorkloadItem(_ id: UUID, body: UpdateTeamWorkloadItemRequestBody) async throws -> TeamWorkloadItemRecord { try await patch("/api/admin/executive-ops/team-workload/items/\(id.uuidString)", body: body, to: executiveApp) }
    func generateQuarterlyOkrs(_ body: GenerateQuarterlyOkrsRequestBody) async throws -> QuarterlyOkrPlanRecord { try await post("/api/admin/executive-ops/okrs/generate", body: body, to: executiveApp) }
    func listQuarterlyOkrs() async throws -> [QuarterlyOkrPlanRecord] { try await fetch("/api/admin/executive-ops/okrs", from: executiveApp) }
    func updateOkrKeyResult(_ id: UUID, body: UpdateOkrKeyResultRequestBody) async throws -> QuarterlyOkrKeyResultRecord { try await patch("/api/admin/executive-ops/okrs/key-results/\(id.uuidString)", body: body, to: executiveApp) }
    func generateAnnualStrategyReview() async throws -> AnnualStrategyReviewRecord { try await request("/api/admin/executive-ops/annual-strategy/generate", from: executiveApp, method: "POST", body: Data()) }
    func listAnnualStrategyReviews() async throws -> [AnnualStrategyReviewRecord] { try await fetch("/api/admin/executive-ops/annual-strategy", from: executiveApp) }
    func generateFundingPacket(_ body: GenerateFundingPacketRequestBody) async throws -> FundingPacketDraftRecord { try await post("/api/admin/executive-ops/funding-packets/generate", body: body, to: executiveApp) }
    func listFundingPackets() async throws -> [FundingPacketDraftRecord] { try await fetch("/api/admin/executive-ops/funding-packets", from: executiveApp) }
    func generateGrantPacket(_ body: GenerateGrantPacketRequestBody) async throws -> GrantPacketDraftRecord { try await post("/api/admin/executive-ops/grant-packets/generate", body: body, to: executiveApp) }
    func listGrantPackets() async throws -> [GrantPacketDraftRecord] { try await fetch("/api/admin/executive-ops/grant-packets", from: executiveApp) }
    func listPartnerSponsorOpportunities() async throws -> [PartnerSponsorOpportunityRecord] { try await fetch("/api/admin/executive-ops/partners", from: executiveApp) }
    func createPartnerSponsorOpportunity(_ body: CreatePartnerOpportunityRequestBody) async throws -> PartnerSponsorOpportunityRecord { try await post("/api/admin/executive-ops/partners", body: body, to: executiveApp) }
    func updatePartnerSponsorOpportunity(_ id: UUID, body: UpdatePartnerOpportunityRequestBody) async throws -> PartnerSponsorOpportunityRecord { try await patch("/api/admin/executive-ops/partners/\(id.uuidString)", body: body, to: executiveApp) }
    func generateBrandEcosystemRoadmap(_ body: GenerateBrandRoadmapRequestBody) async throws -> BrandEcosystemRoadmapRecord { try await post("/api/admin/executive-ops/brand-roadmap/generate", body: body, to: executiveApp) }
    func listBrandEcosystemRoadmaps() async throws -> [BrandEcosystemRoadmapRecord] { try await fetch("/api/admin/executive-ops/brand-roadmap", from: executiveApp) }
    func createBrandEcosystemRoadmapItem(_ body: CreateBrandRoadmapItemRequestBody) async throws -> BrandEcosystemRoadmapItemRecord { try await post("/api/admin/executive-ops/brand-roadmap/items", body: body, to: executiveApp) }
    func updateBrandEcosystemRoadmapItem(_ id: UUID, body: UpdateBrandRoadmapItemRequestBody) async throws -> BrandEcosystemRoadmapItemRecord { try await patch("/api/admin/executive-ops/brand-roadmap/items/\(id.uuidString)", body: body, to: executiveApp) }
    func generateOperatorCommandDigest() async throws -> OperatorCommandDigestRecord { try await request("/api/admin/executive-ops/operator-digest/generate", from: executiveApp, method: "POST", body: Data()) }
    func listOperatorCommandDigests() async throws -> [OperatorCommandDigestRecord] { try await fetch("/api/admin/executive-ops/operator-digests", from: executiveApp) }
    func generateExecutiveOpsRecommendations() async throws -> [ExecutiveOpsRecommendationRecord] { try await request("/api/admin/executive-ops/recommendations/generate", from: executiveApp, method: "POST", body: Data()) }
    func listExecutiveOpsRecommendations() async throws -> [ExecutiveOpsRecommendationRecord] { try await fetch("/api/admin/executive-ops/recommendations", from: executiveApp) }
}

struct ExecutivePortfolioDashboardRecord: Codable, Identifiable { let id: UUID; let organizationName: String; let portfolioName: String; let windowStartUtc: Date; let windowEndUtc: Date; let totalAppsTracked: Int; let overallStatus: String; let growthSummary: String; let revenueSummary: String; let reliabilitySummary: String; let supportSummary: String; let productVelocitySummary: String; let infrastructureCostSummary: String; let topRisks: String; let topOpportunities: String; let recommendedActions: String; let createdAtUtc: Date }
struct PortfolioAppSummaryRecord: Codable, Identifiable { let id: UUID; let appKey: String; let appName: String; let category: String; let status: String; let currentVersion: String?; let launchStatus: String?; let activeUsers: Int?; let trialUsers: Int?; let paidUsers: Int?; let estimatedMrrUsd: Decimal?; let supportTicketCount: Int?; let criticalIssueCount: Int?; let uptimePercent: Decimal?; let costEstimateUsd: Decimal?; let strategicPriority: String; let createdAtUtc: Date }
struct CrossAppKpiComparisonRecord: Codable, Identifiable { let id: UUID; let windowStartUtc: Date; let windowEndUtc: Date; let appAKey: String; let appBKey: String; let appAName: String; let appBName: String; let growthComparisonMarkdown: String; let revenueComparisonMarkdown: String; let retentionComparisonMarkdown: String; let reliabilityComparisonMarkdown: String; let supportComparisonMarkdown: String; let productVelocityComparisonMarkdown: String; let recommendationMarkdown: String; let createdAtUtc: Date }
struct SharedInfrastructureCostAllocationRecord: Codable, Identifiable { let id: UUID; let windowStartUtc: Date; let windowEndUtc: Date; let totalEstimatedCostUsd: Decimal; let musicTrailsAllocatedCostUsd: Decimal; let sceneTrailsAllocatedCostUsd: Decimal; let sharedMonitoringCostUsd: Decimal?; let sharedNetworkingCostUsd: Decimal?; let sharedStorageCostUsd: Decimal?; let sharedAuthCostUsd: Decimal?; let allocationMethod: String; let notesMarkdown: String; let createdAtUtc: Date }
struct TeamWorkloadPlanRecord: Codable, Identifiable { let id: UUID; let windowStartUtc: Date; let windowEndUtc: Date; let status: String; let summaryMarkdown: String; let createdAtUtc: Date; let items: [TeamWorkloadItemRecord]? }
struct TeamWorkloadItemRecord: Codable, Identifiable { let id: UUID; let planId: UUID; let appKey: String; let workstream: String; let title: String; let description: String; let priority: String; let estimatedHours: Decimal?; let ownerName: String?; let status: String; let dueAtUtc: Date? }
struct QuarterlyOkrPlanRecord: Codable, Identifiable { let id: UUID; let year: Int; let quarter: String; let portfolioName: String; let status: String; let executiveSummaryMarkdown: String; let createdAtUtc: Date; let objectives: [QuarterlyOkrObjectiveRecord]? }
struct QuarterlyOkrObjectiveRecord: Codable, Identifiable { let id: UUID; let planId: UUID; let objectiveTitle: String; let objectiveDescription: String; let appKey: String?; let category: String; let priority: String; let status: String; let keyResults: [QuarterlyOkrKeyResultRecord]? }
struct QuarterlyOkrKeyResultRecord: Codable, Identifiable { let id: UUID; let objectiveId: UUID; let keyResultTitle: String; let targetValue: Decimal?; let currentValue: Decimal?; let unit: String?; let status: String }
struct AnnualStrategyReviewRecord: Codable, Identifiable { let id: UUID; let year: Int; let portfolioName: String; let executiveSummaryMarkdown: String; let productPortfolioMarkdown: String; let growthMarkdown: String; let revenueMarkdown: String; let reliabilityMarkdown: String; let brandMarkdown: String; let fundingMarkdown: String; let partnershipMarkdown: String; let infrastructureMarkdown: String; let risksMarkdown: String; let nextYearStrategyMarkdown: String; let createdAtUtc: Date }
struct FundingPacketDraftRecord: Codable, Identifiable { let id: UUID; let packetType: String; let portfolioName: String; let title: String; let audience: String; let markdown: String; let status: String; let createdAtUtc: Date; let updatedAtUtc: Date? }
struct GrantPacketDraftRecord: Codable, Identifiable { let id: UUID; let grantName: String?; let organization: String?; let focusArea: String; let deadlineUtc: Date?; let markdown: String; let status: String; let createdAtUtc: Date }
struct PartnerSponsorOpportunityRecord: Codable, Identifiable { let id: UUID; let partnerName: String; let opportunityType: String; let relatedAppKey: String?; let status: String; let strategicFitScore: Decimal; let revenuePotentialScore: Decimal?; let effortScore: Decimal?; let priorityScore: Decimal; let notesMarkdown: String; let nextAction: String; let dueAtUtc: Date?; let createdAtUtc: Date; let updatedAtUtc: Date? }
struct BrandEcosystemRoadmapRecord: Codable, Identifiable { let id: UUID; let portfolioName: String; let timeHorizon: String; let status: String; let summaryMarkdown: String; let createdAtUtc: Date; let items: [BrandEcosystemRoadmapItemRecord]? }
struct BrandEcosystemRoadmapItemRecord: Codable, Identifiable { let id: UUID; let roadmapId: UUID; let brandKey: String; let title: String; let description: String; let category: String; let targetQuarter: String?; let priority: String; let status: String }
struct OperatorCommandDigestRecord: Codable, Identifiable { let id: UUID; let periodStartUtc: Date; let periodEndUtc: Date; let portfolioName: String; let summaryMarkdown: String; let musicTrailsMarkdown: String?; let sceneTrailsMarkdown: String?; let monixMarkdown: String?; let dumoMarkdown: String?; let worldOfMonaMarkdown: String?; let risksMarkdown: String; let actionItemsMarkdown: String; let createdAtUtc: Date }
struct ExecutiveOpsRecommendationRecord: Codable, Identifiable { let id: UUID; let category: String; let title: String; let recommendationMarkdown: String; let severity: String; let createdAtUtc: Date }

struct ManualPortfolioAppSummaryRequestBody: Encodable { let appKey: String; let appName: String; let category: String; let status: String; let currentVersion: String?; let launchStatus: String?; let activeUsers: Int?; let trialUsers: Int?; let paidUsers: Int?; let estimatedMrrUsd: Decimal?; let supportTicketCount: Int?; let criticalIssueCount: Int?; let uptimePercent: Decimal?; let costEstimateUsd: Decimal?; let strategicPriority: String }
struct GenerateKpiComparisonRequestBody: Encodable { let appAKey: String; let appBKey: String }
struct GenerateCostAllocationRequestBody: Encodable { let allocationMethod: String }
struct CreateTeamWorkloadItemRequestBody: Encodable { let planId: UUID; let appKey: String; let workstream: String; let title: String; let description: String; let priority: String; let estimatedHours: Decimal?; let ownerName: String?; let dueAtUtc: Date? }
struct UpdateTeamWorkloadItemRequestBody: Encodable { let status: String?; let priority: String?; let ownerName: String?; let estimatedHours: Decimal?; let dueAtUtc: Date? }
struct GenerateQuarterlyOkrsRequestBody: Encodable { let year: Int?; let quarter: String? }
struct UpdateOkrKeyResultRequestBody: Encodable { let currentValue: Decimal?; let status: String? }
struct GenerateFundingPacketRequestBody: Encodable { let packetType: String; let audience: String }
struct GenerateGrantPacketRequestBody: Encodable { let grantName: String?; let organization: String?; let focusArea: String; let deadlineUtc: Date? }
struct CreatePartnerOpportunityRequestBody: Encodable { let partnerName: String; let opportunityType: String; let relatedAppKey: String?; let strategicFitScore: Decimal; let revenuePotentialScore: Decimal?; let effortScore: Decimal?; let notesMarkdown: String; let nextAction: String; let dueAtUtc: Date? }
struct UpdatePartnerOpportunityRequestBody: Encodable { let status: String?; let strategicFitScore: Decimal?; let revenuePotentialScore: Decimal?; let effortScore: Decimal?; let notesMarkdown: String?; let nextAction: String?; let dueAtUtc: Date? }
struct GenerateBrandRoadmapRequestBody: Encodable { let timeHorizon: String }
struct CreateBrandRoadmapItemRequestBody: Encodable { let roadmapId: UUID; let brandKey: String; let title: String; let description: String; let category: String; let targetQuarter: String?; let priority: String }
struct UpdateBrandRoadmapItemRequestBody: Encodable { let status: String?; let priority: String?; let targetQuarter: String?; let description: String? }

// Minimal Keychain helper — secrets never touch source files or Config.plist.
enum KeychainHelper {
    static func token(for app: AppTag) -> String? {
        let key = "trails.api.token.\(app.rawValue)" as CFString
        let query: [CFString: Any] = [
            kSecClass:            kSecClassGenericPassword,
            kSecAttrAccount:      key,
            kSecReturnData:       true,
            kSecMatchLimit:       kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(token: String, for app: AppTag) {
        let key = "trails.api.token.\(app.rawValue)" as CFString
        let data = Data(token.utf8)
        let query: [CFString: Any] = [
            kSecClass:       kSecClassGenericPassword,
            kSecAttrAccount: key,
            kSecValueData:   data,
        ]
        SecItemDelete(query as CFDictionary)
        SecItemAdd(query as CFDictionary, nil)
    }
}

// ── Billing Models ────────────────────────────────────────────────────────────

struct BillingIssueRecord: Codable, Identifiable, Hashable {
    let id: UUID
    let appName: String
    let issueType: String
    let severity: String
    let status: String
    let title: String
    let summary: String?
    let stripeEventId: String?
    let stripeCustomerId: String?
    let stripeSubscriptionId: String?
    let userId: String?
    let relatedEntityType: String?
    let relatedEntityId: String?
    let adminNote: String?
    let createdAtUtc: Date
    let resolvedAtUtc: Date?
    let updatedAtUtc: Date?
}

struct StripeWebhookEventLogRecord: Codable, Identifiable, Hashable {
    let id: UUID
    let stripeEventId: String
    let eventType: String
    let status: String
    let actionTaken: String?
    let errorMessage: String?
    let stripeCustomerId: String?
    let stripeSubscriptionId: String?
    let stripeAccountId: String?
    let receivedAtUtc: Date
    let processedAtUtc: Date?
}

struct SubscriptionSyncIssueRecord: Codable, Identifiable, Hashable {
    let id: UUID
    let appName: String
    let stripeSubscriptionId: String
    let stripeCustomerId: String?
    let userId: String?
    let localStatus: String
    let stripeStatus: String
    let localTier: String?
    let stripeTier: String?
    let syncIssueDescription: String
    let resolved: Bool
    let detectedAtUtc: Date
    let resolvedAtUtc: Date?
}

struct TrialExpirationIssueRecord: Codable, Identifiable, Hashable {
    let id: UUID
    let appName: String
    let stripeSubscriptionId: String
    let stripeCustomerId: String?
    let userId: String?
    let trialEndsAt: Date
    let status: String
    let notificationSent: Bool
    let createdAtUtc: Date
    let resolvedAtUtc: Date?
}

struct CheckoutSessionIssueRecord: Codable, Identifiable, Hashable {
    let id: UUID
    let appName: String
    let checkoutSessionId: String
    let stripeCustomerId: String?
    let userId: String?
    let priceId: String?
    let issueType: String
    let status: String
    let notes: String?
    let createdAtUtc: Date
    let resolvedAtUtc: Date?
}

struct BillingDiagnosticSnapshotRecord: Codable, Identifiable, Hashable {
    let id: UUID
    let appName: String
    let openBillingIssues: Int
    let activeSubscriptions: Int
    let pastDueSubscriptions: Int
    let trialingSubscriptions: Int
    let canceledSubscriptions: Int
    let recentPaymentFailures: Int
    let pendingCheckoutSessions: Int
    let stripeEventsLast24h: Int
    let failedWebhookEvents: Int
    let capturedAtUtc: Date
}

struct BillingSummaryRecord: Codable, Hashable {
    let openIssues: Int
    let activeSubscriptions: Int
    let pastDueSubscriptions: Int
    let trialingSubscriptions: Int
    let paymentFailuresLast7Days: Int
    let unresolvedSyncIssues: Int
    let asOf: Date
}

struct UserBillingDiagnosticRecord: Codable {
    let userId: String
    let subscriptionStatus: String?
    let subscriptionTier: String?
    let stripeCustomerId: String?
    let stripeSubscriptionId: String?
    let openBillingIssues: Int
    let openSyncIssues: Int
    let diagnosticSummary: String
    let capturedAtUtc: Date
}

struct BillingTriageDraftRecord: Codable {
    let billingIssueId: UUID
    let suggestedCategory: String
    let suggestedTitle: String
    let suggestedBody: String
    let createdAtUtc: Date
}

// ── Release Readiness Extension ───────────────────────────────────────────────

extension APIClient {

    // Readiness Checklists
    func listReleaseReadinessChecklists(for app: AppTag, take: Int = 20) async throws -> [ReleaseReadinessChecklistRecord] {
        try await fetch("/api/admin/release-readiness/checklists?take=\(take)", from: app)
    }

    func generateReleaseReadinessChecklist(_ body: GenerateReleaseReadinessChecklistBody, for app: AppTag) async throws -> ReleaseReadinessChecklistRecord {
        try await post("/api/admin/release-readiness/checklists/generate", body: body, to: app)
    }

    func getReleaseReadinessChecklist(_ id: UUID, for app: AppTag) async throws -> ReleaseReadinessChecklistRecord {
        try await fetch("/api/admin/release-readiness/checklists/\(id.uuidString)", from: app)
    }

    func updateReleaseReadinessItem(_ itemId: UUID, body: UpdateReadinessItemBody, for app: AppTag) async throws -> ReleaseReadinessChecklistItemRecord {
        try await patch("/api/admin/release-readiness/checklists/items/\(itemId.uuidString)", body: body, to: app)
    }

    func approveReleaseReadinessChecklist(_ id: UUID, approvedBy: String? = nil, for app: AppTag) async throws -> ReleaseReadinessChecklistRecord {
        struct ApprovalBody: Encodable { let approvedBy: String? }
        return try await post("/api/admin/release-readiness/checklists/\(id.uuidString)/approve", body: ApprovalBody(approvedBy: approvedBy), to: app)
    }

    // URL Readiness Checks
    func runUrlReadinessChecks(for app: AppTag) async throws -> [UrlReadinessCheckRecord] {
        struct Empty: Encodable {}
        return try await post("/api/admin/release-readiness/url-checks/run", body: Empty(), to: app)
    }

    func listUrlReadinessChecks(for app: AppTag, take: Int = 50) async throws -> [UrlReadinessCheckRecord] {
        try await fetch("/api/admin/release-readiness/url-checks?take=\(take)", from: app)
    }

    // Store Checklists (at new release-readiness prefix)
    func listReleaseReadinessStoreChecklists(for app: AppTag, take: Int = 20) async throws -> [StoreSubmissionChecklistRecord] {
        try await fetch("/api/admin/release-readiness/store-checklists?take=\(take)", from: app)
    }

    func generateReleaseReadinessStoreChecklist(_ body: GenerateStoreChecklistRequest, for app: AppTag) async throws -> StoreSubmissionChecklistRecord {
        try await post("/api/admin/release-readiness/store-checklists/generate", body: body, to: app)
    }

    // Rollback Checklists (at new release-readiness prefix)
    func listReleaseReadinessRollbackChecklists(for app: AppTag, take: Int = 20) async throws -> [RollbackChecklistRecord] {
        try await fetch("/api/admin/release-readiness/rollback-checklists?take=\(take)", from: app)
    }

    func generateReleaseReadinessRollbackChecklist(_ body: GenerateRollbackChecklistRequest, for app: AppTag) async throws -> RollbackChecklistRecord {
        try await post("/api/admin/release-readiness/rollback-checklists/generate", body: body, to: app)
    }

    // Release Notes (at new release-readiness prefix)
    func listReleaseReadinessNotes(for app: AppTag, take: Int = 20) async throws -> [ReleaseNotesDraftRecord] {
        try await fetch("/api/admin/release-readiness/release-notes?take=\(take)", from: app)
    }

    func generateReleaseReadinessNotes(_ body: GenerateReleaseNotesRequest, for app: AppTag) async throws -> ReleaseNotesDraftRecord {
        try await post("/api/admin/release-readiness/release-notes/generate", body: body, to: app)
    }

    // Go / No-Go Gates (at new release-readiness prefix)
    func listReleaseReadinessGoNoGoGates(for app: AppTag, take: Int = 10) async throws -> [GoNoGoGateRecord] {
        try await fetch("/api/admin/release-readiness/go-no-go?take=\(take)", from: app)
    }

    func generateReleaseReadinessGoNoGoGate(_ body: CreateGoNoGoGateRequest, for app: AppTag) async throws -> GoNoGoGateRecord {
        try await post("/api/admin/release-readiness/go-no-go/generate", body: body, to: app)
    }

    func submitReleaseReadinessGoNoGoDecision(gateId: UUID, decision: String, notes: String? = nil, decidedBy: String? = nil, for app: AppTag) async throws -> GoNoGoGateRecord {
        struct DecisionBody: Encodable { let decision: String; let notes: String?; let decidedBy: String? }
        return try await post("/api/admin/release-readiness/go-no-go/\(gateId.uuidString)/decision", body: DecisionBody(decision: decision, notes: notes, decidedBy: decidedBy), to: app)
    }

    // Version Snapshots (at new release-readiness prefix)
    func captureReleaseReadinessVersionSnapshot(for app: AppTag) async throws -> ReleaseVersionSnapshotRecord {
        struct Empty: Encodable {}
        return try await post("/api/admin/release-readiness/version-snapshots/capture", body: Empty(), to: app)
    }

    func listReleaseReadinessVersionSnapshots(for app: AppTag, take: Int = 20) async throws -> [ReleaseVersionSnapshotRecord] {
        try await fetch("/api/admin/release-readiness/version-snapshots?take=\(take)", from: app)
    }
}

// ── Release Readiness Models ──────────────────────────────────────────────────

struct ReleaseReadinessChecklistRecord: Codable, Identifiable {
    let id: UUID
    let appName: String
    let releaseVersion: String
    let environmentName: String
    let status: String
    let createdAtUtc: Date
    let updatedAtUtc: Date?
    let approvedAtUtc: Date?
    let approvedBy: String?
    let items: [ReleaseReadinessChecklistItemRecord]
}

struct ReleaseReadinessChecklistItemRecord: Codable, Identifiable {
    let id: UUID
    let checklistId: UUID
    let category: String
    let title: String
    let description: String?
    let isRequired: Bool
    let status: String
    let evidenceUrl: String?
    let message: String?
    let sortOrder: Int
    let updatedAtUtc: Date?
}

struct UrlReadinessCheckRecord: Codable, Identifiable {
    let id: UUID
    let appName: String
    let urlType: String
    let url: String
    let status: String
    let httpStatusCode: Int?
    let message: String?
    let checkedAtUtc: Date
}

struct GenerateReleaseReadinessChecklistBody: Encodable {
    let releaseVersion: String
    let environmentName: String

    init(releaseVersion: String, environmentName: String = "Production") {
        self.releaseVersion = releaseVersion
        self.environmentName = environmentName
    }
}

struct UpdateReadinessItemBody: Encodable {
    let status: String
    let message: String?
    let evidenceUrl: String?
}

// ── Final QA / Handoff Packet (Music Trails) ──────────────────────────────────

extension APIClient {

    // QA Runs
    func createFinalQaRun(_ body: CreateFinalQaRunBody) async throws -> FinalProductionQaRunRecord {
        try await post("/api/admin/final-qa/music/run", body: body, to: .musicTrails)
    }

    func listFinalQaRuns(take: Int = 20) async throws -> [FinalProductionQaRunRecord] {
        try await fetch("/api/admin/final-qa/music/runs?take=\(take)", from: .musicTrails)
    }

    func getFinalQaRun(_ id: UUID) async throws -> FinalProductionQaRunRecord {
        try await fetch("/api/admin/final-qa/music/runs/\(id.uuidString)", from: .musicTrails)
    }

    // Route Audit
    func generateRouteAudit(_ body: GenerateRouteAuditBody) async throws -> [FinalQaRouteAuditRecord] {
        try await post("/api/admin/final-qa/music/route-audit/generate", body: body, to: .musicTrails)
    }

    func listRouteAudit(take: Int = 100) async throws -> [FinalQaRouteAuditRecord] {
        try await fetch("/api/admin/final-qa/music/route-audit?take=\(take)", from: .musicTrails)
    }

    func updateRouteAuditItem(_ id: UUID, body: UpdateRouteAuditItemBody) async throws -> FinalQaRouteAuditRecord {
        try await patch("/api/admin/final-qa/music/route-audit/\(id.uuidString)", body: body, to: .musicTrails)
    }

    // Production QA Checklist
    func generateQaChecklist(_ body: GenerateFinalQaChecklistBody) async throws -> FinalQaChecklistRecord {
        try await post("/api/admin/final-qa/music/checklist/generate", body: body, to: .musicTrails)
    }

    func listQaChecklists(take: Int = 20) async throws -> [FinalQaChecklistRecord] {
        try await fetch("/api/admin/final-qa/music/checklist?take=\(take)", from: .musicTrails)
    }

    func getQaChecklist(_ id: UUID) async throws -> FinalQaChecklistRecord {
        try await fetch("/api/admin/final-qa/music/checklist/\(id.uuidString)", from: .musicTrails)
    }

    func updateQaChecklistItem(_ itemId: UUID, body: UpdateFinalQaChecklistItemBody) async throws -> FinalQaChecklistItemRecord {
        try await patch("/api/admin/final-qa/music/checklist/items/\(itemId.uuidString)", body: body, to: .musicTrails)
    }

    // Store Readiness Evidence
    func generateStoreEvidence(_ body: GenerateStoreEvidenceBody) async throws -> StoreReadinessEvidencePacketRecord {
        try await post("/api/admin/final-qa/music/store-evidence/generate", body: body, to: .musicTrails)
    }

    func listStoreEvidence(take: Int = 20) async throws -> [StoreReadinessEvidencePacketRecord] {
        try await fetch("/api/admin/final-qa/music/store-evidence?take=\(take)", from: .musicTrails)
    }

    func getStoreEvidence(_ id: UUID) async throws -> StoreReadinessEvidencePacketRecord {
        try await fetch("/api/admin/final-qa/music/store-evidence/\(id.uuidString)", from: .musicTrails)
    }

    // Launch Archive
    func generateLaunchArchive(_ body: GenerateLaunchArchiveBody) async throws -> FinalQaLaunchArchiveRecord {
        try await post("/api/admin/final-qa/music/launch-archive/generate", body: body, to: .musicTrails)
    }

    func listLaunchArchives(take: Int = 20) async throws -> [FinalQaLaunchArchiveRecord] {
        try await fetch("/api/admin/final-qa/music/launch-archive?take=\(take)", from: .musicTrails)
    }

    func getLaunchArchive(_ id: UUID) async throws -> FinalQaLaunchArchiveRecord {
        try await fetch("/api/admin/final-qa/music/launch-archive/\(id.uuidString)", from: .musicTrails)
    }

    // Known Issues
    func listKnownIssues(releaseVersion: String? = nil, take: Int = 50) async throws -> [KnownIssueRecordModel] {
        var path = "/api/admin/final-qa/music/known-issues?take=\(take)"
        if let v = releaseVersion { path += "&releaseVersion=\(v)" }
        return try await fetch(path, from: .musicTrails)
    }

    func createKnownIssue(_ body: CreateKnownIssueBody) async throws -> KnownIssueRecordModel {
        try await post("/api/admin/final-qa/music/known-issues", body: body, to: .musicTrails)
    }

    func updateKnownIssue(_ id: UUID, body: UpdateKnownIssueBody) async throws -> KnownIssueRecordModel {
        try await patch("/api/admin/final-qa/music/known-issues/\(id.uuidString)", body: body, to: .musicTrails)
    }

    // Rollback Packet
    func generateRollbackPacket(_ body: GenerateRollbackPacketBody) async throws -> FinalQaRollbackPacketRecord {
        try await post("/api/admin/final-qa/music/rollback-packet/generate", body: body, to: .musicTrails)
    }

    func listRollbackPackets(take: Int = 20) async throws -> [FinalQaRollbackPacketRecord] {
        try await fetch("/api/admin/final-qa/music/rollback-packet?take=\(take)", from: .musicTrails)
    }

    func getRollbackPacket(_ id: UUID) async throws -> FinalQaRollbackPacketRecord {
        try await fetch("/api/admin/final-qa/music/rollback-packet/\(id.uuidString)", from: .musicTrails)
    }

    // Operator Handoff Checklist
    func generateHandoffChecklist(_ body: GenerateHandoffChecklistBody) async throws -> FinalQaHandoffChecklistRecord {
        try await post("/api/admin/final-qa/music/handoff-checklist/generate", body: body, to: .musicTrails)
    }

    func listHandoffChecklists(take: Int = 20) async throws -> [FinalQaHandoffChecklistRecord] {
        try await fetch("/api/admin/final-qa/music/handoff-checklist?take=\(take)", from: .musicTrails)
    }

    func updateHandoffItem(_ itemId: UUID, body: UpdateHandoffItemBody) async throws -> FinalQaHandoffChecklistItemRecord {
        try await patch("/api/admin/final-qa/music/handoff-checklist/items/\(itemId.uuidString)", body: body, to: .musicTrails)
    }

    // v1.0 Release Notes
    func generateFinalReleaseNotes(_ body: GenerateFinalReleaseNotesBody) async throws -> MusicTrailsV1ReleaseNotesRecord {
        try await post("/api/admin/final-qa/music/release-notes/generate", body: body, to: .musicTrails)
    }

    func listFinalReleaseNotes(take: Int = 20) async throws -> [MusicTrailsV1ReleaseNotesRecord] {
        try await fetch("/api/admin/final-qa/music/release-notes?take=\(take)", from: .musicTrails)
    }

    func getFinalReleaseNotes(_ id: UUID) async throws -> MusicTrailsV1ReleaseNotesRecord {
        try await fetch("/api/admin/final-qa/music/release-notes/\(id.uuidString)", from: .musicTrails)
    }
}

// ── Final QA Models ───────────────────────────────────────────────────────────

struct FinalProductionQaRunRecord: Codable, Identifiable {
    let id: UUID
    let appName: String
    let releaseVersion: String
    let environmentName: String
    let status: String
    let summaryMarkdown: String?
    let startedAtUtc: Date
    let completedAtUtc: Date?
    let createdBy: String?
}

struct FinalQaRouteAuditRecord: Codable, Identifiable {
    let id: UUID
    let qaRunId: UUID?
    let appName: String
    let route: String
    let method: String
    let area: String
    let authRequired: Bool
    let expectedStatus: Int?
    let actualStatus: Int?
    let status: String
    let notes: String?
    let checkedAtUtc: Date?
}

struct FinalQaChecklistRecord: Codable, Identifiable {
    let id: UUID
    let appName: String
    let releaseVersion: String
    let status: String
    let createdAtUtc: Date
    let updatedAtUtc: Date?
    let items: [FinalQaChecklistItemRecord]
}

struct FinalQaChecklistItemRecord: Codable, Identifiable {
    let id: UUID
    let checklistId: UUID
    let category: String
    let title: String
    let description: String?
    let isRequired: Bool
    let status: String
    let evidenceUrl: String?
    let message: String?
    let sortOrder: Int
    let updatedAtUtc: Date?
}

struct StoreReadinessEvidencePacketRecord: Codable, Identifiable {
    let id: UUID
    let appName: String
    let releaseVersion: String
    let status: String
    let markdown: String
    let jsonSummary: String?
    let createdAtUtc: Date
    let updatedAtUtc: Date?
}

struct FinalQaLaunchArchiveRecord: Codable, Identifiable {
    let id: UUID
    let appName: String
    let releaseVersion: String
    let environmentName: String
    let status: String
    let markdown: String
    let storeEvidencePacketId: UUID?
    let rollbackPacketId: UUID?
    let handoffChecklistId: UUID?
    let releaseNotesId: UUID?
    let createdAtUtc: Date
    let archivedAtUtc: Date?
}

struct KnownIssueRecordModel: Codable, Identifiable {
    let id: UUID
    let appName: String
    let releaseVersion: String
    let title: String
    let description: String
    let severity: String
    let status: String
    let area: String
    let workaroundMarkdown: String?
    let relatedTicketId: String?
    let relatedBugReportId: String?
    let relatedTriageRunId: String?
    let createdAtUtc: Date
    let updatedAtUtc: Date?
}

struct FinalQaRollbackPacketRecord: Codable, Identifiable {
    let id: UUID
    let appName: String
    let releaseVersion: String
    let environmentName: String
    let status: String
    let markdown: String
    let createdAtUtc: Date
    let updatedAtUtc: Date?
}

struct FinalQaHandoffChecklistRecord: Codable, Identifiable {
    let id: UUID
    let appName: String
    let releaseVersion: String
    let status: String
    let markdown: String?
    let createdAtUtc: Date
    let updatedAtUtc: Date?
    let items: [FinalQaHandoffChecklistItemRecord]
}

struct FinalQaHandoffChecklistItemRecord: Codable, Identifiable {
    let id: UUID
    let checklistId: UUID
    let category: String
    let title: String
    let description: String?
    let isRequired: Bool
    let status: String
    let evidenceUrl: String?
    let sortOrder: Int
    let updatedAtUtc: Date?
}

struct MusicTrailsV1ReleaseNotesRecord: Codable, Identifiable {
    let id: UUID
    let appName: String
    let releaseVersion: String
    let audience: String
    let status: String
    let markdown: String
    let createdAtUtc: Date
    let updatedAtUtc: Date?
}

// ── Final QA Request Bodies ───────────────────────────────────────────────────

struct CreateFinalQaRunBody: Encodable {
    let releaseVersion: String
    let environmentName: String
    let createdBy: String?

    init(releaseVersion: String, environmentName: String = "Production", createdBy: String? = nil) {
        self.releaseVersion = releaseVersion
        self.environmentName = environmentName
        self.createdBy = createdBy
    }
}

struct GenerateRouteAuditBody: Encodable {
    let releaseVersion: String
    let qaRunId: UUID?

    init(releaseVersion: String, qaRunId: UUID? = nil) {
        self.releaseVersion = releaseVersion
        self.qaRunId = qaRunId
    }
}

struct UpdateRouteAuditItemBody: Encodable {
    let status: String?
    let actualStatus: Int?
    let notes: String?
}

struct GenerateFinalQaChecklistBody: Encodable {
    let releaseVersion: String
}

struct UpdateFinalQaChecklistItemBody: Encodable {
    let status: String
    let message: String?
    let evidenceUrl: String?
}

struct GenerateStoreEvidenceBody: Encodable {
    let releaseVersion: String
}

struct GenerateLaunchArchiveBody: Encodable {
    let releaseVersion: String
    let environmentName: String
    let storeEvidencePacketId: UUID?
    let rollbackPacketId: UUID?
    let handoffChecklistId: UUID?
    let releaseNotesId: UUID?

    init(releaseVersion: String, environmentName: String = "Production",
         storeEvidencePacketId: UUID? = nil, rollbackPacketId: UUID? = nil,
         handoffChecklistId: UUID? = nil, releaseNotesId: UUID? = nil) {
        self.releaseVersion = releaseVersion
        self.environmentName = environmentName
        self.storeEvidencePacketId = storeEvidencePacketId
        self.rollbackPacketId = rollbackPacketId
        self.handoffChecklistId = handoffChecklistId
        self.releaseNotesId = releaseNotesId
    }
}

struct CreateKnownIssueBody: Encodable {
    let releaseVersion: String
    let title: String
    let description: String
    let severity: String
    let area: String
    let workaroundMarkdown: String?
    let relatedTicketId: String?

    init(releaseVersion: String, title: String, description: String,
         severity: String = "Low", area: String = "Other",
         workaroundMarkdown: String? = nil, relatedTicketId: String? = nil) {
        self.releaseVersion = releaseVersion
        self.title = title
        self.description = description
        self.severity = severity
        self.area = area
        self.workaroundMarkdown = workaroundMarkdown
        self.relatedTicketId = relatedTicketId
    }
}

struct UpdateKnownIssueBody: Encodable {
    let status: String?
    let severity: String?
    let workaroundMarkdown: String?
    let description: String?
}

struct GenerateRollbackPacketBody: Encodable {
    let releaseVersion: String
    let environmentName: String

    init(releaseVersion: String, environmentName: String = "Production") {
        self.releaseVersion = releaseVersion
        self.environmentName = environmentName
    }
}

struct GenerateHandoffChecklistBody: Encodable {
    let releaseVersion: String
}

struct UpdateHandoffItemBody: Encodable {
    let status: String
    let evidenceUrl: String?
}

struct GenerateFinalReleaseNotesBody: Encodable {
    let releaseVersion: String
    let audience: String

    init(releaseVersion: String, audience: String = "Internal") {
        self.releaseVersion = releaseVersion
        self.audience = audience
    }
}
