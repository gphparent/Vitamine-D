import SwiftUI

struct LivreView: View {

    let id: UUID
    @Environment(Appli.self) private var appli
    @State private var seance: Seance?

    var body: some View {
        Group {
            if let seance {
                Lecture(seance: seance)
            } else {
                ContentUnavailableView("Livre introuvable", systemImage: "questionmark.folder")
            }
        }
        .onAppear { seance = appli.ouvrir(id) }
    }
}

/// Un fichier a partager, presente dans la feuille de partage du systeme.
private struct Partage: Identifiable {
    let id = UUID()
    let url: URL
}

private struct FeuilleDePartage: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controleur: UIActivityViewController, context: Context) {}
}

private struct Lecture: View {

    enum Onglet: String, CaseIterable {
        case texte = "Texte", pdf = "PDF", notes = "Notes"
    }

    let seance: Seance
    @Environment(Habitudes.self) private var habitudes
    @State private var onglet = Onglet.texte
    /// Le passage a montrer dans le PDF a la place de la lecture en cours.
    @State private var montre: Range<Int>?
    @State private var ouverte: Note?
    @State private var regle = false
    @State private var sommaire = false
    @State private var partage: Partage?
    @State private var echec: String?

    var body: some View {
        VStack(spacing: 0) {
            Picker("Vue", selection: $onglet) {
                ForEach(Onglet.allCases.filter { $0 != .pdf || seance.livre.aDesPages }, id: \.self) {
                    Text($0.rawValue).tag($0)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.vertical, 8)

            switch onglet {
            case .texte:
                TexteVue(seance: seance, ouvrir: { ouverte = $0 })
            case .pdf:
                ZStack(alignment: .bottom) {
                    PDFVue(livre: seance.livre, texte: seance.texte, natives: seance.natives,
                           cible: montre ?? seance.phraseCourante)
                    if montre != nil {
                        Button("Revenir à la lecture") { montre = nil }
                            .buttonStyle(.borderedProminent)
                            .padding(.bottom, 10)
                    }
                }
            case .notes:
                NotesVue(seance: seance, ouvrir: { ouverte = $0 })
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            BarreLecture(seance: seance, sommaire: { sommaire = true })
        }
        .overlay(alignment: .top) {
            if let fete = habitudes.fete {
                BandeauFete(fete: fete)
                    .padding(.top, 52)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.45), value: habitudes.fete)
        .navigationTitle(seance.livre.titre)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { sommaire = true } label: { Image(systemName: "list.bullet.indent") }
                    .accessibilityLabel("Sommaire")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Menu {
                        Button("5 minutes") { seance.arreter(dans: 5) }
                        Button("15 minutes") { seance.arreter(dans: 15) }
                        Button("30 minutes") { seance.arreter(dans: 30) }
                        if seance.chapitreCourant != nil {
                            Button("À la fin de la section") { seance.arreterEnFinDeChapitre() }
                        }
                        if seance.arretLe != nil || seance.arretAuTexte != nil {
                            Divider()
                            Button("Annuler la minuterie", role: .destructive) { seance.arreter(dans: nil) }
                        }
                    } label: {
                        Label("Écouter, puis s'arrêter", systemImage: "timer")
                    }
                    Divider()
                    if seance.livre.aDesPages {
                        Button { exporterPDF() } label: { Label("Exporter le PDF annoté", systemImage: "doc.richtext") }
                    }
                    Button { exporterMarkdown() } label: { Label("Exporter les notes (Markdown)", systemImage: "doc.plaintext") }
                    Divider()
                    Button { regle = true } label: { Label("Réglages du livre", systemImage: "slider.horizontal.3") }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("Actions")
            }
        }
        .sheet(item: Binding(get: { seance.brouillon }, set: { _ in })) { brouillon in
            PriseDeNoteView(seance: seance, brouillon: brouillon)
                .presentationDetents([.medium, .large])
                .interactiveDismissDisabled()
        }
        .sheet(item: $ouverte) { note in
            NoteView(seance: seance, id: note.id) { plage in
                ouverte = nil
                montre = plage
                onglet = .pdf
            }
        }
        .sheet(isPresented: $regle) { ReglagesLivreView(seance: seance) }
        .sheet(isPresented: $sommaire) { SommaireVue(seance: seance) }
        .sheet(item: $partage) { FeuilleDePartage(url: $0.url) }
        .alert("Export impossible", isPresented: Binding(get: { echec != nil }, set: { if !$0 { echec = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(echec ?? "")
        }
        .onDisappear { seance.sauver() }
    }

    private func exporterPDF() {
        if let url = Annotations.exporter(livre: seance.livre, texte: seance.texte, natives: seance.natives) {
            partage = Partage(url: url)
        } else {
            echec = "Le PDF annoté n'a pas pu être écrit."
        }
    }

    private func exporterMarkdown() {
        if let url = Annotations.exporterMarkdown(livre: seance.livre, texte: seance.texte) {
            partage = Partage(url: url)
        } else {
            echec = "Le fichier de notes n'a pas pu être écrit."
        }
    }
}

/// Les commandes de lecture, et le micro.
private struct BarreLecture: View {

    let seance: Seance
    let sommaire: () -> Void
    @Environment(Habitudes.self) private var habitudes
    private static let vitesses: [Float] = [0.8, 1, 1.15, 1.25, 1.5, 1.75, 2]

    /// L'objectif du jour, la serie, et la date ou le livre sera fini a ce
    /// rythme : de quoi voir que chaque minute compte.
    private var habitude: some View {
        HStack(spacing: 10) {
            Anneau(part: habitudes.part, epaisseur: 3)
                .frame(width: 16, height: 16)
            Text(habitudes.reussi ? "Objectif atteint" : "\(habitudes.minutes) / \(habitudes.journal.objectifMinutes) min")
            if habitudes.serie > 0 {
                Label("\(habitudes.serie) j", systemImage: "flame.fill")
                    .foregroundStyle(Color.accentColor)
            }
            Spacer()
            if let fin = habitudes.fin(reste: seance.reste) {
                Text("Reste \(Duree.texte(seance.reste)) · fini vers le \(fin.formatted(.dateTime.day().month(.abbreviated)))")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }

    /// Le titre sous lequel on se trouve ; le toucher ouvre le sommaire.
    @ViewBuilder
    private var section: some View {
        if let courant = seance.chapitreCourant {
            Button(action: sommaire) {
                HStack(spacing: 6) {
                    Image(systemName: "list.bullet.indent")
                    Text(seance.chapitres[courant].titre)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    if let minuterie {
                        Label(minuterie, systemImage: "timer")
                    } else {
                        Text("\(courant + 1) sur \(seance.chapitres.count)")
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.caption.weight(.semibold))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Sommaire. Section en cours : \(seance.chapitres[courant].titre)")
        } else if let minuterie {
            Label(minuterie, systemImage: "timer")
                .font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    /// « arrêt dans 4 min », ou « arrêt en fin de section ».
    private var minuterie: String? {
        if let arret = seance.arretLe {
            return "arrêt dans \(max(1, Int((arret.timeIntervalSinceNow / 60).rounded(.up)))) min"
        }
        return seance.arretAuTexte != nil ? "arrêt en fin de section" : nil
    }

    var body: some View {
        VStack(spacing: 8) {
            section
            habitude
            ProgressView(value: min(1, max(0, avancement)))
            HStack {
                if seance.livre.aDesPages {
                    Text("Page \(seance.pageCourante + 1) sur \(seance.livre.nombrePages)")
                }
                Spacer()
                Text(etat)
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            if let erreur = seance.erreur {
                Text(erreur)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack {
                Menu {
                    ForEach(Self.vitesses, id: \.self) { vitesse in
                        Button {
                            seance.regler(vitesse: vitesse)
                        } label: {
                            if vitesse == seance.livre.vitesse {
                                Label(libelle(vitesse), systemImage: "checkmark")
                            } else {
                                Text(libelle(vitesse))
                            }
                        }
                    }
                } label: {
                    Text(libelle(seance.livre.vitesse))
                        .font(.subheadline.monospacedDigit())
                        .frame(width: 52, height: 44)
                }
                .accessibilityLabel("Vitesse")

                Spacer()
                Button { seance.sauter(-30) } label: { Image(systemName: "gobackward.30").font(.title2) }
                    .frame(width: 48, height: 48)
                    .accessibilityLabel("Reculer de 30 secondes")
                Button { seance.basculer() } label: {
                    ZStack {
                        if seance.enAttente {
                            ProgressView()
                        } else {
                            Image(systemName: seance.enLecture ? "pause.fill" : "play.fill").font(.largeTitle)
                        }
                    }
                    .frame(width: 60, height: 52)
                }
                .accessibilityLabel(seance.enLecture ? "Pause" : "Lecture")
                Button { seance.sauter(30) } label: { Image(systemName: "goforward.30").font(.title2) }
                    .frame(width: 48, height: 48)
                    .accessibilityLabel("Avancer de 30 secondes")
                Spacer()

                Button { seance.commencerNote(auClavier: true) } label: {
                    Image(systemName: "square.and.pencil").font(.title3)
                }
                .frame(width: 44, height: 48)
                .accessibilityLabel("Écrire une note")

                Button { seance.commencerNote() } label: {
                    Image(systemName: "mic.fill")
                        .font(.title2)
                        .foregroundStyle(.white)
                        .frame(width: 52, height: 52)
                        .background(Color.accentColor, in: Circle())
                }
                .accessibilityLabel("Dicter une note")
            }
        }
        .padding(.horizontal)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .background(.bar)
    }

    private var avancement: Double {
        seance.livre.mode == .narration && seance.texte.longueur > 0
            ? Double(seance.position) / Double(seance.texte.longueur)
            : seance.livre.avancement
    }

    private var etat: String {
        if seance.enAttente { return "Mise en voix du passage…" }
        switch seance.livre.mode {
        case .narration:
            return seance.enGeneration.isEmpty ? "\(Int(avancement * 100)) %" : "\(Int(avancement * 100)) % · mise en voix…"
        case .enregistrement:
            return "\(Duree.texte(seance.livre.tempsGlobal)) / \(Duree.texte(seance.livre.dureeTotale))"
        }
    }

    private func libelle(_ vitesse: Float) -> String {
        (vitesse == vitesse.rounded() ? String(format: "%.0f", vitesse) : String(format: "%g", vitesse)) + "×"
    }
}
