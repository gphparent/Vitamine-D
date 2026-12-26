import Foundation

/// Le texte d'un livre, page par page, et tout ce qui se calcule a partir de
/// lui sans rien demander a l'appareil : phrases, passages, mots.
///
/// Les positions sont des decalages en unites UTF-16 dans le texte complet
/// (les pages mises bout a bout, separees par un saut de ligne). C'est l'unite
/// de PDFKit : une position se convertit donc en selection dans le PDF
/// d'origine sans aucune approximation.
struct TexteLivre: Sendable {

    let pages: [String]
    let unites: [UInt16]
    /// Decalage du debut de chaque page dans le texte complet.
    let debutsPages: [Int]

    init(pages: [String]) {
        self.pages = pages
        var unites: [UInt16] = []
        var debuts: [Int] = []
        for (i, page) in pages.enumerated() {
            if i > 0 { unites.append(0x0A) }
            debuts.append(unites.count)
            unites.append(contentsOf: page.utf16)
        }
        self.unites = unites
        self.debutsPages = debuts
    }

    var longueur: Int { unites.count }

    /// Le contenu d'un fichier texte, quel que soit l'outil qui l'a ecrit :
    /// UTF-8 avec ou sans marque d'ordre, sinon l'encodage de Windows ; les
    /// fins de ligne sont ramenees a un simple saut.
    static func dechiffrer(_ donnees: Data) -> String? {
        guard var texte = String(data: donnees, encoding: .utf8)
                ?? String(data: donnees, encoding: .windowsCP1252) else { return nil }
        if texte.unicodeScalars.first == "\u{FEFF}" { texte.unicodeScalars.removeFirst() }
        return texte.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
    }

    func extrait(_ plage: Range<Int>) -> String {
        let bas = max(0, min(plage.lowerBound, longueur))
        let haut = max(bas, min(plage.upperBound, longueur))
        return String(decoding: unites[bas..<haut], as: UTF16.self)
    }

    /// Indice (a partir de zero) de la page qui contient cette position.
    func page(de position: Int) -> Int {
        guard !debutsPages.isEmpty else { return 0 }
        var bas = 0, haut = debutsPages.count - 1
        while bas < haut {
            let milieu = (bas + haut + 1) / 2
            if debutsPages[milieu] <= position { bas = milieu } else { haut = milieu - 1 }
        }
        return bas
    }

    /// La partie d'une plage qui tombe dans sa premiere page, en positions
    /// locales a cette page : ce que PDFKit attend pour une selection.
    func dansSaPage(_ plage: Range<Int>) -> (page: Int, local: Range<Int>) {
        let p = page(de: plage.lowerBound)
        let debut = debutsPages.isEmpty ? 0 : debutsPages[p]
        let finPage = debut + (pages.isEmpty ? 0 : pages[p].utf16.count)
        let bas = max(plage.lowerBound, debut)
        let haut = max(bas, min(plage.upperBound, finPage))
        return (p, (bas - debut)..<(haut - debut))
    }

    // MARK: - Phrases

    private static func estBlanc(_ u: UInt16) -> Bool {
        u == 0x20 || u == 0x0A || u == 0x0D || u == 0x09 || u == 0xA0 || u == 0x202F || u == 0x0C
    }

    private static func finitUnePhrase(_ u: UInt16) -> Bool {
        u == 0x2E || u == 0x21 || u == 0x3F || u == 0x2026      // . ! ? …
    }

    /// Guillemets et parentheses fermantes qui restent collees a la phrase.
    private static func ferme(_ u: UInt16) -> Bool {
        u == 0x22 || u == 0xBB || u == 0x201D || u == 0x29 || u == 0x2019 || u == 0x27
    }

