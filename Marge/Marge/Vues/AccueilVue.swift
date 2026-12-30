import SwiftUI

/// L'anneau de l'objectif du jour.
struct Anneau: View {
    let part: Double
    var epaisseur: CGFloat = 8

    var body: some View {
        ZStack {
            Circle().stroke(Color.accentColor.opacity(0.18), lineWidth: epaisseur)
            Circle()
                .trim(from: 0, to: max(0.001, min(1, part)))
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: epaisseur, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.4), value: part)
        }
    }
}

/// En tete de la bibliotheque : ou j'en suis aujourd'hui, ma serie, ma semaine.
struct TableauDeBord: View {

    @Environment(Habitudes.self) private var habitudes

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                Anneau(part: habitudes.part)
                VStack(spacing: 0) {
                    Text("\(habitudes.minutes)")
                        .font(.title2.weight(.semibold).monospacedDigit())
                    Text("/ \(habitudes.journal.objectifMinutes) min")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 84, height: 84)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(habitudes.minutes) minutes écoutées sur \(habitudes.journal.objectifMinutes) aujourd'hui")

            VStack(alignment: .leading, spacing: 8) {
                Label(serie, systemImage: "flame.fill")
                    .font(.headline)
                    .foregroundStyle(habitudes.serie > 0 ? Color.accentColor : Color.secondary)
                Text(consigne)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    ForEach(Array(habitudes.semaine.enumerated()), id: \.offset) { _, jour in
                        VStack(spacing: 3) {
                            Anneau(part: jour.part, epaisseur: 3)
                                .frame(width: 18, height: 18)
                                .overlay {
                                    if jour.part >= 1 {
                                        Circle().fill(Color.accentColor).padding(4)
                                    }
                                }
                            Text(jour.jour.formatted(.dateTime.weekday(.narrow)))
                                .font(.system(size: 9))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .accessibilityHidden(true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
    }

    private var serie: String {
        switch habitudes.serie {
        case 0: "Pas encore de série"
        case 1: "1 jour"
        default: "\(habitudes.serie) jours d'affilée"
        }
    }

    private var consigne: String {
        if habitudes.reussi { return "Objectif du jour atteint. Le reste est en prime." }
        if habitudes.enSursis { return "Hier a sauté : \(habitudes.manque) min aujourd'hui, ou la série s'arrête." }
        if habitudes.serie > 0 { return "Encore \(habitudes.manque) min pour la prolonger." }
        return "\(habitudes.manque) min d'écoute pour commencer une série."
    }
}

/// Le plan d'echeance : ce qu'il reste a ecouter, en combien de jours, et ce
/// que cela demande chaque jour. Un chiffre qui vient du travail a rendre
/// porte mieux qu'un objectif choisi au hasard.
struct CartePlan: View {

    let reste: Double
    @Environment(Habitudes.self) private var habitudes

    var body: some View {
        if let echeance = habitudes.journal.echeance, let plan = habitudes.plan(reste: reste) {
            let objectif = habitudes.journal.objectifMinutes
            // L'objectif se regle par pas de cinq minutes.
            let conseille = min(180, max(5, (plan.minutes + 4) / 5 * 5))
            VStack(alignment: .leading, spacing: 6) {
                Label("Échéance le \(echeance.formatted(.dateTime.day().month(.wide)))", systemImage: "calendar")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                if reste < 60 {
                    Text("Tout est écouté.")
                } else {
                    Text("\(Duree.ronde(reste)) à écouter en \(plan.jours) jour\(plan.jours > 1 ? "s" : ""), soit \(plan.minutes) min par jour.")
                        .fixedSize(horizontal: false, vertical: true)
                    if plan.minutes > objectif {
                        Text("Ton objectif de \(objectif) min ne suffit pas.")
                            .font(.caption)
                            .foregroundStyle(.orange)
                        Button("Passer l'objectif à \(conseille) min") { habitudes.regler(objectif: conseille) }
                            .buttonStyle(.borderless)
                            .font(.callout)
                    } else {
                        Text("Ton objectif de \(objectif) min y suffit.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }
}

/// Reprendre d'un seul geste, la ou l'on s'est arrete.
struct CarteReprendre: View {

    let livre: Livre
    let reprendre: () -> Void

    var body: some View {
        Button(action: reprendre) {
            HStack(alignment: .center, spacing: 14) {
                Image(systemName: "play.fill")
                    .font(.title2)
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .background(Color.accentColor, in: Circle())
                VStack(alignment: .leading, spacing: 4) {
                    Text("Reprendre")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                    Text(livre.titre)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if let extrait = livre.extrait, !extrait.isEmpty {
                        Text("« \(extrait) »")
                            .font(.callout)
                            .italic()
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    ProgressView(value: min(1, max(0, livre.avancement)))
                        .padding(.top, 2)
                }
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Reprendre \(livre.titre)")
    }
}

/// Une ancienne note, tiree au sort chaque jour parmi toutes celles prises.
/// Plus on annote, plus cette case a de quoi surprendre — et revoir ses notes
/// a distance est ce qui les fixe.
struct CarteNote: View {

    let livre: Livre
    let note: Note
    let ouvrir: () -> Void
    @State private var citation = ""

    var body: some View {
        Button(action: ouvrir) {
            VStack(alignment: .leading, spacing: 6) {
                Label("Note retrouvée · \(note.date.formatted(.relative(presentation: .named)))",
                      systemImage: "sparkles")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                if !citation.isEmpty {
                    Text("« \(citation) »")
                        .font(.callout)
                        .italic()
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
                Text(note.texte)
                    .foregroundStyle(.primary)
                    .lineLimit(4)
                Text(livre.titre)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .multilineTextAlignment(.leading)
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
        .task(id: note.id) {
            let (id, plage) = (livre.id, note.plage)
            citation = await Task.detached {
                guard let stocke = Magasin.lireTexte(id) else { return "" }
                return TexteLivre(pages: stocke.pages.map { $0 ?? "" }).lisible(plage)
            }.value
        }
    }

    /// La note du jour : toujours la meme d'un bout a l'autre de la journee,
    /// une autre le lendemain. Les notes de moins d'un jour attendent leur tour.
    static func duJour(parmi livres: [Livre], maintenant: Date = Date()) -> (Livre, Note)? {
        let anciennes = livres.flatMap { livre in
            livre.notes.filter { maintenant.timeIntervalSince($0.date) > 86_400 }.map { (livre, $0) }
        }.sorted { $0.1.date < $1.1.date }
        guard !anciennes.isEmpty else { return nil }
        let jour = Int(maintenant.timeIntervalSince1970 / 86_400)
        return anciennes[(jour &* 2_654_435_761) % anciennes.count]
    }
}

/// Le bandeau d'une fete, en haut de l'ecran de lecture.
struct BandeauFete: View {
    let fete: Fete

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: fete.symbole)
                .font(.title2)
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(fete.titre).font(.headline)
                Text(fete.detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
        .padding(.horizontal)
        .accessibilityElement(children: .combine)
    }
}
