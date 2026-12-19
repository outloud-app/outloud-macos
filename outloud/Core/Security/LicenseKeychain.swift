import Foundation
import Security
import LocalAuthentication

enum LicenseKeychain {
    static var service: String {
        #if DEBUG
        if LicenseEnvironment.welcomeDemo { return "com.wirebuilds.outloud.license.welcome.test" }
        if ProcessInfo.processInfo.environment["OUTLOUD_QA_MODE"] == "1" { return "com.wirebuilds.outloud.license.qa." + LicenseEnvironment.mode + LicenseEnvironment.fixtureSuffix }
        #endif
        return "com.wirebuilds.outloud.license." + LicenseEnvironment.mode
    }
    private static func query(account: String = "device-session") -> [String: Any] {
        let context = LAContext()
        context.interactionNotAllowed = true
        return [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service, kSecAttrAccount as String: account,
         kSecUseDataProtectionKeychain as String: true,
         kSecUseAuthenticationContext as String: context]
    }
    static func clear(account: String = "device-session") { SecItemDelete(query(account: account) as CFDictionary) }
    static func read(account: String = "device-session") -> String? {
        var request = query(account: account)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        if SecItemCopyMatching(request as CFDictionary, &item) == errSecSuccess,
           let data = item as? Data { return String(data: data, encoding: .utf8) }
        guard account == "device-session" else { return nil }
        // Old development builds used the file-based login keychain. Never open
        // its password dialog during startup; migrate only an already-readable item.
        request.removeValue(forKey: kSecUseDataProtectionKeychain as String)
        item = nil
        guard SecItemCopyMatching(request as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data, let token = String(data: data, encoding: .utf8) else { return nil }
        try? save(token)
        return token
    }
    static func save(_ value: String, account: String = "device-session") throws {
        let request = query(account: account)
        let data = Data(value.utf8)
        let status = SecItemUpdate(request as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var insert = request
            insert[kSecValueData as String] = data
            insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            guard SecItemAdd(insert as CFDictionary, nil) == errSecSuccess else { throw LicenseError.storage }
        } else if status != errSecSuccess { throw LicenseError.storage }
    }
    #if DEBUG
    static func selfTest() throws {
        let account = "storage-self-test"
        defer { SecItemDelete(query(account: account) as CFDictionary) }
        let token = UUID().uuidString
        try save(token, account: account)
        var request = query(account: account)
        request[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data, String(data: data, encoding: .utf8) == token else { throw LicenseError.storage }
    }
    #endif
}
enum LicenseError: LocalizedError {
    case configuration, storage, response
    case rejected(String)
    var errorDescription: String? {
        switch self {
        case .configuration: "License activation will be available when app access is ready."
        case .storage: "Could not save your license session in Keychain. Please try again."
        case .response: "Could not verify your license. Check your connection and try again."
        case .rejected(let message): message
        }
    }
}
