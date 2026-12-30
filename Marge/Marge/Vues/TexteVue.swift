import SwiftUI

/// Le texte du livre, passage par passage : la phrase en cours est surlignee,
/// les phrases annotees sont soulignees et leurs notes suivent le passage.
struct TexteVue: View {

    let seance: Seance
    let ouvrir: (Note) -> Void
    @State private var suit = true
    @State private var touche: Int?
    /// Le passage ou l'on pose un repere, et le titre qu'on lui donne.
    @State private var aNommer: Int?
    @State private var nom = ""

    var body: some View {
        let courant = seance.passageCourant
        ScrollViewReader { defilement in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(seance.passages.indices, id: \.self) { indice in
                        let passage = seance.passages[indice]
                        Passage(
                            texte: seance.texte,
                            phrases: phrases(du: passage),
                            page: page(indice),
                            titres: seance.chapitres.filter { passage.contains($0.debut) },
                            courante: indice == courant ? seance.phraseCourante : nil,
                            notes: seance.notes(du: passage),
                            toucher: { touche = indice },
                            ouvrir: ouvrir
                        )
                        .equatable()
                        .id(indice)
                    }
                }
                .padding()
            }
            .simultaneousGesture(DragGesture(minimumDistance: 12).onChanged { _ in suit = false })
            .overlay(alignment: .bottomTrailing) {
                if !suit {
                    Button {
                        suit = true
                        withAnimation { defilement.scrollTo(courant, anchor: .top) }
                    } label: {
                        Label("Suivre la lecture", systemImage: "location.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .padding()
                }
            }
            .onAppear { defilement.scrollTo(courant, anchor: .top) }
            .onChange(of: courant) { _, nouveau in
                if suit { withAnimation { defilement.scrollTo(nouveau, anchor: .top) } }
            }
            .onChange(of: seance.sauts) { _, _ in
                // On vient de choisir un endroit (sommaire, note) : le texte y va.
                suit = true
                defilement.scrollTo(seance.passageCourant, anchor: .top)
            }
        }
        .confirmationDialog("Ce passage", isPresented: Binding(get: { touche != nil }, set: { if !$0 { touche = nil } })) {
            if let touche, seance.passages.indices.contains(touche) {
                let passage = seance.passages[touche]
                Button("Reprendre la lecture ici") {
                    suit = true
                    seance.aller(auTexte: passage.lowerBound)
                }
                if seance.livre.mode == .enregistrement {
                    Button("Le narrateur est ici") {
                        suit = true
                        seance.recaler(sur: passage.lowerBound + passage.count / 2)
                    }
                }
                Button("Commencer une section ici") {
                    nom = ""
                    aNommer = touche
                }
            }
        }
        .alert("Nouvelle section", isPresented: Binding(get: { aNommer != nil }, set: { if !$0 { aNommer = nil } })) {
            TextField("Titre", text: $nom)
            Button("Ajouter") {
                if let aNommer, seance.passages.indices.contains(aNommer) {
                    seance.ajouterChapitre(nom, a: seance.passages[aNommer].lowerBound)
                }
                aNommer = nil
            }
            Button("Annuler", role: .cancel) { aNommer = nil }
        } message: {
            Text("Elle paraîtra dans le sommaire et en tête de ce passage.")
        }
    }

    private func phrases(du passage: Range<Int>) -> [Range<Int>] {
        var liste: [Range<Int>] = []
        var i = TexteLivre.indice(dans: seance.phrases, de: passage.lowerBound)
        while i < seance.phrases.count, seance.phrases[i].lowerBound < passage.upperBound {
            if seance.phrases[i].lowerBound >= passage.lowerBound { liste.append(seance.phrases[i]) }
            i += 1
        }
        return liste
    }

    /// Le numero de page, affiche seulement au premier passage de chaque page.
    private func page(_ indice: Int) -> Int? {
        guard seance.livre.aDesPages else { return nil }
        let page = seance.texte.page(de: seance.passages[indice].lowerBound)
        if indice > 0, seance.texte.page(de: seance.passages[indice - 1].lowerBound) == page { return nil }
        return page + 1
    }
}

private struct Passage: View, Equatable {

    let texte: TexteLivre
    let phrases: [Range<Int>]
    let page: Int?
    /// Les titres qui tombent dans ce passage.
    let titres: [Chapitre]
    let courante: Range<Int>?
    let notes: [Note]
    let toucher: () -> Void
    let ouvrir: (Note) -> Void

    nonisolated static func == (a: Passage, b: Passage) -> Bool {
        a.phrases == b.phrases && a.page == b.page && a.titres == b.titres
            && a.courante == b.courante && a.notes == b.notes
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let page {
                Text("Page \(page)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            Text(contenu)
                .font(.body)
                .lineSpacing(5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture(perform: toucher)

            ForEach(notes) { note in
                Button { ouvrir(note) } label: {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: note.approximative ? "mic.badge.xmark" : "mic.fill")
                            .foregroundStyle(Color.accentColor)
                        Text(note.texte)
                            .font(.callout)
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .padding(10)
                    .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var contenu: AttributedString {
        var resultat = AttributedString()
        var dansUnTitre = false
        for phrase in phrases {
            // Un repere pose a la main n'est pas dans le texte : on l'ecrit
            // au-dessus de la phrase qu'il introduit.
            if let pose = titres.first(where: { $0.manuel && $0.debut == phrase.lowerBound }) {
                var etiquette = AttributedString((resultat.characters.isEmpty ? "" : "\n\n") + pose.titre + "\n")
                etiquette.swiftUI.font = Font.title3.weight(.semibold)
                resultat += etiquette
                dansUnTitre = false
            }
            let lisible = texte.lisible(phrase)
            let titre = titres.first { !$0.manuel && $0.debut <= phrase.lowerBound && phrase.lowerBound < $0.fin }
            var morceau: AttributedString
            if let titre {
                // Le titre se detache du texte courant, sur sa propre ligne.
                let avant = dansUnTitre ? " " : (resultat.characters.isEmpty ? "" : "\n\n")
                morceau = AttributedString(avant + lisible)
                morceau.swiftUI.font = titre.niveau == 1 ? Font.title3.weight(.semibold) : Font.headline
                dansUnTitre = true
            } else {
                if dansUnTitre { resultat += AttributedString("\n") }
                dansUnTitre = false
                morceau = AttributedString(lisible + " ")
            }
            if phrase == courante {
                morceau.swiftUI.backgroundColor = Color.yellow.opacity(0.35)
            }
            if notes.contains(where: { $0.debut == phrase.lowerBound }) {
                morceau.swiftUI.underlineStyle = Text.LineStyle(pattern: .solid, color: .accentColor)
            }
            resultat += morceau
        }
        return resultat
    }
}
