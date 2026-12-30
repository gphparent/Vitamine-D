import AVFoundation
import SwiftUI

/// Toutes les notes du livre, dans l'ordre du texte.
struct NotesVue: View {

    let seance: Seance
    let ouvrir: (Note) -> Void

    var body: some View {
        let notes = seance.livre.notes.sorted { $0.debut < $1.debut }
        if notes.isEmpty {
            ContentUnavailableView {
                Label("Aucune note", systemImage: "mic")
            } description: {
                Text("Pendant l'écoute, touche le micro : le livre se met en pause, tu parles, et ta note reste accrochée à la phrase que tu venais d'entendre.")
            }
        } else {
            List {
                // Rangees sous le titre ou elles ont ete prises : c'est par la
                // qu'on les retrouve, bien plus que par leur ordre.
                ForEach(groupes(notes), id: \.cle) { groupe in
                    if let titre = groupe.titre {
                        Section(titre) { ForEach(groupe.notes) { rangee($0) } }
                    } else {
                        ForEach(groupe.notes) { rangee($0) }
                    }
                }
            }
            .listStyle(.plain)
        }
    }

    private func rangee(_ note: Note) -> some View {
        Button { ouvrir(note) } label: {
            VStack(alignment: .leading, spacing: 6) {
                if let entete = entete(note) {
                    Text(entete)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                Text("« \(seance.texte.lisible(note.plage)) »")
                    .font(.callout)
                    .italic()
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                Text(note.texte)
                    .foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .swipeActions {
            Button("Supprimer", role: .destructive) { seance.supprimer(note) }
        }
    }

    private struct Groupe {
        /// Position du titre, ou -1 pour les notes prises avant le premier.
        let cle: Int
        let titre: String?
        var notes: [Note]
    }

    /// Les notes, deja dans l'ordre du texte, regroupees par titre.
    private func groupes(_ notes: [Note]) -> [Groupe] {
        var resultat: [Groupe] = []
        for note in notes {
            let chapitre = Plan.courant(seance.chapitres, a: note.debut).map { seance.chapitres[$0] }
            let cle = chapitre?.debut ?? -1
            if resultat.last?.cle == cle {
                resultat[resultat.count - 1].notes.append(note)
            } else {
                resultat.append(Groupe(cle: cle, titre: chapitre?.titre, notes: [note]))
            }
        }
        return resultat
    }
}

extension NotesVue {
    /// « Page 12 · endroit approximatif » ; rien pour une note sure d'un livre
    /// sans pages.
    fileprivate func entete(_ note: Note) -> String? {
        var parties: [String] = []
        if seance.livre.aDesPages { parties.append("Page \(seance.texte.page(de: note.debut) + 1)") }
        if note.approximative { parties.append("endroit approximatif") }
        return parties.isEmpty ? nil : parties.joined(separator: " · ")
    }
}

/// Une note : la corriger, la deplacer d'une phrase, reecouter sa voix, la
/// retrouver dans le PDF.
struct NoteView: View {

    let seance: Seance
    let id: UUID
    let voirDansLePDF: (Range<Int>) -> Void

    @Environment(\.dismiss) private var fermer
    @State private var texte = ""
    @State private var lecteur: AVAudioPlayer?

    private var note: Note? { seance.livre.notes.first { $0.id == id } }

    var body: some View {
        NavigationStack {
            Form {
                if let note {
                    Section {
                        Text("« \(seance.texte.lisible(note.plage)) »").italic()
                        HStack {
                            Button { seance.decaler(note, de: -1) } label: {
                                Label("Phrase précédente", systemImage: "chevron.left")
                            }
                            .buttonStyle(.borderless)
                            Spacer()
                            Button { seance.decaler(note, de: 1) } label: {
                                Label("Phrase suivante", systemImage: "chevron.right")
                                    .labelStyle(.titleAndIcon)
                            }
                            .buttonStyle(.borderless)
                        }
                        .font(.callout)
                    } header: {
                        if seance.livre.aDesPages {
                            Text("Page \(seance.texte.page(de: note.debut) + 1)")
                        }
                    } footer: {
                        if note.approximative {
                            Text("L'endroit a été estimé : la voix du narrateur n'a pas été reconnue dans le texte. Ajuste-le avec les flèches.")
                        }
                    }

                    Section("Ma note") {
                        TextField("Note", text: $texte, axis: .vertical)
                            .lineLimit(3...12)
                    }

                    Section {
                        if let voix = seance.voix(de: note) {
                            Button { ecouter(voix) } label: { Label("Réécouter ma voix", systemImage: "play.circle") }
                        }
                        if seance.livre.aDesPages {
                            Button { voirDansLePDF(note.plage) } label: { Label("Voir dans le PDF", systemImage: "doc.text.magnifyingglass") }
                        }
                        Button {
                            seance.aller(auTexte: note.debut)
                            fermer()
                        } label: {
                            Label("Reprendre la lecture ici", systemImage: "play")
                        }
                        Button(role: .destructive) {
                            seance.supprimer(note)
                            fermer()
                        } label: {
                            Label("Supprimer la note", systemImage: "trash")
                        }
                    }
                }
            }
            .navigationTitle("Note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") {
                        if let note, texte != note.texte { seance.corriger(note, texte: texte) }
                        fermer()
                    }
                }
            }
            .onAppear { texte = note?.texte ?? "" }
            .onDisappear { lecteur?.stop() }
        }
    }

    private func ecouter(_ fichier: URL) {
        seance.pause()
        lecteur = try? AVAudioPlayer(contentsOf: fichier)
        lecteur?.play()
    }
}

/// La note en cours : ce que le micro comprend, ou ce qu'on tape, et deux
/// gros boutons.
struct PriseDeNoteView: View {

    let seance: Seance
    let brouillon: Brouillon
    @State private var garde = false
    @State private var tape = ""
    @FocusState private var clavier: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                if brouillon.auClavier {
                    Image(systemName: "square.and.pencil")
                    Text("Ma note").font(.headline)
                } else {
                    Image(systemName: "mic.fill")
                        .foregroundStyle(.red)
                        .symbolEffect(.pulse, isActive: seance.dictee.active)
                    Text(seance.dictee.active ? "Je t'écoute…" : "Ouverture du micro…")
                        .font(.headline)
                }
                Spacer()
                if seance.livre.aDesPages {
                    Text("Page \(seance.texte.page(de: brouillon.position) + 1)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if brouillon.auClavier {
                if let phrase = seance.phraseCourante {
                    Text("« \(seance.texte.lisible(phrase)) »")
                        .font(.callout)
                        .italic()
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
                TextEditor(text: $tape)
                    .font(.title3)
                    .focused($clavier)
                    .frame(maxHeight: .infinity)
                    .onAppear { clavier = true }
            } else {
                ScrollView {
                    Text(seance.dictee.texte.isEmpty ? "Parle : ta note s'écrit ici." : seance.dictee.texte)
                        .font(.title3)
                        .foregroundStyle(seance.dictee.texte.isEmpty ? .secondary : .primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if let erreur = seance.dictee.erreur {
                    Text(erreur).font(.callout).foregroundStyle(.orange)
                }
            }

            HStack(spacing: 12) {
                Button(role: .cancel) {
                    seance.annulerNote()
                } label: {
                    Text("Annuler").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)

                Button {
                    garde = true
                    Task { await seance.garderNote(tape: tape) }
                } label: {
                    Text(garde ? "Un instant…" : "Garder la note").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .disabled(garde || (brouillon.auClavier
                                    && tape.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
            }
        }
        .padding()
    }
}
