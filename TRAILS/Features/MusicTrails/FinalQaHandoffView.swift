import SwiftUI

@Observable
private final class FinalQaHandoffViewModel {
    var qaRuns: [FinalProductionQaRunRecord] = []
    var routeAudit: [FinalQaRouteAuditRecord] = []
    var checklists: [FinalQaChecklistRecord] = []
    var storeEvidence: [StoreReadinessEvidencePacketRecord] = []
    var knownIssues: [KnownIssueRecordModel] = []
    var rollbackPackets: [FinalQaRollbackPacketRecord] = []
    var handoffChecklists: [FinalQaHandoffChecklistRecord] = []
    var releaseNotesList: [MusicTrailsV1ReleaseNotesRecord] = []
    var launchArchives: [FinalQaLaunchArchiveRecord] = []

    var isLoading = false
    var isGenerating = false
    var errorMessage: String?
    var newVersion = ""

    @MainActor
    func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        async let runsReq      = APIClient.shared.listFinalQaRuns(take: 10)
        async let auditReq     = APIClient.shared.listRouteAudit(take: 50)
        async let checklistReq = APIClient.shared.listQaChecklists(take: 5)
        async let storeReq     = APIClient.shared.listStoreEvidence(take: 5)
        async let issuesReq    = APIClient.shared.listKnownIssues(take: 30)
        async let rollbackReq  = APIClient.shared.listRollbackPackets(take: 5)
        async let handoffReq   = APIClient.shared.listHandoffChecklists(take: 5)
        async let notesReq     = APIClient.shared.listFinalReleaseNotes(take: 10)
        async let archiveReq   = APIClient.shared.listLaunchArchives(take: 5)

