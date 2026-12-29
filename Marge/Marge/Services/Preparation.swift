import Foundation
import PDFKit
import UIKit
import Vision

/// Du PDF au texte : la couche de texte du PDF quand elle existe, sinon la
/// lecture de l'image de la page par Gemini (et, a defaut de cle ou en cas de
/// refus, par la reconnaissance de texte de l'appareil).
///
/// Un fichier texte deja relu peut tenir lieu de PDF : il est pris tel quel,
/// sans OCR, et le livre n'a alors ni pages ni PDF.
@MainActor
enum Preparation {

    struct Demande {
        /// Le PDF du livre, ou un fichier texte (.txt, .md) qui en tient lieu.
        var document: URL
        var titre: String
        var mode: Mode
        var langue: String
        var audios: [URL] = []
        /// Ignore la couche de texte du PDF et relit tout par OCR : pour les
        /// numerisations dont le texte incruste est truffe de fautes.
        var toutRelire = false
        /// Import groupe : la langue d'un fichier texte est devinee d'apres
        /// son contenu, `langue` ne servant que de repli.
        var devinerLangue = false
    }

    /// Copie les fichiers dans l'appli et extrait ce qui peut l'etre sur-le-champ.
    static func importer(_ demande: Demande, dans magasin: Magasin) async throws -> Livre {
        var livre = Livre(titre: demande.titre, mode: demande.mode)
        livre.langue = demande.langue
        let dossier = Magasin.dossier(livre.id)
        try FileManager.default.createDirectory(at: Magasin.audio(livre.id), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: Magasin.voix(livre.id), withIntermediateDirectories: true)

        let estUnPDF = demande.document.pathExtension.lowercased() == "pdf"
        do {
            try await copierAudios(demande.audios, dans: &livre)
            if !estUnPDF {
                let texte = try lireFichierTexte(demande.document)
                if demande.devinerLangue, let devinee = Appariement.langue(de: texte) {
                    livre.langue = Appariement.region(devinee, defaut: demande.langue)
                }
                livre.longueurTexte = TexteLivre(pages: [texte]).longueur
                livre.pret = true
                Magasin.ecrireTexte(TexteStocke(pages: [texte], natives: [false]), livre.id)
                magasin.enregistrer(livre)
                return livre
            }
            try copier(demande.document, vers: Magasin.pdf(livre.id))
            guard let document = PDFDocument(url: Magasin.pdf(livre.id)), document.pageCount > 0 else {
                throw Gemini.Erreur.refus("Ce fichier n'est pas un PDF lisible.")
            }
            if document.isLocked {
                throw Gemini.Erreur.refus("Ce PDF est protégé par un mot de passe.")
            }
            livre.nombrePages = document.pageCount

            var pages: [String?] = []
            var natives: [Bool] = []
            for i in 0..<document.pageCount {
                let brut = demande.toutRelire ? "" : (document.page(at: i)?.string ?? "")
                let lettres = brut.unicodeScalars.filter { $0.properties.isAlphabetic }.count
                if lettres >= 25 {
                    pages.append(brut)
                    natives.append(true)
                } else {
                    pages.append(nil)
                    natives.append(false)
                }
            }
            Magasin.ecrireTexte(TexteStocke(pages: pages, natives: natives), livre.id)
            magasin.enregistrer(livre)
        } catch {
            try? FileManager.default.removeItem(at: dossier)
            throw error
        }
        return livre
    }

    /// Copie les enregistrements dans l'appli, dans l'ordre de leur nom.
    private static func copierAudios(_ audios: [URL], dans livre: inout Livre) async throws {
        let triees = audios.sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
        for (i, source) in triees.enumerated() {
            let nom = String(format: "%03d-", i) + source.lastPathComponent
            let cible = Magasin.audio(livre.id).appendingPathComponent(nom)
            try copier(source, vers: cible)
            livre.pistes.append(Piste(fichier: nom, duree: await Son.duree(de: cible)))
        }
        if livre.mode == .enregistrement, livre.dureeTotale <= 0 {
            throw Gemini.Erreur.refus("Aucun des fichiers audio n'a pu être lu. Les livres protégés (Audible, Apple Books) ne sont pas lisibles par une autre appli.")
        }
    }

    private static func lireFichierTexte(_ source: URL) throws -> String {
        let acces = source.startAccessingSecurityScopedResource()
        defer { if acces { source.stopAccessingSecurityScopedResource() } }
        guard let texte = TexteLivre.dechiffrer(try Data(contentsOf: source)),
              texte.unicodeScalars.contains(where: { $0.properties.isAlphabetic }) else {
            throw Gemini.Erreur.refus("Ce fichier ne contient pas de texte lisible.")
        }
        return texte
    }

