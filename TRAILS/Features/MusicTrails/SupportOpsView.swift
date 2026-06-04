import AppKit
import SwiftUI

struct SupportOpsView: View {
    let app: AppTag

    @State private var dashboard: SupportOpsDashboardRecord?
    @State private var alerts: [SupportAlertCardRecord] = []
    @State private var timeline: [IncidentTimelineRecord] = []
    @State private var slaStates: [SupportSlaStateRecord] = []
    @State private var deepLinks: [ObservabilityDeepLinkRecord] = []
    @State private var runbooks: [RunbookLinkRecord] = []
    @State private var stripeIssues: [StripeWebhookIssueCardRecord] = []
    @State private var backupCards: [BackupFreshnessCardRecord] = []
    @State private var storeReviews: [StoreReviewIssueTagRecord] = []
    @State private var isLoading = false
    @State private var loadError: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let loadError {
                    Text(loadError)
                        .font(.callout)
                        .foregroundStyle(.red)
                }

                if let dashboard {
                    dashboardCards(dashboard)
                }

                OpsSection(title: "Active Alerts", systemImage: "bell.badge") {
                    if alerts.isEmpty {
                        OpsEmptyRow(text: isLoading ? "Loading alerts..." : "No active alerts.")
                    } else {
                        ForEach(alerts) { alert in
                            AlertCardRow(alert: alert, app: app, onAcknowledge: { Task { await acknowledgeAlert(alert.id) } }, onResolve: { Task { await resolveAlert(alert.id) } })
                        }
                    }
                }

                OpsSection(title: "SLA States", systemImage: "clock.badge.exclamationmark") {
                    if slaStates.isEmpty {
                        OpsEmptyRow(text: isLoading ? "Loading SLA data..." : "No open tickets with SLA data.")
                    } else {
                        ForEach(slaStates) { state in
                            SlaStateRow(state: state)
                        }
                    }
                }

                OpsSection(title: "Incident Timeline (30d)", systemImage: "timeline.selection") {
                    if timeline.isEmpty {
                        OpsEmptyRow(text: isLoading ? "Loading timeline..." : "No incidents in the last 30 days.")
                    } else {
                        ForEach(timeline.prefix(20)) { item in
                            TimelineRow(item: item)
                        }
                    }
                }

                OpsSection(title: "Stripe Webhook Issues (7d)", systemImage: "creditcard.trianglebadge.exclamationmark") {
                    if stripeIssues.isEmpty {
                        OpsEmptyRow(text: isLoading ? "Loading..." : "No Stripe webhook issues in the last 7 days.")
                    } else {
                        ForEach(stripeIssues) { issue in
                            StripeIssueRow(issue: issue)
                        }
                    }
                }

                OpsSection(title: "Backup Freshness", systemImage: "externaldrive.badge.checkmark") {
                    ForEach(backupCards, id: \.backupName) { card in
                        BackupRow(card: card)
                    }
                }

                OpsSection(title: "Store Review Tags", systemImage: "star.bubble") {
                    if storeReviews.isEmpty {
                        OpsEmptyRow(text: "No store review tags recorded.")
                    } else {
                        ForEach(storeReviews) { review in
                            StoreReviewRow(review: review)
                        }
                    }
                }

                OpsSection(title: "Observability Deep Links", systemImage: "link") {
                    ForEach(deepLinks, id: \.url) { link in
                        DeepLinkRow(link: link)
                    }
                }

