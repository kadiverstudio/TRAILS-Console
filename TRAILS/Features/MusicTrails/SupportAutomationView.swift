import AppKit
import SwiftUI

struct SupportAutomationView: View {
    let app: AppTag

    @State private var routes: [NotificationRouteRecord] = []
    @State private var attempts: [NotificationAttemptRecord] = []
    @State private var policies: [EscalationPolicyRecord] = []
    @State private var timers: [EscalationTimerRecord] = []
    @State private var rules: [SupportAssignmentRuleRecord] = []
    @State private var digests: [DailySupportDigestRecord] = []
    @State private var weeklyReports: [WeeklyReliabilityReportRecord] = []
    @State private var kumaPolicy: KumaNotificationPolicyNotesRecord?
    @State private var isLoading = false
    @State private var loadError: String?
    @State private var processingTimers = false
    @State private var generatingDigest = false
    @State private var generatingWeekly = false
    @State private var confirmAction: AutomationConfirmAction?
    @State private var copiedMarkdown: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let loadError {
                    Text(loadError).font(.callout).foregroundStyle(.red)
                }

                automationStatusBadges

                routesSection
                attemptsSection
                escalationPoliciesSection
                escalationTimersSection
                assignmentRulesSection
                digestsSection
                weeklyReportsSection
                kumaSection
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("\(app.displayName) Support Automation")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { Task { await loadAll() } } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
            }
        }
        .task { await loadAll() }
        .confirmationDialog(
            confirmAction?.title ?? "",
            isPresented: Binding(get: { confirmAction != nil }, set: { if !$0 { confirmAction = nil } }),
            titleVisibility: .visible
        ) {
            if let action = confirmAction {
                Button(action.label, role: action.isDestructive ? .destructive : nil) {
                    Task { await action.perform() }
                    confirmAction = nil
                }
                Button("Cancel", role: .cancel) { confirmAction = nil }
            }
        } message: {
            Text(confirmAction?.message ?? "")
        }
    }

    // ── Integration status badges ────────────────────────────────────────────

    private var automationStatusBadges: some View {
        HStack(spacing: 8) {
            AutoBadge(label: "Email", status: badgeStatus(for: routes, channel: "Email"))
            AutoBadge(label: "Slack", status: badgeStatus(for: routes, channel: "Slack"))
            AutoBadge(label: "Push", status: badgeStatus(for: routes, channel: "Push"))
            AutoBadge(label: "Escalation", status: policies.isEmpty ? .missingConfig : policies.contains(where: { $0.isEnabled }) ? .enabled : .disabled)
            AutoBadge(label: "Assignment", status: rules.isEmpty ? .missingConfig : .enabled)
        }
    }

    private func badgeStatus(for routes: [NotificationRouteRecord], channel: String) -> AutoBadgeStatus {
        let matching = routes.filter { $0.channel == channel }
        if matching.isEmpty { return .missingConfig }
        if matching.allSatisfy({ $0.dryRun }) { return .dryRun }
        if matching.allSatisfy({ !$0.isEnabled }) { return .disabled }
        return .enabled
    }

    // ── Notification Routes ──────────────────────────────────────────────────

    private var routesSection: some View {
        AutoSection(title: "Notification Routes", systemImage: "arrow.triangle.branch") {
            if routes.isEmpty {
                AutoEmptyRow(text: isLoading ? "Loading routes..." : "No notification routes configured.")
            } else {
                ForEach(routes) { route in
                    RouteRow(route: route)
                }
            }
        }
    }

    // ── Notification Attempts ────────────────────────────────────────────────

    private var attemptsSection: some View {
        AutoSection(title: "Notification Attempts (50 recent)", systemImage: "paperplane") {
            if attempts.isEmpty {
                AutoEmptyRow(text: isLoading ? "Loading..." : "No notification attempts yet.")
            } else {
                ForEach(attempts.prefix(20)) { attempt in
                    AttemptRow(attempt: attempt, onRetry: attempt.status == "DryRun" || attempt.status == "Failed" ? {
                        confirmAction = AutomationConfirmAction(
                            title: "Retry Notification",
                            message: "This will retry the \(attempt.channel) attempt for route '\(attempt.routeName)'. Currently \(attempt.status).",
                            label: "Retry",
                            isDestructive: false,
                            perform: { await retryAttempt(attempt.id) }
                        )
                    } : nil)
                }
            }
        }
    }

    // ── Escalation Policies ──────────────────────────────────────────────────

    private var escalationPoliciesSection: some View {
        AutoSection(title: "Escalation Policies", systemImage: "exclamationmark.triangle") {
            if policies.isEmpty {
                AutoEmptyRow(text: isLoading ? "Loading..." : "No escalation policies configured.")
            } else {
                ForEach(policies) { policy in
                    PolicyRow(policy: policy)
                }
            }
        }
    }

    // ── Escalation Timers ────────────────────────────────────────────────────

    private var escalationTimersSection: some View {
        AutoSection(title: "Escalation Timers", systemImage: "timer") {
            HStack {
                Button {
                    confirmAction = AutomationConfirmAction(
                        title: "Process Escalation Timers",
                        message: "This will process all past-due escalation timers and create notification attempts (dry-run if not configured).",
                        label: "Process Timers",
                        isDestructive: false,
                        perform: { await processTimers() }
                    )
                } label: {
                    Label(processingTimers ? "Processing..." : "Process Due Timers", systemImage: "play.circle")
                }
                .buttonStyle(.bordered)
                .disabled(processingTimers)
            }
            .padding(.bottom, 4)

            if timers.isEmpty {
                AutoEmptyRow(text: "No escalation timers.")
            } else {
                ForEach(timers.prefix(15)) { timer in
                    TimerRow(timer: timer)
                }
            }
        }
    }

    // ── Assignment Rules ─────────────────────────────────────────────────────

    private var assignmentRulesSection: some View {
        AutoSection(title: "Assignment Rules", systemImage: "person.badge.key") {
            if rules.isEmpty {
                AutoEmptyRow(text: "No assignment rules configured. Using built-in defaults.")
            } else {
                ForEach(rules) { rule in
                    AssignmentRuleRow(rule: rule)
                }
            }
        }
    }

    // ── Daily Digests ────────────────────────────────────────────────────────

    private var digestsSection: some View {
        AutoSection(title: "Daily Support Digest", systemImage: "list.clipboard") {
            HStack(spacing: 8) {
                Button {
                    confirmAction = AutomationConfirmAction(
                        title: "Generate Daily Digest",
                        message: "Generate a new daily support digest for \(app.displayName).",
                        label: "Generate",
                        isDestructive: false,
                        perform: { await generateDigest() }
                    )
                } label: {
                    Label(generatingDigest ? "Generating..." : "Generate Digest", systemImage: "plus.circle")
                }
                .buttonStyle(.bordered)
                .disabled(generatingDigest)
            }
            .padding(.bottom, 4)

            if digests.isEmpty {
                AutoEmptyRow(text: "No digests generated yet.")
            } else {
                ForEach(digests.prefix(5)) { digest in
                    DigestRow(digest: digest)
                }
            }
        }
    }

    // ── Weekly Reports ───────────────────────────────────────────────────────

    private var weeklyReportsSection: some View {
        AutoSection(title: "Weekly Reliability Report", systemImage: "chart.line.uptrend.xyaxis") {
            HStack(spacing: 8) {
                Button {
                    confirmAction = AutomationConfirmAction(
                        title: "Generate Weekly Report",
                        message: "Generate a new weekly reliability report for \(app.displayName).",
                        label: "Generate",
                        isDestructive: false,
                        perform: { await generateWeeklyReport() }
                    )
                } label: {
                    Label(generatingWeekly ? "Generating..." : "Generate Weekly Report", systemImage: "plus.circle")
                }
                .buttonStyle(.bordered)
                .disabled(generatingWeekly)
            }
            .padding(.bottom, 4)

            if weeklyReports.isEmpty {
                AutoEmptyRow(text: "No weekly reports generated yet.")
            } else {
                ForEach(weeklyReports.prefix(4)) { report in
                    WeeklyReportRow(report: report)
                }
            }
        }
    }

    // ── Kuma Policy Notes ────────────────────────────────────────────────────

    private var kumaSection: some View {
        AutoSection(title: "Uptime Kuma Notification Policy Notes", systemImage: "antenna.radiowaves.left.and.right") {
            if let kuma = kumaPolicy {
                Button {
                    let text = kuma.policies.map { p in
                        "[\(p.severity)] \(p.monitorTag): \(p.description)\n  Channels: \(p.notificationChannels.joined(separator: ", "))\n  Note: \(p.escalationNote)"
                    }.joined(separator: "\n\n") + "\n\n## Setup Steps\n" + kuma.manualSetupSteps.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                } label: {
                    Label("Copy Kuma Setup Notes", systemImage: "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .padding(.bottom, 4)

                ForEach(kuma.policies, id: \.monitorTag) { policy in
                    KumaPolicyRow(policy: policy)
                }
            } else {
                AutoEmptyRow(text: isLoading ? "Loading Kuma policy notes..." : "Kuma policy notes unavailable.")
            }
        }
    }

    // ── Data loading ─────────────────────────────────────────────────────────

    @MainActor
    private func loadAll() async {
        isLoading = true
        loadError = nil
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.loadRoutes() }
            group.addTask { await self.loadAttempts() }
            group.addTask { await self.loadPolicies() }
            group.addTask { await self.loadTimers() }
            group.addTask { await self.loadRules() }
            group.addTask { await self.loadDigests() }
            group.addTask { await self.loadWeeklyReports() }
            group.addTask { await self.loadKumaPolicy() }
        }
        isLoading = false
    }

    @MainActor private func loadRoutes() async { routes = (try? await APIClient.shared.getNotificationRoutes(for: app)) ?? [] }
    @MainActor private func loadAttempts() async { attempts = (try? await APIClient.shared.getNotificationAttempts(for: app)) ?? [] }
    @MainActor private func loadPolicies() async { policies = (try? await APIClient.shared.getEscalationPolicies(for: app)) ?? [] }
    @MainActor private func loadTimers() async { timers = (try? await APIClient.shared.getEscalationTimers(for: app)) ?? [] }
    @MainActor private func loadRules() async { rules = (try? await APIClient.shared.getAssignmentRules(for: app)) ?? [] }
    @MainActor private func loadDigests() async { digests = (try? await APIClient.shared.listDailySupportDigests(for: app)) ?? [] }
    @MainActor private func loadWeeklyReports() async { weeklyReports = (try? await APIClient.shared.listWeeklyReliabilityReports(for: app)) ?? [] }
    @MainActor private func loadKumaPolicy() async { kumaPolicy = try? await APIClient.shared.getKumaNotificationPolicyNotes(for: app) }

    @MainActor
    private func retryAttempt(_ id: UUID) async {
        guard let updated = try? await APIClient.shared.retryNotificationAttempt(id, for: app) else { return }
        if let idx = attempts.firstIndex(where: { $0.id == id }) { attempts[idx] = updated }
        else { attempts.insert(updated, at: 0) }
    }

    @MainActor
    private func processTimers() async {
        processingTimers = true
        _ = try? await APIClient.shared.processEscalationTimers(for: app)
        await loadTimers()
        await loadAttempts()
        processingTimers = false
    }

    @MainActor
    private func generateDigest() async {
        generatingDigest = true
        if let digest = try? await APIClient.shared.generateDailySupportDigest(for: app) {
            digests.insert(digest, at: 0)
        }
        generatingDigest = false
    }

    @MainActor
    private func generateWeeklyReport() async {
        generatingWeekly = true
        if let report = try? await APIClient.shared.generateWeeklyReliabilityReport(for: app) {
            weeklyReports.insert(report, at: 0)
        }
        generatingWeekly = false
    }
}

