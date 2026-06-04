import SwiftUI

enum SidebarSection: String {
    case musicTrails    = "Music Trails"
    case sceneTrails    = "Scene Trails"
    case infrastructure = "Infrastructure"
    case communications = "Communications"
    case actions        = "Quick Actions"
}

enum SidebarItem: String, CaseIterable, Identifiable {
    // Top-level
    case overview, executiveOs
    // Music Trails
    case mtIssues, mtSupport, mtSupportOps, mtSupportAutomation, mtDeploys, mtReleaseOps, mtReleaseEvidence, mtReleaseReadiness, mtLaunchOps, mtPostLaunch, mtBilling, mtFinalQa
    // Scene Trails
    case stIssues, stSupport, stSupportOps, stSupportAutomation, stDeploys, stReleaseOps, stReleaseEvidence, stLaunchOps, stPostLaunch
    // Infrastructure
    case infrastructure, grafana, docker, nginxLogs
    // Communications
    case inbox, venueOutreach, studioMemberships
    // Actions
    case quickActions

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview:         "Overview"
        case .executiveOs:      "Executive OS"
        case .mtIssues:         "Issues"
        case .mtSupport:        "Support"
        case .mtSupportOps:         "Support Ops"
        case .mtSupportAutomation:  "Automation"
        case .mtDeploys:            "Deploys"
        case .mtReleaseOps:         "Release Ops"
        case .mtReleaseEvidence:    "Release Evidence"
        case .mtReleaseReadiness:   "Release Readiness"
        case .mtLaunchOps:          "Launch Center"
        case .mtPostLaunch:         "Post-Launch"
        case .mtBilling:            "Billing"
        case .mtFinalQa:            "Final QA / Handoff"
        case .stIssues:             "Issues"
        case .stSupport:            "Support"
        case .stSupportOps:         "Support Ops"
        case .stSupportAutomation:  "Automation"
        case .stDeploys:            "Deploys"
        case .stReleaseOps:         "Release Ops"
        case .stReleaseEvidence:    "Release Evidence"
        case .stLaunchOps:          "Launch Center"
        case .stPostLaunch:         "Post-Launch"
        case .infrastructure:   "Servers"
        case .grafana:          "Grafana"
        case .docker:           "Docker"
        case .nginxLogs:        "NGINX Logs"
        case .inbox:            "Inbox"
        case .venueOutreach:    "Venue Outreach"
        case .studioMemberships:"Studio Members"
        case .quickActions:     "Quick Actions"
        }
    }

    var icon: String {
        switch self {
        case .overview:         "square.grid.2x2.fill"
        case .executiveOs:      "briefcase"
        case .mtIssues:         "exclamationmark.circle"
        case .mtSupport:        "bubble.left.and.bubble.right"
        case .mtSupportOps:         "bell.badge.waveform"
        case .mtSupportAutomation:  "gearshape.2"
        case .mtDeploys:            "arrow.up.to.line.circle"
        case .mtReleaseOps:         "checkmark.seal"
        case .mtReleaseEvidence:    "shippingbox.and.arrow.backward"
        case .mtReleaseReadiness:   "checklist"
        case .mtLaunchOps:          "flag.2.crossed"
        case .mtPostLaunch:         "chart.line.uptrend.xyaxis"
        case .mtBilling:            "creditcard"
        case .mtFinalQa:            "checkmark.shield"
        case .stIssues:             "exclamationmark.circle"
        case .stSupport:            "bubble.left.and.bubble.right"
        case .stSupportOps:         "bell.badge.waveform"
        case .stSupportAutomation:  "gearshape.2"
        case .stDeploys:            "arrow.up.to.line.circle"
        case .stReleaseOps:         "checkmark.seal"
        case .stReleaseEvidence:    "shippingbox.and.arrow.backward"
        case .stLaunchOps:          "flag.2.crossed"
        case .stPostLaunch:         "chart.line.uptrend.xyaxis"
        case .infrastructure:   "server.rack"
        case .grafana:          "chart.bar.xaxis"
        case .docker:           "cube.box"
        case .nginxLogs:        "doc.text"
        case .inbox:            "tray"
        case .venueOutreach:    "mappin.and.ellipse"
        case .studioMemberships:"person.3"
        case .quickActions:     "bolt.fill"
        }
    }

    var section: SidebarSection? {
        switch self {
        case .overview, .executiveOs:   return nil
        case .mtIssues, .mtSupport, .mtSupportOps, .mtSupportAutomation, .mtDeploys, .mtReleaseOps, .mtReleaseEvidence, .mtReleaseReadiness, .mtLaunchOps, .mtPostLaunch, .mtBilling, .mtFinalQa: return .musicTrails
        case .stIssues, .stSupport, .stSupportOps, .stSupportAutomation, .stDeploys, .stReleaseOps, .stReleaseEvidence, .stLaunchOps, .stPostLaunch: return .sceneTrails
        case .infrastructure, .grafana, .docker,
             .nginxLogs:                             return .infrastructure
        case .inbox, .venueOutreach,
             .studioMemberships:                     return .communications
        case .quickActions:                          return .actions
        }
    }
}
