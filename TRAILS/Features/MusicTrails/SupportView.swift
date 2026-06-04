import AppKit
import SwiftUI

struct SupportView: View {
    let app: AppTag

    @Environment(AppState.self) private var appState
    @State private var selected: EmailMessage?
    @State private var tickets: [SupportTicketListItem] = []
    @State private var bugReports: [BugReportListItem] = []
    @State private var diagnostics: [ClientDiagnosticEventRecord] = []
    @State private var triageRuns: [AiTriageRunRecord] = []
    @State private var triageDraft: AiTriageRunRecord?
    @State private var triageContext: TriageContextRecord?
    @State private var githubCreateCandidate: AiTriageRunRecord?
    @State private var healthStatus: ApiHealthResponse?
    @State private var deepHealth: ApiHealthResponse?
    @State private var apiVersion: ApiVersionResponse?
    @State private var isLoadingInbox = false
    @State private var inboxError: String?
    @State private var searchText = ""
    @State private var lastChecked: Date?

    private var messages: [EmailMessage] {
        appState.emailService.messages
            .filter { $0.appTag == app }
            .filter { searchText.isEmpty || $0.subject.localizedCaseInsensitiveContains(searchText) || $0.from.localizedCaseInsensitiveContains(searchText) }
            .sorted { $0.receivedAt > $1.receivedAt }
    }

