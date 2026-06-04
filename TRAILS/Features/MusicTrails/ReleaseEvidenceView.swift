import AppKit
import SwiftUI

struct ReleaseEvidenceView: View {
    let app: AppTag

    @State private var plans: [DeploymentExecutionPlanRecord] = []
    @State private var pins: [DeploymentArtifactPinRecord] = []
    @State private var digests: [ContainerImageDigestRecord] = []
    @State private var approvals: [ReleaseApprovalSignatureRecord] = []
    @State private var windows: [PostDeployObservationWindowRecord] = []
    @State private var packets: [ReleaseEvidencePacketRecord] = []
    @State private var archives: [ProductionLaunchArchiveRecord] = []
    @State private var selectedPlanDetail: DeploymentExecutionPlanDetailRecord?
    @State private var loadError: String?
    @State private var isLoading = false
    @State private var releaseVersion = "v1.8.0"
    @State private var component = "api"

    private var appName: String { app == .musicTrails ? "music-trails" : "scene-trails" }
    private var environmentName: String { "home-prod" }
    private var executeAllowed: Bool { selectedPlanDetail?.execution.blocked == false }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let loadError {
                    Text(loadError).foregroundStyle(.red)
                }

                HStack(spacing: 8) {
                    REBadge(text: "dry-run first", color: .blue)
                    REBadge(text: executeAllowed ? "execution enabled" : "execution blocked", color: executeAllowed ? .green : .gray)
                    REBadge(text: "admin only", color: .purple)
                }

