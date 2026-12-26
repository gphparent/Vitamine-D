import SwiftUI
import UniformTypeIdentifiers

/// Import groupe : on choisit d'un coup des textes, des PDF et des
/// enregistrements ; ils sont ranges en livres d'apres leur nom.
struct ImportGroupeView: View {

    @Environment(Magasin.self) private var magasin
    @Environment(\.dismiss) private var fermer

    @State private var fichiers: [URL] = []
    @State private var rangement = Appariement.Resultat()
    @State private var langue = "fr-CA"
    @State private var choisit = false
    @State private var enCours = false
    @State private var faits = 0
    @State private var erreurs: [String] = []

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button {
                        choisit = true
                    } label: {
                        Label(fichiers.isEmpty ? "Choisir les fichiers" : "Choisir d'autres fichiers",
                              systemImage: "square.stack.3d.up")
                    }
                    .disabled(enCours)
                } footer: {
                    Text("Sélectionne ensemble les textes (ou PDF) et leurs enregistrements. Un texte et un enregistrement du même nom font un livre ; « Titre - 1 », « Titre - 2 » sont les parties d'un même enregistrement. Un texte seul sera lu par la voix Gemini.")
                }

                if !rangement.lots.isEmpty {
                    Section("\(rangement.lots.count) livre\(rangement.lots.count > 1 ? "s" : "")") {
                        ForEach(rangement.lots, id: \.document) { lot in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(lot.titre)
                                Label(detail(lot), systemImage: lot.audios.isEmpty ? "waveform" : "headphones")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    Section {
                        Picker("Langue par défaut", selection: $langue) {
                            ForEach(ImportView.langues, id: \.0) { Text($0.1).tag($0.0) }
                        }
                    } footer: {
                        Text("La langue d'un fichier texte est reconnue d'après son contenu ; ce choix vaut pour les PDF et les cas douteux.")
                    }
                }

                if !rangement.ecartes.isEmpty {
                    Section {
                        ForEach(rangement.ecartes, id: \.self) { rang in
                            Text(fichiers[rang].lastPathComponent)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    } header: {
                        Text("Laissés de côté")
                    } footer: {
                        Text("Un enregistrement sans texte du même nom, le PDF d'un texte déjà choisi, ou un type de fichier que Marge ne lit pas.")
                    }
                }

                if !erreurs.isEmpty {
                    Section("Non importés") {
                        ForEach(erreurs, id: \.self) { Text($0).foregroundStyle(.red) }
                    }
                }
            }
            .navigationTitle("Importer plusieurs livres")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(erreurs.isEmpty ? "Annuler" : "Fermer") { fermer() }.disabled(enCours)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if enCours {
                        HStack(spacing: 8) {
                            Text("\(faits)/\(rangement.lots.count)").font(.callout).monospacedDigit()
                            ProgressView()
                        }
                    } else {
                        Button("Importer") { importer() }
                            .disabled(rangement.lots.isEmpty)
                    }
                }
            }
            .fileImporter(isPresented: $choisit, allowedContentTypes: [.pdf, .plainText, .audio],
                          allowsMultipleSelection: true) { resultat in
                if case .success(let urls) = resultat {
                    fichiers = urls
                    rangement = Appariement.grouper(urls.map(\.lastPathComponent))
                    erreurs = []
                }
            }
            .interactiveDismissDisabled(enCours)
        }
    }

    private func detail(_ lot: Appariement.Lot) -> String {
        let document = fichiers[lot.document].pathExtension.lowercased() == "pdf" ? "PDF" : "Texte"
        switch lot.audios.count {
        case 0: return "\(document) · voix Gemini"
        case 1: return "\(document) · enregistrement"
        default: return "\(document) · enregistrement en \(lot.audios.count) parties"
        }
    }

    private func importer() {
        enCours = true
        faits = 0
        erreurs = []
        let lots = rangement.lots
        Task {
            var crees: [UUID] = []
            var restants: [Appariement.Lot] = []
            for lot in lots {
                let demande = Preparation.Demande(
                    document: fichiers[lot.document], titre: lot.titre,
                    mode: lot.audios.isEmpty ? .narration : .enregistrement, langue: langue,
                    audios: lot.audios.map { fichiers[$0] }, devinerLangue: true)
                do {
                    crees.append(try await Preparation.importer(demande, dans: magasin).id)
                } catch {
                    erreurs.append("\(lot.titre) : \(error.localizedDescription)")
                    restants.append(lot)
                }
                faits += 1
            }
            enCours = false
            if erreurs.isEmpty {
                fermer()
            } else {
                // Ne garde a l'ecran que ce qui reste a reessayer.
                rangement.lots = restants
            }
            // Les PDF numerises restent a lire page par page.
            for id in crees {
                await Preparation.terminer(id, dans: magasin)
            }
        }
    }
}
