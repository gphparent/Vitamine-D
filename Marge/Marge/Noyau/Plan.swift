import Foundation

/// Un titre du livre : repere dans le texte (chapitre, partie, intertitre) ou
/// pose a la main la ou le texte n'en porte pas.
struct Chapitre: Codable, Equatable, Identifiable {
    var titre: String
    /// 1 pour une grande division, 2 pour un intertitre.
    var niveau = 1
    /// Ou le titre commence dans le texte.
    var debut: Int
    /// Fin de la ligne de titre. Egale a `debut` pour un repere pose a la
    /// main : il ne correspond a aucune ligne du texte.
    var fin: Int
    var manuel = false

    var id: Int { debut }
}

/// Le plan d'un livre, tire de son texte : de quoi s'y retrouver, y revenir,
/// et savoir ou l'on en est autrement qu'en pourcentage.
enum Plan {

    private static let numerote =
        #"^(chapitre|chapter|livre|book|partie|part|section)\s+([0-9]{1,3}|[ivxlcm]+)\b"#
    private static let seul =
        #"^(introduction|conclusions?|pr[ée]face|prologue|[ée]pilogue|avant-propos|foreword|appendi(ce|x)|annexe|bibliographie|bibliography)$"#
    private static let ordinal =
        #"^(premi[èe]re|deuxi[èe]me|seconde|troisi[èe]me|quatri[èe]me|cinqui[èe]me|sixi[èe]me)\s+partie\b"#
    /// « IV. », « 8. », « 2) » en tete de ligne.
    private static let rang = #"^([IVXLC]+|[0-9]{1,2})[.)]\s"#

    private static func correspond(_ ligne: String, _ motif: String, casse: Bool = false) -> Bool {
        var options: String.CompareOptions = [.regularExpression]
        if !casse { options.insert(.caseInsensitive) }
        return ligne.range(of: motif, options: options) != nil
    }

    /// Dit si une ligne est un titre, et de quel niveau.
    ///
    /// Deux regimes. `souple` vaut pour un fichier texte, ou une ligne courte
    /// isolee entre deux lignes vides est presque toujours un intertitre. Un
    /// PDF, lui, coupe ses lignes n'importe ou : on n'y retient que ce qui
    /// s'annonce clairement (« Chapitre 3 », une ligne en capitales).
    static func titre(_ ligne: String, isolee: Bool, souple: Bool) -> (titre: String, niveau: Int)? {
        let nette = ligne.trimmingCharacters(in: .whitespaces)

        if nette.hasPrefix("#") {
            let dieses = nette.prefix { $0 == "#" }.count
            let reste = nette.dropFirst(dieses).trimmingCharacters(in: .whitespaces)
            guard dieses <= 6, !reste.isEmpty, reste.count <= 120 else { return nil }
            return (reste, dieses <= 1 ? 1 : 2)
        }

        guard nette.count >= 2, nette.count <= 90,
              nette.split(separator: " ").count <= 14,
              let premier = nette.first, let dernier = nette.last,
              !premier.isLowercase, !".!?…:;,".contains(dernier),
              nette.contains(where: { $0.isLetter }) else { return nil }

        let lettres = nette.filter { $0.isLetter }
        let capitales = lettres.count >= 4 && lettres.allSatisfy { $0.isUppercase }
        let annonce = capitales || correspond(nette, numerote) || correspond(nette, seul)
            || correspond(nette, ordinal)
        if annonce, isolee || nette.count <= 60 { return (nette, 1) }

        guard souple, isolee else { return nil }
        return (nette, correspond(nette, rang, casse: true) ? 1 : 2)
    }

    /// Les titres du texte, dans l'ordre.
    static func reperer(_ texte: TexteLivre, souple: Bool) -> [Chapitre] {
        struct Ligne {
            let debut: Int
            let fin: Int
            let contenu: String
        }
        func blanc(_ u: UInt16) -> Bool { u == 0x20 || u == 0x09 || u == 0x0D || u == 0xA0 || u == 0x0C }

        let unites = texte.unites
        var lignes: [Ligne] = []
        var depart = 0
        for i in 0...unites.count where i == unites.count || unites[i] == 0x0A {
            var bas = depart, haut = i
            while bas < haut, blanc(unites[bas]) { bas += 1 }
            while haut > bas, blanc(unites[haut - 1]) { haut -= 1 }
            lignes.append(Ligne(debut: bas, fin: haut,
                                contenu: String(decoding: unites[bas..<haut], as: UTF16.self)))
            depart = i + 1
        }

        var trouves: [Chapitre] = []
        for (i, ligne) in lignes.enumerated() where !ligne.contenu.isEmpty {
            let isolee = (i == 0 || lignes[i - 1].contenu.isEmpty)
                && (i == lignes.count - 1 || lignes[i + 1].contenu.isEmpty)
            guard let lu = titre(ligne.contenu, isolee: isolee, souple: souple) else { continue }
            trouves.append(Chapitre(titre: lu.titre, niveau: lu.niveau, debut: ligne.debut, fin: ligne.fin))
        }

        if !souple {
            // Un titre courant, repete en haut de chaque page, n'est pas un chapitre.
            var compte: [String: Int] = [:]
            for chapitre in trouves { compte[TexteLivre.forme(chapitre.titre), default: 0] += 1 }
            trouves.removeAll { compte[TexteLivre.forme($0.titre), default: 0] >= 3 }
        }
        // Sans grande division, tous les intertitres sont de meme rang.
        if !trouves.contains(where: { $0.niveau == 1 }) {
            for i in trouves.indices { trouves[i].niveau = 1 }
        }
        return trouves
    }

    /// Le sommaire : les titres reperes, moins ceux ecartes a la main, plus
    /// les reperes poses a la main (qui l'emportent au meme endroit).
    static func fusionner(_ reperes: [Chapitre], manuels: [Chapitre], ecartes: [Int]) -> [Chapitre] {
        var parDebut: [Int: Chapitre] = [:]
        for chapitre in reperes where !ecartes.contains(chapitre.debut) { parDebut[chapitre.debut] = chapitre }
        for chapitre in manuels { parDebut[chapitre.debut] = chapitre }
        return parDebut.values.sorted { $0.debut < $1.debut }
    }

    /// Indice du titre sous lequel tombe cette position ; rien avant le premier.
    static func courant(_ chapitres: [Chapitre], a position: Int) -> Int? {
        var trouve: Int?
        for (i, chapitre) in chapitres.enumerated() {
            if chapitre.debut <= position { trouve = i } else { break }
        }
        return trouve
    }

    /// Ou finit un chapitre : au prochain titre de meme rang ou de rang
    /// superieur. Une partie englobe donc ses intertitres.
    static func fin(_ chapitres: [Chapitre], _ indice: Int, longueur: Int) -> Int {
        guard chapitres.indices.contains(indice) else { return longueur }
        let niveau = chapitres[indice].niveau
        return chapitres[(indice + 1)...].first { $0.niveau <= niveau }?.debut ?? longueur
    }
}
