import AppKit
import SwiftUI

struct PostLaunchOptimizationView: View {
    let app: AppTag

    @State private var version = "1.0.0"
    @State private var dashboard: PostLaunchOptimizationDashboardRecord?
    @State private var cohorts: [CohortAnalyticsSummaryRecord] = []
    @State private var activation: ActivationFunnelSummaryRecord?
    @State private var retention: RetentionDashboardSummaryRecord?
    @State private var conversion: ConversionAnalyticsSummaryRecord?
    @State private var subscriptions: SubscriptionAnalyticsSummaryRecord?
    @State private var features: [FeatureUsageSummaryRecord] = []
    @State private var support: SupportTrendSummaryRecord?
    @State private var crashes: [CrashErrorThemeSummaryRecord] = []
    @State private var performance: [PerformanceBudgetReviewRecord] = []
    @State private var costs: CostMonitoringSummaryRecord?
    @State private var capacity: ServerCapacityPlanningSummaryRecord?
    @State private var storeReviews: [StoreReviewTrendSummaryRecord] = []
    @State private var roadmap: [RoadmapFeedbackItemRecord] = []
    @State private var recommendations: [PostLaunchRecommendationRecord] = []
    @State private var retrospectives: [LaunchRetrospective30DayRecord] = []
    @State private var error: String?
    @State private var isLoading = false

