import SwiftUI

@Observable
private final class BillingViewModel {
    var summary: BillingSummaryRecord?
    var snapshot: BillingDiagnosticSnapshotRecord?
    var issues: [BillingIssueRecord] = []
    var webhookLog: [StripeWebhookEventLogRecord] = []
    var syncIssues: [SubscriptionSyncIssueRecord] = []
    var trialIssues: [TrialExpirationIssueRecord] = []
    var checkoutIssues: [CheckoutSessionIssueRecord] = []

    var isLoading = false
    var isRunningDiagnostic = false
    var isRunningUserDiagnostic = false
    var errorMessage: String?
    var userDiagnosticInput: String = ""
    var userDiagnostic: UserBillingDiagnosticRecord?
    var triageDraft: BillingTriageDraftRecord?
    var isCreatingTriage = false

    private let app: AppTag

    init(app: AppTag) { self.app = app }

    @MainActor
    func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        async let summaryRequest   = APIClient.shared.getBillingSummary(for: app)
        async let snapshotRequest  = APIClient.shared.getLatestBillingDiagnosticSnapshot(for: app)
        async let issuesRequest    = APIClient.shared.listBillingIssues(for: app, take: 50)
        async let webhookRequest   = APIClient.shared.listWebhookEventLog(for: app, take: 50)
        async let syncRequest      = APIClient.shared.listSubscriptionSyncIssues(for: app, take: 30)
        async let trialRequest     = APIClient.shared.listTrialExpirationIssues(for: app, take: 30)
        async let checkoutRequest  = APIClient.shared.listCheckoutSessionIssues(for: app, take: 30)

        summary        = try? await summaryRequest
        snapshot       = try? await snapshotRequest
        issues         = (try? await issuesRequest) ?? []
        webhookLog     = (try? await webhookRequest) ?? []
        syncIssues     = (try? await syncRequest) ?? []
        trialIssues    = (try? await trialRequest) ?? []
        checkoutIssues = (try? await checkoutRequest) ?? []
    }

    @MainActor
    func runDiagnostic() async {
        isRunningDiagnostic = true
        defer { isRunningDiagnostic = false }
        if let snap = try? await APIClient.shared.runBillingDiagnostic(for: app) {
            snapshot = snap
        }
    }

    @MainActor
    func runUserDiagnostic() async {
        let userId = userDiagnosticInput.trimmingCharacters(in: .whitespaces)
        guard !userId.isEmpty else { return }
        isRunningUserDiagnostic = true
        defer { isRunningUserDiagnostic = false }
        userDiagnostic = try? await APIClient.shared.runBillingDiagnosticForUser(userId, for: app)
    }

    @MainActor
    func createTriage(for issue: BillingIssueRecord) async {
        isCreatingTriage = true
        defer { isCreatingTriage = false }
        triageDraft = try? await APIClient.shared.createBillingIssueTriage(for: app, issueId: issue.id)
    }

    @MainActor
    func dismissIssue(_ issue: BillingIssueRecord) async {
        if let updated = try? await APIClient.shared.updateBillingIssueStatus(for: app, id: issue.id, status: "dismissed") {
            issues.replace(issue, with: updated)
        }
    }

    @MainActor
    func resolveIssue(_ issue: BillingIssueRecord) async {
        if let updated = try? await APIClient.shared.updateBillingIssueStatus(for: app, id: issue.id, status: "resolved") {
            issues.replace(issue, with: updated)
        }
    }
}

private extension Array where Element == BillingIssueRecord {
    mutating func replace(_ old: BillingIssueRecord, with new: BillingIssueRecord) {
        if let idx = firstIndex(where: { $0.id == old.id }) { self[idx] = new }
    }
}

struct BillingView: View {
    let app: AppTag

    @State private var vm: BillingViewModel

