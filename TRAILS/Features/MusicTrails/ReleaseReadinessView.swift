import SwiftUI

@Observable
private final class ReleaseReadinessViewModel {
    var checklists: [ReleaseReadinessChecklistRecord] = []
    var selectedChecklist: ReleaseReadinessChecklistRecord?
    var urlChecks: [UrlReadinessCheckRecord] = []
    var storeChecklists: [StoreSubmissionChecklistRecord] = []
    var rollbackChecklists: [RollbackChecklistRecord] = []
    var releaseNotes: [ReleaseNotesDraftRecord] = []
    var goNoGoGates: [GoNoGoGateRecord] = []
    var versionSnapshots: [ReleaseVersionSnapshotRecord] = []

    var isLoading = false
    var isGeneratingChecklist = false
    var isRunningUrlChecks = false
    var isCapturingSnapshot = false
    var errorMessage: String?

    var newVersion = ""
    var newEnvironment = "Production"

    private let app: AppTag

    init(app: AppTag) { self.app = app }

    @MainActor
    func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        async let checklistsRequest      = APIClient.shared.listReleaseReadinessChecklists(for: app, take: 10)
        async let urlChecksRequest       = APIClient.shared.listUrlReadinessChecks(for: app, take: 20)
        async let storeRequest           = APIClient.shared.listReleaseReadinessStoreChecklists(for: app, take: 5)
        async let rollbackRequest        = APIClient.shared.listReleaseReadinessRollbackChecklists(for: app, take: 5)
        async let releaseNotesRequest    = APIClient.shared.listReleaseReadinessNotes(for: app, take: 5)
        async let goNoGoRequest          = APIClient.shared.listReleaseReadinessGoNoGoGates(for: app, take: 5)
        async let snapshotsRequest       = APIClient.shared.listReleaseReadinessVersionSnapshots(for: app, take: 5)

        checklists       = (try? await checklistsRequest) ?? []
        urlChecks        = (try? await urlChecksRequest) ?? []
        storeChecklists  = (try? await storeRequest) ?? []
        rollbackChecklists = (try? await rollbackRequest) ?? []
        releaseNotes     = (try? await releaseNotesRequest) ?? []
        goNoGoGates      = (try? await goNoGoRequest) ?? []
        versionSnapshots = (try? await snapshotsRequest) ?? []
    }

    @MainActor
    func generateChecklist() async {
        let version = newVersion.trimmingCharacters(in: .whitespaces)
        guard !version.isEmpty else { return }
        isGeneratingChecklist = true
        defer { isGeneratingChecklist = false }
        let body = GenerateReleaseReadinessChecklistBody(releaseVersion: version, environmentName: newEnvironment)
        if let created = try? await APIClient.shared.generateReleaseReadinessChecklist(body, for: app) {
            checklists.insert(created, at: 0)
            selectedChecklist = created
            newVersion = ""
        }
    }

    @MainActor
    func runUrlChecks() async {
        isRunningUrlChecks = true
        defer { isRunningUrlChecks = false }
        if let results = try? await APIClient.shared.runUrlReadinessChecks(for: app) {
            urlChecks = results + urlChecks
        }
    }

    @MainActor
    func captureVersionSnapshot() async {
        isCapturingSnapshot = true
        defer { isCapturingSnapshot = false }
        if let snapshot = try? await APIClient.shared.captureReleaseReadinessVersionSnapshot(for: app) {
            versionSnapshots.insert(snapshot, at: 0)
        }
    }

    @MainActor
    func updateItem(_ item: ReleaseReadinessChecklistItemRecord, status: String) async {
        guard let checklist = selectedChecklist else { return }
        let body = UpdateReadinessItemBody(status: status, message: nil, evidenceUrl: nil)
        if let updated = try? await APIClient.shared.updateReleaseReadinessItem(item.id, body: body, for: app) {
            if let refreshed = try? await APIClient.shared.getReleaseReadinessChecklist(checklist.id, for: app) {
                selectedChecklist = refreshed
                if let idx = checklists.firstIndex(where: { $0.id == checklist.id }) {
                    checklists[idx] = refreshed
                }
            }
        }
    }

    @MainActor
    func approveChecklist(_ checklist: ReleaseReadinessChecklistRecord) async {
        if let approved = try? await APIClient.shared.approveReleaseReadinessChecklist(checklist.id, for: app) {
            selectedChecklist = approved
            if let idx = checklists.firstIndex(where: { $0.id == checklist.id }) {
                checklists[idx] = approved
            }
        }
    }
}

