// La password Wi-Fi scritta dalla persona, solo nel suo Portachiavi e solo dopo che ha funzionato. macOS non passa alle
// app quella che conosce già. Mai nel registro, nelle preferenze o altrove. La voce salvata da Vicino non si tocca.

import Foundation
import Security

enum WiFiPassword {
    private static let service = "local.whatsgoingon.wifi"

    private static func base(_ network: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: network]
    }

    /// C'è una password salvata per questa rete? Non la legge.
    static func exists(_ network: String) -> Bool {
        SecItemCopyMatching(base(network) as CFDictionary, nil) == errSecSuccess
    }

    static func read(_ network: String) -> String? {
        var query = base(network)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func save(_ password: String, for network: String) -> Bool {
        let value = [kSecValueData as String: Data(password.utf8)]
        let status = SecItemUpdate(base(network) as CFDictionary, value as CFDictionary)
        guard status == errSecItemNotFound else { return status == errSecSuccess }
        var item = base(network).merging(value) { $1 }
        item[kSecAttrLabel as String] = "What's Going On (Wi-Fi)"
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    @discardableResult
    static func delete(_ network: String) -> Bool {
        let status = SecItemDelete(base(network) as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}