// ── Helper types ─────────────────────────────────────────────────────────────

private struct AutomationConfirmAction {
    let title: String
    let message: String
    let label: String
    let isDestructive: Bool
    let perform: () async -> Void
}

private enum AutoBadgeStatus {
    case enabled, disabled, dryRun, missingConfig

    var label: String {
        switch self {
        case .enabled: "Enabled"
        case .disabled: "Disabled"
        case .dryRun: "Dry Run"
        case .missingConfig: "No Config"
        }
    }
    var color: Color {
        switch self {
        case .enabled: .green
        case .disabled: .secondary
        case .dryRun: .orange
        case .missingConfig: .red
        }
    }
}

// ── Subviews ──────────────────────────────────────────────────────────────────

private struct AutoBadge: View {
    let label: String
    let status: AutoBadgeStatus

    var body: some View {
        VStack(spacing: 2) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            Text(status.label)
                .font(.caption2).fontWeight(.semibold)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(status.color.opacity(0.15))
                .foregroundStyle(status.color)
                .clipShape(Capsule())
        }
    }
}

private struct AutoSection<Content: View>: View {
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
                .font(.title3).fontWeight(.semibold)
            VStack(alignment: .leading, spacing: 6) { content }
        }
    }
}

private struct AutoEmptyRow: View {
    let text: String
    var body: some View {
        Text(text).font(.callout).foregroundStyle(.secondary).padding(10)
    }
}

