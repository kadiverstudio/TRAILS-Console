import SwiftUI

struct ContentView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        NavigationSplitView {
            SidebarView()
        } detail: {
            detailView(for: appState.selectedItem)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationSplitViewStyle(.balanced)
    }

    @ViewBuilder
    private func detailView(for item: SidebarItem?) -> some View {
        switch item ?? .overview {
        case .overview:
            OverviewView()
        case .executiveOs:
            ExecutiveOSView()
        case .mtIssues:
            IssueListView(app: .musicTrails)
        case .mtSupport:
            SupportView(app: .musicTrails)
        case .mtSupportOps:
            SupportOpsView(app: .musicTrails)
        case .mtSupportAutomation:
            SupportAutomationView(app: .musicTrails)
        case .mtDeploys:
            DeployHistoryView(app: .musicTrails)
        case .mtReleaseOps:
            ReleaseOpsView(app: .musicTrails)
        case .mtReleaseEvidence:
            ReleaseEvidenceView(app: .musicTrails)
        case .mtReleaseReadiness:
            ReleaseReadinessView(app: .musicTrails)
        case .mtLaunchOps:
            LaunchCommandCenterView(app: .musicTrails)
        case .mtPostLaunch:
            PostLaunchOptimizationView(app: .musicTrails)
        case .mtBilling:
            BillingView(app: .musicTrails)
        case .mtFinalQa:
            FinalQaHandoffView(app: .musicTrails)
        case .stIssues:
            IssueListView(app: .sceneTrails)
        case .stSupport:
            SupportView(app: .sceneTrails)
        case .stSupportOps:
            SupportOpsView(app: .sceneTrails)
        case .stSupportAutomation:
            SupportAutomationView(app: .sceneTrails)
        case .stDeploys:
            DeployHistoryView(app: .sceneTrails)
        case .stReleaseOps:
            ReleaseOpsView(app: .sceneTrails)
        case .stReleaseEvidence:
            ReleaseEvidenceView(app: .sceneTrails)
        case .stLaunchOps:
            LaunchCommandCenterView(app: .sceneTrails)
        case .stPostLaunch:
            PostLaunchOptimizationView(app: .sceneTrails)
        case .infrastructure:
            InfrastructureView()
        case .grafana:
            GrafanaView()
        case .docker:
            DockerStatusView()
        case .nginxLogs:
            NGINXLogsView()
        case .inbox:
            InboxView()
        case .venueOutreach:
            VenueOutreachView()
        case .studioMemberships:
            StudioMembershipsView()
        case .quickActions:
            QuickActionsView()
        }
    }
}
