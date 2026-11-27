#if os(iOS)
import Foundation
import Security
import CryptoKit

@MainActor
protocol SecretStore {
    func set(_ value: String, for key: String) throws
    func get(_ key: String) throws -> String?
    func remove(_ key: String) throws
}

@MainActor
final class KeychainSecretStore: SecretStore {
    private func query(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: WorkoutPreferences.secretService,
         kSecAttrAccount as String: key]
    }
    func set(_ value: String, for key: String) throws {
        let data = Data(value.utf8)
        let status = SecItemUpdate(query(key) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = query(key)
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            try check(SecItemAdd(item as CFDictionary, nil))
        } else { try check(status) }
    }
    func get(_ key: String) throws -> String? {
        var item = query(key)
        item[kSecReturnData as String] = true
        item[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(item as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        try check(status)
        return (result as? Data).flatMap { String(data: $0, encoding: .utf8) }
    }
    func remove(_ key: String) throws {
        let status = SecItemDelete(query(key) as CFDictionary)
        if status != errSecItemNotFound { try check(status) }
    }
    private func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status),
                          userInfo: [NSLocalizedDescriptionKey: "Secure storage is unavailable."])
        }
    }
}

@MainActor
final class FileSecretStore: SecretStore {
    private func path(_ key: String) throws -> URL {
        let root = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                               appropriateFor: nil, create: true)
        var folder = root.appendingPathComponent(WorkoutPreferences.credentialFolder, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.protectionKey: FileProtectionType.complete])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        let filename = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent(filename)
    }

    func set(_ value: String, for key: String) throws {
        try Data(value.utf8).write(to: path(key), options: [.atomic, .completeFileProtection])
    }
    func get(_ key: String) throws -> String? {
        let url = try path(key)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return String(data: try Data(contentsOf: url), encoding: .utf8)
    }
    func remove(_ key: String) throws {
        let url = try path(key)
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }
}

@MainActor
final class ProtectedSecrets: SecretStore {
    static let shared = ProtectedSecrets()
    private let keychain = KeychainSecretStore()
    private let files = FileSecretStore()
    private var fileMode = WorkoutPreferences.shared.bool(forKey: "workout-credentials-file-mode")
    var storageText: String { fileMode ? "Keys are stored in app-protected storage." : "Keys are stored in the iOS Keychain." }

    private func removalFlag(_ key: String) -> String {
        "workout-secret-removed-" + SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    func set(_ value: String, for key: String) throws {
        if !fileMode {
            do {
                try keychain.set(value, for: key)
                WorkoutPreferences.shared.removeObject(forKey: removalFlag(key))
                return
            } catch { useFiles() }
        }
        try files.set(value, for: key)
        WorkoutPreferences.shared.removeObject(forKey: removalFlag(key))
    }

    func get(_ key: String) throws -> String? {
        // A removed key must stay removed even if a previously unavailable Keychain returns.
        if WorkoutPreferences.shared.bool(forKey: removalFlag(key)) {
            try? keychain.remove(key)
            try? files.remove(key)
            return nil
        }
        if fileMode {
            if let value = try files.get(key) { return value }
            if let value = try? keychain.get(key) { try files.set(value, for: key); return value }
            return nil
        }
        do { return try keychain.get(key) }
        catch { useFiles(); return try files.get(key) }
    }

    func remove(_ key: String) throws {
        WorkoutPreferences.shared.set(true, forKey: removalFlag(key))
        try files.remove(key)
        do { try keychain.remove(key) } catch { if !fileMode { throw error } }
    }

    private func useFiles() {
        fileMode = true
        WorkoutPreferences.shared.set(true, forKey: "workout-credentials-file-mode")
    }
}
#endif
