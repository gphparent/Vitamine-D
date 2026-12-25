import Foundation
import Security

/// La cle Gemini vit dans le trousseau de l'appareil, jamais dans le depot.
enum Trousseau {

    private static let service = "ca.gphparent.Marge"
    private static let compte = "gemini"

    static func lire() -> String? {
        let requete: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: compte,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var resultat: AnyObject?
        guard SecItemCopyMatching(requete as CFDictionary, &resultat) == errSecSuccess,
              let donnees = resultat as? Data else { return nil }
        let cle = String(data: donnees, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return cle?.isEmpty == false ? cle : nil
    }

    static func ecrire(_ cle: String) {
        effacer()
        let nette = cle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !nette.isEmpty else { return }
        let attributs: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: compte,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecValueData as String: Data(nette.utf8),
        ]
        SecItemAdd(attributs as CFDictionary, nil)
    }

    static func effacer() {
        let requete: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: compte,
        ]
        SecItemDelete(requete as CFDictionary)
    }
}