private struct RouteRow: View {
    let route: NotificationRouteRecord

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(route.routeName).font(.callout).fontWeight(.medium)
                Text(route.destination).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            ChannelBadge(channel: route.channel)
            if route.dryRun {
                Text("DRY RUN").font(.caption2).foregroundStyle(.orange).padding(.horizontal, 5).padding(.vertical, 2).background(Color.orange.opacity(0.1)).clipShape(Capsule())
            }
            if !route.isEnabled {
                Text("OFF").font(.caption2).foregroundStyle(.secondary).padding(.horizontal, 5).padding(.vertical, 2).background(Color.secondary.opacity(0.1)).clipShape(Capsule())
            }
        }
        .padding(8)
    }
}

private struct ChannelBadge: View {
    let channel: String

    private var color: Color {
        switch channel {
        case "Email": .blue
        case "Slack": .purple
        case "Push": .green
        default: .secondary
        }
    }

    var body: some View {
        Text(channel)
            .font(.caption2).fontWeight(.semibold)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(color.opacity(0.15))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }
}

private struct AttemptRow: View {
    let attempt: NotificationAttemptRecord
    let onRetry: (() -> Void)?

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(attempt.subject).font(.callout).fontWeight(.medium).lineLimit(1)
                Text(attempt.routeName).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            ChannelBadge(channel: attempt.channel)
            StatusBadge(status: attempt.status)
            if let onRetry {
                Button("Retry", action: onRetry).font(.caption).buttonStyle(.bordered)
            }
        }
        .padding(8)
    }
}

