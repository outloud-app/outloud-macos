import Foundation
import SwiftUI

enum WorkspaceSettingsSection: String, CaseIterable, Identifiable {
    case general = "General"
    case license = "License & Plan"
    case usage = "Credits"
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

enum Platform: String, Codable, CaseIterable, Identifiable {
    case instagram = "Instagram", tiktok = "TikTok", reddit = "Reddit", x = "X", web = "Web"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .instagram: "camera"
        case .tiktok: "music.note"
        case .reddit: "bubble.left"
        case .x: "textformat"
        case .web: "globe"
        }
    }
}

enum DraftFormat: String, Codable, CaseIterable, Identifiable {
    case xPost = "X post", reddit = "Reddit post", image = "Image post", video = "Video brief"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .xPost: "text.alignleft"
        case .reddit: "bubble.left"
        case .image: "photo"
        case .video: "play.rectangle"
        }
    }
}

enum BrandColor: String, Codable, CaseIterable, Identifiable {
    case mint = "Mint", lilac = "Lilac", peach = "Peach", blue = "Sky"
    var id: String { rawValue }
    var hex: UInt32 {
        switch self {
        case .mint: 0xA7F3CE
        case .lilac: 0xC8B9F3
        case .peach: 0xF2BDA5
        case .blue: 0xA8D6F1
        }
    }
    var color: Color { Color(hex: hex) }
}

struct Project: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var description: String
    var audience: String
    var website: String
    var brandColor: BrandColor = .mint
    var isExample = false
    var productPlatform: String?
    var launchStatus: String?
    var researchCategory: String?
    var remoteResearchID: String?
    var researchKeywords: [String]?
    var competitors: [String]?
    var iconURL: String?
    var iconData: Data?
    var iconCustomized: Bool?
    var initialResearchPending: Bool?
    var followedSourcesChanged: Bool?
    var researchState: ResearchProjectState?
    var competitorLinks: [String: String]?
}

struct ResearchProjectState: Codable, Equatable {
    var sections: [String: ResearchDelivery.Section]
    var competitors: [String: ResearchDelivery.Competitor]
    var targets: [ResearchDelivery.Target]
    var notice: String?
    var status: String?
}

enum ResearchMatchTier: String, Codable, CaseIterable {
    case exact, adjacent, category
    var label: String { rawValue.capitalized }
}

struct ReferenceItem: Identifiable, Codable, Equatable {
    var id: String
    var projectID: UUID
    var platform: Platform
    var author: String
    var title: String
    var excerpt: String
    var category: String
    var isCompetitor: Bool
    var artwork: Int
    var sourceURL: String?
    var isExample: Bool
    var createdAt = Date()
    var hook: String
    var approach: String
    var adaptation: String
    var conversationSignalType: String?
    var retrievedFromResearch: Bool?
    var thumbnailURL: String?
    var videoURL: String?
    var transcript: String?
    var measuredViews: Int?
    var measuredLikes: Int?
    var measuredComments: Int?
    var measuredScore: Int?
    var conversationStatus: String?
    var matchedTopics: [String]?
    var matchTier: ResearchMatchTier?
    var canonicalPublicationID: String?
    var sectionMemberships: [String: ResearchDelivery.Membership]?
    var indexedText: String?
    var publicationDate: Date?
    var measuredShares: Int?

    func belongs(to section: ResearchSection) -> Bool {
        if let sectionMemberships {
            guard sectionMemberships[section.rawValue] != nil else { return false }
            if section == .forYou {
                guard [.instagram, .tiktok].contains(platform) else { return false }
                if category == "Video" { return true }
                let path = URL(string: sourceURL ?? "")?.path ?? ""
                return isIndexedOnly && (platform == .tiktok ? path.contains("/video/") : path.hasPrefix("/reel/"))
            }
            return true
        }
        switch section {
        case .conversations: return category == "Conversation" && !isCompetitor && [.reddit, .x].contains(platform)
        case .competitors: return isCompetitor
        case .forYou: return !isCompetitor && category == "Video" && [.instagram, .tiktok].contains(platform)
        }
    }

    var competitorIDs: [String] {
        sectionMemberships?[ResearchSection.competitors.rawValue]?.attribution?.compactMap(\.competitor_id) ?? []
    }

    var hasSeparateHeadline: Bool {
        let firstLine = title.split(whereSeparator: \.isNewline).first.map(String.init) ?? title
        return platform == .reddit || excerpt.isEmpty || !excerpt.hasPrefix(firstLine)
    }

    var readableBody: String {
        excerpt.replacingOccurrences(of: "\u{2028}", with: "\n")
            .replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
    }

