import SwiftUI

enum WorkspaceSettingsSection: String, CaseIterable, Identifiable {
    case general = "General"
    case license = "License & Plan"
    case usage = "Usage"
    case billing = "Billing"
    case research = "Research"
    case privacy = "Privacy & Data"
    case help = "About"
    var id: Self { self }
    var symbol: String {
        switch self {
        case .general: "slider.horizontal.3"
        case .license: "key"
        case .privacy: "hand.raised"
        case .research: "sparkle.magnifyingglass"
        case .billing: "creditcard"
        case .usage: "gauge.with.dots.needle.50percent"
        case .help: "questionmark.circle"
        }
    }
}

enum GlobalArea {
    case home, projects, workspace
}

enum WorkspacePage: String, CaseIterable, Identifiable {
    case discover = "Discover", conversations = "Conversations", saved = "Saved", studio = "Studio", following = "Following"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .discover: "safari"
        case .conversations: "bubble.left.and.bubble.right"
        case .saved: "bookmark"
        case .studio: "paintbrush.pointed"
        case .following: "dot.radiowaves.left.and.right"
        }
    }
}

enum FollowingFilter: String, CaseIterable, Identifiable {
    case all = "All", accounts = "Accounts", topics = "Topics"
    var id: Self { self }
}