// ── Main View ─────────────────────────────────────────────────────────────────

struct ReleaseReadinessView: View {
    let app: AppTag

    @State private var vm: ReleaseReadinessViewModel

    init(app: AppTag) {
        self.app = app
        _vm = State(initialValue: ReleaseReadinessViewModel(app: app))
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                generateSection
                checklistListSection
                if let checklist = vm.selectedChecklist {
                    checklistDetailSection(checklist)
                }
                urlChecksSection
                goNoGoSection
                storeChecklistsSection
                rollbackChecklistsSection
                releaseNotesSection
                versionSnapshotsSection
            }
            .padding()
        }
        .navigationTitle("Release Readiness")
        .task { await vm.load() }
        .overlay {
            if vm.isLoading {
                ProgressView("Loading...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.ultraThinMaterial)
            }
        }
    }

    // ── Generate ──────────────────────────────────────────────────────────────

    private var generateSection: some View {
        GroupBox("Generate Readiness Checklist") {
            HStack {
                TextField("Release version (e.g. 2.0.0)", text: $vm.newVersion)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 200)

                Picker("Environment", selection: $vm.newEnvironment) {
                    Text("Production").tag("Production")
                    Text("Staging").tag("Staging")
                }
                .pickerStyle(.menu)
                .frame(width: 140)

                Button {
                    Task { await vm.generateChecklist() }
                } label: {
                    if vm.isGeneratingChecklist {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Generate", systemImage: "plus.circle")
                    }
                }
                .disabled(vm.newVersion.trimmingCharacters(in: .whitespaces).isEmpty || vm.isGeneratingChecklist)
                .buttonStyle(.borderedProminent)
            }
            .padding(.vertical, 4)
        }
    }

    // ── Checklist list ────────────────────────────────────────────────────────

    private var checklistListSection: some View {
        GroupBox("Readiness Checklists") {
            if vm.checklists.isEmpty {
                Text("No checklists yet. Generate one above.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            } else {
                ForEach(vm.checklists) { checklist in
                    Button {
                        vm.selectedChecklist = checklist
                    } label: {
                        ChecklistRowView(checklist: checklist, isSelected: vm.selectedChecklist?.id == checklist.id)
                    }
                    .buttonStyle(.plain)
                    Divider()
                }
            }
        }
    }

    // ── Checklist detail ──────────────────────────────────────────────────────

    @ViewBuilder
    private func checklistDetailSection(_ checklist: ReleaseReadinessChecklistRecord) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(checklist.releaseVersion)
                            .font(.headline)
                        Text("\(checklist.environmentName) · \(checklist.status)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if checklist.status == "Ready" || checklist.status == "Draft" {
                        Button("Approve") {
                            Task { await vm.approveChecklist(checklist) }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.green)
                        .disabled(checklist.status == "Blocked")
                    }
                    if checklist.status == "Approved" {
                        Label("Approved", systemImage: "checkmark.seal.fill")
                            .foregroundStyle(.green)
                            .font(.caption)
                    }
                }

                Divider()

                let categories = Dictionary(grouping: checklist.items, by: \.category)
                    .sorted(by: { $0.key < $1.key })

                ForEach(categories, id: \.key) { category, items in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(category)
                            .font(.caption)
                            .fontWeight(.semibold)
                            .foregroundStyle(.secondary)
                            .textCase(.uppercase)

                        ForEach(items.sorted(by: { $0.sortOrder < $1.sortOrder })) { item in
                            ReadinessItemRow(item: item) { newStatus in
                                Task { await vm.updateItem(item, status: newStatus) }
                            }
                        }
                    }
                }
            }
            .padding(.vertical, 4)
        } label: {
            Text("Checklist: \(checklist.releaseVersion)")
                .font(.headline)
        }
    }

    // ── URL checks ────────────────────────────────────────────────────────────

    private var urlChecksSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Recent URL Results")
                        .font(.subheadline)
                    Spacer()
                    Button {
                        Task { await vm.runUrlChecks() }
                    } label: {
                        if vm.isRunningUrlChecks {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("Run Checks", systemImage: "arrow.clockwise")
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(vm.isRunningUrlChecks)
                }

                if vm.urlChecks.isEmpty {
                    Text("No URL checks run yet.")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                } else {
                    ForEach(vm.urlChecks.prefix(6)) { check in
                        UrlCheckRow(check: check)
                    }
                }
            }
        } label: {
            Text("URL Readiness Checks")
                .font(.headline)
        }
    }

    // ── Go / No-Go ────────────────────────────────────────────────────────────

    private var goNoGoSection: some View {
        GroupBox("Go / No-Go Gates") {
            if vm.goNoGoGates.isEmpty {
                Text("No gates generated yet.")
                    .foregroundStyle(.secondary)
                    .font(.caption)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            } else {
                ForEach(vm.goNoGoGates) { gate in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(gate.releaseVersion)
                                .font(.subheadline)
                            Text(gate.status)
                                .font(.caption)
                                .foregroundStyle(gateStatusColor(gate.status))
                        }
                        Spacer()
                        Text(gate.createdAtUtc.formatted(date: .abbreviated, time: .omitted))
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 2)
                    Divider()
                }
            }
        }
    }

    // ── Store checklists ──────────────────────────────────────────────────────

    private var storeChecklistsSection: some View {
        GroupBox("Store Submission Checklists") {
            if vm.storeChecklists.isEmpty {
                Text("No store checklists yet.")
                    .foregroundStyle(.secondary)
                    .font(.caption)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            } else {
                ForEach(vm.storeChecklists) { checklist in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(checklist.store) · \(checklist.version)")
                                .font(.subheadline)
                            Text(checklist.status)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(checklist.createdAtUtc.formatted(date: .abbreviated, time: .omitted))
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 2)
                    Divider()
                }
            }
        }
    }

    // ── Rollback checklists ───────────────────────────────────────────────────

    private var rollbackChecklistsSection: some View {
        GroupBox("Rollback Checklists") {
            if vm.rollbackChecklists.isEmpty {
                Text("No rollback checklists yet.")
                    .foregroundStyle(.secondary)
                    .font(.caption)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            } else {
                ForEach(vm.rollbackChecklists) { checklist in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(checklist.targetService) · \(checklist.fromVersion) → \(checklist.toVersion)")
                                .font(.subheadline)
                            Text(checklist.status)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(checklist.createdAtUtc.formatted(date: .abbreviated, time: .omitted))
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 2)
                    Divider()
                }
            }
        }
    }

    // ── Release notes ─────────────────────────────────────────────────────────

    private var releaseNotesSection: some View {
        GroupBox("Release Notes Drafts") {
            if vm.releaseNotes.isEmpty {
                Text("No release note drafts yet.")
                    .foregroundStyle(.secondary)
                    .font(.caption)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            } else {
                ForEach(vm.releaseNotes) { draft in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(draft.version)
                                .font(.subheadline)
                            Text("\(draft.platform) · \(draft.status)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(draft.createdAtUtc.formatted(date: .abbreviated, time: .omitted))
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 2)
                    Divider()
                }
            }
        }
    }

    // ── Version snapshots ─────────────────────────────────────────────────────

    private var versionSnapshotsSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Recent Snapshots")
                        .font(.subheadline)
                    Spacer()
                    Button {
                        Task { await vm.captureVersionSnapshot() }
                    } label: {
                        if vm.isCapturingSnapshot {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("Capture", systemImage: "camera")
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(vm.isCapturingSnapshot)
                }

                if vm.versionSnapshots.isEmpty {
                    Text("No snapshots yet.")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                } else {
                    ForEach(vm.versionSnapshots.prefix(5)) { snapshot in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(snapshot.apiVersion ?? "—")
                                    .font(.subheadline)
                                if let mobile = snapshot.mobileVersion {
                                    Text("Mobile: \(mobile)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Text(snapshot.createdAtUtc.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 2)
                        Divider()
                    }
                }
            }
        } label: {
            Text("Version Snapshots")
                .font(.headline)
        }
    }

    private func gateStatusColor(_ status: String) -> Color {
        switch status {
        case "Go":     return .green
        case "NoGo":   return .red
        case "Pending": return .orange
        default:       return .secondary
        }
    }
}

