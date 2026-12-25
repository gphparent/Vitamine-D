import Foundation

/// Retrouve dans le texte du livre l'endroit que le narrateur vient de lire,
/// a partir d'une transcription approximative de quelques secondes d'audio.
///
/// La reconnaissance vocale se trompe sur un mot sur dix : on ne cherche donc
/// pas la phrase exacte, mais l'endroit du livre ou le plus de suites de trois
/// mots de la transcription se retrouvent dans le meme ordre.
struct IndexLivre: Sendable {

    let mots: [TexteLivre.Mot]
    private let table: [String: [Int32]]

    init(mots: [TexteLivre.Mot]) {
        self.mots = mots
        var table: [String: [Int32]] = [:]
        if mots.count >= 3 {
            for i in 0...(mots.count - 3) {
                table[Self.cle(mots[i].forme, mots[i + 1].forme, mots[i + 2].forme), default: []]
                    .append(Int32(i))
            }
        }
        self.table = table
    }

    private static func cle(_ a: String, _ b: String, _ c: String) -> String {
        a + " " + b + " " + c
    }

    struct Trouvaille: Equatable {
        /// Indices, dans `mots`, du premier et du dernier mot reconnus.
        let premier: Int
        let dernier: Int
        let score: Int
    }

    /// `attendu` est l'indice du mot ou l'on croit etre : il ne sert qu'a
    /// departager deux endroits du livre qui se ressemblent (un refrain, une
    /// citation reprise).
    func localiser(_ transcription: String, attendu: Int? = nil) -> Trouvaille? {
        let entendus = TexteLivre.mots(de: transcription).map(\.forme)
        guard entendus.count >= 5 else { return nil }
        let nombre = entendus.count - 2

        // Chaque suite de trois mots vote pour une « diagonale » : l'ecart
        // entre sa place dans le livre et sa place dans la transcription. Les
        // diagonales sont rangees par paquets de huit pour tolerer les mots
        // sautes ou ajoutes par la reconnaissance.
        var paquets: [Int: [Int: Int]] = [:]          // paquet -> [rang entendu: place]
        for i in 0..<nombre {
            guard let places = table[Self.cle(entendus[i], entendus[i + 1], entendus[i + 2])],
                  places.count <= 40 else { continue }
            for place in places {
                let diagonale = Int(place) - i
                let paquet = diagonale >= 0 ? diagonale / 8 : -((-diagonale + 7) / 8)
                if paquets[paquet]?[i] == nil { paquets[paquet, default: [:]][i] = Int(place) }
            }
        }

        var candidats: [Trouvaille] = []
        for (paquet, votes) in paquets {
            var fusion = votes
            if let voisins = paquets[paquet + 1] {
                for (rang, place) in voisins where fusion[rang] == nil { fusion[rang] = place }
            }
            guard let premier = fusion.values.min(), let dernier = fusion.values.max() else { continue }
            candidats.append(Trouvaille(premier: premier, dernier: min(dernier + 2, mots.count - 1),
                                        score: fusion.count))
        }
        guard let meilleur = candidats.map(\.score).max(),
              meilleur >= max(3, nombre / 6) else { return nil }

        let serieux = candidats.filter { Double($0.score) >= Double(meilleur) * 0.8 }
        if let attendu {
            return serieux.min { a, b in
                let da = abs(a.dernier - attendu), db = abs(b.dernier - attendu)
                return da != db ? da < db : a.score > b.score
            }
        }
        return serieux.max { a, b in
            a.score != b.score ? a.score < b.score : a.premier > b.premier
        }
    }

    /// Indice du mot qui contient la position, ou du premier qui la suit.
    func indiceDuMot(a position: Int) -> Int {
        var bas = 0, haut = mots.count
        while bas < haut {
            let milieu = (bas + haut) / 2
            if mots[milieu].fin <= position { bas = milieu + 1 } else { haut = milieu }
        }
        return min(bas, max(0, mots.count - 1))
    }
}

/// Un point ou l'on sait que tel instant de l'enregistrement correspond a tel
/// endroit du texte.
struct Ancre: Codable, Equatable {
    var temps: Double
    var position: Int
    /// Posee a la main (« Je suis ici ») : elle prime sur la reconnaissance.
    var manuelle: Bool
}

/// La correspondance entre le temps d'un enregistrement et le texte du livre,
/// reconstituee a partir de quelques ancres. Entre deux ancres, on suppose que
/// le narrateur lit a vitesse constante.
struct Reperes {

    private(set) var ancres: [Ancre]
    let duree: Double
    let longueur: Int

    init(ancres: [Ancre], duree: Double, longueur: Int) {
        self.ancres = ancres.sorted { $0.temps < $1.temps }
        self.duree = duree
        self.longueur = longueur
    }

    /// Ajoute une ancre en gardant l'ensemble coherent : le texte doit avancer
    /// avec le temps. Les ancres contredites sont retirees, sauf si elles ont
    /// ete posees a la main et que la nouvelle ne l'est pas.
    @discardableResult
    mutating func ajouter(_ nouvelle: Ancre) -> Bool {
        func contredit(_ a: Ancre) -> Bool {
            if abs(a.temps - nouvelle.temps) < 1 { return true }
            return (a.temps < nouvelle.temps) != (a.position < nouvelle.position)
                || a.position == nouvelle.position
        }
        if !nouvelle.manuelle, ancres.contains(where: { $0.manuelle && contredit($0) }) {
            return false
        }
        ancres.removeAll(where: contredit)
        ancres.append(nouvelle)
        ancres.sort { $0.temps < $1.temps }
        return true
    }

    /// Les ancres, encadrees par le debut et la fin du livre quand ces deux
    /// extremites ne contredisent rien.
    private var jalons: [Ancre] {
        var liste = ancres
        if liste.first.map({ $0.temps > 0 && $0.position > 0 }) ?? true {
            liste.insert(Ancre(temps: 0, position: 0, manuelle: false), at: 0)
        }
        if let dernier = liste.last, dernier.temps < duree, dernier.position < longueur {
            liste.append(Ancre(temps: duree, position: longueur, manuelle: false))
        }
        return liste
    }

    func position(a temps: Double) -> Int {
        let liste = jalons
        guard let premier = liste.first, let dernier = liste.last else { return 0 }
        if temps <= premier.temps { return premier.position }
        if temps >= dernier.temps { return dernier.position }
        for i in 1..<liste.count where temps <= liste[i].temps {
            let a = liste[i - 1], b = liste[i]
            let part = (temps - a.temps) / max(b.temps - a.temps, 0.001)
            return a.position + Int(Double(b.position - a.position) * part)
        }
        return dernier.position
    }

    func temps(a position: Int) -> Double {
        let liste = jalons
        guard let premier = liste.first, let dernier = liste.last else { return 0 }
        if position <= premier.position { return premier.temps }
        if position >= dernier.position { return dernier.temps }
        for i in 1..<liste.count where position <= liste[i].position {
            let a = liste[i - 1], b = liste[i]
            let part = Double(position - a.position) / Double(max(b.position - a.position, 1))
            return a.temps + (b.temps - a.temps) * part
        }
        return dernier.temps
    }
}
