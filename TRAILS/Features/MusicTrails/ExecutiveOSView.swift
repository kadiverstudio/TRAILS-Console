import AppKit
import SwiftUI

struct ExecutiveOSView: View {
    @State private var dashboard: ExecutivePortfolioDashboardRecord?
    @State private var apps: [PortfolioAppSummaryRecord] = []
    @State private var comparisons: [CrossAppKpiComparisonRecord] = []
    @State private var costs: [SharedInfrastructureCostAllocationRecord] = []
    @State private var workload: [TeamWorkloadPlanRecord] = []
    @State private var okrs: [QuarterlyOkrPlanRecord] = []
    @State private var annual: [AnnualStrategyReviewRecord] = []
    @State private var funding: [FundingPacketDraftRecord] = []
    @State private var grants: [GrantPacketDraftRecord] = []
    @State private var partners: [PartnerSponsorOpportunityRecord] = []
    @State private var roadmaps: [BrandEcosystemRoadmapRecord] = []
    @State private var digests: [OperatorCommandDigestRecord] = []
    @State private var recommendations: [ExecutiveOpsRecommendationRecord] = []
    @State private var error: String?
    @State private var isLoading = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let error { Text(error).foregroundStyle(.red) }
                dashboardSection
                appSummarySection
                comparisonSection
                costSection
                workloadSection
                okrSection
                strategySection
                packetSection
                partnerSection
                roadmapSection
                digestSection
            }
            .padding(24)
        }
        .navigationTitle("Executive OS / Portfolio Intelligence")
        .toolbar {
            Button { Task { await loadAll() } } label: { Label("Refresh Portfolio Dashboard", systemImage: "arrow.clockwise") }
        }
        .task { await loadAll() }
    }

    private var dashboardSection: some View {
        ExecPanel(title: "Portfolio Dashboard", icon: "briefcase") {
            HStack {
                ExecBadge(text: "Admin-only", color: .blue)
                ExecBadge(text: "Draft-first", color: .orange)
                ExecBadge(text: "No outreach or publishing", color: .green)
            }
            if let dashboard {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), alignment: .leading)], alignment: .leading, spacing: 8) {
                    ExecMetric("Organization", dashboard.organizationName)
                    ExecMetric("Portfolio", dashboard.portfolioName)
                    ExecMetric("Status", dashboard.overallStatus)
                    ExecMetric("Apps", "\(dashboard.totalAppsTracked)")
                    ExecMetric("Support", dashboard.supportSummary)
                    ExecMetric("Costs", dashboard.infrastructureCostSummary)
                }
                Text(dashboard.recommendedActions).font(.caption.monospaced()).lineLimit(8)
            } else {
                Text(isLoading ? "Loading..." : "No executive dashboard yet.").foregroundStyle(.secondary)
            }
            Button { Task { await generateRecommendations() } } label: { Label("Generate Recommendations", systemImage: "sparkles") }
        }
    }

    private var appSummarySection: some View {
        ExecPanel(title: "App Summary Cards", icon: "square.grid.2x2") {
            Button { Task { await addManualSummary() } } label: { Label("Add Manual App Summary", systemImage: "plus") }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), alignment: .leading)], alignment: .leading, spacing: 10) {
                ForEach(apps) { app in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(app.appName).font(.headline)
                        Text("\(app.status) · \(app.strategicPriority)").foregroundStyle(.secondary)
                        Text("MRR $\(app.estimatedMrrUsd ?? 0) · support \(app.supportTicketCount ?? 0)")
                            .font(.caption)
                    }
                }
            }
        }
    }

    private var comparisonSection: some View {
        ExecPanel(title: "Music vs Scene KPI Comparison", icon: "chart.bar.xaxis") {
            Button { Task { await generateComparison() } } label: { Label("Generate KPI Comparison", systemImage: "arrow.left.arrow.right") }
            ForEach(comparisons.prefix(2)) { item in
                Text(item.recommendationMarkdown).font(.caption.monospaced()).lineLimit(8)
            }
        }
    }

    private var costSection: some View {
        ExecPanel(title: "Shared Infrastructure Costs", icon: "server.rack") {
            Button { Task { await generateCostAllocation() } } label: { Label("Generate Cost Allocation", systemImage: "dollarsign.circle") }
            ForEach(costs.prefix(3)) { cost in
                Text("\(cost.allocationMethod): total $\(cost.totalEstimatedCostUsd), Music $\(cost.musicTrailsAllocatedCostUsd), Scene $\(cost.sceneTrailsAllocatedCostUsd)")
            }
        }
    }

    private var workloadSection: some View {
        ExecPanel(title: "Team Workload Plan", icon: "person.2.badge.gearshape") {
            HStack {
                Button { Task { await generateWorkload() } } label: { Label("Generate Team Workload Plan", systemImage: "list.bullet.clipboard") }
                Button { Task { await addWorkloadItem() } } label: { Label("Add Workload Item", systemImage: "plus.circle") }.disabled(workload.first == nil)
            }
            ForEach(workload.prefix(2)) { plan in
                Text(plan.summaryMarkdown).font(.caption.monospaced()).lineLimit(6)
                ForEach((plan.items ?? []).prefix(5)) { item in
                    Text("\(item.priority) · \(item.workstream) · \(item.title)").foregroundStyle(.secondary)
                }
            }
        }
    }

    private var okrSection: some View {
        ExecPanel(title: "Quarterly OKRs", icon: "target") {
            HStack {
                Button { Task { await generateOkrs() } } label: { Label("Generate Quarterly OKRs", systemImage: "target") }
                Button { Task { await updateKeyResult() } } label: { Label("Update Key Result", systemImage: "checkmark.circle") }.disabled(firstKeyResultId == nil)
            }
            ForEach(okrs.prefix(2)) { plan in
                Text("\(plan.year) \(plan.quarter): \(plan.status)").font(.headline)
                ForEach((plan.objectives ?? []).prefix(5)) { objective in
                    Text("\(objective.priority) · \(objective.objectiveTitle)").foregroundStyle(.secondary)
                }
            }
        }
    }

    private var strategySection: some View {
        ExecPanel(title: "Annual Strategy Review", icon: "calendar.badge.clock") {
            Button { Task { await generateAnnualStrategy() } } label: { Label("Generate Annual Strategy Review", systemImage: "doc.badge.plus") }
            ForEach(annual.prefix(1)) { item in
                Text(item.executiveSummaryMarkdown).font(.caption.monospaced()).lineLimit(8)
            }
        }
    }

    private var packetSection: some View {
        ExecPanel(title: "Funding / Grant Packets", icon: "doc.richtext") {
            HStack {
                Button { Task { await generateFundingPacket() } } label: { Label("Generate Funding Packet", systemImage: "doc.badge.plus") }
                Button { Task { await generateGrantPacket() } } label: { Label("Generate Grant Packet", systemImage: "doc.badge.plus") }
                Button { copy(packetMarkdown) } label: { Label("Copy Markdown", systemImage: "doc.on.doc") }
                Button { copy(packetMarkdown) } label: { Label("Export Packet Markdown", systemImage: "square.and.arrow.up") }
            }
            ForEach(funding.prefix(1)) { packet in Text(packet.markdown).font(.caption.monospaced()).lineLimit(8) }
            ForEach(grants.prefix(1)) { packet in Text(packet.markdown).font(.caption.monospaced()).lineLimit(6) }
        }
    }

    private var partnerSection: some View {
        ExecPanel(title: "Partner / Sponsor Pipeline", icon: "handshake") {
            HStack {
                Button { Task { await addPartnerOpportunity() } } label: { Label("Add Partner Opportunity", systemImage: "plus") }
                Button { Task { await updatePartnerOpportunity() } } label: { Label("Update Partner Opportunity", systemImage: "square.and.pencil") }.disabled(partners.first == nil)
            }
            ForEach(partners.prefix(6)) { partner in
                Text("\(partner.partnerName): \(partner.status), score \(partner.priorityScore)")
            }
        }
    }

    private var roadmapSection: some View {
        ExecPanel(title: "Brand Ecosystem Roadmap", icon: "map") {
            HStack {
                Button { Task { await generateBrandRoadmap() } } label: { Label("Generate Brand Roadmap", systemImage: "map") }
                Button { Task { await addBrandRoadmapItem() } } label: { Label("Add Brand Roadmap Item", systemImage: "plus.circle") }.disabled(roadmaps.first == nil)
            }
            ForEach(roadmaps.prefix(1)) { roadmap in
                Text(roadmap.summaryMarkdown).font(.caption.monospaced()).lineLimit(7)
                ForEach((roadmap.items ?? []).prefix(8)) { item in
                    Text("\(item.brandKey): \(item.title)").foregroundStyle(.secondary)
                }
            }
        }
    }

    private var digestSection: some View {
        ExecPanel(title: "Operator Command Digest", icon: "doc.text.magnifyingglass") {
            HStack {
                Button { Task { await generateDigest() } } label: { Label("Generate Operator Digest", systemImage: "doc.badge.plus") }
                Button { copy(digests.first?.summaryMarkdown ?? "") } label: { Label("Copy Markdown", systemImage: "doc.on.doc") }
            }
            ForEach(digests.prefix(1)) { digest in Text(digest.summaryMarkdown).font(.caption.monospaced()).lineLimit(12) }
            ForEach(recommendations.prefix(3)) { rec in Text("\(rec.severity) · \(rec.title)").foregroundStyle(.secondary) }
        }
    }

    private var firstKeyResultId: UUID? {
        okrs.first?.objectives?.compactMap { $0.keyResults?.first?.id }.first
    }

    private var packetMarkdown: String {
        funding.first?.markdown ?? grants.first?.markdown ?? annual.first?.executiveSummaryMarkdown ?? digests.first?.summaryMarkdown ?? ""
    }

    private func loadAll() async {
        isLoading = true
        error = nil
        do {
            async let d = APIClient.shared.getExecutivePortfolioDashboard()
            async let a = APIClient.shared.listPortfolioAppSummaries()
            async let c = APIClient.shared.listCrossAppKpiComparisons()
            async let co = APIClient.shared.listInfrastructureCostAllocations()
            async let w = APIClient.shared.listTeamWorkloadPlans()
            async let o = APIClient.shared.listQuarterlyOkrs()
            async let an = APIClient.shared.listAnnualStrategyReviews()
            async let f = APIClient.shared.listFundingPackets()
            async let g = APIClient.shared.listGrantPackets()
            async let p = APIClient.shared.listPartnerSponsorOpportunities()
            async let r = APIClient.shared.listBrandEcosystemRoadmaps()
            async let di = APIClient.shared.listOperatorCommandDigests()
            async let re = APIClient.shared.listExecutiveOpsRecommendations()
            dashboard = try await d
            apps = try await a
            comparisons = try await c
            costs = try await co
            workload = try await w
            okrs = try await o
            annual = try await an
            funding = try await f
            grants = try await g
            partners = try await p
            roadmaps = try await r
            digests = try await di
            recommendations = try await re
        } catch { self.error = error.localizedDescription }
        isLoading = false
    }

    private func addManualSummary() async {
        await run { try await APIClient.shared.createManualPortfolioAppSummary(.init(appKey: "monix", appName: "MONIX", category: "CreativeTool", status: "Concept", currentVersion: nil, launchStatus: "Manual", activeUsers: nil, trialUsers: nil, paidUsers: nil, estimatedMrrUsd: 0, supportTicketCount: 0, criticalIssueCount: 0, uptimePercent: nil, costEstimateUsd: 0, strategicPriority: "High")) }
    }
    private func generateComparison() async { await run { try await APIClient.shared.generateCrossAppKpiComparison(.init(appAKey: "music-trails", appBKey: "scene-trails")) } }
    private func generateCostAllocation() async { await run { try await APIClient.shared.generateInfrastructureCostAllocation(.init(allocationMethod: "EqualSplit")) } }
    private func generateWorkload() async { await run { try await APIClient.shared.generateTeamWorkloadPlan() } }
    private func addWorkloadItem() async {
        guard let plan = workload.first else { return }
        await run { try await APIClient.shared.createTeamWorkloadItem(.init(planId: plan.id, appKey: "portfolio", workstream: "PartnerOps", title: "Review partner packet draft", description: "Manual executive OS workload item.", priority: "Medium", estimatedHours: 1, ownerName: "Operator", dueAtUtc: nil)) }
    }
    private func generateOkrs() async { await run { try await APIClient.shared.generateQuarterlyOkrs(.init(year: nil, quarter: nil)) } }
    private func updateKeyResult() async {
        guard let id = firstKeyResultId else { return }
        await run { try await APIClient.shared.updateOkrKeyResult(id, body: .init(currentValue: 1, status: "OnTrack")) }
    }
    private func generateAnnualStrategy() async { await run { try await APIClient.shared.generateAnnualStrategyReview() } }
    private func generateFundingPacket() async { await run { try await APIClient.shared.generateFundingPacket(.init(packetType: "Investor", audience: "Operator review")) } }
    private func generateGrantPacket() async { await run { try await APIClient.shared.generateGrantPacket(.init(grantName: nil, organization: nil, focusArea: "Creative technology and community impact", deadlineUtc: nil)) } }
    private func addPartnerOpportunity() async { await run { try await APIClient.shared.createPartnerSponsorOpportunity(.init(partnerName: "Manual Partner Lead", opportunityType: "Sponsor", relatedAppKey: "music-trails", strategicFitScore: 8, revenuePotentialScore: 5, effortScore: 3, notesMarkdown: "Draft opportunity from Console.", nextAction: "Research fit", dueAtUtc: nil)) } }
    private func updatePartnerOpportunity() async {
        guard let partner = partners.first else { return }
        await run { try await APIClient.shared.updatePartnerSponsorOpportunity(partner.id, body: .init(status: "Researching", strategicFitScore: nil, revenuePotentialScore: nil, effortScore: nil, notesMarkdown: nil, nextAction: "Prepare draft notes", dueAtUtc: nil)) }
    }
    private func generateBrandRoadmap() async { await run { try await APIClient.shared.generateBrandEcosystemRoadmap(.init(timeHorizon: "Quarter")) } }
    private func addBrandRoadmapItem() async {
        guard let roadmap = roadmaps.first else { return }
        await run { try await APIClient.shared.createBrandEcosystemRoadmapItem(.init(roadmapId: roadmap.id, brandKey: "KaDiverStudio", title: "Shared creator ecosystem milestone", description: "Draft roadmap item from Console.", category: "Platform", targetQuarter: nil, priority: "High")) }
    }
    private func generateDigest() async { await run { try await APIClient.shared.generateOperatorCommandDigest() } }
    private func generateRecommendations() async { await run { try await APIClient.shared.generateExecutiveOpsRecommendations() } }

    private func run<T>(_ action: () async throws -> T) async {
        do { _ = try await action(); await loadAll() } catch { self.error = error.localizedDescription }
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

private struct ExecPanel<Content: View>: View {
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

private struct ExecBadge: View {
    let text: String
    let color: Color
    var body: some View { Text(text).font(.caption.weight(.semibold)).padding(.horizontal, 8).padding(.vertical, 4).background(color.opacity(0.14)).foregroundStyle(color).clipShape(Capsule()) }
}

private struct ExecMetric: View {
    let label: String
    let value: String
    init(_ label: String, _ value: String) { self.label = label; self.value = value }
    var body: some View {
        VStack(alignment: .leading) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.callout.weight(.semibold)).lineLimit(3)
        }
    }
}
