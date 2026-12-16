import Foundation

struct ResearchBrief: Encodable {
    let name: String
    let platform: String
    let status: String
    let url: String
    let description: String
    let category: String
    let audience: String
    let competitors: [String]
    let keywords: [String]

    struct FollowedSource: Encodable {
        let name: String
        let platform: String
        let kind: String
        let url: String
    }
    let followed_sources: [FollowedSource]

    init(project: Project, targets: [WatchTarget] = []) {
        followed_sources = targets.filter { $0.projectID == project.id }.map {
            FollowedSource(name: $0.name, platform: $0.platform.rawValue,
                kind: $0.profileURL == nil ? "topic" : "account", url: $0.profileURL ?? "")
        }
        name = project.name
        let supportedPlatforms = ["iOS", "Android", "Web", "Mac", "Windows", "Linux", "HarmonyOS", "Other"]
        let selectedPlatform = project.productPlatform == "macOS" ? "Mac" : project.productPlatform ?? "Mac"
        platform = supportedPlatforms.contains(selectedPlatform) ? selectedPlatform : "Other"
        status = project.launchStatus ?? "unlaunched"
        url = project.website
        description = project.description
        category = project.researchCategory ?? "other"
        audience = project.audience
        keywords = project.researchKeywords ?? []
        competitors = project.competitors ?? []
    }
}

struct ResearchWorkspaceReply: Decodable {
    let id: String
    let results: Results
    func references(projectID: UUID) -> [ReferenceItem] {
        if let delivery = results.delivery, delivery.version == 1 { return delivery.references(projectID: projectID) }
        let content = (results.discover ?? []).compactMap { $0.reference(projectID: projectID, conversation: false) }
        let discussions = (results.conversations ?? []).filter { !$0.competitor }.compactMap { $0.reference(projectID: projectID, conversation: true) }
        var seen = Set<String>()
        return (content + discussions).filter { seen.insert($0.id).inserted }
    }

    struct QualityReport: Decodable {
        let lane_counts: [String: Int]?
        let conversation_platform_counts: [String: Int]?
        let release_minimum: [String: Int]?
        let blockers: [String]?
        let retrieval: Retrieval?
        let stopping_condition: String?

        var conversationShortfalls: [String] {
            let minimum = release_minimum?["conversations"] ?? 15
            let total = lane_counts?["conversations"] ?? 0
            return total < minimum ? ["Conversations \(total) of \(minimum)"] : []
        }

        struct Retrieval: Decodable {
            let native_collections: [Collection]?
            let x_canary: Canary?

            struct Canary: Decodable {
                let status: String
            }

            struct Collection: Decodable {
                let platform: String
                let lane: String
                let returned: Int?
                let status: String?
            }
        }

        func acquisitionMessage(conversations: Bool) -> String? {
            switch stopping_condition {
            case "apify_monthly_capacity": return "The research provider has reached its monthly allowance."
            case "apify_access_unavailable": return "The research provider is unavailable."
            case "gemini_daily_quota": return "Research review has reached its daily provider limit."
            case "cache_only", "budget_limited": return "Fresh collection is paused."
            case "conversation_plan_empty" where conversations: return "No usable conversation searches were available."
            default:
                if conversations, let x = retrieval?.x_canary, x.status != "healthy" {
                    return "X collection is unavailable."
                }
                return nil
            }
        }
    }

    struct Results: Decodable {
        let discover: [ResearchSource]?
        let conversations: [ResearchSource]?
        let notice: String?
        let quality_report: QualityReport?
        let research_issues: [String]?
        let delivery: ResearchDelivery?
    }
}