                controls
                plansSection
                artifactsSection
                approvalsSection
                observationSection
                evidenceSection
                archiveSection
            }
            .padding(24)
        }
        .navigationTitle("\(app.displayName) Deployment Execution")
        .toolbar {
            Button { Task { await loadAll() } } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
        }
        .task { await loadAll() }
    }

    private var controls: some View {
        REPanel(title: "Release Target", icon: "scope") {
            HStack {
                TextField("Version", text: $releaseVersion)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 180)
                TextField("Component", text: $component)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 180)
                Button { Task { await createPlan() } } label: {
                    Label("Create Deployment Plan", systemImage: "plus.circle")
                }
                Button { Task { await generateReleasePacket() } } label: {
                    Label("Generate Release Evidence Packet", systemImage: "doc.badge.plus")
                }
            }
        }
    }

    private var plansSection: some View {
        REPanel(title: "Deployment Plans", icon: "list.bullet.rectangle") {
            if plans.isEmpty {
                REEmpty(text: isLoading ? "Loading..." : "No deployment plans.")
            } else {
                ForEach(plans) { plan in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(plan.releaseVersion).font(.headline)
                            REBadge(text: plan.status, color: plan.status == "Approved" ? .green : .gray)
                            REBadge(text: plan.dryRun ? "dry-run" : "live", color: plan.dryRun ? .blue : .orange)
                            Spacer()
                            Button { Task { await loadPlan(plan.id) } } label: { Label("Preview Commands", systemImage: "terminal") }
                            Button { Task { await approvePlan(plan.id) } } label: { Label("Approve Plan", systemImage: "checkmark.seal") }
                            Button { Task { await dryRun(plan.id) } } label: { Label("Dry Run Deployment", systemImage: "play.circle") }
                            Button { Task { await execute(plan.id) } } label: { Label("Execute Deployment", systemImage: "bolt.trianglebadge.exclamationmark") }
                                .disabled(!executeAllowed || selectedPlanDetail?.plan.id != plan.id)
                        }
                        if selectedPlanDetail?.plan.id == plan.id {
                            ForEach(selectedPlanDetail?.previews ?? [], id: \.stepName) { preview in
                                Text("\(preview.stepName): \(preview.command)")
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                            if let execution = selectedPlanDetail?.execution, execution.blocked {
                                Text(execution.reason).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(10)
                    .background(.quaternary.opacity(0.35))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }

    private var artifactsSection: some View {
        REPanel(title: "Artifact Pins and Container Digests", icon: "pin") {
            HStack {
                Button { Task { await pinArtifact() } } label: { Label("Pin Artifact", systemImage: "pin.circle") }
                Button { Task { await captureDigest() } } label: { Label("Capture Container Digest", systemImage: "number.circle") }
            }
            ForEach(pins.prefix(6)) { pin in
                Text("\(pin.componentName) \(pin.version) \(pin.digest ?? "no digest")").font(.callout)
            }
            ForEach(digests.prefix(6)) { digest in
                Text("\(digest.repository):\(digest.tag) \(digest.digest)").font(.caption.monospaced())
            }
        }
    }

    private var approvalsSection: some View {
        REPanel(title: "Approval Signatures", icon: "signature") {
            Button { Task { await createApproval() } } label: { Label("Record Deploy Approval", systemImage: "checkmark.circle") }
            ForEach(approvals.prefix(8)) { approval in
                Text("\(approval.approvalType) \(approval.decision) by \(approval.approvedBy)").font(.callout)
            }
        }
    }

    private var observationSection: some View {
        REPanel(title: "Observation Windows", icon: "waveform.path.ecg") {
            Button { Task { await startObservation() } } label: { Label("Start Observation Window", systemImage: "timer") }
            ForEach(windows.prefix(6)) { window in
                HStack {
                    Text("\(window.releaseVersion) \(window.status)")
                    Spacer()
                    Button { Task { await captureSnapshot(window.id) } } label: { Label("Capture Observation Snapshot", systemImage: "camera.metering.center.weighted") }
                }
            }
        }
    }

    private var evidenceSection: some View {
        REPanel(title: "Evidence Packets", icon: "doc.richtext") {
            HStack {
                Button { Task { await generateReleasePacket() } } label: { Label("Release", systemImage: "doc.badge.plus") }
                Button { Task { await generateStorePacket() } } label: { Label("Store Submission", systemImage: "app.badge.checkmark") }
                Button { Task { await generateRollbackPacket() } } label: { Label("Rollback", systemImage: "arrow.uturn.backward.circle") }
            }
            ForEach(packets.prefix(8)) { packet in
                HStack {
                    VStack(alignment: .leading) {
                        Text("\(packet.packetType) \(packet.releaseVersion)").font(.headline)
                        Text(packet.status).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { copy(packet.markdown) } label: { Label("Copy Evidence Markdown", systemImage: "doc.on.doc") }
                    Button { Task { await finalize(packet.id) } } label: { Label("Finalize Evidence Packet", systemImage: "lock.doc") }
                }
            }
        }
    }

    private var archiveSection: some View {
        REPanel(title: "Production Launch Archive", icon: "archivebox") {
            Button { Task { await generateArchive() } } label: { Label("Generate Production Launch Archive", systemImage: "archivebox") }
            ForEach(archives.prefix(6)) { archive in
                Text("\(archive.launchVersion) \(archive.archiveStatus)").font(.callout)
            }
        }
    }

    private func loadAll() async {
        isLoading = true
        loadError = nil
        do {
            async let loadedPlans = APIClient.shared.listDeploymentPlans(for: app)
            async let loadedPins = APIClient.shared.listArtifactPins(for: app)
            async let loadedDigests = APIClient.shared.listContainerDigests(for: app)
            async let loadedApprovals = APIClient.shared.listReleaseApprovals(for: app)
            async let loadedWindows = APIClient.shared.listObservationWindows(for: app)
            async let loadedPackets = APIClient.shared.listEvidencePackets(for: app)
            async let loadedArchives = APIClient.shared.getProductionLaunchArchive(for: app)
            (plans, pins, digests, approvals, windows, packets, archives) = try await (loadedPlans, loadedPins, loadedDigests, loadedApprovals, loadedWindows, loadedPackets, loadedArchives)
        } catch {
            loadError = error.localizedDescription
        }
        isLoading = false
    }

    private func createPlan() async {
        do {
            _ = try await APIClient.shared.createDeploymentPlan(CreateDeploymentPlanRequest(appName: appName, environmentName: environmentName, releaseVersion: releaseVersion, targetComponents: component, dryRun: true, requiresApproval: true, createdBy: "console"), for: app)
            await loadAll()
        } catch { loadError = error.localizedDescription }
    }

    private func loadPlan(_ id: UUID) async {
        do { selectedPlanDetail = try await APIClient.shared.getDeploymentPlan(id, for: app) }
        catch { loadError = error.localizedDescription }
    }

    private func approvePlan(_ id: UUID) async {
        do {
            _ = try await APIClient.shared.approveDeploymentPlan(id, ApproveDeploymentPlanRequest(approvedBy: "console", notes: "Approved from TRAILS Console."), for: app)
            await loadPlan(id)
            await loadAll()
        } catch { loadError = error.localizedDescription }
    }

    private func dryRun(_ id: UUID) async {
        do {
            _ = try await APIClient.shared.dryRunDeploymentPlan(id, for: app)
            await loadPlan(id)
            await loadAll()
        } catch { loadError = error.localizedDescription }
    }

    private func execute(_ id: UUID) async {
        do {
            let phrase = app == .musicTrails ? "execute-music-trails-deploy" : "execute-scene-trails-deploy"
            _ = try await APIClient.shared.executeDeploymentPlan(id, confirmation: ExecuteDeploymentPlanRequest(triggeredBy: "console", confirmationPhrase: phrase), for: app)
            await loadAll()
        } catch { loadError = error.localizedDescription }
    }

    private func pinArtifact() async {
        do {
            _ = try await APIClient.shared.pinDeploymentArtifact(PinDeploymentArtifactRequest(appName: appName, componentName: component, artifactType: "ContainerImage", version: releaseVersion, commitSha: nil, artifactUri: nil, digest: nil, buildNumber: nil, pinnedBy: "console"), for: app)
            await loadAll()
        } catch { loadError = error.localizedDescription }
    }

    private func captureDigest() async {
        do {
            _ = try await APIClient.shared.captureContainerDigest(CaptureContainerDigestRequest(appName: appName, componentName: component, registry: "manual", repository: component, tag: releaseVersion, digest: "manual-digest-pending", commitSha: nil), for: app)
            await loadAll()
        } catch { loadError = error.localizedDescription }
    }

    private func createApproval() async {
        do {
            _ = try await APIClient.shared.createReleaseApproval(CreateReleaseApprovalRequest(appName: appName, releaseVersion: releaseVersion, environmentName: environmentName, approvalType: "Deploy", approvedBy: "console", decision: "Approved", notes: "Console approval signature.", evidencePacketId: nil), for: app)
            await loadAll()
        } catch { loadError = error.localizedDescription }
    }

    private func startObservation() async {
        do {
            _ = try await APIClient.shared.startObservationWindow(StartObservationWindowRequest(appName: appName, releaseVersion: releaseVersion, environmentName: environmentName, observationWindowMinutes: 30, createdBy: "console"), for: app)
            await loadAll()
        } catch { loadError = error.localizedDescription }
    }

    private func captureSnapshot(_ id: UUID) async {
        do {
            _ = try await APIClient.shared.captureObservationSnapshot(id, for: app)
            await loadAll()
        } catch { loadError = error.localizedDescription }
    }

    private func generateReleasePacket() async { await generatePacket { try await APIClient.shared.generateReleaseEvidencePacket($0, for: app) } }
    private func generateStorePacket() async { await generatePacket { try await APIClient.shared.generateStoreSubmissionEvidencePacket($0, for: app) } }
    private func generateRollbackPacket() async { await generatePacket { try await APIClient.shared.generateRollbackEvidencePacket($0, for: app) } }

    private func generatePacket(_ action: (GenerateEvidencePacketRequest) async throws -> ReleaseEvidencePacketRecord) async {
        do {
            _ = try await action(GenerateEvidencePacketRequest(appName: appName, releaseVersion: releaseVersion, environmentName: environmentName, packetType: "Release", createdBy: "console"))
            await loadAll()
        } catch { loadError = error.localizedDescription }
    }

    private func finalize(_ id: UUID) async {
        do {
            _ = try await APIClient.shared.finalizeEvidencePacket(id, for: app)
            await loadAll()
        } catch { loadError = error.localizedDescription }
    }

    private func generateArchive() async {
        do {
            _ = try await APIClient.shared.generateProductionLaunchArchive(GenerateLaunchArchiveRequest(appName: appName, launchVersion: releaseVersion, environmentName: environmentName, releaseEvidencePacketId: packets.first(where: { $0.packetType == "Release" })?.id, storeSubmissionEvidencePacketId: packets.first(where: { $0.packetType == "StoreSubmission" })?.id, rollbackEvidencePacketId: packets.first(where: { $0.packetType == "Rollback" })?.id), for: app)
            await loadAll()
        } catch { loadError = error.localizedDescription }
    }

    private func copy(_ markdown: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(markdown, forType: .string)
    }
}

private struct REPanel<Content: View>: View {
    let title: String
    let icon: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: icon).font(.title3.weight(.semibold))
            content
        }
        .padding(14)
        .background(.background)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.gray.opacity(0.25), lineWidth: 1))
    }
}

private struct REBadge: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color.opacity(0.14))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }
}

private struct REEmpty: View {
    let text: String
    var body: some View {
        Text(text).font(.callout).foregroundStyle(.secondary)
    }
}