    var hasVideo: Bool {
        if category == "Video" || videoURL != nil { return true }
        let path = URL(string: sourceURL ?? "")?.path ?? ""
        return (platform == .instagram && (path.hasPrefix("/reel/") || path.hasPrefix("/reels/")))
            || (platform == .tiktok && path.contains("/video/"))
    }

    var isIndexedOnly: Bool {
        guard let sectionMemberships, !sectionMemberships.isEmpty else { return false }
        return sectionMemberships.values.allSatisfy { $0.retrieval_status != "verified_original" }
    }
}

struct StudioDraft: Identifiable, Codable, Equatable {
    var id = UUID()
    var projectID: UUID
    var referenceID: String?
    var title: String
    var format: DraftFormat
    var body: String
    var updatedAt = Date()
}

struct WatchTarget: Identifiable, Codable {
    var id = UUID()
    var projectID: UUID
    var name: String
    var platform: Platform
    var profileURL: String?
    var avatarData: Data?
    var displayName: String {
        if let url = URL(string: profileURL ?? name), let host = url.host, !host.isEmpty {
            let handle = url.pathComponents.last ?? name
            return handle.hasPrefix("@") ? handle : "@" + handle
        }
        return name
    }
}

enum SocialProfile {
    static func handle(_ raw: String?) -> String? {
        guard let raw, let value = URL(string: raw)?.pathComponents.last, value != "/" else { return nil }
        return value.trimmingCharacters(in: CharacterSet(charactersIn: "@ /")).lowercased()
    }

    static func resolve(_ name: String, platform: Platform) -> (url: URL, platform: Platform)? {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let bare = value.hasPrefix("@") ? String(value.dropFirst()) : value
        if !value.contains("/") && !value.contains(":"), let url = profileURL(bare, platform: platform),
           !["x.com", "twitter.com", "instagram.com", "tiktok.com", "reddit.com"].contains(bare.lowercased()) {
            return (url, platform)
        }

        let address = value.contains("://") ? value : "https://" + value
        guard let input = URL(string: address), input.scheme?.lowercased() == "https",
              input.user == nil, input.password == nil, input.port == nil,
              let host = input.host?.lowercased() else { return nil }
        let path = input.path.split(separator: "/").map(String.init)
        let resolvedPlatform: Platform
        let account: String
        switch host {
        case "x.com", "www.x.com", "twitter.com", "www.twitter.com", "mobile.twitter.com":
            guard path.count == 1, let handle = path.first else { return nil }
            resolvedPlatform = .x; account = handle
        case "instagram.com", "www.instagram.com":
            guard path.count == 1, let handle = path.first else { return nil }
            resolvedPlatform = .instagram; account = handle
        case "tiktok.com", "www.tiktok.com":
            guard path.count == 1, let handle = path.first, handle.hasPrefix("@") else { return nil }
            resolvedPlatform = .tiktok; account = String(handle.dropFirst())
        case "reddit.com", "www.reddit.com", "old.reddit.com":
            guard path.count == 2, ["u", "user"].contains(path[0]) else { return nil }
            resolvedPlatform = .reddit; account = path[1]
        default: return nil
        }
        guard let url = profileURL(account, platform: resolvedPlatform) else { return nil }
        return (url, resolvedPlatform)
    }

    private static func profileURL(_ handle: String, platform: Platform) -> URL? {
        let base: String
        let pattern: String
        switch platform {
        case .x: base = "https://x.com/"; pattern = "^[A-Za-z0-9_]{1,15}$"
        case .instagram: base = "https://www.instagram.com/"; pattern = "^[A-Za-z0-9_.]{1,30}$"
        case .tiktok: base = "https://www.tiktok.com/@"; pattern = "^[A-Za-z0-9_.]{1,24}$"
        case .reddit: base = "https://www.reddit.com/user/"; pattern = "^[A-Za-z0-9_-]{3,20}$"
        default: return nil
        }
        let reserved = ["accounts", "about", "compose", "explore", "home", "i", "intent",
                        "login", "messages", "notifications", "p", "reel", "search", "settings", "signup"]
        guard handle.range(of: pattern, options: .regularExpression) != nil,
              !reserved.contains(handle.lowercased()) else { return nil }
        return URL(string: base + handle.lowercased())
    }
}

struct WorkspaceSnapshot: Codable {
    var version = 1
    var projects: [Project]
    var selectedProjectID: UUID?
    var references: [ReferenceItem]
    var savedIDs: Set<String>
    var drafts: [StudioDraft]
    var watchTargets: [WatchTarget]
}

