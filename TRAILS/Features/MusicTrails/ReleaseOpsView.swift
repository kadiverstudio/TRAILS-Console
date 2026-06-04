import AppKit
import SwiftUI

struct ReleaseOpsView: View {
    let app: AppTag

    @State private var deploymentCards: [DeploymentStatusCardRecord] = []
    @State private var githubWorkflows: [GitHubWorkflowStatusCardRecord] = []
    @State private var versionSnapshots: [ReleaseVersionSnapshotRecord] = []
    @State private var smokeTests: [PostDeploySmokeTestRecord] = []
    @State private var smokeTestResults: [PostDeploySmokeTestResultRecord] = []
    @State private var migrationHistory: [DatabaseMigrationVerificationRecord] = []
    @State private var rollbackChecklists: [RollbackChecklistRecord] = []
    @State private var releaseNotes: [ReleaseNotesDraftRecord] = []
    @State private var storeChecklists: [StoreSubmissionChecklistRecord] = []
    @State private var goNoGoGates: [GoNoGoGateRecord] = []
    @State private var rollbackTriggers: [IncidentRollbackTriggerRecord] = []

    @State private var isLoading = false
    @State private var loadError: String?
    @State private var confirmAction: ReleaseOpsConfirmAction?
    @State private var copiedMarkdown: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let loadError {
                    Text(loadError).font(.callout).foregroundStyle(.red)
                }

                statusBadges

                deploymentStatusSection
                githubWorkflowsSection
                versionSnapshotsSection
                smokeTestsSection
                smokeTestResultsSection
                migrationVerificationSection
                rollbackChecklistsSection
                releaseNotesSection
                storeChecklistsSection
                goNoGoGatesSection
                rollbackTriggersSection
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("\(app.displayName) Release Ops")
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

    // ── Status badges ─────────────────────────────────────────────────────────

    private var statusBadges: some View {
        HStack(spacing: 8) {
            let current = deploymentCards.filter { $0.status == "Current" }.count
            let total = deploymentCards.count
            ROBadge(label: "Deployment", status: total == 0 ? .unknown : current == total ? .ok : .warning)

            let ghEnabled = githubWorkflows.contains(where: { !$0.isDryRun })
            ROBadge(label: "GitHub CI", status: githubWorkflows.isEmpty ? .unknown : ghEnabled ? .ok : .dryRun)

            let lastMig = migrationHistory.first
            ROBadge(label: "Migrations", status: lastMig == nil ? .unknown : lastMig?.status == "Verified" ? .ok : .warning)

            let lastGate = goNoGoGates.first
            ROBadge(label: "Go/No-Go", status: lastGate == nil ? .unknown : lastGate?.status == "Go" ? .ok : lastGate?.status == "NoGo" ? .failing : .warning)

            let passedSmoke = smokeTestResults.prefix(5).filter { $0.status == "Pass" }.count
            ROBadge(label: "Smoke Tests", status: smokeTestResults.isEmpty ? .unknown : passedSmoke == min(5, smokeTestResults.count) ? .ok : .warning)
        }
    }

    // ── Deployment Status ─────────────────────────────────────────────────────

    private var deploymentStatusSection: some View {
        ROSection(title: "Deployment Status", systemImage: "square.stack.3d.up") {
            HStack(spacing: 8) {
                Button {
                    confirmAction = ReleaseOpsConfirmAction(
                        title: "Take Version Snapshot",
                        message: "Record the current running versions of all components for \(app.displayName).",
                        label: "Take Snapshot",
                        isDestructive: false,
                        perform: { await takeVersionSnapshot() }
                    )
                } label: {
                    Label("Snapshot Versions", systemImage: "camera")
                }
                .buttonStyle(.bordered)
            }
            .padding(.bottom, 4)

            if deploymentCards.isEmpty {
                ROEmptyRow(text: isLoading ? "Loading..." : "No deployment status records.")
            } else {
                ForEach(deploymentCards) { card in
                    DeploymentCardRow(card: card)
                }
            }
        }
    }

    // ── GitHub Workflows ──────────────────────────────────────────────────────