                OpsSection(title: "Runbooks", systemImage: "doc.text") {
                    ForEach(runbooks, id: \.url) { book in
                        RunbookRow(book: book)
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("\(app.displayName) Support Ops")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { Task { await loadAll() } } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
            }
        }
        .task { await loadAll() }
    }

    @ViewBuilder
    private func dashboardCards(_ d: SupportOpsDashboardRecord) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12)], spacing: 12) {
            DashCard(label: "Open Tickets", value: "\(d.openTicketCount)", color: .blue)
            DashCard(label: "High/Critical", value: "\(d.highCriticalTicketCount)", color: d.highCriticalTicketCount > 0 ? .orange : .secondary)
            DashCard(label: "Open Bugs", value: "\(d.openBugReportCount)", color: .purple)
            DashCard(label: "Active Alerts", value: "\(d.activeAlertCount)", color: d.activeAlertCount > 0 ? .red : .secondary)
            DashCard(label: "SLA Breached", value: "\(d.slaBreachedCount)", color: d.slaBreachedCount > 0 ? .red : .green)
            DashCard(label: "Stripe Issues", value: "\(d.stripeWebhookIssueCount)", color: d.stripeWebhookIssueCount > 0 ? .orange : .secondary)
            DashCard(label: "Backup Status", value: d.backupFreshnessStatus, color: d.backupFreshnessStatus == "OK" ? .green : d.backupFreshnessStatus == "Unknown" ? .secondary : .red)
            DashCard(label: "Incidents (30d)", value: "\(d.recentIncidentCount)", color: .secondary)
        }
    }

    @MainActor
    private func loadAll() async {
        isLoading = true
        loadError = nil
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.loadDashboard() }
            group.addTask { await self.loadAlerts() }
            group.addTask { await self.loadTimeline() }
            group.addTask { await self.loadSla() }
            group.addTask { await self.loadDeepLinks() }
            group.addTask { await self.loadRunbooks() }
            group.addTask { await self.loadStripeIssues() }
            group.addTask { await self.loadBackup() }
            group.addTask { await self.loadStoreReviews() }
        }
        isLoading = false
    }

    @MainActor private func loadDashboard() async { dashboard = try? await APIClient.shared.getSupportOpsDashboard(for: app) }
    @MainActor private func loadAlerts() async { alerts = (try? await APIClient.shared.getSupportOpsAlerts(for: app)) ?? [] }
    @MainActor private func loadTimeline() async { timeline = (try? await APIClient.shared.getIncidentTimeline(for: app)) ?? [] }
    @MainActor private func loadSla() async { slaStates = (try? await APIClient.shared.getSupportSlaStates(for: app)) ?? [] }
    @MainActor private func loadDeepLinks() async { deepLinks = (try? await APIClient.shared.getObservabilityDeepLinks(for: app)) ?? [] }
    @MainActor private func loadRunbooks() async { runbooks = (try? await APIClient.shared.getRunbookLinks(for: app)) ?? [] }
    @MainActor private func loadStripeIssues() async { stripeIssues = (try? await APIClient.shared.getStripeWebhookIssueCards(for: app)) ?? [] }
    @MainActor private func loadBackup() async { backupCards = (try? await APIClient.shared.getBackupFreshnessCards(for: app)) ?? [] }
    @MainActor private func loadStoreReviews() async { storeReviews = (try? await APIClient.shared.getStoreReviewIssueTags(for: app)) ?? [] }

    @MainActor
    private func acknowledgeAlert(_ id: UUID) async {
        guard let updated = try? await APIClient.shared.acknowledgeSupportAlert(id, for: app) else { return }
        if let idx = alerts.firstIndex(where: { $0.id == id }) { alerts[idx] = updated }
    }

    @MainActor
    private func resolveAlert(_ id: UUID) async {
        if let _ = try? await APIClient.shared.resolveSupportAlert(id, for: app) {
            alerts.removeAll { $0.id == id }
        }
    }
}

// ── Reusable subviews ─────────────────────────────────────────────────────────

private struct DashCard: View {
    let label: String
    let value: String
    let color: Color

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 6) {
                Text(value)
                    .font(.title2)
                    .fontWeight(.bold)
                    .foregroundStyle(color)
                Text(label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct OpsSection<Content: View>: View {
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
            VStack(alignment: .leading, spacing: 6) {
                content
            }
        }
    }
}

private struct OpsEmptyRow: View {
    let text: String
    var body: some View {
        Text(text).font(.callout).foregroundStyle(.secondary).padding(10)
    }
}

private struct AlertCardRow: View {
    let alert: SupportAlertCardRecord
    let app: AppTag
    let onAcknowledge: () -> Void
    let onResolve: () -> Void

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    SeverityBadge(severity: alert.severity)
                    Text(alert.title).font(.headline)
                    Spacer()
                    Text(alert.status).font(.caption).foregroundStyle(.secondary)
                }
                Text(alert.summary).font(.callout).foregroundStyle(.secondary).lineLimit(3)
                if let action = alert.recommendedAction {
                    Text(action).font(.caption).foregroundStyle(.tertiary)
                }
                HStack(spacing: 8) {
                    if alert.status == "Active" {
                        Button("Acknowledge", action: onAcknowledge).buttonStyle(.bordered)
                    }
                    Button("Resolve", role: .destructive, action: onResolve).buttonStyle(.bordered)
                }
            }
        }
    }
}