enum ExampleWorkspace {
    static func make() -> WorkspaceSnapshot {
        let project = Project(name: "Loop", description: "A kinder habit tracker that celebrates consistency without perfect streaks.",
                              audience: "People building sustainable habits without the pressure of being perfect.", website: "", isExample: true)
        let entries: [(Platform, String, String, String, String, Bool, Int)] = [
            (.instagram, "Everyday practice", "Missed a day? You haven't lost your progress.", "Reframe a missed habit as part of the process, rather than a reason to quit.", "Image", false, 0),
            (.tiktok, "A habit builder", "I stopped tracking streaks. Here's what changed.", "A personal story that introduces a different way to measure consistency.", "Video", true, 1),
            (.reddit, "Habit-building community", "Does anyone else give up after breaking a streak?", "A discussion about all-or-nothing thinking and the tools people wish existed.", "Conversation", false, 2),
            (.x, "An independent maker", "Your habit app shouldn't make you feel behind.", "A concise opinion that opens a conversation around product philosophy.", "Text", true, 3),
            (.instagram, "Small steps journal", "Small is a perfectly good place to start.", "A typography-led reminder with one actionable takeaway.", "Image", false, 4),
            (.tiktok, "Building in public", "One tiny change made my mornings easier.", "Start with a specific problem. Demonstrate the change before introducing the tool.", "Video", false, 5)
        ]
        let refs = entries.enumerated().map { index, item in
            ReferenceItem(id: "example-\(index)", projectID: project.id, platform: item.0, author: item.1,
                          title: item.2, excerpt: item.3, category: item.4, isCompetitor: item.5, artwork: item.6,
                          isExample: true,
                          hook: item.2,
                          approach: "Lead with a recognizable experience, then offer a useful alternative. Keep the message focused on one change the audience can make.",
                          adaptation: "Start with a real frustration your audience describes. Explain your product's approach in your own words, and support it with something specific you can demonstrate.")
        }
        return WorkspaceSnapshot(projects: [project], selectedProjectID: project.id, references: refs, savedIDs: [], drafts: [], watchTargets: [])
    }
}

/// User-selected research seeds, distinct from confirmed product capabilities.
enum ResearchKeywords {
    static func parse(_ raw: String) -> [String] {
        var seen = Set<String>()
        return raw.replacingOccurrences(of: "，", with: ",").components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }
    static func valid(_ raw: String) -> Bool { !parse(raw).isEmpty && raw.count <= 100 && !raw.contains(where: { $0 == "<" || $0 == ">" || $0.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) }) }
}

/// Competitors have no count limit; normalise lines without silently truncating lists.
enum CompetitorNames {
    static func parse(_ value: String) -> [String] {
        var seen = Set<String>()
        return value.components(separatedBy: .newlines)
            .flatMap { line in
                if line.contains("://") && !line.contains(", ") && !line.contains("，") { return [line] }
                return line.replacingOccurrences(of: "，", with: ",").components(separatedBy: ",")
            }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0.folding(options: [.caseInsensitive], locale: nil)).inserted }
    }
}

/// Local edits must not be blocked by unchanged details from an older import.
enum ProjectEditRules {
    static func same(_ a: Project, _ b: Project) -> Bool {
        a.name == b.name && a.description == b.description && a.audience == b.audience && a.website == b.website
        && a.brandColor == b.brandColor && a.productPlatform == b.productPlatform && a.launchStatus == b.launchStatus
        && (a.researchKeywords ?? []) == (b.researchKeywords ?? []) && (a.competitors ?? []) == (b.competitors ?? [])
        && a.iconURL == b.iconURL && a.iconData == b.iconData && a.iconCustomized == b.iconCustomized
    }
    static func issue(_ draft: Project, original: Project, keywords: String) -> String? {
        if draft.name != original.name && !(2...70).contains(draft.name.trimmingCharacters(in: .whitespacesAndNewlines).count) { return "App name needs 2–70 characters." }
        if draft.description != original.description && !(30...1200).contains(draft.description.trimmingCharacters(in: .whitespacesAndNewlines).count) { return "Description needs 30–1,200 characters." }
        if draft.audience != original.audience && (draft.audience.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || draft.audience.count > 240) { return "Add an audience within 240 characters." }
        if draft.website != original.website && draft.website.count > 500 { return "Keep the link within 500 characters." }
        if (draft.researchKeywords ?? []) != (original.researchKeywords ?? []) && !ResearchKeywords.valid(keywords) { return "Add research keywords within 100 characters." }
        if (draft.competitors ?? []) != (original.competitors ?? []) && (draft.competitors ?? []).contains(where: { $0.count > 300 }) { return "Keep each competitor name or link within 300 characters." }
        return nil
    }
}