    private var githubWorkflowsSection: some View {
        ROSection(title: "GitHub Workflows", systemImage: "arrow.triangle.branch") {
            HStack(spacing: 8) {
                Button {
                    confirmAction = ReleaseOpsConfirmAction(
                        title: "Record Workflow Status",
                        message: "Record the current GitHub Actions deploy workflow status for \(app.displayName). GitHub integration must be enabled in config.",
                        label: "Record Status",
                        isDestructive: false,
                        perform: { await recordWorkflow() }
                    )
                } label: {
                    Label("Record Workflow", systemImage: "plus.circle")
                }
                .buttonStyle(.bordered)
            }
            .padding(.bottom, 4)

            if githubWorkflows.isEmpty {
                ROEmptyRow(text: isLoading ? "Loading..." : "No workflow records. GitHub integration may be disabled.")
            } else {
                ForEach(githubWorkflows) { wf in
                    WorkflowRow(workflow: wf)
                }
            }
        }
    }

    // ── Version Snapshots ─────────────────────────────────────────────────────

    private var versionSnapshotsSection: some View {
        ROSection(title: "Version Snapshots", systemImage: "camera.on.rectangle") {
            if versionSnapshots.isEmpty {
                ROEmptyRow(text: isLoading ? "Loading..." : "No version snapshots taken.")
            } else {
                ForEach(versionSnapshots.prefix(10)) { snap in
                    VersionSnapshotRow(snapshot: snap)
                }
            }
        }
    }

    // ── Smoke Tests ───────────────────────────────────────────────────────────

    private var smokeTestsSection: some View {
        ROSection(title: "Smoke Tests", systemImage: "flame") {
            HStack(spacing: 8) {
                Button {
                    confirmAction = ReleaseOpsConfirmAction(
                        title: "Run Smoke Tests (Dry Run)",
                        message: "Run smoke tests in dry-run mode — no real HTTP requests will be made. Results will be recorded as DryRun.",
                        label: "Run Dry Run",
                        isDestructive: false,
                        perform: { await runSmokeTests(dryRun: true) }
                    )
                } label: {
                    Label("Run (Dry Run)", systemImage: "play.circle")
                }
                .buttonStyle(.bordered)

                Button {
                    confirmAction = ReleaseOpsConfirmAction(
                        title: "Run Smoke Tests (Live)",
                        message: "Run live smoke tests against \(app.displayName) endpoints. This will make real HTTP GET requests.",
                        label: "Run Live",
                        isDestructive: false,
                        perform: { await runSmokeTests(dryRun: false) }
                    )
                } label: {
                    Label("Run Live", systemImage: "bolt.circle")
                }
                .buttonStyle(.bordered)
            }
            .padding(.bottom, 4)

            if smokeTests.isEmpty {
                ROEmptyRow(text: isLoading ? "Loading..." : "No smoke tests configured.")
            } else {
                ForEach(smokeTests) { test in
                    SmokeTestRow(test: test)
                }
            }
        }
    }

    // ── Smoke Test Results ────────────────────────────────────────────────────

    private var smokeTestResultsSection: some View {
        ROSection(title: "Smoke Test Results (50 recent)", systemImage: "checkmark.circle") {
            if smokeTestResults.isEmpty {
                ROEmptyRow(text: isLoading ? "Loading..." : "No smoke test results yet.")
            } else {
                ForEach(smokeTestResults.prefix(20)) { result in
                    SmokeTestResultRow(result: result)
                }
            }
        }
    }

    // ── DB Migration Verification ─────────────────────────────────────────────

    private var migrationVerificationSection: some View {
        ROSection(title: "DB Migration Verification", systemImage: "cylinder.split.1x2") {
            HStack(spacing: 8) {
                Button {
                    confirmAction = ReleaseOpsConfirmAction(
                        title: "Verify Migrations",
                        message: "Run a read-only check comparing applied vs pending EF Core migrations for \(app.displayName). No migrations will be applied.",
                        label: "Verify",
                        isDestructive: false,
                        perform: { await verifyMigrations() }
                    )
                } label: {
                    Label("Verify Migrations", systemImage: "checkmark.shield")
                }
                .buttonStyle(.bordered)
            }
            .padding(.bottom, 4)

            if migrationHistory.isEmpty {
                ROEmptyRow(text: isLoading ? "Loading..." : "No migration verifications recorded.")
            } else {
                ForEach(migrationHistory.prefix(10)) { record in
                    MigrationVerificationRow(record: record)
                }
            }
        }
    }

