import Foundation

/// La forme des demandes et des reponses de l'API Gemini (`generateContent`),
/// separee du reseau pour pouvoir etre eprouvee sans cle.
enum GeminiFormats {

    static let consigneOCR = """
        Transcris fidèlement tout le texte de cette page de livre, dans l'ordre de lecture. \
        Recolle les mots coupés en fin de ligne. Sépare les paragraphes par une ligne vide. \
        Omets les en-têtes, les pieds de page et les numéros de page. Garde les notes de bas \
        de page à la fin. Ne résume pas, ne corrige pas, ne traduis pas, ne commente pas : \
        réponds uniquement par le texte de la page. Si la page ne contient aucun texte, \
        réponds par le seul mot VIDE.
        """

    static func demandeOCR(jpeg: Data) -> [String: Any] {
        [
            "contents": [[
                "role": "user",
                "parts": [
                    ["inlineData": ["mimeType": "image/jpeg", "data": jpeg.base64EncodedString()]],
                    ["text": consigneOCR],
                ],
            ]],
        ]
    }

    /// Le texte est lu tel quel ; la maniere de le dire voyage a part, dans
    /// `speechMetadata`, pour que la voix ne prononce jamais la consigne.
    static func demandeVoix(texte: String, voix: String, style: String) -> [String: Any] {
        var partie: [String: Any] = ["text": texte]
        let consigne = style.trimmingCharacters(in: .whitespacesAndNewlines)
        if !consigne.isEmpty { partie["speechMetadata"] = ["style": consigne] }
        return [
            "contents": [["role": "user", "parts": [partie]]],
            "generationConfig": [
                "responseModalities": ["AUDIO"],
                "speechConfig": ["voiceConfig": ["prebuiltVoiceConfig": ["voiceName": voix]]],
            ],
        ]
    }

    enum Erreur: Error, Equatable {
        case refus(String)
        case vide(String)
    }

    private static func parties(_ json: Any) throws -> [[String: Any]] {
        guard let racine = json as? [String: Any] else { throw Erreur.vide("Réponse illisible.") }
        if let erreur = racine["error"] as? [String: Any] {
            throw Erreur.refus(erreur["message"] as? String ?? "Erreur inconnue.")
        }
        let candidat = (racine["candidates"] as? [[String: Any]])?.first
        let parties = (candidat?["content"] as? [String: Any])?["parts"] as? [[String: Any]] ?? []
        if parties.isEmpty {
            let blocage = (racine["promptFeedback"] as? [String: Any])?["blockReason"] as? String
            let raison = blocage ?? candidat?["finishReason"] as? String ?? "aucun contenu"
            throw Erreur.vide("Gemini n'a rien rendu (\(raison)).")
        }
        return parties
    }

    static func texte(de json: Any) throws -> String {
        let texte = try parties(json)
            .filter { ($0["thought"] as? Bool) != true }
            .compactMap { $0["text"] as? String }
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return texte == "VIDE" ? "" : texte
    }

    /// Les octets audio (toutes les parties bout a bout) et leur type.
    static func audio(de json: Any) throws -> (donnees: Data, typeMime: String) {
        var donnees = Data()
        var type = ""
        for partie in try parties(json) {
            guard let bloc = partie["inlineData"] as? [String: Any],
                  let base64 = bloc["data"] as? String,
                  let octets = Data(base64Encoded: base64) else { continue }
            // Un WAV complet par partie : on ne garde l'en-tete que du premier.
            if !donnees.isEmpty, octets.count > 44, octets.prefix(4) == Data("RIFF".utf8) {
                donnees.append(octets.dropFirst(44))
            } else {
                donnees.append(octets)
            }
            if type.isEmpty { type = bloc["mimeType"] as? String ?? "" }
        }
        if donnees.isEmpty { throw Erreur.vide("Gemini n'a rendu aucun son.") }
        return (donnees, type)
    }

    // MARK: - Choix des modeles

    struct Modele: Equatable {
        let nom: String
        let genere: Bool
    }

    static func modeles(de json: Any) -> [Modele] {
        let liste = (json as? [String: Any])?["models"] as? [[String: Any]] ?? []
        return liste.compactMap { m in
            guard let nom = (m["name"] as? String)?.replacingOccurrences(of: "models/", with: "") else { return nil }
            let methodes = m["supportedGenerationMethods"] as? [String] ?? []
            return Modele(nom: nom, genere: methodes.contains("generateContent"))
        }
    }

    static let voixParDefaut = "gemini-3.8-flash-tts"
    static let texteParDefaut = "gemini-3.8-flash"

    static func voix(parmi modeles: [Modele]) -> [String] {
        modeles.map(\.nom).filter { $0.contains("tts") }.sorted(by: >)
    }

    static func lecteurs(parmi modeles: [Modele]) -> [String] {
        let exclus = ["tts", "image", "live", "audio", "embedding", "aqa", "veo", "imagen", "lyria",
                      "computer", "robotics", "learnlm", "gemma"]
        return modeles.filter { m in m.genere && m.nom.hasPrefix("gemini") && !exclus.contains { m.nom.contains($0) } }
            .map(\.nom).sorted(by: >)
    }

    /// Le modele demande s'il existe encore, sinon le plus recent qui convient.
    /// Les noms de modeles changent plus vite que l'appli : mieux vaut s'en
    /// remettre a la liste que rend l'API.
    static func choisir(prefere: String, parmi disponibles: [String], eviter: [String] = []) -> String {
        if disponibles.isEmpty || disponibles.contains(prefere) { return prefere }
        let sobres = disponibles.filter { nom in !eviter.contains { nom.contains($0) } }
        return sobres.first ?? disponibles[0]
    }

    static let voixDisponibles = [
        "Achernar", "Achird", "Algenib", "Algieba", "Alnilam", "Aoede", "Autonoe", "Callirrhoe",
        "Charon", "Despina", "Enceladus", "Erinome", "Fenrir", "Gacrux", "Iapetus", "Kore",
        "Laomedeia", "Leda", "Orus", "Puck", "Pulcherrima", "Rasalgethi", "Sadachbia",
        "Sadaltager", "Schedar", "Sulafat", "Umbriel", "Vindemiatrix", "Zephyr", "Zubenelgenubi",
    ]
}
