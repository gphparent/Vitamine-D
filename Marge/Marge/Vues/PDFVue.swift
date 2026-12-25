import PDFKit
import SwiftUI

/// Le PDF d'origine, avec les notes posees dessus. Suit la lecture, ou montre
/// le passage d'une note.
struct PDFVue: UIViewRepresentable {

    let livre: Livre
    let texte: TexteLivre
    let natives: [Bool]
    let cible: Range<Int>?

    final class Coordinateur {
        var notes: [Note]?
        var cible: Range<Int>?
    }

    func makeCoordinator() -> Coordinateur { Coordinateur() }

    func makeUIView(context: Context) -> PDFView {
        let vue = PDFView()
        vue.autoScales = true
        vue.displayMode = .singlePageContinuous
        vue.displayDirection = .vertical
        vue.document = PDFDocument(url: Magasin.pdf(livre.id))
        return vue
    }

    func updateUIView(_ vue: PDFView, context: Context) {
        guard let document = vue.document else { return }
        let coordinateur = context.coordinator
        if coordinateur.notes != livre.notes {
            coordinateur.notes = livre.notes
            Annotations.poser(sur: document, livre: livre, texte: texte, natives: natives)
            vue.setNeedsDisplay()
        }
        guard coordinateur.cible != cible, let cible else { return }
        let pageAvant = coordinateur.cible.map { texte.page(de: $0.lowerBound) }
        coordinateur.cible = cible
        if let selection = Annotations.selection(dans: document, plage: cible, texte: texte, natives: natives) {
            selection.color = UIColor.systemOrange.withAlphaComponent(0.35)
            vue.highlightedSelections = [selection]
            vue.go(to: selection)
        } else {
            // Page numerisee : rien a surligner, on montre la page.
            vue.highlightedSelections = nil
            let page = texte.page(de: cible.lowerBound)
            if page != pageAvant, let cible = document.page(at: page) { vue.go(to: cible) }
        }
    }
}