    // ── Rollback Checklists ───────────────────────────────────────────────────

    private var rollbackChecklistsSection: some View {
        ROSection(title: "Rollback Checklists", systemImage: "arrow.uturn.backward.circle") {
            if rollbackChecklists.isEmpty {
                ROEmptyRow(text: isLoading ? "Loading..." : "No rollback checklists generated.")
            } else {
                ForEach(rollbackChecklists.prefix(10)) { checklist in
                    RollbackChecklistRow(checklist: checklist, onCopy: {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(checklist.checklistMarkdown, forType: .string)
                        copiedMarkdown = checklist.id.uuidString
                    })
                }
            }
        }
    }

    // ── Release Notes ─────────────────────────────────────────────────────────

    private var releaseNotesSection: some View {
        ROSection(title: "Release Notes", systemImage: "doc.text") {
            if releaseNotes.isEmpty {
                ROEmptyRow(text: isLoading ? "Loading..." : "No release notes drafts.")
            } else {
                ForEach(releaseNotes.prefix(10)) { draft in
                    ReleaseNotesDraftRow(draft: draft, onApprove: draft.status == "Draft" ? {
                        confirmAction = ReleaseOpsConfirmAction(
                            title: "Approve Release Notes",
                            message: "Mark release notes for \(draft.version) (\(draft.platform)) as approved.",
                            label: "Approve",
                            isDestructive: false,
                            perform: { await approveReleaseNotes(draft.id) }
                        )
                    } : nil, onCopy: {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(draft.notesMarkdown, forType: .string)
                    })
                }
            }
        }
    }

    // ── Store Submission Checklists ───────────────────────────────────────────

    private var storeChecklistsSection: some View {
        ROSection(title: "Store Submission Checklists", systemImage: "app.badge.checkmark") {
            if storeChecklists.isEmpty {
                ROEmptyRow(text: isLoading ? "Loading..." : "No store submission checklists generated.")
            } else {
                ForEach(storeChecklists.prefix(10)) { checklist in
                    StoreChecklistRow(checklist: checklist, onCopy: {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(checklist.checklistMarkdown, forType: .string)
                    })
                }
            }
        }
    }

    // ── Go / No-Go Gates ─────────────────────────────────────────────────────

    private var goNoGoGatesSection: some View {
        ROSection(title: "Go / No-Go Gates", systemImage: "flag.checkered") {
            if goNoGoGates.isEmpty {
                ROEmptyRow(text: isLoading ? "Loading..." : "No go/no-go gates created.")
            } else {
                ForEach(goNoGoGates.prefix(5)) { gate in
                    GoNoGoGateRow(gate: gate)
                }
            }
        }
    }

    // ── Incident Rollback Triggers ────────────────────────────────────────────

    private var rollbackTriggersSection: some View {
        ROSection(title: "Incident Rollback Triggers", systemImage: "exclamationmark.triangle") {
            if rollbackTriggers.isEmpty {
                ROEmptyRow(text: isLoading ? "Loading..." : "No rollback triggers recorded.")
            } else {
                ForEach(rollbackTriggers.prefix(10)) { trigger in
                    RollbackTriggerRow(trigger: trigger)
                }
            }
        }
    }

    // ── Load ──────────────────────────────────────────────────────────────────

    private func loadAll() async {
        isLoading = true
        loadError = nil
        do {
            async let cards = APIClient.shared.getDeploymentStatus(for: app)
            async let workflows = APIClient.shared.getGitHubWorkflows(for: app)
            async let snapshots = APIClient.shared.getVersionSnapshots(for: app, take: 10)
            async let tests = APIClient.shared.getSmokeTests(for: app)
            async let results = APIClient.shared.getSmokeTestResults(for: app, take: 50)
            async let migrations = APIClient.shared.getMigrationHistory(for: app, take: 10)
            async let checklists = APIClient.shared.getRollbackChecklists(for: app, take: 10)
            async let notes = APIClient.shared.getReleaseNotes(for: app, take: 10)
            async let storeLists = APIClient.shared.getStoreSubmissionChecklists(for: app, take: 10)
            async let gates = APIClient.shared.getGoNoGoGates(for: app, take: 5)
            async let triggers = APIClient.shared.getIncidentRollbackTriggers(for: app, take: 10)

            (deploymentCards, githubWorkflows, versionSnapshots, smokeTests, smokeTestResults,
             migrationHistory, rollbackChecklists, releaseNotes, storeChecklists, goNoGoGates, rollbackTriggers) =
                try await (cards, workflows, snapshots, tests, results, migrations, checklists, notes, storeLists, gates, triggers)
        } catch {
            loadError = error.localizedDescription
        }
        isLoading = false
    }

