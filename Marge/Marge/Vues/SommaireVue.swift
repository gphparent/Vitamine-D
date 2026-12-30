import SwiftUI

/// Le plan du livre : ses titres, ce qui est deja ecoute, ou l'on en est, et
/// les notes prises sous chacun. Toucher un titre y reprend la lecture.
struct SommaireVue: View {

    let seance: Seance
    @Environment(\.dismiss) private var fermer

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
                        .id(chapitre.id)
                    }
                } footer: {
                    Text("Glisse un titre vers la gauche pour le retirer du sommaire. Pour en ajouter un, touche un passage dans l'onglet Texte.")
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
        let fini = seance.position >= fin
        let notes = seance.livre.notes.filter { $0.debut >= chapitre.debut && $0.debut < fin }.count
        let minutes = max(1, Int((seance.duree(de: chapitre.debut, a: fin) / 60).rounded()))
        var detail = "≈ \(minutes) min"
        if notes > 0 { detail += " · \(notes) note\(notes > 1 ? "s" : "")" }

        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: courant ? "speaker.wave.2.fill" : (fini ? "checkmark.circle.fill" : "circle"))
                .font(.footnote)
                .foregroundStyle(courant || fini ? Color.accentColor : Color.secondary.opacity(0.5))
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
