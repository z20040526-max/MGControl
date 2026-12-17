import Foundation
import Security

enum KeychainKey: String {
    case token = "mg.token"
    case refreshToken = "mg.refresh"
    case vehicleAppId = "mg.vehicleAppId"
    case safeToken = "mg.safeToken"
    case vin = "mg.vin"
    case deviceId = "mg.deviceId"
    case userId = "mg.userId"
    case keyId = "mg.keyId"
    case calibration = "mg.calibration"
    case signedOut = "mg.signedOut"
    case pat = "mg.pat"
}

enum KeychainStore {
    static func set(_ value: String, for key: KeychainKey) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key.rawValue
        ]
        SecItemDelete(query as CFDictionary)
        var attr = query
        attr[kSecValueData as String] = Data(value.utf8)
        attr[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(attr as CFDictionary, nil)
    }

    static func string(for key: KeychainKey) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key.rawValue,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func remove(_ key: KeychainKey) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key.rawValue
        ]
        SecItemDelete(query as CFDictionary)
    }
}