    private func takeVersionSnapshot() async {
        do { let snap = try await APIClient.shared.takeVersionSnapshot(for: app)
            versionSnapshots.insert(snap, at: 0) } catch { loadError = error.localizedDescription }
    }

    private func recordWorkflow() async {
        do { let wf = try await APIClient.shared.recordGitHubWorkflow(workflowName: "deploy", branch: "main", for: app)
            githubWorkflows.insert(wf, at: 0) } catch { loadError = error.localizedDescription }
    }

    private func runSmokeTests(dryRun: Bool) async {
        do { _ = try await APIClient.shared.runSmokeTests(dryRun: dryRun, for: app)
            async let results = APIClient.shared.getSmokeTestResults(for: app, take: 50)
            smokeTestResults = try await results } catch { loadError = error.localizedDescription }
    }

    private func verifyMigrations() async {
        do { let record = try await APIClient.shared.verifyMigrations(for: app)
            migrationHistory.insert(record, at: 0) } catch { loadError = error.localizedDescription }
    }

    private func approveReleaseNotes(_ id: UUID) async {
        do { let updated = try await APIClient.shared.approveReleaseNotes(id, for: app)
            if let idx = releaseNotes.firstIndex(where: { $0.id == id }) { releaseNotes[idx] = updated }
        } catch { loadError = error.localizedDescription }
    }
}

// ── Private row/section helpers ───────────────────────────────────────────────

private struct ReleaseOpsConfirmAction {
    let title: String
    let message: String
    let label: String
    let isDestructive: Bool
    let perform: () async -> Void
}

private enum ROBadgeStatus { case ok, warning, failing, dryRun, unknown }

private struct ROBadge: View {
    let label: String
    let status: ROBadgeStatus

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
    }

    private var color: Color {
        switch status {
        case .ok: .green
        case .warning: .orange
        case .failing: .red
        case .dryRun: .yellow
        case .unknown: .gray
        }
    }
}

private struct ROSection<Content: View>: View {
    let title: String
    let systemImage: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 6) {
                content()
            }
            .padding(.top, 4)
        } label: {
            Label(title, systemImage: systemImage).font(.headline)
        }
    }
}

private struct ROEmptyRow: View {
    let text: String
    var body: some View {
        Text(text).font(.callout).foregroundStyle(.secondary).padding(.vertical, 4)
    }
}

private struct DeploymentCardRow: View {
    let card: DeploymentStatusCardRecord
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(card.serviceName).font(.callout).fontWeight(.medium)
                Text(card.environment).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                StatusPill(status: card.status)
                if let ver = card.deployedVersion {
                    Text(ver).font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 3)
        Divider()
    }
}

private struct WorkflowRow: View {
    let workflow: GitHubWorkflowStatusCardRecord
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(workflow.workflowName).font(.callout).fontWeight(.medium)
                Text("Branch: \(workflow.branch)").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                StatusPill(status: workflow.status)
                if workflow.isDryRun {
                    Text("dry-run").font(.caption2).foregroundStyle(.orange)
                }
            }
        }
        .padding(.vertical, 3)
        Divider()
    }
}

private struct VersionSnapshotRow: View {
    let snapshot: ReleaseVersionSnapshotRecord
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(snapshot.apiVersion ?? "—").font(.callout).fontWeight(.medium)
                Text("mobile: \(snapshot.mobileVersion ?? "—")  portal: \(snapshot.portalVersion ?? "—")")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(snapshot.createdAtUtc, style: .date).font(.caption2).foregroundStyle(.secondary)
        }
        .padding(.vertical, 3)
        Divider()
    }
}

private struct SmokeTestRow: View {
    let test: PostDeploySmokeTestRecord
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(test.testName).font(.callout).fontWeight(.medium)
                Text(test.endpointUrl).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            HStack(spacing: 6) {
                if !test.isEnabled {
                    Text("disabled").font(.caption2).foregroundStyle(.orange)
                }
                Text("→ \(test.expectedHttpStatus)").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 3)
        Divider()
    }
}

