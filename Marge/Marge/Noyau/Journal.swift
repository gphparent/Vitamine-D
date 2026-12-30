import Foundation

/// Le journal d'ecoute : combien de temps chaque jour, combien de notes. Tout
/// ce qui entretient l'habitude s'en deduit — l'objectif du jour, la serie, la
/// semaine, la date ou le livre sera fini.
struct Journal: Codable, Equatable {

    struct Jour: Codable, Equatable {
        var secondes: Double = 0
        var notes = 0
    }

    /// Par jour, sous la forme « 2026-12-29 ».
    var jours: [String: Jour] = [:]
    var objectifMinutes = 20
    /// La date pour laquelle tout doit etre ecoute (un travail a remettre).
    var echeance: Date?

    var objectif: Double { Double(max(1, objectifMinutes)) * 60 }

    static func cle(_ date: Date, _ calendrier: Calendar) -> String {
        let c = calendrier.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    func jour(_ date: Date, _ calendrier: Calendar) -> Jour {
        jours[Self.cle(date, calendrier)] ?? Jour()
    }

    func reussi(_ date: Date, _ calendrier: Calendar) -> Bool {
        jour(date, calendrier).secondes >= objectif
    }

    /// Part de l'objectif du jour deja ecoutee, de 0 a 1.
    func part(_ date: Date, _ calendrier: Calendar) -> Double {
        min(1, jour(date, calendrier).secondes / objectif)
    }

    /// Ajoute du temps d'ecoute. Rend vrai a l'instant ou l'objectif du jour
    /// est franchi, pour le feter une seule fois.
    @discardableResult
    mutating func ecouter(_ secondes: Double, le date: Date, _ calendrier: Calendar) -> Bool {
        let cle = Self.cle(date, calendrier)
        let avant = jours[cle, default: Jour()].secondes
        jours[cle, default: Jour()].secondes = avant + max(0, secondes)
        return avant < objectif && avant + secondes >= objectif
    }

    mutating func noter(le date: Date, _ calendrier: Calendar) {
        jours[Self.cle(date, calendrier), default: Jour()].notes += 1
    }

    private func veille(_ date: Date, _ calendrier: Calendar) -> Date {
        calendrier.date(byAdding: .day, value: -1, to: date) ?? date.addingTimeInterval(-86_400)
    }

    /// Nombre de jours reussis d'affilee. Aujourd'hui ne casse rien tant qu'il
    /// n'est pas fini ; et un jour manque est pardonne par tranche de sept
    /// jours, pourvu que la veille ait ete reussie : une serie qui meurt au
    /// premier empechement decourage plus qu'elle n'entraine.
    func serie(au date: Date, _ calendrier: Calendar) -> Int {
        var jour = reussi(date, calendrier) ? date : veille(date, calendrier)
        var compte = 0
        var depuisLaGrace = 7
        for _ in 0..<3650 {
            if reussi(jour, calendrier) {
                compte += 1
                depuisLaGrace += 1
            } else if depuisLaGrace >= 7, reussi(veille(jour, calendrier), calendrier) {
                depuisLaGrace = 0
            } else {
                break
            }
            jour = veille(jour, calendrier)
        }
        return compte
    }

    /// Vrai quand la serie ne tient aujourd'hui que par le jour de grace :
    /// hier a ete manque, il faut ecouter aujourd'hui pour la garder.
    func enSursis(au date: Date, _ calendrier: Calendar) -> Bool {
        let hier = veille(date, calendrier)
        return !reussi(date, calendrier) && !reussi(hier, calendrier) && serie(au: date, calendrier) > 0
    }

    /// Les sept derniers jours, du plus ancien a aujourd'hui.
    func semaine(au date: Date, _ calendrier: Calendar) -> [(jour: Date, part: Double)] {
        (0..<7).reversed().map { recul in
            let jour = calendrier.date(byAdding: .day, value: -recul, to: date) ?? date
            return (jour, part(jour, calendrier))
        }
    }

    /// Secondes ecoutees par jour, en moyenne sur les sept derniers jours.
    func rythme(au date: Date, _ calendrier: Calendar) -> Double {
        semaine(au: date, calendrier).reduce(0) { $0 + self.jour($1.jour, calendrier).secondes } / 7
    }

    /// Dans combien de jours un livre sera fini, au rythme de la semaine (ou,
    /// faute d'ecoute recente, a celui de l'objectif).
    func joursPourFinir(reste secondes: Double, au date: Date, _ calendrier: Calendar) -> Int {
        let rythme = rythme(au: date, calendrier)
        let parJour = rythme >= 60 ? rythme : objectif
        return max(0, Int((max(0, secondes) / parJour).rounded(.up)))
    }

    var total: Double { jours.values.reduce(0) { $0 + $1.secondes } }

    /// Ce qu'il faut ecouter chaque jour pour finir avant l'echeance : les
    /// jours qui restent (aujourd'hui compris, le jour de l'echeance exclu)
    /// et les minutes par jour. Rien sans echeance.
    func plan(reste secondes: Double, au date: Date, _ calendrier: Calendar) -> (jours: Int, minutes: Int)? {
        guard let echeance else { return nil }
        let ecart = calendrier.dateComponents(
            [.day], from: calendrier.startOfDay(for: date), to: calendrier.startOfDay(for: echeance)).day ?? 0
        let jours = max(1, ecart)
        return (jours, Int((max(0, secondes) / 60 / Double(jours)).rounded(.up)))
    }

    /// Le quart du livre que l'on vient de franchir (1 a 4), ou rien.
    static func palier(avant: Int, avancement: Double) -> Int? {
        let atteint = min(4, Int((avancement + 0.0005) * 4))
        return atteint > avant ? atteint : nil
    }
}
