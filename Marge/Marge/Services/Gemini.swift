import Foundation

/// L'API Gemini, sans SDK : deux usages seulement, lire une page numerisee et
/// mettre un passage en voix.
enum Gemini {

    enum Erreur: LocalizedError {
        case pasDeCle
        case refus(String)

        var errorDescription: String? {
            switch self {
            case .pasDeCle: "Ajoute ta clé d'API Gemini dans Réglages."
            case .refus(let message): message
            }
        }
    }

    enum Reglage {
        static let modeleVoix = "modeleVoix"
        static let modeleTexte = "modeleTexte"
    }

    private static let racine = "https://generativelanguage.googleapis.com/v1beta/"
    private static var disponibles: [GeminiFormats.Modele]?

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 240
        configuration.timeoutIntervalForResource = 300
        return URLSession(configuration: configuration)
    }()

    static func modeles(rafraichir: Bool = false) async throws -> [GeminiFormats.Modele] {
        if let disponibles, !rafraichir { return disponibles }
        guard let cle = Trousseau.lire() else { throw Erreur.pasDeCle }
        var requete = URLRequest(url: URL(string: racine + "models?pageSize=1000")!)
        requete.setValue(cle, forHTTPHeaderField: "x-goog-api-key")
        let (donnees, reponse) = try await session.data(for: requete)
        let json = try JSONSerialization.jsonObject(with: donnees)
        if (reponse as? HTTPURLResponse)?.statusCode != 200 {
            let message = ((json as? [String: Any])?["error"] as? [String: Any])?["message"] as? String
            throw Erreur.refus(message ?? "La clé Gemini est refusée.")
        }
        let liste = GeminiFormats.modeles(de: json)
        disponibles = liste
        return liste
    }

    private static func modele(_ reglage: String, defaut: String,
                               parmi: ([GeminiFormats.Modele]) -> [String], eviter: [String]) async -> String {
        let voulu = UserDefaults.standard.string(forKey: reglage) ?? ""
        let prefere = voulu.isEmpty ? defaut : voulu
        guard let liste = try? await modeles() else { return prefere }
        return GeminiFormats.choisir(prefere: prefere, parmi: parmi(liste), eviter: eviter)
    }

    /// Les erreurs passageres (quota a la minute, surcharge) sont retentees
    /// avec des attentes de plus en plus longues ; les autres remontent.
    private static func appeler(modele: String, corps: [String: Any]) async throws -> Any {
        guard let cle = Trousseau.lire() else { throw Erreur.pasDeCle }
        var requete = URLRequest(url: URL(string: racine + "models/\(modele):generateContent")!)
        requete.httpMethod = "POST"
        requete.setValue(cle, forHTTPHeaderField: "x-goog-api-key")
        requete.setValue("application/json", forHTTPHeaderField: "Content-Type")
        requete.httpBody = try JSONSerialization.data(withJSONObject: corps)

        let attentes: [UInt64] = [3, 10, 25, 45]
        var essai = 0
        while true {
            try Task.checkCancellation()
            do {
                let (donnees, reponse) = try await session.data(for: requete)
                let code = (reponse as? HTTPURLResponse)?.statusCode ?? 0
                let json = (try? JSONSerialization.jsonObject(with: donnees)) ?? [String: Any]()
                if code == 200 { return json }
                let message = ((json as? [String: Any])?["error"] as? [String: Any])?["message"] as? String
                if [429, 500, 502, 503, 504].contains(code), essai < attentes.count {
                    try await Task.sleep(nanoseconds: attentes[essai] * 1_000_000_000)
                    essai += 1
                    continue
                }
                throw Erreur.refus(message ?? "Gemini a répondu par une erreur \(code).")
            } catch let erreur as URLError where essai < 2 && erreur.code != .cancelled {
                try await Task.sleep(nanoseconds: attentes[essai] * 1_000_000_000)
                essai += 1
            }
        }
    }

    /// Lit une page numerisee et rend son texte.
    static func lire(jpeg: Data) async throws -> String {
        let nom = await modele(Reglage.modeleTexte, defaut: GeminiFormats.texteParDefaut,
                               parmi: GeminiFormats.lecteurs, eviter: ["preview", "exp", "lite"])
        let json = try await appeler(modele: nom, corps: GeminiFormats.demandeOCR(jpeg: jpeg))
        return try GeminiFormats.texte(de: json)
    }

    /// Met un passage en voix et rend un fichier WAV complet.
    static func dire(_ texte: String, voix: String, style: String) async throws -> Data {
        let nom = await modele(Reglage.modeleVoix, defaut: GeminiFormats.voixParDefaut,
                               parmi: GeminiFormats.voix, eviter: ["lite", "preview"])
        let corps = GeminiFormats.demandeVoix(texte: texte, voix: voix, style: style)
        let json = try await appeler(modele: nom, corps: corps)
        let (donnees, type) = try GeminiFormats.audio(de: json)
        return Wav.emballer(donnees, typeMime: type)
    }
}
