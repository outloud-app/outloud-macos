import Foundation

private final class ResearchSessionDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}

@MainActor
struct ResearchClient {
    static let researchWindow: TimeInterval = 8_460
    private static let session = URLSession(configuration: .ephemeral, delegate: ResearchSessionDelegate(), delegateQueue: nil)
    private let endpoint: URL

    init() throws {
        #if DEBUG
        if LicenseEnvironment.customerLab {
            endpoint = URL(string: "http://127.0.0.1:48735")!
            return
        }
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
            guard ["desktop/preview", "desktop/preview/claim", "desktop/preview/register"].contains(path),
                  invitation.range(of: "^[A-Za-z0-9_-]{43,128}$", options: .regularExpression) != nil
            else { throw ResearchError.rejected("Check the preview invitation and try again.") }
            request.setValue(invitation, forHTTPHeaderField: "X-Outloud-Preview")
        }
        if path != "desktop/preview/availability" && (invitation == nil || path == "desktop/preview/claim") {
            #if DEBUG
            if !LicenseEnvironment.customerLab, endpoint.scheme == "http", ["127.0.0.1", "localhost"].contains(endpoint.host ?? ""),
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

    func previewAvailable() async throws -> Bool {
        struct Availability: Decodable { let available: Bool }
        let reply: Availability = try await request("desktop/preview/availability", researchContract: true)
        return reply.available
    }

    func registerPreview(_ proof: String, installation: String) async throws {
        struct Registration: Decodable { let registered: Bool }
        let reply: Registration = try await request("desktop/preview/register",
            body: JSONEncoder().encode(["installation": installation]), researchContract: true, invitation: proof)
        guard reply.registered else { throw ResearchError.response }
    }

    struct LockedSummary: Decodable {
        let milestones: [String: String]?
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
              report.credits == 0 else { throw ResearchError.response }
        return report
    }

    func claimPreview(_ invitation: String, credits: Int) async throws -> String {
        guard credits == 0 else { throw ResearchError.response }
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
        var paused = false
    }
    struct Schedule: Decodable {
        let intervals, next_runs: [String: Int]
        let timezone: String
        let purchased, enabled: Bool
        let active: Bool?
        let choices_left, last_success, project_month, project_until: Int?
        let paused: Bool?
        let month, until_reset, included, allowance: Int
        let reason: String?
    }
    func chooseActiveProject(_ id: String) async throws {
        guard id.range(of: "^[a-zA-Z0-9_-]{8,100}$", options: .regularExpression) != nil else { throw ResearchError.response }
        let _: Created = try await request("desktop/projects/" + id + "/activate", body: Data("{}".utf8), researchContract: true)
    }

    func schedule(_ id: String, settings: ScheduleInput? = nil, estimate: Bool = false) async throws -> Schedule {
        guard id.range(of: "^[a-zA-Z0-9_-]{8,100}$", options: .regularExpression) != nil else { throw ResearchError.response }
        return try await request("desktop/projects/" + id + (estimate ? "/estimate" : "/schedule"), body: try settings.map { try JSONEncoder().encode($0) }, researchContract: true)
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
        let access_ends_at, access_starts_at: String?
        let spent, month, until_reset: Int?
        let costs: [String: Int]?
        let period_start: String
        let recorded_sessions: Int
        let last_model: String?
        let included, purchased, held, reset, allowance, project_limit, saved_projects: Int?
        let renewal: String?
        let portal: Bool?
        let packs: [Int]?
        let custom_limit: Int?
        let activity: [Activity]?
        struct Activity: Decodable {
            let project, lane: String
            let name: String?
            let scheduled: Bool?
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
                                    seconds_remaining: min(Self.researchWindow, max(0.1, deadline.timeIntervalSinceNow)),
                                    request_id: UUID().uuidString)
        let body = try JSONEncoder().encode(options)
        var state: ProgressReply
        do { state = try await request(path, body: attachOnly ? nil : body, researchContract: true, deadline: deadline) }
        catch let error as URLError where error.code != .cancelled {
            // The server may have accepted the original request before the connection went away.
            state = try await request(path, researchContract: true, deadline: deadline)
        }
        var deliveredRevision = -1
        var pollInterval = 1.2
        while true {
            try Task.checkCancellation()
            if let revision = state.revision, revision > deliveredRevision {
                onProgress(state)
                deliveredRevision = revision
                pollInterval = 1.2
            }
            if ["complete", "partial", "failed"].contains(state.status) { return state }
            guard state.status == "running" else { throw ResearchError.response }
            guard Date() < deadline else {
                return ProgressReply(status: "partial", revision: nil, workspace: state.workspace,
                    error: "Research reached its time limit. Your available results are saved.", milestones: state.milestones)
            }
            try await Task.sleep(for: .seconds(min(pollInterval, max(0, deadline.timeIntervalSinceNow))))
            pollInterval = min(8, pollInterval * 1.25)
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