    var body: some View {
        TabView {
            supportInbox
                .tabItem { Label("Support Inbox", systemImage: "tray.full") }

            emailInbox
                .tabItem { Label("Email", systemImage: "envelope") }
        }
        .navigationTitle("\(app.displayName) Support")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { Task { await refreshSupportInbox() } } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
            }
        }
        .task { await refreshSupportInbox() }
        .confirmationDialog(
            "Create GitHub issue?",
            isPresented: Binding(
                get: { githubCreateCandidate != nil },
                set: { if !$0 { githubCreateCandidate = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Create Issue", role: .destructive) {
                if let candidate = githubCreateCandidate {
                    Task { await createGitHubIssue(for: candidate.id) }
                }
                githubCreateCandidate = nil
            }
            Button("Cancel", role: .cancel) { githubCreateCandidate = nil }
        } message: {
            Text("Server-side GitHub creation remains dry-run safe unless GitHub is explicitly enabled with a token.")
        }
    }

    private var supportInbox: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let inboxError {
                    Text(inboxError)
                        .font(.callout)
                        .foregroundStyle(.red)
                }

                healthCard

                SupportInboxSection(title: "Open Tickets", systemImage: "lifepreserver") {
                    if tickets.isEmpty {
                        SupportEmptyRow(text: isLoadingInbox ? "Loading tickets..." : "No support tickets returned.")
                    } else {
                        ForEach(tickets) { ticket in
                            SupportTicketInboxRow(ticket: ticket) {
                                Task { await createTicketDraft(ticket.id) }
                            }
                        }
                    }
                }

                SupportInboxSection(title: "Bug Reports", systemImage: "ladybug") {
                    if bugReports.isEmpty {
                        SupportEmptyRow(text: isLoadingInbox ? "Loading bug reports..." : "No bug reports returned.")
                    } else {
                        ForEach(bugReports) { bug in
                            BugReportInboxRow(bugReport: bug) {
                                Task { await createBugDraft(bug.id) }
                            }
                        }
                    }
                }

                SupportInboxSection(title: "Recent Diagnostics", systemImage: "waveform.path.ecg") {
                    if diagnostics.isEmpty {
                        SupportEmptyRow(text: isLoadingInbox ? "Loading diagnostics..." : "No diagnostic events returned.")
                    } else {
                        ForEach(diagnostics.prefix(12)) { event in
                            DiagnosticInboxRow(event: event)
                        }
                    }
                }

                triageRunsSection

                monitoringLinksSection

                if let triageDraft {
                    SupportInboxSection(title: "Latest Triage Draft", systemImage: "doc.plaintext") {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(triageDraft.githubIssueTitle ?? "Draft")
                                .font(.headline)
                            Text(triageDraft.summary)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                            if let action = triageDraft.recommendedAction {
                                Text(action)
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                            evidenceSummary
                            Button {
                                Task { await copyMarkdown(for: triageDraft.id) }
                            } label: {
                                Label("Copy GitHub Issue Draft", systemImage: "doc.on.doc")
                            }
                            .buttonStyle(.borderedProminent)
                            Button {
                                Task { await copySupportEmailDraft(for: triageDraft.id) }
                            } label: {
                                Label("Copy Support Email Draft", systemImage: "envelope")
                            }
                            .buttonStyle(.bordered)
                            Button(role: .destructive) {
                                githubCreateCandidate = triageDraft
                            } label: {
                                Label("Create GitHub Issue", systemImage: "exclamationmark.octagon")
                            }
                            .buttonStyle(.bordered)
                        }
                        .padding(12)
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // ── Health Card ───────────────────────────────────────────────────────────

    private var healthCard: some View {
        SupportInboxSection(title: "API Health", systemImage: "heart.text.square") {
            HStack(spacing: 16) {
                HealthBadge(label: "Health", status: healthStatus?.status)
                HealthBadge(label: "Deep", status: deepHealth?.status)
                if let ver = apiVersion?.version {
                    Text("v\(ver)").font(.caption).foregroundStyle(.secondary)
                }
                if let env = apiVersion?.environment {
                    Text(env).font(.caption2).foregroundStyle(.tertiary)
                }
                Spacer()
                if let lastChecked {
                    Text("Checked \(lastChecked, style: .relative) ago")
                        .font(.caption2).foregroundStyle(.tertiary)
                }
            }
            if let entries = deepHealth?.entries, !entries.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(entries.sorted(by: { $0.key < $1.key }), id: \.key) { key, entry in
                        HStack(spacing: 6) {
                            Circle()
                                .fill(entry.status == "Healthy" ? Color.green : Color.orange)
                                .frame(width: 6, height: 6)
                            Text(key).font(.caption2).foregroundStyle(.secondary)
                            Text(entry.status).font(.caption2).foregroundStyle(entry.status == "Healthy" ? .green : .orange)
                        }
                    }
                }
                .padding(.top, 4)
            }
        }
    }

    // ── Triage Runs ───────────────────────────────────────────────────────────

    private var triageRunsSection: some View {
        SupportInboxSection(title: "AI Triage Runs", systemImage: "brain") {
            if triageRuns.isEmpty {
                SupportEmptyRow(text: isLoadingInbox ? "Loading triage runs..." : "No triage runs recorded.")
            } else {
                ForEach(triageRuns.prefix(10)) { run in
                    TriageRunRow(run: run,
                        onCopyMarkdown: run.githubIssueBody != nil ? { Task { await copyMarkdownDirect(run) } } : nil,
                        onCopyReply: run.supportEmailBody != nil ? { copyReplyDirect(run) } : nil)
                }
            }
        }
    }

    // ── Monitoring Links ──────────────────────────────────────────────────────

    private var monitoringLinksSection: some View {
        SupportInboxSection(title: "Monitoring", systemImage: "antenna.radiowaves.left.and.right") {
            HStack(spacing: 10) {
                MonitoringLink(label: "Grafana", systemImage: "chart.bar.xaxis", url: AppConfig.grafanaURL)
                MonitoringLink(label: "Uptime Kuma", systemImage: "clock.badge.checkmark", url: AppConfig.uptimeKumaURL)
                MonitoringLink(label: "Prometheus", systemImage: "gauge", url: AppConfig.prometheusURL)
            }
        }
    }

    @ViewBuilder
    private var evidenceSummary: some View {
        if let triageContext {
            VStack(alignment: .leading, spacing: 6) {
                Text("Evidence")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                Text("Logs: \(triageContext.lokiLogs.count) • Prometheus: \(triageContext.prometheusTargets.count) • Kuma: \(triageContext.uptimeKumaMonitors.count) • Diagnostics: \(triageContext.clientDiagnostics.count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ForEach(triageContext.warnings, id: \.message) { warning in
                    Text("\(warning.integration): \(warning.message)")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
        } else if let confidence = triageDraft?.confidenceScore {
            Text("Confidence: \(Int(confidence * 100))%")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var emailInbox: some View {
        NavigationSplitView {
            List(messages, selection: $selected) { msg in
                SupportMessageRow(message: msg).tag(msg)
            }
            .listStyle(.plain)
            .overlay {
                if messages.isEmpty {
                    ContentUnavailableView(
                        searchText.isEmpty ? "No Support Emails" : "No Results",
                        systemImage: "envelope",
                        description: Text(searchText.isEmpty ? "All support emails for \(app.displayName) will appear here." : "Try a different search.")
                    )
                }
            }
        } detail: {
            if let msg = selected {
                SupportMessageDetail(message: msg)
            } else {
                ContentUnavailableView("Select a Message", systemImage: "envelope")
            }
        }
        .searchable(text: $searchText, placement: .sidebar, prompt: "Search messages")
        .task { await appState.emailService.refresh() }
    }

    @MainActor
    private func refreshSupportInbox() async {
        isLoadingInbox = true
        inboxError = nil

        async let ticketRequest = APIClient.shared.listSupportTickets(for: app)
        async let bugRequest = APIClient.shared.listBugReports(for: app)
        async let eventRequest = APIClient.shared.listClientDiagnosticEvents(for: app)
        async let triageRequest = APIClient.shared.listTriageRuns(for: app, take: 20)
        async let healthRequest = APIClient.shared.getHealth(for: app)
        async let deepRequest = APIClient.shared.getDeepHealth(for: app)
        async let versionRequest = APIClient.shared.getApiVersion(for: app)

        do {
            tickets = try await ticketRequest
            bugReports = try await bugRequest
            diagnostics = try await eventRequest
            triageRuns = (try? await triageRequest) ?? []
        } catch {
            inboxError = error.localizedDescription
        }

        healthStatus = try? await healthRequest
        deepHealth = try? await deepRequest
        apiVersion = try? await versionRequest
        lastChecked = Date()
        isLoadingInbox = false
    }

    @MainActor
    private func createTicketDraft(_ id: UUID) async {
        do {
            triageDraft = try await APIClient.shared.generateTicketTriageRun(id, for: app)
            if let draft = triageDraft {
                triageContext = try? await APIClient.shared.getTriageRunContext(draft.id, for: app)
            }
        } catch {
            inboxError = error.localizedDescription
        }
    }

    @MainActor
    private func createBugDraft(_ id: UUID) async {
        do {
            triageDraft = try await APIClient.shared.generateBugReportTriageRun(id, for: app)
            if let draft = triageDraft {
                triageContext = try? await APIClient.shared.getTriageRunContext(draft.id, for: app)
            }
        } catch {
            inboxError = error.localizedDescription
        }
    }

    @MainActor
    private func copyMarkdown(for id: UUID) async {
        do {
            let markdown = try await APIClient.shared.getGitHubIssueMarkdown(id, for: app)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(markdown, forType: .string)
        } catch {
            inboxError = error.localizedDescription
        }
    }

    @MainActor
    private func copySupportEmailDraft(for id: UUID) async {
        do {
            let draft = try await APIClient.shared.getSupportEmailDraft(id, for: app)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString("Subject: \(draft.subject)\n\n\(draft.body)", forType: .string)
        } catch {
            inboxError = error.localizedDescription
        }
    }

    @MainActor
    private func createGitHubIssue(for id: UUID) async {
        do {
            let result = try await APIClient.shared.createGitHubIssue(id, for: app)
            inboxError = result.dryRun ? "GitHub dry run: \(result.message)" : result.message
        } catch {
            inboxError = error.localizedDescription
        }
    }

    @MainActor
    private func copyMarkdownDirect(_ run: AiTriageRunRecord) async {
        if let body = run.githubIssueBody {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(body, forType: .string)
        } else {
            do {
                let md = try await APIClient.shared.getGitHubIssueMarkdown(run.id, for: app)
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(md, forType: .string)
            } catch { inboxError = error.localizedDescription }
        }
    }

    private func copyReplyDirect(_ run: AiTriageRunRecord) {
        let subject = run.supportEmailSubject ?? ""
        let body = run.supportEmailBody ?? ""
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("Subject: \(subject)\n\n\(body)", forType: .string)
    }
}

private struct HealthBadge: View {
    let label: String
    let status: String?

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
            Text(label).font(.caption2).foregroundStyle(.secondary)
            Text(status ?? "—").font(.caption2).foregroundStyle(color)
        }
        .padding(.horizontal, 6).padding(.vertical, 3)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
    }

    private var color: Color {
        switch status?.lowercased() {
        case "healthy": return .green
        case "degraded": return .orange
        case "unhealthy": return .red
        default: return .gray
        }
    }
}

private struct TriageRunRow: View {
    let run: AiTriageRunRecord
    let onCopyMarkdown: (() -> Void)?
    let onCopyReply: (() -> Void)?

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Text(run.summary)
                    .font(.callout)
                    .fontWeight(.medium)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    if let area = run.suspectedArea {
                        Text(area).font(.caption).foregroundStyle(.secondary)
                    }
                    if let priority = run.suggestedPriority {
                        Text("•").font(.caption2).foregroundStyle(.tertiary)
                        Text(priority).font(.caption).foregroundStyle(.secondary)
                    }
                }
                if let confidence = run.confidenceScore {
                    Text("Confidence: \(Int(confidence * 100))%")
                        .font(.caption2).foregroundStyle(.tertiary)
                }
                Text(run.createdAtUtc, style: .date)
                    .font(.caption2).foregroundStyle(.tertiary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                TriageStatusPill(status: run.status)
                if let onCopyMarkdown {
                    Button { onCopyMarkdown() } label: {
                        Label("MD", systemImage: "doc.on.doc").font(.caption2)
                    }
                    .buttonStyle(.bordered).controlSize(.mini)
                }
                if let onCopyReply {
                    Button { onCopyReply() } label: {
                        Label("Reply", systemImage: "envelope").font(.caption2)
                    }
                    .buttonStyle(.bordered).controlSize(.mini)
                }
            }
        }
        .padding(10)
        Divider()
    }
}

