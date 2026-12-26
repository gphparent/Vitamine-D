import Foundation

/// Import groupe : range une poignee de fichiers choisis d'un coup en livres,
/// d'apres leur nom. « Titre.txt » (ou .pdf) fait un livre ; « Titre.mp3 »,
/// « Titre - 01.mp3 », « Titre - 02.mp3 » sont ses enregistrements. Un texte
/// sans enregistrement sera mis en voix par Gemini.
enum Appariement {

    /// Un livre a creer. Les entiers renvoient aux rangs des noms recus.
    struct Lot: Equatable {
        var titre: String
        var document: Int
        var audios: [Int] = []
    }

    struct Resultat: Equatable {
        var lots: [Lot] = []
        /// Fichiers laisses de cote : enregistrement sans texte, doublon d'un
        /// texte, type inconnu.
        var ecartes: [Int] = []
    }

    static let textes: Set<String> = ["txt", "md", "text", "markdown"]
    static let audios: Set<String> = ["mp3", "m4a", "m4b", "aac", "wav", "aif", "aiff", "caf", "flac", "mp4", "ogg", "opus"]

    static func grouper(_ noms: [String]) -> Resultat {
        var resultat = Resultat()
        var documents: [(cle: String, rang: Int)] = []
        var sons: [(cle: String, rang: Int)] = []

        for (rang, nom) in noms.enumerated() {
            let (base, extensionFichier) = decouper(nom)
            if extensionFichier == "pdf" || textes.contains(extensionFichier) {
                documents.append((cle(base), rang))
            } else if audios.contains(extensionFichier) {
                sons.append((cle(base), rang))
            } else {
                resultat.ecartes.append(rang)
            }
        }

        // Deux documents du meme nom : le texte deja relu l'emporte sur le PDF.
        var parCle: [String: Int] = [:]
        for document in documents {
            guard let autre = parCle[document.cle] else {
                parCle[document.cle] = document.rang
                continue
            }
            let nouveauEstTexte = decouper(noms[document.rang]).1 != "pdf"
            let ancienEstTexte = decouper(noms[autre]).1 != "pdf"
            if nouveauEstTexte && !ancienEstTexte {
                parCle[document.cle] = document.rang
                resultat.ecartes.append(autre)
            } else {
                resultat.ecartes.append(document.rang)
            }
        }

        var audiosParCle: [String: [Int]] = [:]
        for son in sons {
            if let trouvee = proprietaire(de: son.cle, parmi: parCle.keys) {
                audiosParCle[trouvee, default: []].append(son.rang)
            } else {
                resultat.ecartes.append(son.rang)
            }
        }

        resultat.lots = parCle.map { (cle, rang) -> Lot in
            let pistes = (audiosParCle[cle] ?? []).sorted {
                noms[$0].localizedStandardCompare(noms[$1]) == .orderedAscending
            }
            return Lot(titre: decouper(noms[rang]).0.trimmingCharacters(in: .whitespaces),
                       document: rang, audios: pistes)
        }
        .sorted { $0.titre.localizedStandardCompare($1.titre) == .orderedAscending }
        resultat.ecartes.sort()
        return resultat
    }

    /// La cle du document auquel appartient cet enregistrement : le meme nom,
    /// ou le plus long nom de document qui en est le debut, suivi d'autre
    /// chose qu'une lettre (« Titre - 02 », « Titre (partie 1) », « Titre 3 »).
    private static func proprietaire<C: Collection>(de son: String, parmi cles: C) -> String? where C.Element == String {
        if cles.contains(son) { return son }
        var meilleure: String?
        for cle in cles where son.hasPrefix(cle) && !cle.isEmpty {
            let suite = son[son.index(son.startIndex, offsetBy: cle.count)...]
            guard let premier = suite.unicodeScalars.first, !premier.properties.isAlphabetic else { continue }
            if cle.count > (meilleure?.count ?? 0) { meilleure = cle }
        }
        return meilleure
    }

    private static func decouper(_ nom: String) -> (String, String) {
        guard let point = nom.lastIndex(of: "."), point != nom.startIndex else { return (nom, "") }
        return (String(nom[..<point]), nom[nom.index(after: point)...].lowercased())
    }

    /// Nom compare sans casse, sans accents et sans espaces superflus.
    private static func cle(_ base: String) -> String {
        base.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split(whereSeparator: { $0 == " " || $0 == "_" })
            .joined(separator: " ")
    }

    /// Langue d'un livre d'apres son texte : compte quelques mots tres
    /// frequents. Rend `nil` quand rien ne se degage.
    static func langue(de texte: String) -> String? {
        let reperes: [(String, Set<String>)] = [
            ("fr", ["le", "la", "les", "des", "est", "et", "que", "dans", "une", "qui", "pas", "pour"]),
            ("en", ["the", "of", "and", "is", "that", "in", "to", "with", "which", "not", "for", "as"]),
            ("es", ["el", "los", "las", "del", "es", "y", "que", "en", "una", "por", "con", "para"]),
            ("de", ["der", "die", "das", "und", "ist", "nicht", "den", "mit", "von", "ein", "eine", "zu"]),
            ("it", ["il", "gli", "della", "che", "di", "e", "non", "per", "una", "con", "sono", "nel"]),
        ]
        var comptes = [String: Int]()
        let mots = texte.prefix(6000).lowercased()
            .split(whereSeparator: { !$0.isLetter })
        for mot in mots {
            for (langue, liste) in reperes where liste.contains(String(mot)) {
                comptes[langue, default: 0] += 1
            }
        }
        let classement = comptes.sorted { $0.value > $1.value }
        guard let premier = classement.first, premier.value >= 5 else { return nil }
        if classement.count > 1, Double(classement[1].value) > Double(premier.value) * 0.7 { return nil }
        return premier.key
    }

    /// La variante regionale a retenir pour une langue devinee : celle que
    /// l'utilisateur a choisie par defaut si elle convient, sinon l'usuelle.
    static func region(_ langue: String, defaut: String) -> String {
        if defaut.hasPrefix(langue) { return defaut }
        return ["fr": "fr-CA", "en": "en-US", "es": "es-ES", "de": "de-DE", "it": "it-IT"][langue] ?? defaut
    }
}
