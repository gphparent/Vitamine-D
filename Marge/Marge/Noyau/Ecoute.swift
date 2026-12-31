import Foundation

/// Ce qui a reellement ete entendu d'un livre : des plages qui ne se
/// chevauchent pas, en ordre. L'unite est celle du livre — positions du texte
/// pour une narration, secondes pour un enregistrement.
struct Plages: Codable, Equatable {

    /// Debut, fin, debut, fin… en ordre croissant.
    private(set) var bornes: [Double] = []

    init() {}

    init(_ plage: Range<Double>) { ajouter(plage) }

    var total: Double {
        stride(from: 0, to: bornes.count - 1, by: 2).reduce(0.0) { $0 + bornes[$1 + 1] - bornes[$1] }
    }

    /// Ajoute une plage et la soude a ses voisines. Un trou plus petit que la
    /// tolerance (un blanc entre deux passages, une demi-seconde perdue a la
    /// pause) est comble ; une plage qui commence aussi pres du debut part de
    /// zero.
    mutating func ajouter(_ plage: Range<Double>, tolerance: Double = 0) {
        guard plage.upperBound > plage.lowerBound else { return }
        var debut = plage.lowerBound <= tolerance ? 0 : plage.lowerBound
        var fin = plage.upperBound
        var gardees: [Double] = []
        var placee = false
        for i in stride(from: 0, to: bornes.count - 1, by: 2) {
            let a = bornes[i], b = bornes[i + 1]
            if b < debut - tolerance {
                gardees += [a, b]
            } else if a > fin + tolerance {
                if !placee {
                    gardees += [debut, fin]
                    placee = true
                }
                gardees += [a, b]
            } else {
                debut = min(debut, a)
                fin = max(fin, b)
            }
        }
        if !placee { gardees += [debut, fin] }
        bornes = gardees
    }

    mutating func retirer(_ plage: Range<Double>) {
        var gardees: [Double] = []
        for i in stride(from: 0, to: bornes.count - 1, by: 2) {
            let a = bornes[i], b = bornes[i + 1]
            if a < plage.lowerBound { gardees += [a, min(b, plage.lowerBound)] }
            if b > plage.upperBound { gardees += [max(a, plage.upperBound), b] }
        }
        bornes = gardees
    }

    /// Ce qui a ete entendu a l'interieur de cette plage.
    func couvert(dans plage: Range<Double>) -> Double {
        var somme = 0.0
        for i in stride(from: 0, to: bornes.count - 1, by: 2) {
            somme += max(0, min(bornes[i + 1], plage.upperBound) - max(bornes[i], plage.lowerBound))
        }
        return somme
    }

    /// La part de cette plage qui a ete entendue, de 0 a 1.
    func part(de plage: Range<Double>) -> Double {
        let longueur = plage.upperBound - plage.lowerBound
        return longueur > 0 ? min(1, couvert(dans: plage) / longueur) : 0
    }
}
