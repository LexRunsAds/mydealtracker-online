import Foundation
import Security

struct SessionCredential: Codable, Equatable {
    let token: String
    let expiresAt: Date
}

protocol SessionStorage {
    func read() throws -> SessionCredential?
    func write(_ credential: SessionCredential) throws
    func remove() throws
}

/// Only the opaque server session is persisted. Passwords and deal records are never stored here.
final class SessionKeychain: SessionStorage {
    private let service: String
    private let account = "session"

    init(service: String = "com.ezdealtrack.ios.session") { self.service = service }

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    func read() throws -> SessionCredential? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else { throw storageError(status) }
        do { return try JSONDecoder().decode(SessionCredential.self, from: data) }
        catch { try remove(); return nil }
    }

    func write(_ credential: SessionCredential) throws {
        let data = try JSONEncoder().encode(credential)
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess { return }
        guard updateStatus == errSecItemNotFound else { throw storageError(updateStatus) }
        var insert = query
        attributes.forEach { insert[$0.key] = $0.value }
        let status = SecItemAdd(insert as CFDictionary, nil)
        guard status == errSecSuccess else { throw storageError(status) }
    }

    func remove() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw storageError(status) }
    }

    private func storageError(_ status: OSStatus) -> NSError {
        NSError(domain: "ezDealTrack.SessionKeychain", code: Int(status),
                userInfo: [NSLocalizedDescriptionKey: "Your sign-in could not be securely saved. Unlock your iPhone and try again."])
    }
}