    /// Decoupe le texte en phrases. Une phrase finit sur un point suivi d'un
    /// blanc, ou sur une ligne vide ; une phrase trop longue (tableau, texte
    /// sans ponctuation) est coupee au premier blanc apres `plafond`.
    func phrases(plafond: Int = 600) -> [Range<Int>] {
        var resultat: [Range<Int>] = []
        let n = unites.count
        var i = 0
        while i < n {
            while i < n, Self.estBlanc(unites[i]) { i += 1 }
            guard i < n else { break }
            let debut = i
            var fin = n
            while i < n {
                let u = unites[i]
                if Self.finitUnePhrase(u) {
                    var j = i + 1
                    while j < n, Self.finitUnePhrase(unites[j]) || Self.ferme(unites[j]) { j += 1 }
                    if j >= n || Self.estBlanc(unites[j]) { fin = j; break }
                } else if u == 0x0A {
                    // Ligne vide : fin de paragraphe.
                    var j = i + 1
                    while j < n, unites[j] == 0x20 || unites[j] == 0x09 || unites[j] == 0x0D { j += 1 }
                    if j < n, unites[j] == 0x0A { fin = i; break }
                }
                if i - debut >= plafond, Self.estBlanc(u) { fin = i; break }
                i += 1
            }
            if fin > debut { resultat.append(debut..<fin) }
            i = max(fin, i)
        }
        return resultat
    }

    /// Regroupe les phrases en passages d'environ une minute de lecture. Le
    /// passage est a la fois l'unite envoyee a la narration et le paragraphe
    /// affiche a l'ecran.
    static func passages(_ phrases: [Range<Int>], maximum: Int = 1200) -> [Range<Int>] {
        var resultat: [Range<Int>] = []
        var debut: Int?
        var fin = 0
        for phrase in phrases {
            if let d = debut, phrase.upperBound - d > maximum {
                resultat.append(d..<fin)
                debut = nil
            }
            if debut == nil { debut = phrase.lowerBound }
            fin = phrase.upperBound
        }
        if let d = debut { resultat.append(d..<fin) }
        return resultat
    }

    /// Indice du dernier element dont le debut ne depasse pas la position.
    static func indice(dans plages: [Range<Int>], de position: Int) -> Int {
        guard !plages.isEmpty else { return 0 }
        var bas = 0, haut = plages.count - 1
        while bas < haut {
            let milieu = (bas + haut + 1) / 2
            if plages[milieu].lowerBound <= position { bas = milieu } else { haut = milieu - 1 }
        }
        return bas
    }

    // MARK: - Texte a lire

    /// Prepare un extrait pour la voix ou pour une citation : les mots coupes
    /// en fin de ligne sont recolles, les lignes qui ne portent qu'un numero
    /// de page disparaissent, les sauts de ligne deviennent des espaces.
    static func lisible(_ brut: String) -> String {
        var lignes: [String] = []
        for ligne in brut.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
            let nette = ligne.trimmingCharacters(in: .whitespaces)
            if nette.isEmpty { continue }
            if nette.count <= 4, nette.allSatisfy({ $0.isNumber }) { continue }
            lignes.append(nette)
        }
        var texte = ""
        for ligne in lignes {
            if texte.isEmpty {
                texte = ligne
            } else if let dernier = texte.last, dernier == "-" || dernier == "\u{00AD}",
                      texte.dropLast().last?.isLetter == true, ligne.first?.isLowercase == true {
                texte.removeLast()
                texte += ligne
            } else {
                texte += " " + ligne
            }
        }
        return texte
    }

    func lisible(_ plage: Range<Int>) -> String {
        Self.lisible(extrait(plage))
    }

    // MARK: - Mots

    struct Mot: Equatable, Sendable {
        /// Sans majuscules ni accents, pour comparer a une transcription.
        let forme: String
        let debut: Int
        let fin: Int
    }

    static func forme(_ mot: String) -> String {
        mot.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
    }

    /// Les mots d'une chaine, avec leurs positions UTF-16 (decalees de `base`).
    static func mots(de chaine: String, base: Int = 0) -> [Mot] {
        var resultat: [Mot] = []
        var courant = String.UnicodeScalarView()
        var debut = 0
        var position = base
        func clore(_ fin: Int) {
            if !courant.isEmpty {
                resultat.append(Mot(forme: forme(String(courant)), debut: debut, fin: fin))
                courant = String.UnicodeScalarView()
            }
        }
        for scalaire in chaine.unicodeScalars {
            let proprietes = scalaire.properties
            if proprietes.isAlphabetic || proprietes.numericType != nil {
                if courant.isEmpty { debut = position }
                courant.append(scalaire)
            } else {
                clore(position)
            }
            position += scalaire.utf16.count
        }
        clore(position)
        return resultat
    }

    func mots() -> [Mot] {
        var resultat: [Mot] = []
        for (i, page) in pages.enumerated() {
            resultat.append(contentsOf: Self.mots(de: page, base: debutsPages[i]))
        }
        return resultat
    }
}