struct ResearchSource: Decodable {
    let id: String
    let platform: String
    let kind: String
    let title: String
    let author: String
    let url: String
    let summary: String
    let competitor: Bool
    let locked: Bool?
    let section: String?
    let match_reason: String?
    let match_tier: String?
    let published_at: String?
    let matched_terms: [String]?
    let media: Media?
    let analysis: Analysis?
    let metrics: Metrics?
    let conversation_signal: ConversationSignal?
    struct ConversationSignal: Decodable { let type: String; let quote: String }
    struct Metrics: Decodable {
        let views: Int?; let plays: Int?; let likes: Int?; let comments: Int?; let score: Int?
        let provider: String?; let checked_at: String?; let shares: Int?
    }
    struct Media: Decodable {
        let type: String
        let url: String?
        let poster: String?
        var thumbnail: URL? {
            ResearchSource.publicURL(poster) ?? (type == "image" ? ResearchSource.publicURL(url) : nil)
        }
    }
    struct Analysis: Decodable { let problem_quote: String?; let product_problem: String?; let transcript: String? }

    func reference(projectID: UUID, conversation: Bool? = nil) -> ReferenceItem? {
        guard locked != true, let network = Platform(rawValue: platform), Self.publicURL(url) != nil else { return nil }
        let isConversation = conversation ?? (section == "conversations")
        let quote = conversation_signal?.quote.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayTitle: String
        if isConversation && title.count < 35, let quote, !quote.isEmpty {
            displayTitle = quote
        } else if network == .reddit && ["community", "reddit"].contains(title.lowercased()),
                  let opening = summary.split(whereSeparator: \.isNewline).first {
            let words = opening.split(whereSeparator: \.isWhitespace)
            displayTitle = words.prefix(18).joined(separator: " ") + (words.count > 18 ? "…" : "")
        } else {
            displayTitle = title
        }
        var item = ReferenceItem(id: "\(projectID.uuidString):\(id)", projectID: projectID, platform: network,
            author: author, title: displayTitle, excerpt: summary,
            category: (conversation ?? (section == "conversations")) ? "Conversation" : kind, isCompetitor: competitor,
            artwork: 6, sourceURL: url, isExample: false,
            hook: quote.flatMap { $0.isEmpty ? nil : $0 } ?? analysis?.problem_quote ?? "No verified opening has been retrieved.",
            approach: match_reason ?? "Open the original to inspect the source context.",
            adaptation: "Add your own perspective in Studio. This reference is research, not a generated draft.")
        item.retrievedFromResearch = true
        item.conversationSignalType = conversation_signal?.type
        item.matchedTopics = matched_terms
        item.matchTier = match_tier.flatMap(ResearchMatchTier.init(rawValue:))
        item.thumbnailURL = media?.thumbnail?.absoluteString
        item.videoURL = media?.type == "video" ? Self.publicURL(media?.url)?.absoluteString : nil
        item.transcript = analysis?.transcript
        if let metrics, !(metrics.provider ?? "").isEmpty, !(metrics.checked_at ?? "").isEmpty {
            item.measuredViews = (metrics.views ?? metrics.plays).flatMap { $0 >= 0 ? $0 : nil }
            item.measuredLikes = metrics.likes.flatMap { $0 >= 0 ? $0 : nil }
            item.measuredComments = metrics.comments.flatMap { $0 >= 0 ? $0 : nil }
            item.measuredScore = metrics.score
        }
        if let published_at {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
            if let date = formatter.date(from: published_at) ?? ISO8601DateFormatter().date(from: published_at) {
                item.createdAt = date
                item.publicationDate = date
            }
        }
        return item
    }

    static func publicURL(_ raw: String?) -> URL? {
        guard let raw, let url = URL(string: raw), url.scheme == "https", url.host != nil,
              url.user == nil, url.password == nil, url.port == nil || url.port == 443 else { return nil }
        return url
    }
}

enum ResearchError: LocalizedError {
    case configuration, activation, response, rejected(String), invalidBrief(String)
    var errorDescription: String? {
        switch self {
        case .configuration: "Research isn’t connected in this build yet. Your project is saved."
        case .activation: "Activate your license to use research."
        case .response: "Research couldn’t be loaded. Your existing references are safe. Please try again."
        case .rejected(let message): message
        case .invalidBrief(let message): message
        }
    }
}

// Prevent an unexpected redirect from forwarding a device-session credential.