private struct TriageStatusPill: View {
    let status: String
    var body: some View {
        Text(status)
            .font(.caption2).fontWeight(.semibold)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(pillColor.opacity(0.12), in: Capsule())
            .foregroundStyle(pillColor)
    }
    private var pillColor: Color {
        switch status.lowercased() {
        case "ready": return .green
        case "draft": return .blue
        case "failed": return .red
        default: return .gray
        }
    }
}

private struct MonitoringLink: View {
    let label: String
    let systemImage: String
    let url: URL

    var body: some View {
        Link(destination: url) {
            Label(label, systemImage: systemImage)
                .font(.caption)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
    }
}

private struct SupportInboxSection<Content: View>: View {
    let title: String
    let systemImage: String
    let content: Content

    init(title: String, systemImage: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.systemImage = systemImage
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: systemImage)
                .font(.title3)
                .fontWeight(.semibold)
            VStack(alignment: .leading, spacing: 8) {
                content
            }
        }
    }
}

private struct SupportEmptyRow: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct SupportTicketInboxRow: View {
    let ticket: SupportTicketListItem
    let createDraft: () -> Void

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(ticket.subject)
                    .font(.headline)
                Text("\(ticket.ticketNumber) • \(ticket.category) • \(ticket.severity) • \(ticket.status)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(ticket.createdAtUtc.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            Spacer()
            Button(action: createDraft) {
                Label("Draft", systemImage: "wand.and.stars")
            }
            .buttonStyle(.bordered)
        }
        .padding(12)
    }
}

