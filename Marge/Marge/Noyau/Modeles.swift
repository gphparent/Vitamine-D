import Foundation

/// D'ou vient le son d'un livre.
enum Mode: String, Codable {
    /// Le texte est lu par une voix Gemini, passage par passage. Chaque
    /// fichier audio correspond a un passage precis : la position dans le
    /// texte est connue sans rien deviner.
    case narration
    /// L'enregistrement existe deja (MP3, M4B…). La position dans le texte
    /// est retrouvee par reconnaissance vocale, puis interpolee.
    case enregistrement
}

struct Piste: Codable, Equatable {
    var fichier: String
    var duree: Double
}

struct Note: Codable, Identifiable, Equatable {
    var id = UUID()
    var date = Date()
    /// Ce qui a ete dicte.
    var texte: String
    /// La phrase du livre a laquelle la note est accrochee.
    var debut: Int
    var fin: Int
    /// Vrai quand l'endroit a ete estime faute d'avoir pu etre reconnu.
    var approximative = false
    /// Nom du fichier de la voix d'origine, garde au cas ou la dictee se
    /// serait trompee.
    var enregistrement: String?

    var plage: Range<Int> { debut..<max(debut, fin) }
}

struct Livre: Codable, Identifiable, Equatable {
    var id = UUID()
    var titre: String
    var mode: Mode
    /// Langue du livre (« fr-CA », « en-US »…) : sert a reconnaitre la voix
    /// du narrateur d'un enregistrement.
    var langue = "fr-CA"
    var ajoute = Date()
    var nombrePages = 0
    /// Faux tant que toutes les pages n'ont pas ete lues (OCR en cours).
    var pret = false
    var longueurTexte = 0

    // Narration
    var voix = "Charon"
    var style = "Narration de livre audio : voix posée, naturelle, au rythme calme."
    /// Duree de chaque passage deja mis en voix, par indice de passage.
    var durees: [Int: Double] = [:]

    // Enregistrement
    var pistes: [Piste] = []
    var ancres: [Ancre] = []

    // Lecture
    /// Indice du passage (narration) ou de la piste (enregistrement).
    var indice = 0
    var temps: Double = 0
    /// Position dans le texte au dernier arret, pour l'affichage hors lecture.
    var position = 0
    var vitesse: Float = 1

    var notes: [Note] = []

    // Habitude — champs optionnels : les livres deja enregistres ne les ont pas.
    /// Dernier quart du livre fete (1 a 4).
    var palier: Int?
    /// Quand on a ecoute ce livre pour la derniere fois.
    var ecoute: Date?
    /// La phrase ou l'on s'est arrete, pour l'accueil et les rappels.
    var extrait: String?

    // Plan du livre — optionnels pour la meme raison.
    /// Reperes poses a la main dans le texte.
    var chapitres: [Chapitre]?
    /// Titres reperes a tort et retires du sommaire, par position.
    var titresEcartes: [Int]?
    /// Vrai pour un livre qui ne compte pas dans le plan d'echeance.
    var horsPlan: Bool?

    /// Ce qui a reellement ete entendu : positions du texte pour une
    /// narration, secondes pour un enregistrement. Optionnel comme le reste.
    var entendu: Plages?

    /// Faux pour un livre ajoute a partir d'un fichier texte : il n'a ni
    /// pages ni PDF, et tout ce qui les montre s'efface.
    var aDesPages: Bool { nombrePages > 0 }

    /// La taille du livre dans l'unite de `entendu` : longueur du texte pour
    /// une narration, duree pour un enregistrement.
    var etendue: Double {
        mode == .narration ? Double(longueurTexte) : dureeTotale
    }

    /// Ce qui est entendu, dans la meme unite. Un livre d'avant le suivi est
    /// tenu pour ecoute du debut jusqu'a l'endroit ou l'on s'est arrete.
    var acquis: Double {
        entendu?.total ?? (mode == .narration ? Double(position) : tempsGlobal)
    }

    /// La part du livre reellement ecoutee, quel que soit l'ordre.
    var avancement: Double {
        let total = etendue
        return total > 0 ? min(1, acquis / total) : 0
    }

    /// Temps ecoule depuis le debut de la premiere piste.
    var tempsGlobal: Double {
        pistes.prefix(indice).reduce(0) { $0 + $1.duree } + temps
    }

    var dureeTotale: Double { pistes.reduce(0) { $0 + $1.duree } }

    /// Temps d'ecoute qu'il reste, estime sans ouvrir le livre : exact pour un
    /// enregistrement, au debit d'une lecture posee pour une narration.
    var resteEstime: Double {
        let allure = Double(max(0.5, vitesse))
        let manque = max(0, etendue - acquis)
        switch mode {
        case .enregistrement:
            return manque / allure
        case .narration:
            return manque / 15 / allure
        }
    }

    /// Convertit un temps global en (piste, temps dans la piste).
    func piste(a tempsGlobal: Double) -> (indice: Int, temps: Double) {
        var reste = max(0, tempsGlobal)
        for (i, piste) in pistes.enumerated() {
            if reste < piste.duree || i == pistes.count - 1 { return (i, min(reste, piste.duree)) }
            reste -= piste.duree
        }
        return (0, 0)
    }
}

/// Le texte extrait du PDF, garde a cote du livre. Une page vaut `nil` tant
/// qu'elle attend sa lecture par OCR.
struct TexteStocke: Codable {
    var pages: [String?]
    /// Vrai pour les pages dont le texte vient du PDF lui-meme : une note y
    /// surligne le passage exact. Les autres (OCR) recoivent une note en marge.
    var natives: [Bool]

    var complet: Bool { !pages.contains { $0 == nil } }
}

enum Duree {
    static func texte(_ secondes: Double) -> String {
        let s = Int(max(0, secondes).rounded())
        let h = s / 3600, m = (s % 3600) / 60, r = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, r) : String(format: "%d:%02d", m, r)
    }

    /// « 9 h 40 », « 35 min » : une duree a lire, pas a chronometrer.
    static func ronde(_ secondes: Double) -> String {
        let minutes = Int((max(0, secondes) / 60).rounded())
        return minutes >= 60 ? String(format: "%d h %02d", minutes / 60, minutes % 60) : "\(minutes) min"
    }
}