private struct StatusBadge: View {
    let status: String

    private var color: Color {
        switch status {
        case "Sent": .green
        case "Failed": .red
        case "DryRun": .orange
        case "Skipped": .secondary
        default: .secondary
        }
    }

    var body: some View {
        Text(status)
            .font(.caption2).fontWeight(.semibold)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(color.opacity(0.15))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }
}

private struct PolicyRow: View {
    let policy: EscalationPolicyRecord

    var body: some View {
        HStack {
            SeverityBadge2(severity: policy.severity)
            VStack(alignment: .leading, spacing: 2) {
                Text("First escalation: \(Int(policy.firstEscalationMinutes)) min").font(.callout)
                if let second = policy.secondEscalationMinutes {
                    Text("Second: \(Int(second)) min").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if !policy.isEnabled {
                Text("Disabled").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(8)
    }
}

private struct TimerRow: View {
    let timer: EscalationTimerRecord

    var body: some View {
        HStack {
            SeverityBadge2(severity: timer.severity)
            VStack(alignment: .leading, spacing: 2) {
                Text("Due: \(timer.dueAtUtc.formatted(date: .abbreviated, time: .shortened))").font(.callout)
                Text("Created: \(timer.createdAtUtc.formatted(date: .abbreviated, time: .shortened))").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            StatusBadge(status: timer.status)
        }
        .padding(8)
    }
}

private struct AssignmentRuleRow: View {
    let rule: SupportAssignmentRuleRecord

    var body: some View {
        HStack {
            Text(rule.category).font(.callout).fontWeight(.medium)
            if let sev = rule.severity {
                SeverityBadge2(severity: sev)
            }
            Spacer()
            Text(rule.assignedTeam).font(.caption).foregroundStyle(.secondary)
            Text("#\(rule.priorityOrder)").font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(8)
    }
}

private struct DigestRow: View {
    let digest: DailySupportDigestRecord

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(digest.periodStartUtc.formatted(date: .abbreviated, time: .omitted)).font(.callout).fontWeight(.medium)
                    Spacer()
                    if digest.criticalTickets > 0 {
                        Text("\(digest.criticalTickets) critical").font(.caption2).foregroundStyle(.red)
                    }
                }
                HStack(spacing: 12) {
                    StatChip(label: "Open", value: digest.openTickets)
                    StatChip(label: "New Bugs", value: digest.newBugReports)
                    StatChip(label: "Resolved", value: digest.resolvedTickets)
                    StatChip(label: "Alerts", value: digest.activeIncidents)
                }
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(digest.summaryMarkdown, forType: .string)
                } label: {
                    Label("Copy Markdown", systemImage: "doc.on.doc")
                }
                .font(.caption).buttonStyle(.borderless)
            }
        }
    }
}

private struct WeeklyReportRow: View {
    let report: WeeklyReliabilityReportRecord

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 6) {
                Text("Week of \(report.weekStartUtc.formatted(date: .abbreviated, time: .omitted))")
                    .font(.callout).fontWeight(.medium)
                Text(report.incidentSummary).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(report.recommendationsMarkdown, forType: .string)
                } label: {
                    Label("Copy Report", systemImage: "doc.on.doc")
                }
                .font(.caption).buttonStyle(.borderless)
            }
        }
    }
}

private struct KumaPolicyRow: View {
    let policy: KumaMonitorPolicyRecord

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            SeverityBadge2(severity: policy.severity)
            VStack(alignment: .leading, spacing: 2) {
                Text(policy.monitorTag).font(.callout).fontWeight(.medium)
                Text(policy.description).font(.caption).foregroundStyle(.secondary)
                Text(policy.notificationChannels.joined(separator: " · ")).font(.caption2).foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct StatChip: View {
    let label: String
    let value: Int

    var body: some View {
        VStack(spacing: 1) {
            Text("\(value)").font(.callout).fontWeight(.bold)
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
    }
}

private struct SeverityBadge2: View {
    let severity: String

    private var color: Color {
        switch severity {
        case "Critical": .red
        case "High": .orange
        case "Medium": .yellow
        default: .secondary
        }
    }

    var body: some View {
        Text(severity)
            .font(.caption2).fontWeight(.semibold)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(color.opacity(0.2))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }
}