    init(app: AppTag) {
        self.app = app
        _vm = State(wrappedValue: BillingViewModel(app: app))
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                summaryCard
                billingIssuesSection
                subscriptionSyncSection
                trialExpirationSection
                checkoutIssuesSection
                webhookLogSection
                userDiagnosticSection
            }
            .padding()
        }
        .navigationTitle("Billing — \(app.displayName)")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    Task { await vm.runDiagnostic() }
                } label: {
                    if vm.isRunningDiagnostic {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Run Diagnostic", systemImage: "stethoscope")
                    }
                }
                .disabled(vm.isRunningDiagnostic)

                Button {
                    Task { await vm.load() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .disabled(vm.isLoading)
            }
        }
        .task { await vm.load() }
        .overlay {
            if vm.isLoading && vm.summary == nil {
                ProgressView("Loading billing data…")
            }
        }
    }

    // MARK: - Summary Card

    private var summaryCard: some View {
        GroupBox("Billing Summary") {
            if let s = vm.summary {
                Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 8) {
                    GridRow {
                        BillingStatCell(label: "Active", value: "\(s.activeSubscriptions)", color: .green)
                        BillingStatCell(label: "Past Due", value: "\(s.pastDueSubscriptions)", color: s.pastDueSubscriptions > 0 ? .red : .secondary)
                        BillingStatCell(label: "Trialing", value: "\(s.trialingSubscriptions)", color: .blue)
                    }
                    GridRow {
                        BillingStatCell(label: "Open Issues", value: "\(s.openIssues)", color: s.openIssues > 0 ? .orange : .secondary)
                        BillingStatCell(label: "Failures (7d)", value: "\(s.paymentFailuresLast7Days)", color: s.paymentFailuresLast7Days > 0 ? .red : .secondary)
                        BillingStatCell(label: "Sync Issues", value: "\(s.unresolvedSyncIssues)", color: s.unresolvedSyncIssues > 0 ? .orange : .secondary)
                    }
                }
                .padding(.top, 6)

                if let snap = vm.snapshot {
                    Divider().padding(.vertical, 4)
                    HStack {
                        Text("Diagnostic snapshot")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(snap.capturedAtUtc, style: .relative)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("ago")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 12) {
                        Label("\(snap.stripeEventsLast24h) events (24h)", systemImage: "bolt")
                            .font(.caption2)
                        if snap.failedWebhookEvents > 0 {
                            Label("\(snap.failedWebhookEvents) failed webhooks", systemImage: "exclamationmark.triangle")
                                .font(.caption2)
                                .foregroundStyle(.red)
                        }
                    }
                }
            } else if !vm.isLoading {
                Text("No billing summary available.")
                    .foregroundStyle(.secondary)
                    .font(.callout)
            }
        }
    }

    // MARK: - Billing Issues

    private var billingIssuesSection: some View {
        BillingSection(title: "Billing Issues (\(vm.issues.filter { $0.status == "open" || $0.status == "investigating" }.count) open)") {
            if vm.issues.isEmpty {
                Text("No billing issues.")
                    .foregroundStyle(.secondary)
                    .font(.callout)
            } else {
                ForEach(vm.issues.prefix(25)) { issue in
                    BillingIssueRow(issue: issue) {
                        Task { await vm.resolveIssue(issue) }
                    } onDismiss: {
                        Task { await vm.dismissIssue(issue) }
                    } onTriage: {
                        Task { await vm.createTriage(for: issue) }
                    }
                    if issue.id != vm.issues.prefix(25).last?.id {
                        Divider()
                    }
                }
            }
            if let draft = vm.triageDraft {
                Divider().padding(.vertical, 4)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Triage Draft")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(draft.suggestedTitle)
                        .font(.callout)
                        .fontWeight(.medium)
                    Text(draft.suggestedBody)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("Copy to Clipboard") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString("\(draft.suggestedTitle)\n\n\(draft.suggestedBody)", forType: .string)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
                .padding(.top, 4)
            }
        }
    }

    // MARK: - User Diagnostic

    private var userDiagnosticSection: some View {
        BillingSection(title: "User Billing Diagnostic") {
            HStack {
                TextField("User ID (UUID)", text: $vm.userDiagnosticInput)
                    .textFieldStyle(.roundedBorder)
                Button {
                    Task { await vm.runUserDiagnostic() }
                } label: {
                    if vm.isRunningUserDiagnostic {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Run")
                    }
                }
                .disabled(vm.isRunningUserDiagnostic || vm.userDiagnosticInput.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let diag = vm.userDiagnostic {
                Divider().padding(.vertical, 6)
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
                    if let status = diag.subscriptionStatus {
                        GridRow {
                            Text("Status").font(.caption).foregroundStyle(.secondary)
                            Text(status).font(.callout)
                        }
                    }
                    if let tier = diag.subscriptionTier {
                        GridRow {
                            Text("Tier").font(.caption).foregroundStyle(.secondary)
                            Text(tier).font(.callout)
                        }
                    }
                    if let cus = diag.stripeCustomerId {
                        GridRow {
                            Text("Stripe customer").font(.caption).foregroundStyle(.secondary)
                            Text(cus).font(.system(.caption, design: .monospaced))
                        }
                    }
                    GridRow {
                        Text("Open issues").font(.caption).foregroundStyle(.secondary)
                        Text("\(diag.openBillingIssues)").font(.callout)
                            .foregroundStyle(diag.openBillingIssues > 0 ? .orange : .primary)
                    }
                    GridRow {
                        Text("Sync issues").font(.caption).foregroundStyle(.secondary)
                        Text("\(diag.openSyncIssues)").font(.callout)
                            .foregroundStyle(diag.openSyncIssues > 0 ? .orange : .primary)
                    }
                }
                Text(diag.diagnosticSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
            }
        }
    }

    // MARK: - Subscription Sync Issues

    private var subscriptionSyncSection: some View {
        BillingSection(title: "Subscription Sync Issues (\(vm.syncIssues.filter { !$0.resolved }.count))") {
            if vm.syncIssues.isEmpty {
                Text("No sync issues detected.")
                    .foregroundStyle(.secondary)
                    .font(.callout)
            } else {
                ForEach(vm.syncIssues.prefix(15)) { issue in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(issue.stripeSubscriptionId)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                            Spacer()
                            BillingStatusPill(text: issue.resolved ? "Resolved" : "Open",
                                             color: issue.resolved ? .green : .orange)
                        }
                        Text(issue.syncIssueDescription)
                            .font(.callout)
                        HStack(spacing: 8) {
                            Text("Local: \(issue.localStatus)")
                                .font(.caption)
                            Text("Stripe: \(issue.stripeStatus)")
                                .font(.caption)
                        }
                        .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                    if issue.id != vm.syncIssues.prefix(15).last?.id {
                        Divider()
                    }
                }
            }
        }
    }

    // MARK: - Trial Expiration Issues

    private var trialExpirationSection: some View {
        BillingSection(title: "Trial Expirations (\(vm.trialIssues.count))") {
            if vm.trialIssues.isEmpty {
                Text("No trial expiration issues.")
                    .foregroundStyle(.secondary)
                    .font(.callout)
            } else {
                ForEach(vm.trialIssues.prefix(15)) { issue in
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(issue.stripeSubscriptionId)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                            HStack(spacing: 4) {
                                Text("Trial ends:")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(issue.trialEndsAt, style: .date)
                                    .font(.caption)
                                    .foregroundStyle(issue.trialEndsAt < Date() ? .red : .primary)
                            }
                        }
                        Spacer()
                        BillingStatusPill(text: issue.status, color: statusColor(issue.status))
                    }
                    .padding(.vertical, 4)
                    if issue.id != vm.trialIssues.prefix(15).last?.id {
                        Divider()
                    }
                }
            }
        }
    }

    // MARK: - Checkout Session Issues

    private var checkoutIssuesSection: some View {
        BillingSection(title: "Checkout Session Issues (\(vm.checkoutIssues.count))") {
            if vm.checkoutIssues.isEmpty {
                Text("No checkout session issues.")
                    .foregroundStyle(.secondary)
                    .font(.callout)
            } else {
                ForEach(vm.checkoutIssues.prefix(15)) { issue in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(issue.issueType.replacingOccurrences(of: "_", with: " ").capitalized)
                                .font(.callout)
                            Spacer()
                            BillingStatusPill(text: issue.status, color: statusColor(issue.status))
                        }
                        Text(issue.checkoutSessionId)
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundStyle(.secondary)
                        if let notes = issue.notes {
                            Text(notes)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                    if issue.id != vm.checkoutIssues.prefix(15).last?.id {
                        Divider()
                    }
                }
            }
        }
    }

    // MARK: - Webhook Log

    private var webhookLogSection: some View {
        BillingSection(title: "Recent Webhook Events") {
            if vm.webhookLog.isEmpty {
                Text("No webhook events logged.")
                    .foregroundStyle(.secondary)
                    .font(.callout)
            } else {
                ForEach(vm.webhookLog.prefix(20)) { log in
                    HStack(alignment: .top) {
                        Circle()
                            .fill(log.status == "failed" ? Color.red : log.status == "processed" ? Color.green : Color.orange)
                            .frame(width: 7, height: 7)
                            .padding(.top, 5)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(log.eventType)
                                    .font(.callout)
                                Spacer()
                                Text(log.receivedAtUtc, style: .relative)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            if let action = log.actionTaken {
                                Text(action.replacingOccurrences(of: "_", with: " "))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            if let err = log.errorMessage {
                                Text(err)
                                    .font(.caption)
                                    .foregroundStyle(.red)
                            }
                        }
                    }
                    .padding(.vertical, 3)
                    if log.id != vm.webhookLog.prefix(20).last?.id {
                        Divider()
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    private func statusColor(_ status: String) -> Color {
        switch status {
        case "open":          return .orange
        case "investigating": return .yellow
        case "resolved":      return .green
        case "dismissed":     return .secondary
        default:              return .secondary
        }
    }
}

// MARK: - Private Types

private struct BillingSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        GroupBox(title) {
            VStack(alignment: .leading, spacing: 0) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct BillingStatCell: View {
    let label: String
    let value: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(.title2, design: .rounded))
                .fontWeight(.semibold)
                .foregroundStyle(color)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(minWidth: 80, alignment: .leading)
    }
}

private struct BillingStatusPill: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text.replacingOccurrences(of: "_", with: " ").capitalized)
            .font(.system(size: 10, weight: .semibold))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }
}