        qaRuns           = (try? await runsReq) ?? []
        routeAudit       = (try? await auditReq) ?? []
        checklists       = (try? await checklistReq) ?? []
        storeEvidence    = (try? await storeReq) ?? []
        knownIssues      = (try? await issuesReq) ?? []
        rollbackPackets  = (try? await rollbackReq) ?? []
        handoffChecklists = (try? await handoffReq) ?? []
        releaseNotesList = (try? await notesReq) ?? []
        launchArchives   = (try? await archiveReq) ?? []
    }

    @MainActor
    func generateAll() async {
        guard !newVersion.isEmpty else { return }
        isGenerating = true
        errorMessage = nil
        defer { isGenerating = false }
        do {
            let run      = try await APIClient.shared.createFinalQaRun(CreateFinalQaRunBody(releaseVersion: newVersion))
            let _        = try await APIClient.shared.generateRouteAudit(GenerateRouteAuditBody(releaseVersion: newVersion, qaRunId: run.id))
            let _        = try await APIClient.shared.generateQaChecklist(GenerateFinalQaChecklistBody(releaseVersion: newVersion))
            let evidence = try await APIClient.shared.generateStoreEvidence(GenerateStoreEvidenceBody(releaseVersion: newVersion))
            let rollback = try await APIClient.shared.generateRollbackPacket(GenerateRollbackPacketBody(releaseVersion: newVersion))
            let handoff  = try await APIClient.shared.generateHandoffChecklist(GenerateHandoffChecklistBody(releaseVersion: newVersion))
            let notes    = try await APIClient.shared.generateFinalReleaseNotes(GenerateFinalReleaseNotesBody(releaseVersion: newVersion, audience: "Internal"))
            let _        = try await APIClient.shared.generateLaunchArchive(GenerateLaunchArchiveBody(
                releaseVersion: newVersion,
                storeEvidencePacketId: evidence.id,
                rollbackPacketId: rollback.id,
                handoffChecklistId: handoff.id,
                releaseNotesId: notes.id))
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct FinalQaHandoffView: View {
    let app: AppTag
    @State private var vm = FinalQaHandoffViewModel()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                headerSection
                if let err = vm.errorMessage {
                    Text(err).foregroundStyle(.red).font(.caption)
                }
                qaRunsSection
                routeAuditSection
                qaChecklistSection
                storeEvidenceSection
                knownIssuesSection
                rollbackSection
                handoffSection
                releaseNotesSection
                launchArchiveSection
                quickLinksSection
            }
            .padding()
        }
        .navigationTitle("Final QA / Handoff — Music Trails v1")
        .task { await vm.load() }
        .overlay {
            if vm.isLoading {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black.opacity(0.15))
            }
        }
    }

    // ── Header ────────────────────────────────────────────────────────────────

    private var headerSection: some View {
        GroupBox("Generate Full Handoff Packet") {
            HStack {
                TextField("Release version (e.g. 1.0.0)", text: $vm.newVersion)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 240)
                Button("Generate All") {
                    Task { await vm.generateAll() }
                }
                .disabled(vm.newVersion.isEmpty || vm.isGenerating)
                .keyboardShortcut(.return, modifiers: .command)
                if vm.isGenerating { ProgressView().controlSize(.small) }
            }
            .padding(.vertical, 4)
        }
    }

    // ── QA Runs ───────────────────────────────────────────────────────────────

    private var qaRunsSection: some View {
        GroupBox("Final QA Runs") {
            if vm.qaRuns.isEmpty {
                Text("No QA runs yet.").foregroundStyle(.secondary).font(.caption)
            } else {
                ForEach(vm.qaRuns.prefix(5)) { run in
                    HStack {
                        statusDot(run.status)
                        Text(run.releaseVersion).bold()
                        Text(run.status).foregroundStyle(.secondary).font(.caption)
                        Spacer()
                        Text(run.startedAtUtc, format: .dateTime.month().day().year()).font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                    Divider()
                }
            }
        }
    }

    // ── Route Audit ───────────────────────────────────────────────────────────

    private var routeAuditSection: some View {
        GroupBox("Route Audit") {
            let passed  = vm.routeAudit.filter { $0.status == "Passed" }.count
            let failed  = vm.routeAudit.filter { $0.status == "Failed" }.count
            let pending = vm.routeAudit.filter { $0.status == "NotChecked" }.count
            let total   = vm.routeAudit.count
            HStack(spacing: 16) {
                statPill("\(total)", label: "Total", color: .secondary)
                statPill("\(passed)", label: "Passed", color: .green)
                statPill("\(failed)", label: "Failed", color: .red)
                statPill("\(pending)", label: "Pending", color: .orange)
            }
            .padding(.vertical, 4)
        }
    }

    // ── QA Checklist ──────────────────────────────────────────────────────────

    private var qaChecklistSection: some View {
        GroupBox("Production QA Checklist") {
            if let cl = vm.checklists.first {
                let passed = cl.items.filter { $0.status == "Passed" }.count
                let total  = cl.items.count
                HStack {
                    ProgressView(value: Double(passed), total: Double(max(total, 1)))
                        .frame(maxWidth: 200)
                    Text("\(passed)/\(total) passed").font(.caption)
                    Spacer()
                    Text(cl.releaseVersion).bold().font(.caption)
                    statusDot(cl.status)
                }
            } else {
                Text("No checklist generated yet.").foregroundStyle(.secondary).font(.caption)
            }
        }
    }

    // ── Store Evidence ────────────────────────────────────────────────────────

    private var storeEvidenceSection: some View {
        GroupBox("Store Readiness Evidence") {
            if let packet = vm.storeEvidence.first {
                HStack {
                    statusDot(packet.status)
                    Text("v\(packet.releaseVersion)").bold()
                    Text(packet.status).foregroundStyle(.secondary).font(.caption)
                    Spacer()
                    Text(packet.createdAtUtc, format: .dateTime.month().day().year()).font(.caption2).foregroundStyle(.secondary)
                }
            } else {
                Text("No evidence packet generated yet.").foregroundStyle(.secondary).font(.caption)
            }
        }
    }

    // ── Known Issues ──────────────────────────────────────────────────────────

    private var knownIssuesSection: some View {
        GroupBox("Known Issues") {
            let open     = vm.knownIssues.filter { $0.status == "Open" || $0.status == "Accepted" }.count
            let critical = vm.knownIssues.filter { $0.severity == "Critical" }.count
            let high     = vm.knownIssues.filter { $0.severity == "High" }.count
            HStack(spacing: 16) {
                statPill("\(open)", label: "Open", color: open > 0 ? .orange : .green)
                statPill("\(critical)", label: "Critical", color: critical > 0 ? .red : .secondary)
                statPill("\(high)", label: "High", color: high > 0 ? .orange : .secondary)
            }
            .padding(.vertical, 4)
            if !vm.knownIssues.isEmpty {
                ForEach(vm.knownIssues.prefix(3)) { issue in
                    HStack {
                        severityDot(issue.severity)
                        Text(issue.title).lineLimit(1)
                        Spacer()
                        Text(issue.area).font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 1)
                    Divider()
                }
            }
        }
    }

    // ── Rollback Packet ───────────────────────────────────────────────────────

    private var rollbackSection: some View {
        GroupBox("Rollback Packet") {
            if let packet = vm.rollbackPackets.first {
                HStack {
                    statusDot(packet.status)
                    Text("v\(packet.releaseVersion)").bold()
                    Text(packet.environmentName).foregroundStyle(.secondary).font(.caption)
                    Spacer()
                    Text(packet.createdAtUtc, format: .dateTime.month().day().year()).font(.caption2).foregroundStyle(.secondary)
                }
                Text("Manual execution only — no automatic rollback")
                    .font(.caption2).foregroundStyle(.red).italic()
            } else {
                Text("No rollback packet generated yet.").foregroundStyle(.secondary).font(.caption)
            }
        }
    }

    // ── Operator Handoff ──────────────────────────────────────────────────────

    private var handoffSection: some View {
        GroupBox("Operator Handoff Checklist") {
            if let cl = vm.handoffChecklists.first {
                let complete = cl.items.filter { $0.status == "Complete" }.count
                let total    = cl.items.count
                HStack {
                    ProgressView(value: Double(complete), total: Double(max(total, 1)))
                        .frame(maxWidth: 200)
                    Text("\(complete)/\(total) complete").font(.caption)
                    Spacer()
                    statusDot(cl.status)
                }
            } else {
                Text("No handoff checklist generated yet.").foregroundStyle(.secondary).font(.caption)
            }
        }
    }

    // ── Release Notes ─────────────────────────────────────────────────────────

    private var releaseNotesSection: some View {
        GroupBox("v1.0 Release Notes") {
            if vm.releaseNotesList.isEmpty {
                Text("No release notes generated yet.").foregroundStyle(.secondary).font(.caption)
            } else {
                let audiences = ["Internal", "AppStore", "GooglePlay", "Public"]
                HStack(spacing: 8) {
                    ForEach(audiences, id: \.self) { audience in
                        let exists = vm.releaseNotesList.contains { $0.audience == audience }
                        HStack(spacing: 4) {
                            Image(systemName: exists ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(exists ? .green : .secondary)
                                .imageScale(.small)
                            Text(audience).font(.caption2)
                        }
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(Color.secondary.opacity(0.1), in: Capsule())
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    // ── Launch Archive ────────────────────────────────────────────────────────

    private var launchArchiveSection: some View {
        GroupBox("Production Launch Archive") {
            if let archive = vm.launchArchives.first {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        statusDot(archive.status)
                        Text("v\(archive.releaseVersion)").bold()
                        Text(archive.status).foregroundStyle(.secondary).font(.caption)
                        Spacer()
                        Text(archive.createdAtUtc, format: .dateTime.month().day().year()).font(.caption2).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 12) {
                        artifactBadge("Store Evidence", id: archive.storeEvidencePacketId)
                        artifactBadge("Rollback", id: archive.rollbackPacketId)
                        artifactBadge("Handoff", id: archive.handoffChecklistId)
                        artifactBadge("Release Notes", id: archive.releaseNotesId)
                    }
                }
            } else {
                Text("No launch archive generated yet.").foregroundStyle(.secondary).font(.caption)
            }
        }
    }

    // ── Quick Links ───────────────────────────────────────────────────────────

    private var quickLinksSection: some View {
        GroupBox("Quick Links") {
            HStack(spacing: 12) {
                Link("Uptime Kuma", destination: URL(string: "http://10.0.0.40:3001")!)
                Link("Grafana", destination: URL(string: "http://10.0.0.40:3000")!)
                Link("App Store Connect", destination: URL(string: "https://appstoreconnect.apple.com")!)
                Link("Google Play Console", destination: URL(string: "https://play.google.com/console")!)
            }
            .font(.caption)
            .padding(.vertical, 4)
            Text("No automatic store submission or deployment — all actions are manual.")
                .font(.caption2).foregroundStyle(.secondary).italic()
        }
    }

    // ── Helpers ───────────────────────────────────────────────────────────────

    private func statusDot(_ status: String) -> some View {
        Circle().fill(colorForStatus(status)).frame(width: 8, height: 8)
    }

    private func severityDot(_ severity: String) -> some View {
        Circle().fill(colorForSeverity(severity)).frame(width: 8, height: 8)
    }

    private func colorForStatus(_ status: String) -> Color {
        switch status {
        case "Passed", "Complete", "Ready": return .green
        case "Failed": return .red
        case "Running", "NeedsReview", "Warning": return .orange
        default: return .secondary
        }
    }

    private func colorForSeverity(_ severity: String) -> Color {
        switch severity {
        case "Critical": return .red
        case "High": return .orange
        case "Medium": return .yellow
        default: return .secondary
        }
    }

    private func statPill(_ value: String, label: String, color: Color) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.headline).foregroundStyle(color)
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
    }

    private func artifactBadge(_ label: String, id: UUID?) -> some View {
        HStack(spacing: 4) {
            Image(systemName: id != nil ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(id != nil ? .green : .secondary)
                .imageScale(.small)
            Text(label).font(.caption2)
        }
        .padding(.horizontal, 6).padding(.vertical, 3)
        .background(Color.secondary.opacity(0.1), in: Capsule())
    }
}
