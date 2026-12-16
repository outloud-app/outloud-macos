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
private final class ResearchSessionDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}

@MainActor
struct ResearchClient {
    private static let session = URLSession(configuration: .ephemeral, delegate: ResearchSessionDelegate(), delegateQueue: nil)
    private let endpoint: URL

    init() throws {
        #if DEBUG
        if let raw = ProcessInfo.processInfo.environment["OUTLOUD_RESEARCH_API_URL"],
           let url = URL(string: raw), url.scheme == "http", ["127.0.0.1", "localhost"].contains(url.host ?? "") {
            endpoint = url; return
        }
        #endif
        #if DEBUG
        if let raw = Bundle.main.object(forInfoDictionaryKey: "OutloudResearchServerURL") as? String,
           let url = URL(string: raw), url.scheme == "http", ["127.0.0.1", "localhost"].contains(url.host ?? "") { endpoint = url; return }
        #endif
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "OutloudResearchServerURL") as? String,
              let url = URL(string: raw), url.scheme == "https", url.host != nil,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else { throw ResearchError.configuration }
        endpoint = url
    }

    private func request<T: Decodable>(_ path: String, body: Data? = nil,
                                       researchContract: Bool = false, deadline: Date? = nil,
                                       invitation: String? = nil, deleting: Bool = false) async throws -> T {
        var request = URLRequest(url: endpoint.appending(path: path))
        request.httpMethod = deleting ? "DELETE" : body == nil ? "GET" : "POST"
        request.httpBody = body
        let timeout: TimeInterval = researchContract ? 12 : 150
        request.timeoutInterval = min(timeout, max(0.1, deadline?.timeIntervalSinceNow ?? timeout))
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if researchContract { request.setValue("1", forHTTPHeaderField: "X-Outloud-Research-Contract") }
        if let invitation {
            guard ["desktop/preview", "desktop/preview/claim"].contains(path),
                  invitation.range(of: "^[A-Za-z0-9_-]{43,128}$", options: .regularExpression) != nil
            else { throw ResearchError.rejected("Check the preview invitation and try again.") }
            request.setValue(invitation, forHTTPHeaderField: "X-Outloud-Preview")
        }
        if invitation == nil || path == "desktop/preview/claim" {
            #if DEBUG
            if endpoint.scheme == "http", ["127.0.0.1", "localhost"].contains(endpoint.host ?? ""),
               ProcessInfo.processInfo.environment["OUTLOUD_TEST_LICENSING"] != "1" {
                // Accepted only by the explicitly enabled, loopback development service.
                request.setValue("Bearer outloud-local-development", forHTTPHeaderField: "Authorization")
            } else {
                try LicenseController.shared.authorizeResearch(&request)
            }
            #else
            try LicenseController.shared.authorizeResearch(&request)
            #endif
        }
        let (data, response) = try await Self.session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ResearchError.response }
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode == 422 { throw ResearchError.invalidBrief(Self.validationMessage(data)) }
            if let error = try? JSONDecoder().decode(ServiceError.self, from: data) {
                throw ResearchError.rejected(String(error.detail.prefix(260)))
            }
            throw ResearchError.response
        }
        if !researchContract && data.count >= 2_000_000 { throw ResearchError.response }
        return try JSONDecoder().decode(T.self, from: data)
    }

    struct Metadata: Decodable {
        let title: String
        let description: String
        let image: String?
        let profile_image: String?
        let icon: String?
        let details: Details?
        struct Details: Decodable { let description: String?; let subtitle: String?; let categories: [String]?; let headings: [String]? }
        var researchDescription: String {
            let full = details?.description.flatMap { $0.isEmpty ? nil : $0 } ?? description
            return String(([details?.subtitle, full, details?.categories?.joined(separator: ", "), details?.headings?.prefix(6).joined(separator: ". ")].compactMap { $0 }.filter { !$0.isEmpty }).joined(separator: "\n").prefix(1200))
        }
    }
    struct ThumbnailReply: Decodable {
        let thumbnail: String?
        let video: String?
        let media_type: String?
        let unavailable: Bool?
    }
    private struct PreviewRequest: Encodable {
        let url: String
        let include_video: Bool
    }
    func preview(_ url: String, includeVideo: Bool = false) async throws -> ThumbnailReply {
        try await request("desktop/sources/thumbnail",
            body: JSONEncoder().encode(PreviewRequest(url: url, include_video: includeVideo)), researchContract: true)
    }
    func metadata(_ url: String) async throws -> Metadata {
        try await request("desktop/metadata", body: JSONEncoder().encode(["url":url]))
    }

    private struct SourceIcon: Decodable { let icon: String? }
    func sourceIcon(_ url: URL) async throws -> String? {
        let reply: SourceIcon = try await request("desktop/sources/icon", body: JSONEncoder().encode(["url":url.absoluteString]),
                                                 deadline: Date().addingTimeInterval(8))
        return reply.icon
    }

    func prepare(_ project: Project, targets: [WatchTarget] = []) async throws -> String {
        try Self.validateBrief(project)
        if let id = project.remoteResearchID, id.range(of: "^[a-zA-Z0-9_-]{8,100}$", options: .regularExpression) == nil { throw ResearchError.response }
        let path = project.remoteResearchID.map { "desktop/projects/" + $0 + "/brief" } ?? "desktop/research"
        let reply: Created = try await request(path, body: JSONEncoder().encode(ResearchBrief(project: project, targets: targets)),
                                               researchContract: true)
        guard reply.id.range(of: "^[a-zA-Z0-9_-]{8,100}$", options: .regularExpression) != nil else { throw ResearchError.response }
        return reply.id
    }

    struct LockedSummary: Decodable {
        let status: String
        let credits: Int
        let sections: [String]
        let expires: Int?
    }
    func lockedSummary(_ invitation: String, start: Project? = nil) async throws -> LockedSummary {
        if let start { try Self.validateBrief(start) }
        let report: LockedSummary = try await request("desktop/preview",
            body: try start.map { try JSONEncoder().encode(ResearchBrief(project: $0)) },
            researchContract: true, invitation: invitation)
        let prices = ["conversations": 150, "competitors": 150, "for_you": 100]
        guard Set(report.sections).count == report.sections.count,
              report.sections.allSatisfy({ prices[$0] != nil }),
              report.sections.compactMap({ prices[$0] }).reduce(0, +) == report.credits else { throw ResearchError.response }
        return report
    }

    func claimPreview(_ invitation: String, credits: Int) async throws -> String {
        guard (1...400).contains(credits) else { throw ResearchError.response }
        let reply: Created = try await request("desktop/preview/claim", body: JSONEncoder().encode(["credits": credits]),
                                               researchContract: true, invitation: invitation)
        guard reply.id.range(of: "^[a-zA-Z0-9_-]{8,100}$", options: .regularExpression) != nil else { throw ResearchError.response }
        return reply.id
    }

    func discardPreview(_ invitation: String) async throws {
        let result: [String: Bool] = try await request("desktop/preview", researchContract: true,
                                                       invitation: invitation, deleting: true)
        guard result["deleted"] == true else { throw ResearchError.response }
    }

    struct ScheduleInput: Encodable {
        let intervals: [String: Int]
        let timezone: String
        let purchased: Bool
    }
    struct Schedule: Decodable {
        let intervals, next_runs: [String: Int]
        let timezone: String
        let purchased, enabled: Bool
        let active: Bool?
        let choices_left: Int?
        let month, until_reset, included, allowance: Int
        let reason: String?
    }
    func chooseActiveProject(_ id: String) async throws {
        guard id.range(of: "^[a-zA-Z0-9_-]{8,100}$", options: .regularExpression) != nil else { throw ResearchError.response }
        let _: Created = try await request("desktop/projects/" + id + "/activate", body: Data("{}".utf8), researchContract: true)
    }

    func schedule(_ id: String, settings: ScheduleInput? = nil) async throws -> Schedule {
        guard id.range(of: "^[a-zA-Z0-9_-]{8,100}$", options: .regularExpression) != nil else { throw ResearchError.response }
        return try await request("desktop/projects/" + id + "/schedule", body: try settings.map { try JSONEncoder().encode($0) }, researchContract: true)
    }

    func delete(_ id: String, name: String) async throws {
        guard id.range(of: "^[a-zA-Z0-9_-]{8,100}$", options: .regularExpression) != nil else { throw ResearchError.response }
        let _: Created = try await request("desktop/projects/" + id + "/delete", body: JSONEncoder().encode(["name": name]), researchContract: true)
    }

    struct ModelRegistry: Decodable {
        let default_model: String
        let models: [Option]
        struct Option: Decodable, Identifiable { let id: String; let label: String; let free: Bool }
    }

    func researchModels() async throws -> ModelRegistry { try await request("desktop/research/models") }

    struct ResearchUsage: Decodable {
        let plan: String?
        let access_ends_at: String?
        let period_start: String
        let recorded_sessions: Int
        let last_model: String?
        let included, purchased, held, reset, allowance, project_limit, saved_projects: Int?
        let renewal: String?
        let portal: Bool?
        let packs: [Int]?
        let activity: [Activity]?
        struct Activity: Decodable {
            let project, lane: String
            let amount, recorded: Int
        }
    }

    func researchUsage() async throws -> ResearchUsage {
        try await request("desktop/research/usage", researchContract: true)
    }

    func load(_ id: String, deadline: Date, model: String?, retry: Bool, attachOnly: Bool = false, section: String? = nil,
              onProgress: (ProgressReply) -> Void) async throws -> ProgressReply {
        guard id.range(of: "^[a-zA-Z0-9_-]{8,100}$", options: .regularExpression) != nil else { throw ResearchError.response }
        let path = "desktop/projects/" + id + "/stream"
        let options = ResearchStart(model: model, retry: retry, section: section,
                                    seconds_remaining: min(300, max(0.1, deadline.timeIntervalSinceNow)),
                                    request_id: UUID().uuidString)
        let body = try JSONEncoder().encode(options)
        var state: ProgressReply
        do { state = try await request(path, body: attachOnly ? nil : body, researchContract: true, deadline: deadline) }
        catch let error as URLError where error.code != .cancelled {
            // The server may have accepted the original request before the connection went away.
            state = try await request(path, researchContract: true, deadline: deadline)
        }
        var deliveredRevision = -1
        while true {
            try Task.checkCancellation()
            if let revision = state.revision, revision > deliveredRevision {
                onProgress(state)
                deliveredRevision = revision
            }
            if ["complete", "partial", "failed"].contains(state.status) { return state }
            guard state.status == "running" else { throw ResearchError.response }
            guard Date() < deadline else {
                return ProgressReply(status: "partial", revision: nil, workspace: state.workspace,
                    error: "Initial research reached five minutes. Your available results are saved.", milestones: state.milestones)
            }
            try await Task.sleep(for: .seconds(min(1.2, max(0, deadline.timeIntervalSinceNow))))
            guard Date() < deadline else { continue }
            do { state = try await request(path, researchContract: true, deadline: deadline) }
            catch let error as URLError where error.code != .cancelled {
                guard Date() < deadline else { continue }
                try await Task.sleep(for: .seconds(1))
            }
        }
    }
    private struct ResearchStart: Encodable {
        let model: String?
        let retry: Bool
        let section: String?
        let seconds_remaining: Double
        let request_id: String
    }
    struct ProgressReply: Decodable {
        let status: String
        let revision: Int?
        let workspace: ResearchWorkspaceReply?
        let error: String?
        let milestones: [String: String]?
    }
    private struct Created: Decodable { let id: String }
    private struct ServiceError: Decodable { let detail: String }

    static func validateBrief(_ project: Project) throws {
        let name = project.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let description = project.description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (2...70).contains(name.count) else {
            throw ResearchError.invalidBrief("Update your app name in Product details. Use 2–70 characters.")
        }
        guard (30...1200).contains(description.count) else {
            throw ResearchError.invalidBrief("Research needs a little more detail about what your app does. Add a description of 30–1200 characters in Product details.")
        }
        guard ResearchKeywords.valid((project.researchKeywords ?? []).joined(separator: ",")) else {
            throw ResearchError.invalidBrief("Add research keywords in Product details. Use comma-separated keywords, up to 100 characters.")
        }
    }

    static func validationMessage(_ data: Data) -> String {
        if let reply = try? JSONDecoder().decode(ServiceError.self, from: data) { return reply.detail }
        let fields: [String: String] = ["name": "app name", "description": "product description", "audience": "audience", "url": "website link", "platform": "platform", "status": "launch status", "features": "research topics", "competitors": "competitors", "category": "category"]
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let issues = object["detail"] as? [[String: Any]],
           let location = issues.first?["loc"] as? [Any],
           let key = location.dropFirst().first as? String, let field = fields[key] {
            return "Check the \(field) in Product details before starting research."
        }
        return "Check your Product details before starting research. Some information couldn’t be accepted."
    }
}
