import SwiftUI

/// Reglages de l'appli : la cle Gemini, les modeles et la langue des notes.
struct ReglagesView: View {

    @Environment(\.dismiss) private var fermer
    @AppStorage(Gemini.Reglage.modeleVoix) private var modeleVoix = ""
    @AppStorage(Gemini.Reglage.modeleTexte) private var modeleTexte = ""
    @AppStorage("langueNotes") private var langueNotes = "fr-CA"
    @AppStorage(Habitudes.Reglage.rappel) private var rappel = false
    @AppStorage(Habitudes.Reglage.minute) private var minuteDuRappel = 19 * 60 + 30
    @Environment(Habitudes.self) private var habitudes

    @State private var cle = Trousseau.lire() ?? ""
    @State private var voix: [String] = []
    @State private var lecteurs: [String] = []
    @State private var etat: String?
    @State private var verifie = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper("Objectif : \(habitudes.journal.objectifMinutes) min par jour",
                            value: Binding(get: { habitudes.journal.objectifMinutes },
                                           set: { habitudes.regler(objectif: $0) }),
                            in: 5...180, step: 5)
                    Toggle("Tout finir pour une date", isOn: Binding(
                        get: { habitudes.journal.echeance != nil },
                        set: { actif in
                            habitudes.regler(echeance: actif
                                ? Calendar.current.date(byAdding: .day, value: 14, to: Date()) : nil)
                        }))
                    if let echeance = habitudes.journal.echeance {
                        DatePicker("Échéance", selection: Binding(
                            get: { echeance }, set: { habitudes.regler(echeance: $0) }),
                                   displayedComponents: .date)
                    }
                    Toggle("Rappel quotidien", isOn: $rappel)
                    if rappel {
                        DatePicker("Heure du rappel", selection: Binding(
                            get: {
                                Calendar.current.date(bySettingHour: minuteDuRappel / 60, minute: minuteDuRappel % 60,
                                                      second: 0, of: Date()) ?? Date()
                            },
                            set: {
                                let c = Calendar.current.dateComponents([.hour, .minute], from: $0)
                                minuteDuRappel = (c.hour ?? 19) * 60 + (c.minute ?? 30)
                            }), displayedComponents: .hourAndMinute)
                    }
                } header: {
                    Text("Habitude")
                } footer: {
                    Text("Un objectif assez petit pour être tenu même les mauvais jours vaut mieux qu'un grand. Le rappel ne sonne que si l'objectif du jour n'est pas atteint, cite la phrase où tu t'es arrêté, et se tait après trois jours sans nouvelles. Un jour manqué par semaine ne casse pas la série. Avec une échéance, la bibliothèque dit combien de minutes par jour il faut pour finir tous les livres à temps.")
                }

                Section {
                    SecureField("Clé d'API Gemini", text: $cle)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button(verifie ? "Vérification…" : "Enregistrer et vérifier") { verifier() }
                        .disabled(verifie)
                    if let etat { Text(etat).font(.callout).foregroundStyle(.secondary) }
                } header: {
                    Text("Gemini")
                } footer: {
                    Text("La clé se crée sur aistudio.google.com. Elle reste dans le trousseau de cet appareil. Elle sert à lire les pages numérisées et à mettre le texte en voix ; l'usage est facturé par Google sur ton compte.")
                }

                Section {
                    Picker("Voix", selection: $modeleVoix) {
                        Text("Automatique").tag("")
                        ForEach(avec(modeleVoix, voix), id: \.self) { Text($0).tag($0) }
                    }
                    Picker("Lecture des pages", selection: $modeleTexte) {
                        Text("Automatique").tag("")
                        ForEach(avec(modeleTexte, lecteurs), id: \.self) { Text($0).tag($0) }
                    }
                } header: {
                    Text("Modèles")
                } footer: {
                    Text("« Automatique » prend \(GeminiFormats.voixParDefaut) et \(GeminiFormats.texteParDefaut), ou à défaut le plus récent que ta clé propose.")
                }

                Section {
                    Picker("Langue de mes notes", selection: $langueNotes) {
                        ForEach(ImportView.langues, id: \.0) { Text($0.1).tag($0.0) }
                    }
                } footer: {
                    Text("La dictée se fait sur l'appareil quand la langue le permet. Ta voix est toujours gardée avec la note.")
                }
            }
            .onChange(of: rappel) { _, actif in
                guard actif else { habitudes.planifier(); return }
                Task {
                    // Sans la permission, l'interrupteur revient a zero.
                    if await Habitudes.demanderLesRappels() { habitudes.planifier() } else { rappel = false }
                }
            }
            .onChange(of: minuteDuRappel) { _, _ in habitudes.planifier() }
            .navigationTitle("Réglages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") {
                        Trousseau.ecrire(cle)
                        fermer()
                    }
                }
            }
            .task { if Trousseau.lire() != nil { await lister() } }
        }
    }

    /// Garde le choix courant dans la liste meme s'il n'a pas (encore) ete rendu par l'API.
    private func avec(_ choix: String, _ liste: [String]) -> [String] {
        choix.isEmpty || liste.contains(choix) ? liste : [choix] + liste
    }

    private func verifier() {
        Trousseau.ecrire(cle)
        verifie = true
        Task {
            await lister(rafraichir: true)
            verifie = false
        }
    }

    private func lister(rafraichir: Bool = false) async {
        do {
            let modeles = try await Gemini.modeles(rafraichir: rafraichir)
            voix = GeminiFormats.voix(parmi: modeles)
            lecteurs = GeminiFormats.lecteurs(parmi: modeles)
            etat = voix.isEmpty
                ? "Clé acceptée, mais elle ne donne accès à aucun modèle de voix."
                : "Clé acceptée : \(voix.count) modèle\(voix.count > 1 ? "s" : "") de voix disponible\(voix.count > 1 ? "s" : "")."
        } catch {
            etat = error.localizedDescription
        }
    }
}