private struct BillingIssueRow: View {
    let issue: BillingIssueRecord
    let onResolve: () -> Void
    let onDismiss: () -> Void
    let onTriage: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(issue.title)
                        .font(.callout)
                        .fontWeight(.medium)
                    Text(issue.issueType.replacingOccurrences(of: "_", with: " ").capitalized)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                BillingStatusPill(text: issue.severity, color: severityColor(issue.severity))
                BillingStatusPill(text: issue.status, color: statusColor(issue.status))
            }

            if let customer = issue.stripeCustomerId {
                Text("Customer: \(customer)")
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            if let note = issue.adminNote {
                Text("Note: \(note)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .italic()
            }

            if issue.status == "open" || issue.status == "investigating" {
                HStack(spacing: 8) {
                    Button("Mark Resolved", action: onResolve)
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    Button("Dismiss", action: onDismiss)
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .foregroundStyle(.secondary)
                    Button("Create Triage", action: onTriage)
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .foregroundStyle(.blue)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func severityColor(_ s: String) -> Color {
        switch s {
        case "critical": return .red
        case "high":     return .orange
        case "medium":   return .yellow
        default:         return .secondary
        }
    }

    private func statusColor(_ s: String) -> Color {
        switch s {
        case "open":          return .orange
        case "investigating": return .yellow
        case "resolved":      return .green
        case "dismissed":     return .secondary
        default:              return .secondary
        }
    }
}
