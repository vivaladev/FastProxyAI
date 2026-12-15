import CursorFastProxyCore
import Foundation
import Security

struct KeychainStore: CredentialStore {
    let service: String
    init(service: String = "local.cursorfastproxy.vps") { self.service = service }

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: "FastProxyAI",
         kSecAttrSynchronizable as String: false]
    }

    private func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else {
            throw WorkflowError(step: "Связка ключей", message: "Нет доступа к данным VPS (код \(status)). Проверь доступ к Связке ключей macOS.")
        }
    }

    func read() throws -> ZshrcSettings.Credentials? {
        var search = query
        search[kSecReturnData as String] = true
        search[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(search as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        try check(status)
        guard let data = item as? Data,
              let value = try? JSONDecoder().decode(ZshrcSettings.Credentials.self, from: data) else {
            throw WorkflowError(step: "Связка ключей", message: "Не удалось прочитать запись FastProxyAI.")
        }
        try ZshrcSettings.validate(value)
        return value
    }

    func write(_ value: ZshrcSettings.Credentials) throws {
        let data = try JSONEncoder().encode(value)
        let changes: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, changes as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            item[kSecAttrLabel as String] = "FastProxyAI VPS"
            try check(SecItemAdd(item as CFDictionary, nil))
        } else {
            try check(status)
        }
    }
}