private struct SmokeTestResultRow: View {
    let result: PostDeploySmokeTestResultRecord
    var body: some View {
        HStack {
            StatusPill(status: result.status)
            if let msg = result.errorMessage {
                Text(msg).font(.caption).foregroundStyle(.red).lineLimit(1)
            } else if let code = result.actualHttpStatus {
                Text("HTTP \(code)").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if result.dryRun { Text("dry-run").font(.caption2).foregroundStyle(.orange) }
            Text(result.createdAtUtc, style: .time).font(.caption2).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        Divider()
    }
}

private struct MigrationVerificationRow: View {
    let record: DatabaseMigrationVerificationRecord
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                StatusPill(status: record.status)
                Text("Applied: \(record.appliedMigrationsCount)  Pending: \(record.pendingMigrationsCount)")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(record.createdAtUtc, style: .date).font(.caption2).foregroundStyle(.secondary)
        }
        .padding(.vertical, 3)
        Divider()
    }
}

private struct RollbackChecklistRow: View {
    let checklist: RollbackChecklistRecord
    let onCopy: () -> Void
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(checklist.targetService): \(checklist.fromVersion) → \(checklist.toVersion)")
                    .font(.callout).fontWeight(.medium)
                Text(checklist.reason).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            HStack(spacing: 6) {
                StatusPill(status: checklist.status)
                Button { onCopy() } label: { Image(systemName: "doc.on.doc") }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 3)
        Divider()
    }
}

private struct ReleaseNotesDraftRow: View {
    let draft: ReleaseNotesDraftRecord
    let onApprove: (() -> Void)?
    let onCopy: () -> Void
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("v\(draft.version) (\(draft.platform))").font(.callout).fontWeight(.medium)
                Text(draft.status).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            HStack(spacing: 6) {
                if let onApprove {
                    Button("Approve") { onApprove() }.buttonStyle(.bordered).controlSize(.small)
                }
                Button { onCopy() } label: { Image(systemName: "doc.on.doc") }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 3)
        Divider()
    }
}

private struct StoreChecklistRow: View {
    let checklist: StoreSubmissionChecklistRecord
    let onCopy: () -> Void
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(checklist.store) — v\(checklist.version)").font(.callout).fontWeight(.medium)
                StatusPill(status: checklist.status)
            }
            Spacer()
            HStack(spacing: 6) {
                if checklist.dryRun { Text("dry-run").font(.caption2).foregroundStyle(.orange) }
                Button { onCopy() } label: { Image(systemName: "doc.on.doc") }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 3)
        Divider()
    }
}

private struct GoNoGoGateRow: View {
    let gate: GoNoGoGateRecord
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("v\(gate.releaseVersion)").font(.callout).fontWeight(.medium)
                if let dec = gate.decision { Text("Decision: \(dec)").font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                StatusPill(status: gate.status)
                if gate.dryRun { Text("dry-run").font(.caption2).foregroundStyle(.orange) }
            }
        }
        .padding(.vertical, 3)
        Divider()
    }
}

private struct RollbackTriggerRow: View {
    let trigger: IncidentRollbackTriggerRecord
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(trigger.triggerReason).font(.callout).fontWeight(.medium).lineLimit(1)
                if let svc = trigger.serviceName { Text(svc).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                StatusPill(status: trigger.status)
                if trigger.dryRun { Text("dry-run").font(.caption2).foregroundStyle(.orange) }
            }
        }
        .padding(.vertical, 3)
        Divider()
    }
}

private struct StatusPill: View {
    let status: String
    var body: some View {
        Text(status)
            .font(.caption2)
            .fontWeight(.semibold)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(pillColor(for: status).opacity(0.15), in: Capsule())
            .foregroundStyle(pillColor(for: status))
    }

    private func pillColor(for status: String) -> Color {
        switch status.lowercased() {
        case "current", "verified", "go", "pass", "success", "approved", "finalized": return .green
        case "outofdate", "failed", "failure", "nogo", "fail", "cancelled": return .red
        case "pending", "running", "draft", "executing": return .blue
        case "dryrun", "disabled", "unknown": return .gray
        case "warning", "readytoexecute", "pendingapproval": return .orange
        default: return .secondary
        }
    }
}
