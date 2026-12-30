import Foundation

enum ExportMarkdown {

    /// Les notes d'un livre en Markdown, dans l'ordre du texte : la page, la
    /// phrase du livre en citation, puis la note. Se depose tel quel dans
    /// Obsidian.
    static func texte(livre: Livre, texte: TexteLivre, maintenant: Date = Date()) -> String {
        let jour = DateFormatter()
        jour.locale = Locale(identifier: "fr_CA")
        jour.dateFormat = "yyyy-MM-dd"

        var lignes: [String] = [
            "---",
            "titre: \"\(livre.titre.replacingOccurrences(of: "\"", with: "'"))\"",
            "type: notes-de-lecture",
            "export: \(jour.string(from: maintenant))",
            "---",
            "",
            "# \(livre.titre)",
            "",
        ]
        let notes = livre.notes.sorted { ($0.debut, $0.date) < ($1.debut, $1.date) }
        if notes.isEmpty { lignes.append("*Aucune note pour l'instant.*") }

        // Les notes se rangent sous les titres du livre ; les pages, s'il y en
        // a, descendent alors d'un cran.
        let chapitres = Plan.fusionner(Plan.reperer(texte, souple: !livre.aDesPages),
                                       manuels: livre.chapitres ?? [], ecartes: livre.titresEcartes ?? [])
        let rangPage = chapitres.isEmpty ? "##" : "###"
        var pageCourante = -1
        var chapitreCourant: Int?
        for note in notes {
            let chapitre = Plan.courant(chapitres, a: note.debut)
            if let chapitre, chapitre != chapitreCourant {
                lignes += ["## \(chapitres[chapitre].titre)", ""]
                chapitreCourant = chapitre
                pageCourante = -1
            }
            let page = texte.page(de: note.debut) + 1
            if livre.aDesPages, page != pageCourante {
                lignes += ["\(rangPage) Page \(page)", ""]
                pageCourante = page
            }
            let citation = texte.lisible(note.plage)
            if !citation.isEmpty {
                lignes += ["> \(citation)", ""]
            }
            lignes.append(note.texte.trimmingCharacters(in: .whitespacesAndNewlines))
            let marque = note.approximative ? " · endroit approximatif" : ""
            lignes += ["", "*\(jour.string(from: note.date))\(marque)*", ""]
        }
        return lignes.joined(separator: "\n")
    }

    /// Un nom de fichier sans caracteres interdits.
    static func nomDeFichier(_ titre: String) -> String {
        let interdits = CharacterSet(charactersIn: "/\\:*?\"<>|\n\r")
        let net = titre.components(separatedBy: interdits).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        return net.isEmpty ? "Livre" : String(net.prefix(80))
    }
}

enum Wav {

    /// Gemini rend la voix en echantillons bruts (16 bits, mono) ou deja
    /// emballes en WAV selon le modele. Rend dans tous les cas un fichier WAV
    /// complet, que l'appareil sait lire et convertir.
    static func emballer(_ donnees: Data, typeMime: String) -> Data {
        if donnees.count >= 4, donnees.prefix(4) == Data("RIFF".utf8) { return donnees }
        var cadence: UInt32 = 24_000
        if let r = typeMime.range(of: "rate=") {
            let chiffres = typeMime[r.upperBound...].prefix { $0.isNumber }
            cadence = UInt32(chiffres) ?? cadence
        }
        var sortie = Data()
        func ajouter<T: FixedWidthInteger>(_ valeur: T) {
            withUnsafeBytes(of: valeur.littleEndian) { sortie.append(contentsOf: $0) }
        }
        sortie.append(Data("RIFF".utf8))
        ajouter(UInt32(36 + donnees.count))
        sortie.append(Data("WAVEfmt ".utf8))
        ajouter(UInt32(16))                 // taille du bloc de format
        ajouter(UInt16(1))                  // PCM
        ajouter(UInt16(1))                  // mono
        ajouter(cadence)
        ajouter(cadence * 2)                // octets par seconde
        ajouter(UInt16(2))                  // octets par echantillon
        ajouter(UInt16(16))                 // bits par echantillon
        sortie.append(Data("data".utf8))
        ajouter(UInt32(donnees.count))
        sortie.append(donnees)
        return sortie
    }
}
