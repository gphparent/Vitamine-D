import SwiftUI

struct BibliothequeView: View {

    @Environment(Appli.self) private var appli
    @Environment(Magasin.self) private var magasin
    @Environment(Habitudes.self) private var habitudes
    @Environment(\.scenePhase) private var phase
    @State private var chemin: [UUID] = []
    @State private var importe = false
    @State private var importeEnLot = false
    @State private var regle = false
    @State private var aSupprimer: Livre?

    var body: some View {
        NavigationStack(path: $chemin) {
            Group {
                if magasin.livres.isEmpty {
                    ContentUnavailableView {
                        Label("Aucun livre", systemImage: "books.vertical")
                    } description: {
                        Text("Ajoute un PDF ou un texte : Marge le lit, le met en voix et garde tes notes dictées à l'endroit exact du texte.")
                    } actions: {
                        Button("Ajouter un livre") { importe = true }
                            .buttonStyle(.borderedProminent)
                        Button("Importer plusieurs livres") { importeEnLot = true }
                    }
                } else {
                    List {
                        Section {
                            TableauDeBord()
                            if let dernier {
                                CarteReprendre(livre: dernier) {
                                    // Un seul geste : le livre s'ouvre et la voix reprend.
                                    appli.ouvrir(dernier.id)?.jouer()
                                    chemin = [dernier.id]
                                }
                            }
                        }
                        if let retrouvee = CarteNote.duJour(parmi: magasin.livres) {
                            Section {
                                CarteNote(livre: retrouvee.0, note: retrouvee.1) { chemin = [retrouvee.0.id] }
                            }
                        }
                        Section("Mes livres") {
                            ForEach(magasin.livres) { livre in
                                rangee(livre)
                                    .swipeActions {
                                        Button("Supprimer", role: .destructive) { aSupprimer = livre }
                                    }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Marge")
            .navigationDestination(for: UUID.self) { LivreView(id: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { regle = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Réglages")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { importe = true } label: { Label("Ajouter un livre", systemImage: "doc.badge.plus") }
                        Button { importeEnLot = true } label: {
                            Label("Importer plusieurs livres", systemImage: "square.stack.3d.up")
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Ajouter des livres")
                }
            }
            .sheet(isPresented: $importe) { ImportView() }
            .sheet(isPresented: $importeEnLot) { ImportGroupeView() }
            .sheet(isPresented: $regle) { ReglagesView() }
            .confirmationDialog("Supprimer ce livre, son audio et ses notes ?",
                                isPresented: Binding(get: { aSupprimer != nil }, set: { if !$0 { aSupprimer = nil } }),
                                titleVisibility: .visible) {
                Button("Supprimer", role: .destructive) {
                    if let aSupprimer { appli.supprimer(aSupprimer) }
                    aSupprimer = nil
                }
            }
            .onChange(of: phase) { _, nouvelle in
                // A chaque retour dans l'appli, les rappels sont recalcules.
                if nouvelle == .active { planifier() }
            }
            .task {
                magasin.charger()
                planifier()
                // Reprend la lecture des pages restee en plan.
                for livre in magasin.livres where !livre.pret {
                    await Preparation.terminer(livre.id, dans: magasin)
                }
            }
        }
    }

    /// Le livre a reprendre : le dernier ecoute, sinon le dernier ajoute.
    private var dernier: Livre? {
        let prets = magasin.livres.filter { $0.pret && $0.avancement < 0.999 }
        return prets.max { ($0.ecoute ?? .distantPast) < ($1.ecoute ?? .distantPast) }
    }

    private func planifier() {
        if let dernier, let extrait = dernier.extrait {
            habitudes.retenir(titre: dernier.titre, extrait: extrait)
        }
        habitudes.planifier(noteAncienne: CarteNote.duJour(parmi: magasin.livres)?.1.texte)
    }

    @ViewBuilder
    private func rangee(_ livre: Livre) -> some View {
        let contenu = VStack(alignment: .leading, spacing: 6) {
            Text(livre.titre).font(.headline)
            if livre.pret {
                ProgressView(value: min(1, max(0, livre.avancement)))
                HStack {
                    Label(livre.mode == .narration ? "Voix Gemini" : "Enregistrement",
                          systemImage: livre.mode == .narration ? "waveform" : "headphones")
                    Spacer()
                    Text("\(Int(livre.avancement * 100)) % · \(livre.notes.count) note\(livre.notes.count > 1 ? "s" : "")")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            } else if let avancement = magasin.preparations[livre.id] {
                ProgressView(value: avancement)
                Text("Lecture des pages… \(Int(avancement * 100)) %")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Button("Reprendre la lecture des pages") {
                    Task { await Preparation.terminer(livre.id, dans: magasin) }
                }
                .font(.caption)
            }
            if let erreur = magasin.erreurs[livre.id] {
                Text(erreur).font(.caption).foregroundStyle(.orange)
            }
        }
        if livre.pret {
            NavigationLink(value: livre.id) { contenu }
        } else {
            contenu
        }
    }
}
