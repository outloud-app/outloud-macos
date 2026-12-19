import Foundation
import Observation
import Security
import LocalAuthentication
import SwiftUI

struct ContinuationPlan: Decodable {
    let name: String
    let pence, credits: Int
    let projects: Int?
    var price: String { String(format: "£%d.%02d", pence / 100, pence % 100) }
}

private struct LicenseReply: Decodable {
    var continuation: [String: ContinuationPlan]?
    var status: String
    var unlocked: Bool
    var device_token: String?
    var message: String?
    var environment: String?
    var preorder_verified: Bool?
    var launch_at: String?
    var founding_number: Int?
    var plan_id: String?
}

enum LicenseEnvironment {
    #if DEBUG
    // Xcode Run and opening the built app directly must select the same account,
    // Keychain, project file and services. Keep explicit developer tools isolated.
    static let customerLab: Bool = {
        let env = ProcessInfo.processInfo.environment
        if let override = env["OUTLOUD_CUSTOMER_LAB"] { return override == "1" }
        if env["OUTLOUD_TEST_LICENSING"] != nil || env["OUTLOUD_LICENSE_API_URL"] != nil ||
            env["OUTLOUD_RESEARCH_API_URL"] != nil || env["OUTLOUD_QA_MODE"] != nil { return false }
        return env["OUTLOUD_PREVIEW_PATH"] == nil || env["OUTLOUD_PREVIEW_REAL_DATA"] == "1"
    }()
    #endif

    static var welcomeDemo: Bool {
        #if DEBUG
        return customerLab && ProcessInfo.processInfo.environment["OUTLOUD_WELCOME_DEMO"] == "1"
        #else
        return false
        #endif
    }
    static var fixtureSuffix: String {
        #if DEBUG
        let env = ProcessInfo.processInfo.environment
        if env["OUTLOUD_TEST_LICENSING"] == "1", env["OUTLOUD_QA_MODE"] == "1",
           let id = UUID(uuidString: env["OUTLOUD_QA_PROFILE"] ?? "") { return "." + id.uuidString }
        #endif
        return ""
    }
    static var firstProjectKey: String { "outloud.firstProject." + mode + fixtureSuffix + (welcomeDemo ? ".welcome" : "") }
    static var previewPendingKey: String { welcomeDemo ? "outloud.welcome.pending" : "outloud.previewPending" + fixtureSuffix }
    static var previewDraftKey: String { welcomeDemo ? "outloud.welcome.draft" : "outloud.previewDraft" + fixtureSuffix }

    static var mode: String {
        #if DEBUG
        if LicenseEnvironment.customerLab { return "test" }
        #endif
        if let configured = Bundle.main.object(forInfoDictionaryKey: "OutloudLicenseEnvironment") as? String { return configured }
        #if DEBUG
        return "test"
        #else
        return "live"
        #endif
    }
}

private final class LicenseSessionDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