/// Reglages d'un livre : titre, voix de narration, mise en voix hors ligne.
struct ReglagesLivreView: View {

    let seance: Seance
    @Environment(\.dismiss) private var fermer
    @State private var titre = ""
    @State private var voix = ""
    @State private var style = ""
    @State private var langue = ""
    @State private var confirme = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Le livre") {
                    TextField("Titre", text: $titre)
                    Picker("Langue", selection: $langue) {
                        ForEach(ImportView.langues, id: \.0) { Text($0.1).tag($0.0) }
                    }
                    if seance.livre.aDesPages {
                        LabeledContent("Pages", value: "\(seance.livre.nombrePages)")
                    }
                    Toggle("Compter dans le plan d'échéance", isOn: Binding(
                        get: { seance.livre.horsPlan != true },
                        set: { compte in seance.modifier { $0.horsPlan = compte ? nil : true } }))
                }

                if seance.livre.mode == .narration {
                    Section {
                        Picker("Voix", selection: $voix) {
                            ForEach(GeminiFormats.voixDisponibles, id: \.self) { Text($0).tag($0) }
                        }
                        TextField("Manière de lire", text: $style, axis: .vertical)
                            .lineLimit(2...5)
                    } header: {
                        Text("Narration")
                    } footer: {
                        Text("Les voix s'écoutent sur aistudio.google.com/generate-speech. Un changement ne vaut que pour les passages pas encore mis en voix.")
                    }

                    Section {
                        LabeledContent("Passages prêts", value: "\(seance.passagesPrets) sur \(seance.passages.count)")
                        Toggle("Tout mettre en voix maintenant", isOn: Binding(
                            get: { seance.toutGenerer }, set: { seance.genererTout($0) }))
                        Button("Refaire la narration depuis le début", role: .destructive) { confirme = true }
                    } footer: {
                        Text("Par défaut, Marge garde quelques minutes d'avance sur l'écoute. Pour écouter hors ligne, mets tout en voix d'avance en gardant l'appli ouverte.")
                    }
                } else {
                    Section {
                        LabeledContent("Durée", value: Duree.texte(seance.livre.dureeTotale))
                        LabeledContent("Repères trouvés", value: "\(seance.livre.ancres.count)")
                    } header: {
                        Text("Enregistrement")
                    } footer: {
                        Text("Un repère relie un instant de l'enregistrement à un endroit du texte. Marge en pose un toutes les minutes et demie d'écoute, et à chaque note. Si le texte affiché ne suit pas, touche le bon paragraphe et choisis « Le narrateur est ici ».")
                    }
                }
            }
            .navigationTitle("Ce livre")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") {
                        seance.modifier {
                            let net = titre.trimmingCharacters(in: .whitespaces)
                            if !net.isEmpty { $0.titre = net }
                            $0.voix = voix
                            $0.style = style
                            $0.langue = langue
                        }
                        fermer()
                    }
                }
            }
            .confirmationDialog("Effacer tout l'audio déjà produit ?", isPresented: $confirme, titleVisibility: .visible) {
                Button("Effacer et recommencer", role: .destructive) { seance.refaireLaNarration() }
            }
            .onAppear {
                titre = seance.livre.titre
                voix = seance.livre.voix
                style = seance.livre.style
                langue = seance.livre.langue
            }
        }
    }
}
