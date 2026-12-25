import PDFKit
import UIKit

/// Les notes posees dans le PDF d'origine : le passage est surligne la ou il
/// se trouve et la note s'ouvre en commentaire, dans n'importe quel lecteur.
/// Sur une page numerisee (sans texte a selectionner), la note est epinglee
/// dans la marge, avec la phrase citee.
@MainActor
enum Annotations {

    private static let marque = "Marge"

    static func poser(sur document: PDFDocument, livre: Livre, texte: TexteLivre, natives: [Bool]) {
        // On repart de zero a chaque fois : les notes ont pu changer.
        for i in 0..<document.pageCount {
            guard let page = document.page(at: i) else { continue }
            for annotation in page.annotations where annotation.userName == marque {
                page.removeAnnotation(annotation)
            }
        }
        var epingles: [Int: Int] = [:]
        for note in livre.notes.sorted(by: { $0.debut < $1.debut }) {
            let (indice, local) = texte.dansSaPage(note.plage)
            guard let page = document.page(at: indice) else { continue }
            let citation = texte.lisible(note.plage)
            let cadre = page.bounds(for: .mediaBox)
            var ancre: CGPoint?

            if natives.indices.contains(indice), natives[indice], !local.isEmpty,
               let selection = page.selection(for: NSRange(location: local.lowerBound, length: local.count)) {
                for ligne in selection.selectionsByLine() {
                    let bornes = ligne.bounds(for: page)
                    guard bornes.width > 1, bornes.height > 1 else { continue }
                    let surlignage = PDFAnnotation(bounds: bornes, forType: .highlight, withProperties: nil)
                    surlignage.color = UIColor.systemYellow.withAlphaComponent(0.45)
                    surlignage.contents = note.texte
                    surlignage.userName = marque
                    surlignage.modificationDate = note.date
                    page.addAnnotation(surlignage)
                    if ancre == nil { ancre = CGPoint(x: cadre.maxX - 30, y: bornes.maxY - 20) }
                }
            }

            let rang = epingles[indice, default: 0]
            let point = ancre ?? CGPoint(x: cadre.maxX - 30, y: cadre.maxY - 34 - CGFloat(rang) * 26)
            if ancre == nil { epingles[indice] = rang + 1 }
            let epingle = PDFAnnotation(bounds: CGRect(x: point.x, y: point.y, width: 20, height: 20),
                                        forType: .text, withProperties: nil)
            epingle.iconType = .comment
            epingle.color = .systemOrange
            epingle.userName = marque
            epingle.modificationDate = note.date
            epingle.contents = ancre != nil || citation.isEmpty ? note.texte : "« \(citation) »\n\n\(note.texte)"
            page.addAnnotation(epingle)
        }
    }

    /// La selection du passage dans le PDF, pour y sauter et le faire voir.
    static func selection(dans document: PDFDocument, plage: Range<Int>,
                          texte: TexteLivre, natives: [Bool]) -> PDFSelection? {
        let (indice, local) = texte.dansSaPage(plage)
        guard natives.indices.contains(indice), natives[indice], !local.isEmpty,
              let page = document.page(at: indice) else { return nil }
        return page.selection(for: NSRange(location: local.lowerBound, length: local.count))
    }

    /// Ecrit une copie annotee du PDF dans le dossier temporaire.
    static func exporter(livre: Livre, texte: TexteLivre, natives: [Bool]) -> URL? {
        guard let document = PDFDocument(url: Magasin.pdf(livre.id)) else { return nil }
        poser(sur: document, livre: livre, texte: texte, natives: natives)
        let sortie = FileManager.default.temporaryDirectory
            .appendingPathComponent(ExportMarkdown.nomDeFichier(livre.titre) + " (annoté).pdf")
        try? FileManager.default.removeItem(at: sortie)
        return document.write(to: sortie) ? sortie : nil
    }

    static func exporterMarkdown(livre: Livre, texte: TexteLivre) -> URL? {
        let sortie = FileManager.default.temporaryDirectory
            .appendingPathComponent(ExportMarkdown.nomDeFichier(livre.titre) + " — notes.md")
        let contenu = ExportMarkdown.texte(livre: livre, texte: texte)
        do {
            try contenu.write(to: sortie, atomically: true, encoding: .utf8)
            return sortie
        } catch {
            return nil
        }
    }
}