@MainActor @Observable final class LicenseController {
    private static let session = URLSession(configuration: .ephemeral, delegate: LicenseSessionDelegate(), delegateQueue: nil)
    static let shared = LicenseController()
    private(set) var continuation: [String: ContinuationPlan] = [:]
    private var continuationOperation = ""
    private var continuationKey = ""
    private(set) var unlocked = false
    private(set) var hasReservation = false
    private(set) var hasCompletedInitialCheck = false
    private(set) var launchDate = ISO8601DateFormatter().date(from: "2026-12-20T00:00:00+03:00")!
    private(set) var busy = false
    private(set) var planID: String?
    private(set) var foundingNumber: Int?
    private(set) var message = "Enter the key from your license file."
    private var endpoint: URL? {
        #if DEBUG
        if LicenseEnvironment.customerLab { return URL(string: "http://127.0.0.1:48734") }
        if let value = ProcessInfo.processInfo.environment["OUTLOUD_LICENSE_API_URL"],
           let url = URL(string: value), ["https", "http"].contains(url.scheme ?? "") { return url }
        if Bundle.main.object(forInfoDictionaryKey: "OutloudLicenseServerURL") == nil {
            return URL(string: "https://outloud-license-sandbox.wirebuilds-outloud.workers.dev")
        }
        #endif
        guard let value = Bundle.main.object(forInfoDictionaryKey: "OutloudLicenseServerURL") as? String,
              let url = URL(string: value), url.scheme == "https" else { return nil }
        return url
    }
    var deviceID: String {
        var storageKey = LicenseEnvironment.welcomeDemo ? "OutloudLicenseDeviceID.welcome" : "OutloudLicenseDeviceID"
        #if DEBUG
        if ProcessInfo.processInfo.environment["OUTLOUD_QA_MODE"] == "1" { storageKey += ".qa" + LicenseEnvironment.fixtureSuffix }
        #endif
        if let value = UserDefaults.standard.string(forKey: storageKey) { return value }
        let value = UUID().uuidString
        UserDefaults.standard.set(value, forKey: storageKey)
        return value
    }
    private func send(_ path: String, body: [String: String]) async throws -> LicenseReply {
        guard let endpoint else { throw LicenseError.configuration }
        var request = URLRequest(url: endpoint.appending(path: path))
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await Self.session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw LicenseError.response }
        if http.statusCode != 200 {
            let detail = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            if let message = detail?["detail"] as? String { throw LicenseError.rejected(message) }
            throw LicenseError.response
        }
        let reply = try JSONDecoder().decode(LicenseReply.self, from: data)
        guard reply.environment == LicenseEnvironment.mode else { throw LicenseError.response }
        return reply
    }
    func previewProof(for id: UUID) -> String? {
        LicenseKeychain.read(account: "preview-" + id.uuidString)
    }
    func keepPreview(_ proof: String, for id: UUID) throws {
        try LicenseKeychain.save(proof, account: "preview-" + id.uuidString)
    }
    func clearPreview(for id: UUID) {
        LicenseKeychain.clear(account: "preview-" + id.uuidString)
    }

    func authorizeResearch(_ request: inout URLRequest) throws {
        guard unlocked, let token = LicenseKeychain.read() else { throw ResearchError.activation }
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
    }

    func deactivate() async throws {
        guard let token = LicenseKeychain.read() else { throw LicenseError.storage }
        let reply = try await send("v1/licenses/deactivate", body: ["device_token": token])
        guard reply.status == "deactivated" else { throw LicenseError.response }
        forget()
    }

    func billingURL(pack: Int? = nil, operation: UUID = UUID()) async throws -> URL {
        guard let endpoint, unlocked, let token = LicenseKeychain.read() else { throw LicenseError.configuration }
        var body = ["device_token": token]
        if let pack {
            body["pack"] = String(pack)
            body["accepted"] = "1.2026.20"
            body["operation"] = operation.uuidString
        }
        let action = pack == nil ? "portal" : "topup"
        return try await destination(endpoint, action: action, body: body)
    }

    func continueFounder(_ key: String, plan: String) async throws -> URL {
        guard let endpoint, key == continuationKey, continuation[plan] != nil,
              !busy, !unlocked else { throw LicenseError.configuration }
        busy = true
        defer { busy = false }
        return try await destination(endpoint, action: "continue", body: [
            "license_key": key, "plan": plan, "accepted": "1.2026.20", "operation": continuationOperation
        ])
    }

    private func destination(_ endpoint: URL, action: String, body: [String: String]) async throws -> URL {
        var request = URLRequest(url: endpoint.appending(path: "v1/billing/" + action))
        request.httpMethod = "POST"
        request.httpBody = try JSONEncoder().encode(body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 20
        let (data, response) = try await Self.session.data(for: request)
        struct Destination: Decodable { let url: URL; let environment: String }
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let result = try? JSONDecoder().decode(Destination.self, from: data),
              result.environment == LicenseEnvironment.mode, result.url.scheme == "https",
              result.url.user == nil, result.url.password == nil, result.url.port == nil,
              result.url.host == (action == "portal" ? "billing.stripe.com" : "checkout.stripe.com")
        else { throw LicenseError.response }
        return result.url
    }

    func activate(_ key: String) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        continuation = [:]
        continuationKey = ""
        do {
            let reply = try await send("v1/licenses/activate", body: ["license_key": key.trimmingCharacters(in: .whitespacesAndNewlines), "device_id": deviceID])
            if (reply.preorder_verified == true || reply.unlocked), let token = reply.device_token {
                try LicenseKeychain.save(token)
                hasReservation = true
                unlocked = reply.unlocked
            planID = reply.plan_id ?? (reply.founding_number == nil ? nil : "founding")
                foundingNumber = reply.founding_number.flatMap { (1...200).contains($0) ? $0 : nil }
                if let date = reply.launch_at.flatMap({ ISO8601DateFormatter().date(from:$0) }) { launchDate = date }
                message = "Your pre-order is saved on this Mac."
            } else {
                hasReservation = false
                unlocked = false
                if reply.status == "expired" {
                    continuation = reply.continuation ?? [:]
                    continuationKey = key
                    continuationOperation = (UUID().uuidString + UUID().uuidString).replacingOccurrences(of: "-", with: "").lowercased()
                }
                message = reply.message ?? "This license needs attention. Contact support with your receipt."
            }
        } catch { unlocked = false; message = error.localizedDescription }
    }
    func restore() async {
        guard !busy else { return }
        busy = true
        defer { busy = false; hasCompletedInitialCheck = true }
        if LicenseEnvironment.welcomeDemo && !unlocked && !hasReservation { return }
        guard let token = LicenseKeychain.read() else { return }
        do {
            let reply = try await send("v1/licenses/check", body: ["device_token": token])
            unlocked = reply.unlocked
            planID = reply.plan_id ?? (reply.founding_number == nil ? nil : "founding")
            hasReservation = reply.preorder_verified == true || reply.unlocked
            foundingNumber = reply.founding_number.flatMap { (1...200).contains($0) ? $0 : nil }
            if let date = reply.launch_at.flatMap({ ISO8601DateFormatter().date(from:$0) }) { launchDate = date }
            message = hasReservation ? "Your pre-order is saved on this Mac." : "Your license needs attention. Enter your key or contact support."
        } catch { unlocked = false; message = error.localizedDescription }
    }
    #if DEBUG
    static func storageSelfTest() throws { try LicenseKeychain.selfTest() }
    #endif
    func forget() {
        LicenseKeychain.clear()
        planID = nil
        foundingNumber = nil
        hasReservation = false
        unlocked = false
        message = "Enter the key from your license file."
    }
}

extension LicenseController {
    struct History: Decodable {
        let entries: [Payment]
        struct Payment: Decodable {
            let title, status: String
            let date, pence: Int
            let receipt: URL?
        }
    }
    struct Order: Decodable { let state: String; let credits: Int? }

    func history() async throws -> History { try await account("history", [:]) }
    func order(_ operation: UUID, cancel: Bool = false) async throws -> Order {
        try await account("status", ["operation": operation.uuidString, "cancel": cancel])
    }
    private func account<T: Decodable>(_ action: String, _ fields: [String: Any]) async throws -> T {
        guard let endpoint, unlocked, let token = LicenseKeychain.read() else { throw LicenseError.configuration }
        var request = URLRequest(url: endpoint.appending(path: "v1/billing/" + action))
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.httpBody = try JSONSerialization.data(withJSONObject: fields.merging(["device_token": token]) { _, new in new })
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await Self.session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              (try JSONSerialization.jsonObject(with: data) as? [String: Any])?["environment"] as? String == LicenseEnvironment.mode
        else { throw LicenseError.response }
        return try JSONDecoder().decode(T.self, from: data)
    }
}