private struct BugReportInboxRow: View {
    let bugReport: BugReportListItem
    let createDraft: () -> Void

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(bugReport.title)
                    .font(.headline)
                Text("\(bugReport.bugReportNumber) • \(bugReport.severity) • \(bugReport.status)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(bugReport.screenName ?? "No screen")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            Spacer()
            Button(action: createDraft) {
                Label("Draft", systemImage: "wand.and.stars")
            }
            .buttonStyle(.bordered)
        }
        .padding(12)
    }
}

private struct DiagnosticInboxRow: View {
    let event: ClientDiagnosticEventRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(event.eventType) • \(event.severity)")
                .font(.headline)
            Text(event.message)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            Text(event.createdAtUtc.formatted(date: .abbreviated, time: .shortened))
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(12)
    }
}

private struct SupportMessageRow: View {
    let message: EmailMessage

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(message.isRead ? Color.clear : Color.blue)
                .overlay(Circle().stroke(message.isRead ? Color.secondary.opacity(0.3) : Color.clear, lineWidth: 1))
                .frame(width: 8, height: 8)

            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(message.senderName)
                        .font(.callout)
                        .fontWeight(message.isRead ? .regular : .semibold)
                        .lineLimit(1)
                    Spacer()
                    Text(message.ageDescription)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                Text(message.subject)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(message.preview)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 3)
    }
}

private struct SupportMessageDetail: View {
    let message: EmailMessage

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(message.subject)
                        .font(.title2)
                        .fontWeight(.semibold)
                    HStack {
                        Text("From: \(message.from)")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(message.receivedAt.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }

                Divider()

                Text(message.preview)
                    .font(.body)

                Text("[ Full email body would be fetched from Microsoft Graph API ]")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .padding(.top, 8)

                Spacer()
            }
            .padding(24)
        }
        .navigationTitle(message.senderName)
    }
}
