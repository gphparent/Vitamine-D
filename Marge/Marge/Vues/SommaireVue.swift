import SwiftUI

/// Le plan du livre : ses titres, ce qui est deja ecoute, ou l'on en est, et
/// les notes prises sous chacun. Toucher un titre y reprend la lecture.
struct SommaireVue: View {

    let seance: Seance
    @Environment(\.dismiss) private var fermer

    /// Part d'une section a partir de laquelle elle compte comme ecoutee :
    /// quelques secondes sautees ne la decochent pas.
    private static let seuil = 0.9

    var body: some View {
        NavigationStack {
            Group {
                if seance.chapitres.isEmpty {
                    ContentUnavailableView {
                        Label("Aucun titre repéré", systemImage: "list.bullet.indent")
                    } description: {
                        Text("Ce texte ne porte pas de titres reconnaissables. Dans l'onglet Texte, touche un passage puis « Commencer une section ici » pour poser tes propres repères.")
                    }
                } else {
                    liste
                }
            }
            .navigationTitle("Sommaire")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") { fermer() }
                }
            }
        }
    }

    private var liste: some View {
        let courant = seance.chapitreCourant
        return ScrollViewReader { defilement in
            List {
                Section {
                    ForEach(Array(seance.chapitres.enumerated()), id: \.element.id) { indice, chapitre in
                        Button {
                            seance.aller(auChapitre: indice)
                            fermer()
                        } label: {
                            rangee(indice, chapitre, courant: indice == courant)
                        }
                        .buttonStyle(.plain)
                        .swipeActions {
                            Button("Retirer", role: .destructive) { seance.retirer(chapitre) }
                        }
                        .swipeActions(edge: .leading) {
                            let fini = seance.part(entendueDuChapitre: indice) >= SommaireVue.seuil
                            Button(fini ? "Non écouté" : "Écouté") {
                                seance.marquer(chapitre: indice, entendu: !fini)
                            }
                            .tint(Color.accentColor)
                        }
                        .id(chapitre.id)
                    }
                } footer: {
                    Text("Une section est cochée quand tu l'as réellement écoutée, peu importe l'ordre. Glisse un titre vers la droite pour le cocher ou le décocher à la main, vers la gauche pour le retirer du sommaire. Pour en ajouter un, touche un passage dans l'onglet Texte.")
                }
            }
            .listStyle(.plain)
            .onAppear {
                if let courant { defilement.scrollTo(seance.chapitres[courant].id, anchor: .center) }
            }
        }
    }

    private func rangee(_ indice: Int, _ chapitre: Chapitre, courant: Bool) -> some View {
        let fin = seance.fin(duChapitre: indice)
        let part = seance.part(entendueDuChapitre: indice)
        let fini = part >= SommaireVue.seuil
        let entame = !fini && part >= 0.05
        let notes = seance.livre.notes.filter { $0.debut >= chapitre.debut && $0.debut < fin }.count
        let minutes = max(1, Int((seance.duree(de: chapitre.debut, a: fin) / 60).rounded()))
        var detail = "≈ \(minutes) min"
        if entame { detail += " · \(Int(part * 100)) % écouté" }
        if notes > 0 { detail += " · \(notes) note\(notes > 1 ? "s" : "")" }
        let symbole = courant ? "speaker.wave.2.fill"
            : (fini ? "checkmark.circle.fill" : (entame ? "circle.lefthalf.filled" : "circle"))

        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbole)
                .font(.footnote)
                .foregroundStyle(courant || fini || entame ? Color.accentColor : Color.secondary.opacity(0.5))
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(chapitre.titre)
                    .font(chapitre.niveau == 1 ? Font.body.weight(.semibold) : Font.body)
                    .foregroundStyle(fini && !courant ? .secondary : .primary)
                    .multilineTextAlignment(.leading)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, chapitre.niveau == 1 ? 0 : 18)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(chapitre.titre), \(detail)\(courant ? ", en cours" : (fini ? ", écouté" : ""))")
    }
}