    private static func copier(_ source: URL, vers cible: URL) throws {
        let acces = source.startAccessingSecurityScopedResource()
        defer { if acces { source.stopAccessingSecurityScopedResource() } }
        try? FileManager.default.removeItem(at: cible)
        try FileManager.default.copyItem(at: source, to: cible)
    }

    /// Lit par OCR les pages qui attendent encore, trois a la fois. Peut etre
    /// interrompue et reprise : chaque page lue est aussitot gardee.
    static func terminer(_ id: UUID, dans magasin: Magasin) async {
        guard magasin.preparations[id] == nil,
              var stocke = Magasin.lireTexte(id),
              let document = PDFDocument(url: Magasin.pdf(id)) else { return }
        magasin.erreurs[id] = nil
        let attente = stocke.pages.indices.filter { stocke.pages[$0] == nil }
        let langue = magasin.livre(id)?.langue ?? "fr-CA"

        if !attente.isEmpty {
            magasin.preparations[id] = 0
            defer { magasin.preparations[id] = nil }
            var faites = 0
            var avecGemini = Trousseau.lire() != nil
            var premiereErreur: String?

            var file = attente[...]
            while !file.isEmpty {
                let lot = file.prefix(3)
                file = file.dropFirst(3)
                // PDFKit n'aime pas etre appele de plusieurs fils : les images
                // sont rendues ici, seuls les appels reseau sont paralleles.
                let images = lot.map { ($0, image(document, $0)) }
                let gemini = avecGemini
                let resultats = await withTaskGroup(of: (Int, String, String?).self) { groupe in
                    for (indice, jpeg) in images {
                        groupe.addTask {
                            guard let jpeg else { return (indice, "", nil) }
                            if gemini {
                                do { return (indice, try await Gemini.lire(jpeg: jpeg), nil) }
                                catch { return (indice, await lireSurPlace(jpeg, langue: langue), error.localizedDescription) }
                            }
                            return (indice, await lireSurPlace(jpeg, langue: langue), nil)
                        }
                    }
                    var liste: [(Int, String, String?)] = []
                    for await r in groupe { liste.append(r) }
                    return liste
                }
                for (indice, texte, erreur) in resultats {
                    stocke.pages[indice] = texte
                    if let erreur, premiereErreur == nil {
                        premiereErreur = erreur
                        // Un refus des la premiere page tient a la cle ou au
                        // modele : inutile d'insister pour les suivantes.
                        if faites == 0 { avecGemini = false }
                    }
                }
                faites += lot.count
                Magasin.ecrireTexte(stocke, id)
                magasin.preparations[id] = Double(faites) / Double(attente.count)
                if Task.isCancelled { return }
            }
            if let premiereErreur {
                magasin.erreurs[id] = "Gemini n'a pas pu lire certaines pages (\(premiereErreur)) : elles ont été lues par l'appareil."
            }
        }

        guard stocke.complet, var livre = magasin.livre(id), !livre.pret else { return }
        let texte = TexteLivre(pages: stocke.pages.map { $0 ?? "" })
        livre.longueurTexte = texte.longueur
        livre.pret = true
        magasin.enregistrer(livre)
    }

    private static func image(_ document: PDFDocument, _ indice: Int) -> Data? {
        guard let page = document.page(at: indice) else { return nil }
        let cadre = page.bounds(for: .mediaBox)
        let grand = max(cadre.width, cadre.height, 1)
        let echelle = 1700 / grand
        let taille = CGSize(width: cadre.width * echelle, height: cadre.height * echelle)
        return page.thumbnail(of: taille, for: .mediaBox).jpegData(compressionQuality: 0.72)
    }

    /// Reconnaissance de texte de l'appareil : gratuite et hors ligne, mais
    /// moins fine que Gemini sur les mises en page difficiles.
    nonisolated static func lireSurPlace(_ jpeg: Data, langue: String) async -> String {
        guard let image = UIImage(data: jpeg)?.cgImage else { return "" }
        return await withCheckedContinuation { suite in
            DispatchQueue.global(qos: .userInitiated).async {
                let requete = VNRecognizeTextRequest()
                requete.recognitionLevel = .accurate
                requete.usesLanguageCorrection = true
                requete.recognitionLanguages = langue.hasPrefix("fr") ? ["fr-FR", "en-US"] : ["en-US", "fr-FR"]
                try? VNImageRequestHandler(cgImage: image).perform([requete])
                let lignes = (requete.results ?? []).compactMap { $0.topCandidates(1).first?.string }
                suite.resume(returning: lignes.joined(separator: "\n"))
            }
        }
    }
}
