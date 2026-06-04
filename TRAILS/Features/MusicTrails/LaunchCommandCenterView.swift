import AppKit
import SwiftUI

struct LaunchCommandCenterView: View {
    let app: AppTag

    @State private var version = "1.0.0"
    @State private var summary: LaunchCommandCenterSummaryRecord?
    @State private var timeline: [LaunchTimelineEventRecord] = []
    @State private var store: [StoreReviewStatusCardRecord] = []
    @State private var beta: [BetaTestingStatusCardRecord] = []
    @State private var rollout: [StagedRolloutStatusRecord] = []
    @State private var checklist: LaunchChecklistRecord?
    @State private var checklistItems: [LaunchChecklistItemRecord] = []
    @State private var incidents: [IncidentBridgeNoteRecord] = []
    @State private var staffing: [SupportStaffingShiftRecord] = []
    @State private var marketing: [MarketingReadinessCardRecord] = []
    @State private var reviews: [PostLaunchReviewDashboardRecord] = []
    @State private var digests: [FounderOperatorLaunchDigestRecord] = []
    @State private var reliabilitySnapshots: [PostLaunchReliabilitySnapshotRecord] = []
    @State private var error: String?
    @State private var isLoading = false

    private var appName: String { app == .musicTrails ? "music-trails" : "scene-trails" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let error { Text(error).foregroundStyle(.red) }
                header
                timelineSection
                storeSection
                betaSection
                rolloutSection
                checklistSection
                incidentSection
                staffingSection
                marketingSection
                reliabilitySnapshotsSection
                reviewsSection
                digestSection
            }
            .padding(24)
        }
        .navigationTitle("\(app.displayName) Launch Command Center")
        .toolbar {
            Button { Task { await loadAll() } } label: { Label("Refresh Command Center", systemImage: "arrow.clockwise") }
        }
        .task { await loadAll() }
    }

    private var header: some View {
        LaunchPanel(title: "Launch Status Header", icon: "flag.2.crossed") {
            HStack {
                TextField("Launch version", text: $version).textFieldStyle(.roundedBorder).frame(width: 180)
                LaunchBadge(text: "Manual", color: .blue)
                LaunchBadge(text: "Dry Run", color: .orange)
                LaunchBadge(text: "Disabled integrations degrade safely", color: .gray)
            }
            if let summary {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), alignment: .leading)], alignment: .leading, spacing: 8) {
                    LaunchMetric("Status", summary.launchStatus)
                    LaunchMetric("Go/No-Go", summary.goNoGoStatus)
                    LaunchMetric("Store", summary.storeStatusSummary)
                    LaunchMetric("Rollout", "\(summary.rolloutPercentage)%")
                    LaunchMetric("Incidents", "\(summary.activeIncidentCount)")
                    LaunchMetric("Support", "\(summary.criticalSupportTicketCount) critical/high")
                    LaunchMetric("Marketing", summary.marketingReadinessStatus)
                    LaunchMetric("Staffing", summary.supportStaffingStatus)
                }
            } else {
                Text(isLoading ? "Loading..." : "No command center summary yet.").foregroundStyle(.secondary)
            }
        }
    }

    private var timelineSection: some View {
        LaunchPanel(title: "Launch Timeline", icon: "timeline.selection") {
            Button { Task { await addTimelineNote() } } label: { Label("Add Timeline Note", systemImage: "plus.message") }
            ForEach(timeline.prefix(8)) { item in Text("\(item.severity) · \(item.title)").font(.callout) }
        }
    }

    private var storeSection: some View {
        LaunchPanel(title: "Store Review Status", icon: "app.badge.checkmark") {
            Button { Task { await updateStoreStatus() } } label: { Label("Update Store Status", systemImage: "square.and.pencil") }
            ForEach(store) { item in Text("\(item.store) \(item.version): \(item.status)").font(.callout) }
        }
    }

    private var betaSection: some View {
        LaunchPanel(title: "TestFlight / Play Internal Testing", icon: "testtube.2") {
            Button { Task { await updateBetaStatus() } } label: { Label("Update Beta Testing Status", systemImage: "person.2.badge.gearshape") }
            ForEach(beta) { item in Text("\(item.platform) \(item.buildNumber): \(item.status), crashes \(item.crashCount ?? 0)").font(.callout) }
        }
    }

    private var rolloutSection: some View {
        LaunchPanel(title: "Staged Rollout", icon: "percent") {
            HStack {
                Button { Task { await requestRollout() } } label: { Label("Request Rollout Percentage Change", systemImage: "slider.horizontal.3") }
                Button { Task { await approveRollout() } } label: { Label("Approve Rollout Change", systemImage: "checkmark.seal") }
            }
            ForEach(rollout) { item in Text("\(item.store): \(item.currentPercentage)% target \(item.targetPercentage ?? item.currentPercentage)%").font(.callout) }
        }
    }

    private var checklistSection: some View {
        LaunchPanel(title: "Launch Checklist", icon: "checklist") {
            HStack {
                Button { Task { await generateChecklist() } } label: { Label("Generate Launch Checklist", systemImage: "checklist") }
                Button { Task { await lockChecklist() } } label: { Label("Lock Launch Checklist", systemImage: "lock") }.disabled(checklist == nil)
                Button { copyChecklist() } label: { Label("Copy Checklist Markdown", systemImage: "doc.on.doc") }
            }
            ForEach(checklistItems.prefix(16)) { item in
                HStack {
                    Text(item.title)
                    Spacer()
                    LaunchBadge(text: item.status, color: item.status == "Complete" ? .green : item.status == "Warning" ? .orange : .gray)
                    Button { Task { await completeItem(item.id) } } label: { Image(systemName: "checkmark.circle") }
                }
            }
        }
    }

    private var incidentSection: some View {
        LaunchPanel(title: "Incident Bridge Notes", icon: "exclamationmark.bubble") {
            Button { Task { await addIncidentNote() } } label: { Label("Add Incident Bridge Note", systemImage: "plus.bubble") }
            ForEach(incidents.prefix(6)) { note in Text("\(note.severity) · \(note.title)").font(.callout) }
        }
    }

    private var staffingSection: some View {
        LaunchPanel(title: "Support Staffing", icon: "person.2.wave.2") {
            Button { Task { await addShift() } } label: { Label("Add Support Shift", systemImage: "calendar.badge.plus") }
            ForEach(staffing.prefix(6)) { shift in Text("\(shift.staffName) · \(shift.staffRole) · \(shift.status)").font(.callout) }
        }
    }

    private var marketingSection: some View {
        LaunchPanel(title: "Marketing Readiness", icon: "megaphone") {
            Button { Task { await updateMarketing() } } label: { Label("Update Marketing Readiness", systemImage: "megaphone") }
            ForEach(marketing.prefix(8)) { card in Text("\(card.channel): \(card.status)").font(.callout) }
        }
    }

    private var reliabilitySnapshotsSection: some View {
        LaunchPanel(title: "Reliability Snapshots", icon: "waveform.path.ecg") {
            HStack {
                Button { Task { await captureReliabilitySnapshot() } } label: {
                    Label("Capture Snapshot", systemImage: "camera.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(.purple)
            }
            if reliabilitySnapshots.isEmpty {
                Text("No snapshots yet. Capture one to record current health.")
                    .foregroundStyle(.secondary)
                    .font(.caption)
            } else {
                ForEach(reliabilitySnapshots.prefix(5)) { snap in
                    HStack(spacing: 8) {
                        Circle()
                            .fill(reliabilityStatusColor(snap.status))
                            .frame(width: 8, height: 8)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(snap.releaseVersion)
                                .font(.subheadline)
                            Text(snap.status)
                                .font(.caption)
                                .foregroundStyle(reliabilityStatusColor(snap.status))
                        }
                        Spacer()
                        Text(snap.capturedAtUtc.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 2)
                    Divider()
                }
            }
        }
    }

    private func reliabilityStatusColor(_ status: String) -> Color {
        switch status {
        case "Healthy":  return .green
        case "Warning":  return .orange
        case "Critical": return .red
        default:         return .secondary
        }
    }

    private var reviewsSection: some View {
        LaunchPanel(title: "Post-Launch Reviews: 24h / 72h / 7d", icon: "chart.xyaxis.line") {
            HStack {
                Button { Task { await generateReview("24h") } } label: { Label("Generate 24h Review", systemImage: "clock") }
                Button { Task { await generateReview("72h") } } label: { Label("Generate 72h Review", systemImage: "clock.badge") }
                Button { Task { await generateReview("7d") } } label: { Label("Generate 7d Review", systemImage: "calendar") }
            }
            ForEach(reviews.prefix(6)) { review in Text("\(review.window): \(review.supportTicketCount) tickets, \(review.bugReportCount) bugs").font(.callout) }
        }
    }

    private var digestSection: some View {
        LaunchPanel(title: "Founder Daily Digest", icon: "doc.text.magnifyingglass") {
            HStack {
                Button { Task { await generateDigest() } } label: { Label("Generate Founder Digest", systemImage: "doc.badge.plus") }
                Button { copyDigest() } label: { Label("Copy Digest Markdown", systemImage: "doc.on.doc") }
            }
            ForEach(digests.prefix(3)) { digest in Text(digest.summaryMarkdown).font(.caption.monospaced()).lineLimit(8) }
        }
    }

    private func loadAll() async {
        isLoading = true
        error = nil
        do {
            async let s = APIClient.shared.getLaunchCommandCenter(for: app, version: version)
            async let t = APIClient.shared.getLaunchTimeline(for: app, version: version)
            async let st = APIClient.shared.getStoreReviewStatus(for: app)
            async let b = APIClient.shared.getBetaTestingStatus(for: app)
            async let r = APIClient.shared.getStagedRolloutStatus(for: app)
            async let c = APIClient.shared.getLaunchChecklist(for: app, version: version)
            async let i = APIClient.shared.getIncidentBridgeNotes(for: app, version: version)
            async let sf = APIClient.shared.getSupportStaffing(for: app, version: version)
            async let m = APIClient.shared.getMarketingReadiness(for: app, version: version)
            async let pr = APIClient.shared.listPostLaunchReviews(for: app, version: version)
            async let d = APIClient.shared.listFounderDigests(for: app, version: version)
            async let rs = APIClient.shared.listMusicReliabilitySnapshots()
            let checklistResponse = try await c
            summary = try await s
            timeline = try await t
            store = try await st
            beta = try await b
            rollout = try await r
            checklist = checklistResponse.checklist
            checklistItems = checklistResponse.items
            incidents = try await i
            staffing = try await sf
            marketing = try await m
            reviews = try await pr
            digests = try await d
            reliabilitySnapshots = (try? await rs) ?? []
        } catch { self.error = error.localizedDescription }
        isLoading = false
    }

    private func addTimelineNote() async { await run { try await APIClient.shared.addLaunchTimelineNote(.init(appName: appName, launchVersion: version, title: "Manual launch note", description: "Recorded from TRAILS Console.", severity: "Info", createdBy: "console"), for: app) } }
    private func updateStoreStatus() async { await run { try await APIClient.shared.updateStoreReviewStatus(.init(appName: appName, store: "AppleAppStore", version: version, buildNumber: nil, status: "Prepared", reviewNotes: "Manual status from console.", rejectionReason: nil, storeUrl: nil, dryRun: true), for: app) } }
    private func updateBetaStatus() async { await run { try await APIClient.shared.updateBetaTestingStatus(.init(appName: appName, platform: "TestFlight", version: version, buildNumber: "manual", testerCount: 0, activeTesterCount: 0, feedbackCount: 0, crashCount: 0, status: "Ready"), for: app) } }
    private func requestRollout() async { await run { try await APIClient.shared.requestRolloutChange(.init(appName: appName, store: "AppleAppStore", version: version, targetPercentage: 10, requestedBy: "console", notes: "Manual request only."), for: app) } }
    private func approveRollout() async { await run { try await APIClient.shared.approveRolloutChange(.init(appName: appName, store: "AppleAppStore", version: version, approvedBy: "console", notes: "Manual approval only."), for: app) } }
    private func generateChecklist() async { await run { try await APIClient.shared.generateLaunchChecklist(.init(appName: appName, launchVersion: version), for: app) } }
    private func lockChecklist() async { guard let checklist else { return }; await run { try await APIClient.shared.lockLaunchChecklist(checklist.id, body: .init(lockedBy: "console", approvalNotes: "Confirmed in TRAILS Console."), for: app) } }
    private func completeItem(_ id: UUID) async { await run { try await APIClient.shared.updateLaunchChecklistItem(id, body: .init(status: "Complete", evidenceUrl: nil, completedBy: "console", description: nil), for: app) } }
    private func addIncidentNote() async { await run { try await APIClient.shared.addIncidentBridgeNote(.init(appName: appName, launchVersion: version, incidentKey: nil, severity: "Info", title: "Launch bridge opened", noteMarkdown: "Monitoring launch bridge.", createdBy: "console", relatedAlertId: nil, relatedTicketId: nil), for: app) } }
    private func addShift() async { await run { try await APIClient.shared.createSupportStaffingShift(.init(appName: appName, launchVersion: version, staffName: "Founder", staffRole: "Operator", contactMethod: "Console", shiftStartUtc: Date(), shiftEndUtc: Date().addingTimeInterval(14_400), backupContact: nil), for: app) } }
    private func updateMarketing() async { await run { try await APIClient.shared.createMarketingReadinessCard(.init(appName: appName, launchVersion: version, channel: "Website", status: "Ready", owner: "console", url: nil, notes: "Manual readiness card."), for: app) } }
    private func generateReview(_ window: String) async { await run { try await APIClient.shared.generatePostLaunchReview(.init(appName: appName, launchVersion: version, window: window), for: app) } }
    private func generateDigest() async { await run { try await APIClient.shared.generateFounderDigest(.init(appName: appName, launchVersion: version), for: app) } }
    private func captureReliabilitySnapshot() async { await run { try await APIClient.shared.captureMusicReliabilitySnapshot(releaseVersion: version) } }

    private func run<T>(_ action: () async throws -> T) async {
        do { _ = try await action(); await loadAll() } catch { self.error = error.localizedDescription }
    }

    private func copyDigest() { copy(digests.first?.summaryMarkdown ?? "") }
    private func copyChecklist() { copy(checklistItems.map { "- [\($0.status == "Complete" ? "x" : " ")] \($0.title)" }.joined(separator: "\n")) }
    private func copy(_ text: String) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) }
}

private struct LaunchPanel<Content: View>: View {
    let title: String
    let icon: String
    let content: Content

    init(title: String, icon: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.icon = icon
        self.content = content()
    }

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

private struct LaunchBadge: View {
    let text: String
    let color: Color
    var body: some View { Text(text).font(.caption.weight(.semibold)).padding(.horizontal, 8).padding(.vertical, 4).background(color.opacity(0.14)).foregroundStyle(color).clipShape(Capsule()) }
}

private struct LaunchMetric: View {
    let label: String
    let value: String
    init(_ label: String, _ value: String) { self.label = label; self.value = value }
    var body: some View {
        VStack(alignment: .leading) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.headline)
        }
    }
}