    private var appName: String { app == .musicTrails ? "music-trails" : "scene-trails" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let error { Text(error).foregroundStyle(.red) }
                healthSection
                cohortSection
                activationSection
                retentionSection
                conversionSection
                featureSection
                supportSection
                reliabilitySection
                performanceSection
                costCapacitySection
                storeSection
                roadmapSection
                retrospectiveSection
            }
            .padding(24)
        }
        .navigationTitle("\(app.displayName) Post-Launch Optimization")
        .toolbar {
            Button { Task { await loadAll() } } label: { Label("Refresh Dashboard", systemImage: "arrow.clockwise") }
        }
        .task { await loadAll() }
    }

    private var healthSection: some View {
        PostPanel(title: "Launch Health Summary", icon: "heart.text.square") {
            HStack {
                TextField("Launch version", text: $version).textFieldStyle(.roundedBorder).frame(width: 180)
                PostBadge(text: "Admin-only", color: .blue)
                PostBadge(text: "Aggregate-first", color: .green)
                PostBadge(text: "Dry Run", color: .orange)
            }
            if let dashboard {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), alignment: .leading)], alignment: .leading, spacing: 8) {
                    PostMetric("Activation", "\(dashboard.activationRate)%")
                    PostMetric("Retention", dashboard.retentionSummary)
                    PostMetric("Conversion", dashboard.conversionSummary)
                    PostMetric("Support", dashboard.supportTrendSummary)
                    PostMetric("Reliability", dashboard.reliabilitySummary)
                    PostMetric("Cost", dashboard.costSummary)
                    PostMetric("Capacity", dashboard.capacitySummary)
                    PostMetric("Store", dashboard.storeReviewSummary)
                }
            } else {
                Text(isLoading ? "Loading..." : "No post-launch dashboard yet.").foregroundStyle(.secondary)
            }
        }
    }

    private var cohortSection: some View {
        PostPanel(title: "Cohort Analytics", icon: "person.3.sequence") {
            ForEach(cohorts.prefix(6)) { item in
                Text("\(item.cohortKey): \(item.signupCount) signups, \(item.activatedCount) activated, \(item.conversionCount) converted")
            }
        }
    }

    private var activationSection: some View {
        PostPanel(title: "Activation Funnel", icon: "point.topleft.down.curvedto.point.bottomright.up") {
            if let activation {
                Text("Signups \(activation.signupCount) -> profiles \(activation.profileCompletedCount) -> activated \(activation.activatedCount)")
                Text("Search/applicant \(activation.firstSearchCount), message \(activation.firstMessageCount), action \(activation.firstEventActionCount ?? 0)")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var retentionSection: some View {
        PostPanel(title: "Retention", icon: "calendar.badge.clock") {
            if let retention {
                Text("D1 \(retention.day1RetentionPercent)% · D7 \(retention.day7RetentionPercent)% · D30 \(retention.day30RetentionPercent)%")
                Text("WAU \(retention.weeklyActiveUsers), MAU \(retention.monthlyActiveUsers), returning \(retention.returningUserCount)")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var conversionSection: some View {
        PostPanel(title: "Conversion / Subscriptions", icon: "creditcard") {
            if let conversion {
                Text("Trials \(conversion.trialStartedCount), paid \(conversion.paidSubscriptionStartedCount), cancelled \(conversion.cancelledSubscriptionCount)")
                Text("Conversion \(conversion.conversionRatePercent)% · churn \(conversion.churnRatePercent)%")
            }
            if let subscriptions {
                Text("Subscription view: \(subscriptions.paidSubscriptionStartedCount) active starts").foregroundStyle(.secondary)
            }
        }
    }

    private var featureSection: some View {
        PostPanel(title: "Feature Usage", icon: "switch.2") {
            ForEach(features.prefix(9)) { feature in
                HStack {
                    Text(feature.featureName.capitalized)
                    Spacer()
                    Text("\(feature.usageCount) uses / \(feature.uniqueUserCount) users").foregroundStyle(.secondary)
                }
            }
        }
    }

    private var supportSection: some View {
        PostPanel(title: "Support Trends", icon: "bubble.left.and.exclamationmark.bubble.right") {
            if let support {
                Text("\(support.ticketCount) tickets, \(support.criticalTicketCount) critical/high, \(support.bugReportCount) bug reports")
                Text(support.topCategoriesJson).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(4)
            }
            Button { openSupportQueue() } label: { Label("Open Support Queue", systemImage: "tray.full") }
        }
    }

    private var reliabilitySection: some View {
        PostPanel(title: "Crash/Error Themes", icon: "waveform.path.ecg.rectangle") {
            ForEach(crashes.prefix(6)) { theme in
                Text("\(theme.severity) · \(theme.themeTitle): \(theme.occurrenceCount) events")
            }
            HStack {
                Button { NSWorkspace.shared.open(AppConfig.grafanaURL) } label: { Label("Open Grafana", systemImage: "chart.xyaxis.line") }
                Button { NSWorkspace.shared.open(AppConfig.prometheusURL) } label: { Label("Open Prometheus", systemImage: "speedometer") }
                Button { NSWorkspace.shared.open(AppConfig.uptimeKumaURL) } label: { Label("Open Uptime Kuma", systemImage: "checkmark.icloud") }
            }
        }
    }

    private var performanceSection: some View {
        PostPanel(title: "Performance Budget", icon: "gauge.with.dots.needle.67percent") {
            ForEach(performance) { review in
                Text("\(review.componentName): \(review.budgetStatus) · \(review.recommendedAction)")
            }
        }
    }

    private var costCapacitySection: some View {
        PostPanel(title: "Cost Monitoring / Server Capacity Planning", icon: "server.rack") {
            if let costs {
                Text("\(costs.status): $\(costs.estimatedCostUsd) estimated, \(costs.budgetUsedPercent ?? 0)% budget used")
            }
            if let capacity {
                Text("CPU \(capacity.cpuTrend), memory \(capacity.memoryTrend), disk \(capacity.diskTrend)")
                Text(capacity.recommendedVmChanges).foregroundStyle(.secondary)
            }
        }
    }

    private var storeSection: some View {
        PostPanel(title: "Store Review Trends", icon: "star.bubble") {
            ForEach(storeReviews) { review in
                Text("\(review.store): \(review.reviewCount) reviews, rating \(review.averageRating ?? 0)")
            }
        }
    }

    private var roadmapSection: some View {
        PostPanel(title: "Roadmap Feedback", icon: "map") {
            HStack {
                Button { Task { await addRoadmapFeedback() } } label: { Label("Add Roadmap Feedback", systemImage: "plus") }
                Button { Task { await updateRoadmapFeedbackStatus() } } label: { Label("Update Roadmap Feedback Status", systemImage: "checkmark.circle") }
                Button { Task { await generateRecommendations() } } label: { Label("Generate Recommendations", systemImage: "sparkles") }
                Button { copyRecommendations() } label: { Label("Copy Recommendations", systemImage: "doc.on.doc") }
            }
            ForEach(roadmap.prefix(6)) { item in
                Text("\(item.status) · \(item.title) · score \(item.priorityScore ?? 0)")
            }
            ForEach(recommendations.prefix(4)) { rec in
                Text("\(rec.severity) · \(rec.title)").foregroundStyle(.secondary)
            }
        }
    }

    private var retrospectiveSection: some View {
        PostPanel(title: "30-Day Retrospective", icon: "doc.text.magnifyingglass") {
            HStack {
                Button { Task { await generateRetrospective() } } label: { Label("Generate 30-Day Retrospective", systemImage: "doc.badge.plus") }
                Button { copyRetrospective() } label: { Label("Copy Retrospective Markdown", systemImage: "doc.on.doc") }
            }
            ForEach(retrospectives.prefix(2)) { retro in
                Text(retro.summaryMarkdown).font(.caption.monospaced()).lineLimit(10)
            }
        }
    }

    private func loadAll() async {
        isLoading = true
        error = nil
        do {
            async let d = APIClient.shared.getPostLaunchDashboard(for: app, version: version)
            async let c = APIClient.shared.getCohortAnalytics(for: app)
            async let a = APIClient.shared.getActivationFunnel(for: app)
            async let r = APIClient.shared.getRetentionDashboard(for: app)
            async let conv = APIClient.shared.getConversionAnalytics(for: app)
            async let sub = APIClient.shared.getSubscriptionAnalytics(for: app)
            async let f = APIClient.shared.getFeatureUsage(for: app)
            async let s = APIClient.shared.getSupportTrends(for: app)
            async let crash = APIClient.shared.getCrashErrorThemes(for: app)
            async let p = APIClient.shared.getPerformanceBudgetReview(for: app)
            async let cost = APIClient.shared.getCostMonitoring(for: app)
            async let cap = APIClient.shared.getCapacityPlanning(for: app)
            async let store = APIClient.shared.getStoreReviewTrends(for: app)
            async let road = APIClient.shared.listRoadmapFeedback(for: app)
            async let rec = APIClient.shared.listPostLaunchRecommendations(for: app, version: version)
            async let retro = APIClient.shared.get30DayRetrospective(for: app, version: version)
            dashboard = try await d
            cohorts = try await c
            activation = try await a
            retention = try await r
            conversion = try await conv
            subscriptions = try await sub
            features = try await f
            support = try await s
            crashes = try await crash
            performance = try await p
            costs = try await cost
            capacity = try await cap
            storeReviews = try await store
            roadmap = try await road
            recommendations = try await rec
            retrospectives = try await retro
        } catch { self.error = error.localizedDescription }
        isLoading = false
    }

    private func addRoadmapFeedback() async {
        await run { try await APIClient.shared.createRoadmapFeedback(.init(appName: appName, source: "Admin", category: "activation", title: "Review activation drop-off", description: "Manual post-launch roadmap note from TRAILS Console.", impact: "Medium", effortEstimate: "Medium", userId: nil), for: app) }
    }

    private func updateRoadmapFeedbackStatus() async {
        guard let first = roadmap.first else { return }
        await run { try await APIClient.shared.updateRoadmapFeedback(first.id, body: .init(status: "Reviewing", impact: nil, effortEstimate: nil, category: nil), for: app) }
    }

    private func generateRecommendations() async {
        await run { try await APIClient.shared.generatePostLaunchRecommendations(.init(appName: appName, launchVersion: version), for: app) }
    }

    private func generateRetrospective() async {
        await run { try await APIClient.shared.generate30DayRetrospective(.init(appName: appName, launchVersion: version), for: app) }
    }

    private func run<T>(_ action: () async throws -> T) async {
        do { _ = try await action(); await loadAll() } catch { self.error = error.localizedDescription }
    }

    private func copyRecommendations() {
        copy(recommendations.map { "- \($0.title): \($0.recommendationMarkdown)" }.joined(separator: "\n"))
    }

    private func copyRetrospective() {
        copy(retrospectives.first?.summaryMarkdown ?? "")
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func openSupportQueue() {
        let base = app == .musicTrails ? AppConfig.musicTrailsAPIURL : AppConfig.sceneTrailsAPIURL
        NSWorkspace.shared.open(base.appendingPathComponent("/api/admin/support/tickets"))
    }
}

private struct PostPanel<Content: View>: View {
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

private struct PostBadge: View {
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

private struct PostMetric: View {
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