// ── Sub-views ─────────────────────────────────────────────────────────────────

private struct ChecklistRowView: View {
    let checklist: ReleaseReadinessChecklistRecord
    let isSelected: Bool

    var body: some View {
        HStack {
            Circle()
                .fill(statusColor(checklist.status))
                .frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(checklist.releaseVersion)
                    .font(.subheadline)
                    .fontWeight(isSelected ? .semibold : .regular)
                Text("\(checklist.environmentName) · \(checklist.items.count) items")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(checklist.status)
                .font(.caption)
                .foregroundStyle(statusColor(checklist.status))
            Text(checklist.createdAtUtc.formatted(date: .abbreviated, time: .omitted))
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 4)
        .background(isSelected ? Color.accentColor.opacity(0.1) : Color.clear)
        .cornerRadius(4)
    }

    private func statusColor(_ status: String) -> Color {
        switch status {
        case "Ready":    return .green
        case "Blocked":  return .red
        case "Approved": return .blue
        default:         return .orange
        }
    }
}

private struct ReadinessItemRow: View {
    let item: ReleaseReadinessChecklistItemRecord
    let onUpdateStatus: (String) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: statusIcon(item.status))
                .foregroundStyle(statusColor(item.status))
                .frame(width: 16)

            VStack(alignment: .leading, spacing: 1) {
                HStack {
                    Text(item.title)
                        .font(.caption)
                    if item.isRequired {
                        Text("required")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                if let msg = item.message {
                    Text(msg)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Menu {
                Button("Mark Passed")  { onUpdateStatus("Passed") }
                Button("Mark Failed")  { onUpdateStatus("Failed") }
                Button("Mark Warning") { onUpdateStatus("Warning") }
                Button("Mark Manual")  { onUpdateStatus("Manual") }
                Button("Reset")        { onUpdateStatus("Pending") }
            } label: {
                Image(systemName: "chevron.down.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .frame(width: 24)
        }
        .padding(.vertical, 2)
    }

    private func statusIcon(_ status: String) -> String {
        switch status {
        case "Passed":  return "checkmark.circle.fill"
        case "Failed":  return "xmark.circle.fill"
        case "Warning": return "exclamationmark.triangle.fill"
        case "Manual":  return "hand.raised.fill"
        default:        return "circle"
        }
    }

    private func statusColor(_ status: String) -> Color {
        switch status {
        case "Passed":  return .green
        case "Failed":  return .red
        case "Warning": return .orange
        case "Manual":  return .blue
        default:        return .secondary
        }
    }
}

private struct UrlCheckRow: View {
    let check: UrlReadinessCheckRecord

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: statusIcon(check.status))
                .foregroundStyle(statusColor(check.status))
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(check.url)
                    .font(.caption)
                    .lineLimit(1)
                if let code = check.httpStatusCode {
                    Text("HTTP \(code)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else if let msg = check.message {
                    Text(msg)
                        .font(.caption2)
                        .foregroundStyle(.red)
                        .lineLimit(1)
                }
            }
            Spacer()
            Text(check.checkedAtUtc.formatted(date: .omitted, time: .shortened))
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 2)
    }

    private func statusIcon(_ status: String) -> String {
        switch status {
        case "Passed":  return "checkmark.circle.fill"
        case "Failed":  return "xmark.circle.fill"
        case "Warning": return "exclamationmark.triangle.fill"
        default:        return "circle"
        }
    }

    private func statusColor(_ status: String) -> Color {
        switch status {
        case "Passed":  return .green
        case "Failed":  return .red
        case "Warning": return .orange
        default:        return .secondary
        }
    }
}
