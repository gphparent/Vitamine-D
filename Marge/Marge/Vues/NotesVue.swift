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
                ForEach(notes) { note in
                    Button { ouvrir(note) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Page \(seance.texte.page(de: note.debut) + 1)\(note.approximative ? " · endroit approximatif" : "")")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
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
            }
            .listStyle(.plain)
        }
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
                        Text("Page \(seance.texte.page(de: note.debut) + 1)")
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
                        Button { voirDansLePDF(note.plage) } label: { Label("Voir dans le PDF", systemImage: "doc.text.magnifyingglass") }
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

/// La dictee en cours : la phrase visee, ce que le micro comprend, et deux
/// gros boutons.
struct PriseDeNoteView: View {

    let seance: Seance
    let brouillon: Brouillon
    @State private var garde = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "mic.fill")
                    .foregroundStyle(.red)
                    .symbolEffect(.pulse, isActive: seance.dictee.active)
                Text(seance.dictee.active ? "Je t'écoute…" : "Ouverture du micro…")
                    .font(.headline)
                Spacer()
                Text("Page \(seance.texte.page(de: brouillon.position) + 1)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            ScrollView {
                Text(seance.dictee.texte.isEmpty ? "Parle : ta note s'écrit ici." : seance.dictee.texte)
                    .font(.title3)
                    .foregroundStyle(seance.dictee.texte.isEmpty ? .secondary : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let erreur = seance.dictee.erreur {
                Text(erreur).font(.callout).foregroundStyle(.orange)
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
                    Task { await seance.garderNote() }
                } label: {
                    Text(garde ? "Un instant…" : "Garder la note").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .disabled(garde)
            }
        }
        .padding()
    }
}
