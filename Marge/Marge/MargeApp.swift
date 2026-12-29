import SwiftUI

@main
struct MargeApp: App {

    @State private var appli = Appli()

    init() {
        Son.sessionDeLecture()
    }

    var body: some Scene {
        WindowGroup {
            BibliothequeView()
                .environment(appli)
                .environment(appli.magasin)
                .environment(appli.habitudes)
        }
    }
}

/// L'etat de l'appli : la bibliotheque et le livre ouvert.
@MainActor
@Observable
final class Appli {

    let magasin = Magasin()
    let habitudes = Habitudes()
    private(set) var seance: Seance?

    /// Ouvre un livre, ou rend la seance en cours si c'est deja le bon : le
    /// son continue quand on passe par la bibliotheque.
    func ouvrir(_ id: UUID) -> Seance? {
        if let seance, seance.livre.id == id { return seance }
        guard let livre = magasin.livre(id), livre.pret,
              let stocke = Magasin.lireTexte(id) else { return nil }
        seance?.fermer()
        let nouvelle = Seance(livre: livre, stocke: stocke, magasin: magasin, habitudes: habitudes)
        seance = nouvelle
        return nouvelle
    }

    func supprimer(_ livre: Livre) {
        if seance?.livre.id == livre.id {
            seance?.fermer()
            seance = nil
        }
        magasin.supprimer(livre)
    }
}
