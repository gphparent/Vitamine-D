import Foundation
import Observation

/// La bibliotheque : un dossier par livre dans l'appareil, avec son PDF, son
/// texte, son audio et ses notes. Rien ne quitte le telephone, hormis les
/// pages et passages envoyes a Gemini.
@MainActor
@Observable
final class Magasin {

    private(set) var livres: [Livre] = []
    /// Avancement de la lecture des pages (OCR), par livre, de 0 a 1.
    var preparations: [UUID: Double] = [:]
    var erreurs: [UUID: String] = [:]

    nonisolated static var racine: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Livres", isDirectory: true)
    }

    nonisolated static func dossier(_ id: UUID) -> URL {
        racine.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    nonisolated static func pdf(_ id: UUID) -> URL { dossier(id).appendingPathComponent("document.pdf") }
    nonisolated static func audio(_ id: UUID) -> URL { dossier(id).appendingPathComponent("audio", isDirectory: true) }
    nonisolated static func voix(_ id: UUID) -> URL { dossier(id).appendingPathComponent("notes", isDirectory: true) }

    nonisolated static func passage(_ id: UUID, _ indice: Int) -> URL {
        audio(id).appendingPathComponent(String(format: "p-%05d.m4a", indice))
    }

    func charger() {
        let dossiers = (try? FileManager.default.contentsOfDirectory(
            at: Self.racine, includingPropertiesForKeys: nil)) ?? []
        livres = dossiers.compactMap { dossier in
            guard let donnees = try? Data(contentsOf: dossier.appendingPathComponent("livre.json")) else { return nil }
            return try? JSONDecoder().decode(Livre.self, from: donnees)
        }.sorted { $0.ajoute > $1.ajoute }
    }

    func enregistrer(_ livre: Livre) {
        if let i = livres.firstIndex(where: { $0.id == livre.id }) {
            livres[i] = livre
        } else {
            livres.insert(livre, at: 0)
        }
        let dossier = Self.dossier(livre.id)
        try? FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
        if let donnees = try? JSONEncoder().encode(livre) {
            try? donnees.write(to: dossier.appendingPathComponent("livre.json"), options: .atomic)
        }
    }

    func supprimer(_ livre: Livre) {
        livres.removeAll { $0.id == livre.id }
        try? FileManager.default.removeItem(at: Self.dossier(livre.id))
    }

    func livre(_ id: UUID) -> Livre? { livres.first { $0.id == id } }

    /// Le livre a reprendre : le dernier ecoute, sinon le dernier ajoute.
    var aReprendre: Livre? {
        let prets = livres.filter { $0.pret && $0.avancement < 0.999 }
        return prets.max { ($0.ecoute ?? .distantPast) < ($1.ecoute ?? .distantPast) }
    }

    /// Temps d'ecoute qu'il reste dans tous les livres entames ou a venir,
    /// hormis ceux sortis du plan.
    var resteAEcouter: Double {
        livres.filter { $0.pret && $0.horsPlan != true && $0.avancement < 0.999 }
            .reduce(0) { $0 + $1.resteEstime }
    }

    nonisolated static func lireTexte(_ id: UUID) -> TexteStocke? {
        guard let donnees = try? Data(contentsOf: dossier(id).appendingPathComponent("texte.json")) else { return nil }
        return try? JSONDecoder().decode(TexteStocke.self, from: donnees)
    }

    nonisolated static func ecrireTexte(_ texte: TexteStocke, _ id: UUID) {
        if let donnees = try? JSONEncoder().encode(texte) {
            try? donnees.write(to: dossier(id).appendingPathComponent("texte.json"), options: .atomic)
        }
    }
}
