import SwiftUI
import UniformTypeIdentifiers

struct ImportView: View {

    @Environment(Magasin.self) private var magasin
    @Environment(\.dismiss) private var fermer

    @State private var document: URL?
    @State private var titre = ""
    @State private var mode = Mode.narration
    @State private var langue = "fr-CA"
    @State private var audios: [URL] = []
    @State private var toutRelire = false
    @State private var choisitPDF = false
    @State private var choisitAudio = false
    @State private var enCours = false
    @State private var erreur: String?

    static let langues = [("fr-CA", "Français (Canada)"), ("fr-FR", "Français (France)"),
                          ("en-US", "Anglais (États-Unis)"), ("en-GB", "Anglais (Royaume-Uni)"),
                          ("es-ES", "Espagnol"), ("de-DE", "Allemand"), ("it-IT", "Italien")]

    var body: some View {
        NavigationStack {
            Form {
                Section("Le livre") {
                    Button {
                        choisitPDF = true
                    } label: {
                        Label(document?.lastPathComponent ?? "Choisir le PDF ou le texte", systemImage: "doc.richtext")
                    }
                    TextField("Titre", text: $titre)
                    Picker("Langue du livre", selection: $langue) {
                        ForEach(Self.langues, id: \.0) { Text($0.1).tag($0.0) }
                    }
                }

                Section {
                    Picker("Le son", selection: $mode) {
                        Text("Voix Gemini").tag(Mode.narration)
                        Text("J'ai l'enregistrement").tag(Mode.enregistrement)
                    }
                    .pickerStyle(.segmented)
                    if mode == .enregistrement {
                        Button {
                            choisitAudio = true
                        } label: {
                            Label(audios.isEmpty ? "Choisir les fichiers audio"
                                  : "\(audios.count) fichier\(audios.count > 1 ? "s" : "") audio",
                                  systemImage: "headphones")
                        }
                    }
                } header: {
                    Text("Le son")
                } footer: {
                    Text(mode == .narration
                         ? "Le texte est mis en voix par Gemini au fil de l'écoute. Chaque note tombe sur la phrase exacte."
                         : "Les fichiers sont lus dans l'ordre de leur nom. L'endroit du texte est retrouvé en écoutant le narrateur ; les livres protégés (Audible) ne sont pas lisibles.")
                }

                if estUnTexte {
                    Section {
                    } footer: {
                        Text("Un fichier texte est pris tel quel, sans OCR : c'est le bon choix pour un texte déjà relu. Le livre n'aura pas d'onglet PDF ; les notes s'exportent en Markdown.")
                    }
                } else {
                    Section {
                        Toggle("Relire toutes les pages par OCR", isOn: $toutRelire)
                    } footer: {
                        Text("Les pages numérisées sont toujours lues par Gemini. Active ceci si le texte incrusté dans le PDF est truffé de fautes ; les notes seront alors épinglées en marge de la page plutôt que surlignées.")
                    }
                }

                if let erreur {
                    Section { Text(erreur).foregroundStyle(.red) }
                }
            }
            .navigationTitle("Ajouter un livre")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { fermer() } }
                ToolbarItem(placement: .confirmationAction) {
                    if enCours {
                        ProgressView()
                    } else {
                        Button("Ajouter") { ajouter() }
                            .disabled(document == nil || titre.trimmingCharacters(in: .whitespaces).isEmpty
                                      || (mode == .enregistrement && audios.isEmpty))
                    }
                }
            }
            .fileImporter(isPresented: $choisitPDF, allowedContentTypes: [.pdf, .plainText]) { resultat in
                if case .success(let url) = resultat {
                    document = url
                    if titre.isEmpty { titre = url.deletingPathExtension().lastPathComponent }
                }
            }
            .background {
                // Deux selecteurs de fichiers ne peuvent pas pendre a la meme vue.
                Color.clear.fileImporter(isPresented: $choisitAudio, allowedContentTypes: [.audio],
                                         allowsMultipleSelection: true) { resultat in
                    if case .success(let urls) = resultat { audios = urls }
                }
            }
        }
    }

    private var estUnTexte: Bool {
        document.map { $0.pathExtension.lowercased() != "pdf" } ?? false
    }

    private func ajouter() {
        guard let document else { return }
        enCours = true
        erreur = nil
        let demande = Preparation.Demande(
            document: document, titre: titre.trimmingCharacters(in: .whitespaces), mode: mode, langue: langue,
            audios: mode == .enregistrement ? audios : [], toutRelire: toutRelire && !estUnTexte)
        Task {
            do {
                let livre = try await Preparation.importer(demande, dans: magasin)
                fermer()
                await Preparation.terminer(livre.id, dans: magasin)
            } catch {
                erreur = error.localizedDescription
                enCours = false
            }
        }
    }
}