private struct SlaStateRow: View {
    let state: SupportSlaStateRecord

    var body: some View {
        HStack {
            SeverityBadge(severity: state.severity)
            VStack(alignment: .leading, spacing: 2) {
                Text(state.ticketNumber).font(.headline)
                Text(state.slaLabel).font(.caption).foregroundStyle(state.isBreached ? .red : .secondary)
            }
            Spacer()
            Text(state.status).font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(10)
    }
}

private struct TimelineRow: View {
    let item: IncidentTimelineRecord

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: iconFor(item.source))
                .foregroundStyle(colorFor(item.severity))
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.callout).fontWeight(.medium).lineLimit(2)
                HStack(spacing: 6) {
                    Text(item.source).font(.caption2).foregroundStyle(.secondary)
                    Text(item.createdAtUtc.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(.tertiary)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func iconFor(_ source: String) -> String {
        switch source {
        case "ticket": "lifepreserver"
        case "bug": "ladybug"
        case "triage": "wand.and.stars"
        default: "circle.fill"
        }
    }

    private func colorFor(_ severity: String) -> Color {
        switch severity {
        case "Critical": .red
        case "High": .orange
        case "Medium": .yellow
        default: .secondary
        }
    }
}

private struct StripeIssueRow: View {
    let issue: StripeWebhookIssueCardRecord

    var body: some View {
        HStack {
            SeverityBadge(severity: issue.severity)
            VStack(alignment: .leading, spacing: 2) {
                Text(issue.eventType).font(.callout).fontWeight(.medium)
                Text(issue.message).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(issue.createdAtUtc.formatted(date: .abbreviated, time: .omitted)).font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(10)
    }
}

private struct BackupRow: View {
    let card: BackupFreshnessCardRecord

    var body: some View {
        HStack {
            Image(systemName: card.status == "OK" ? "checkmark.circle.fill" : card.status == "Failed" ? "xmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(card.status == "OK" ? Color.green : card.status == "Failed" ? Color.red : Color.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(card.backupName).font(.callout).fontWeight(.medium)
                Text(card.recommendedAction).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            if let age = card.ageHours {
                Text("\(Int(age))h ago").font(.caption2).foregroundStyle(.tertiary)
            }
        }
        .padding(10)
    }
}

private struct StoreReviewRow: View {
    let review: StoreReviewIssueTagRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(review.store).font(.caption).padding(.horizontal, 6).padding(.vertical, 2).background(Color.accentColor.opacity(0.15)).clipShape(Capsule())
                if let rating = review.rating {
                    Text("\(rating)★").font(.caption).foregroundStyle(.secondary)
                }
                SeverityBadge(severity: review.suggestedSeverity)
            }
            Text(review.reviewText).font(.callout).lineLimit(3).foregroundStyle(.secondary)
            Text(review.suggestedSupportAction).font(.caption).foregroundStyle(.tertiary)
        }
        .padding(10)
    }
}

private struct DeepLinkRow: View {
    let link: ObservabilityDeepLinkRecord

    var body: some View {
        HStack {
            Image(systemName: iconFor(link.type)).foregroundStyle(.secondary)
            Text(link.name).font(.callout)
            Spacer()
            if let url = URL(string: link.url) {
                Link("Open", destination: url).font(.caption).buttonStyle(.borderless)
            }
        }
        .padding(.vertical, 4)
    }

    private func iconFor(_ type: String) -> String {
        switch type {
        case "grafana": "chart.xyaxis.line"
        case "prometheus": "gauge.with.dots.needle.bottom.50percent"
        case "loki": "doc.text.magnifyingglass"
        case "kuma": "antenna.radiowaves.left.and.right"
        default: "link"
        }
    }
}

private struct RunbookRow: View {
    let book: RunbookLinkRecord

    var body: some View {
        HStack {
            Image(systemName: "doc.text").foregroundStyle(.secondary)
            Text(book.name).font(.callout)
            Spacer()
            if let url = URL(string: book.url) {
                Link("Open", destination: url).font(.caption).buttonStyle(.borderless)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct SeverityBadge: View {
    let severity: String

    var body: some View {
        Text(severity)
            .font(.caption2)
            .fontWeight(.semibold)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.2))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }

    private var color: Color {
        switch severity {
        case "Critical": .red
        case "High": .orange
        case "Medium": .yellow
        default: .secondary
        }
    }
}
