import Foundation

enum ResearchSection: String, Codable, CaseIterable {
    case forYou = "for_you", conversations, competitors

    var title: String {
        switch self {
        case .forYou: "For You"
        case .conversations: "Conversations"
        case .competitors: "Competitors"
        }
    }
}

struct ResearchDelivery: Decodable {
    let version: Int
    let sections: [String: Section]
    let publications: [String: Publication]
    let competitors: [String: Competitor]?
    let competitor_targets: [Target]?

    struct Section: Codable, Equatable {
        let status: String
        let completion_seconds: Double?
        let publication_ids: [String]
    }

    struct Publication: Decodable {
        let id: String
        let platform: String
        let url: String
        let original: Original?
        let indexed: IndexEntry?
        let sections: [String: Membership]
    }

    struct Original: Decodable {
        let kind: String?
        let title: String?
        let summary: String?
        let author: String?
        let published_at: String?
        let media: ResearchSource.Media?
        let metrics: ResearchSource.Metrics?
    }

    struct IndexEntry: Decodable {
        let title: String?
        let summary: String?
        let excerpt: String?
        let community: String?
        let author: String?
    }

    struct Rank: Codable, Equatable {
        let score: Double?
        let reason: String?
    }

    struct Membership: Codable, Equatable {
        let retrieval_status: String
        let ranking: Rank?
        let attribution: [Attribution]?
    }

    struct Attribution: Codable, Equatable {
        let competitor_id: String?
        let publisher_account: String?
        let publisher_role: String?
        let affiliationLinks: [String]

        private enum CodingKeys: String, CodingKey {
            case competitor_id, publisher_account, publisher_role, attribution_evidence
        }
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            competitor_id = try container.decodeIfPresent(String.self, forKey: .competitor_id)
            publisher_account = try container.decodeIfPresent(String.self, forKey: .publisher_account)
            publisher_role = try container.decodeIfPresent(String.self, forKey: .publisher_role)
            if let links = try? container.decode([String].self, forKey: .attribution_evidence) {
                affiliationLinks = links
            } else if let link = try? container.decode(String.self, forKey: .attribution_evidence) {
                affiliationLinks = [link]
            } else { affiliationLinks = [] }
        }
        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encodeIfPresent(competitor_id, forKey: .competitor_id)
            try container.encodeIfPresent(publisher_account, forKey: .publisher_account)
            try container.encodeIfPresent(publisher_role, forKey: .publisher_role)
            try container.encode(affiliationLinks, forKey: .attribution_evidence)
        }
    }

    struct Competitor: Codable, Equatable, Identifiable {
        let id: String
        let title: String
        let product_name: String?
        let website: String?
        let relationship: String?
        let profiles: [String: [Publisher]]?
        var name: String {
            if let product_name, !product_name.isEmpty { return product_name }
            let fragments = title.components(separatedBy: " | ").flatMap { $0.components(separatedBy: ": ") }
            if let website, let host = URL(string: website)?.host {
                let domain = host.replacingOccurrences(of: "www.", with: "").split(separator: ".").first
                if let short = fragments.first(where: { part in
                    part.lowercased().filter(\.isLetter) == domain?.lowercased().filter(\.isLetter)
                }) { return short }
            }
            return title
        }

        struct Publisher: Codable, Equatable {
            let handle: String
            let url: String
            let role: String?
        }
    }

    struct Target: Codable, Equatable, Identifiable {
        let id: String
        let input: String?
        let name: String?
        let competitor_id: String?
        let status: String?
        let coverage_note: String?
    }

    func references(projectID: UUID) -> [ReferenceItem] {
        var seen = Set<String>()
        let ids = ResearchSection.allCases.flatMap { sections[$0.rawValue]?.publication_ids ?? [] }
        return ids.compactMap { id in
            guard seen.insert(id).inserted, let publication = publications[id],
                  let platform = Platform(rawValue: publication.platform),
                  ResearchSource.publicURL(publication.url) != nil else { return nil }
            let source = publication.original
            let indexed = publication.indexed
            let discussion = publication.sections[ResearchSection.conversations.rawValue] != nil
            let competitive = publication.sections[ResearchSection.competitors.rawValue] != nil
            var item = ReferenceItem(id: "\(projectID.uuidString):\(id)", projectID: projectID, platform: platform,
                author: source?.author ?? indexed?.author ?? indexed?.community ?? platform.rawValue,
                title: source?.title ?? indexed?.title ?? "Original publication",
                excerpt: source?.summary ?? indexed?.excerpt ?? indexed?.summary ?? "",
                category: source?.kind ?? (discussion ? "Conversation" : "Post"), isCompetitor: competitive,
                artwork: 6, sourceURL: publication.url, isExample: false, hook: "",
                approach: "", adaptation: "")
            item.canonicalPublicationID = id
            item.sectionMemberships = publication.sections
            item.indexedText = [indexed?.title, indexed?.excerpt, indexed?.summary, indexed?.community]
                .compactMap { $0 }.joined(separator: " ")
            item.retrievedFromResearch = true
            item.thumbnailURL = ResearchSource.publicURL(source?.media?.poster ?? (source?.media?.type == "image" ? source?.media?.url : nil))?.absoluteString
            item.videoURL = source?.media?.type == "video" ? ResearchSource.publicURL(source?.media?.url)?.absoluteString : nil
            item.measuredViews = Self.nonnegative(source?.metrics?.views ?? source?.metrics?.plays)
            item.measuredLikes = Self.nonnegative(source?.metrics?.likes)
            item.measuredComments = Self.nonnegative(source?.metrics?.comments)
            item.measuredShares = Self.nonnegative(source?.metrics?.shares)
            item.measuredScore = source?.metrics?.score
            if let value = source?.published_at {
                let parser = ISO8601DateFormatter()
                parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                item.publicationDate = parser.date(from: value) ?? ISO8601DateFormatter().date(from: value)
            }
            item.createdAt = item.publicationDate ?? .distantPast
            return item
        }
    }

    private static func nonnegative(_ value: Int?) -> Int? {
        value.flatMap { $0 >= 0 ? $0 : nil }
    }
}

enum PublicationIdentity {
    static func key(_ raw: String?) -> String? {
        guard let url = ResearchSource.publicURL(raw), let host = url.host?.lowercased() else { return nil }
        let parts = url.path.split(separator: "/")
        switch host {
        case "x.com", "www.x.com", "twitter.com", "www.twitter.com", "mobile.twitter.com":
            if let index = parts.firstIndex(of: "status"), parts.indices.contains(index + 1) { return "X:\(parts[index + 1])" }
        case "reddit.com", "www.reddit.com", "old.reddit.com":
            if let index = parts.firstIndex(of: "comments"), parts.indices.contains(index + 1) { return "Reddit:\(parts[index + 1])" }
        case "instagram.com", "www.instagram.com":
            if parts.count >= 2, ["p", "reel", "reels"].contains(parts[0]) { return "Instagram:\(parts[1])" }
        case "tiktok.com", "www.tiktok.com":
            if parts.count >= 3, parts[1] == "video" { return "TikTok:\(parts[2])" }
        default: break
        }
        return nil
    }
}
