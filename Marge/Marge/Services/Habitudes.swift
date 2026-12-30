import Foundation
import Observation
import UIKit
import UserNotifications

/// Un moment a marquer : objectif du jour atteint, quart de livre franchi.
struct Fete: Identifiable, Equatable {
    let id = UUID()
    var symbole: String
    var titre: String
    var detail: String
}

/// Ce qui ramene vers le livre, jour apres jour : le journal d'ecoute, les
/// fetes, et les rappels. Tout sert un seul but — ecouter un peu chaque jour
/// et finir ses livres — et rien ne relance indefiniment : apres trois jours
/// sans ouvrir l'appli, les rappels se taisent.
@MainActor
@Observable
final class Habitudes {

    enum Reglage {
        static let rappel = "rappelActif"
        static let minute = "rappelMinute"          // minutes depuis minuit
    }

    private(set) var journal: Journal
    var fete: Fete?
    /// De quoi ecrire un rappel qui donne envie : ou l'on s'est arrete.
    @ObservationIgnored private var amorce: (titre: String, extrait: String)?
    @ObservationIgnored private var nonSauve = 0.0
    @ObservationIgnored private let calendrier = Calendar.current

    private static var fichier: URL {
        Magasin.racine.deletingLastPathComponent().appendingPathComponent("journal.json")
    }

    init() {
        let donnees = try? Data(contentsOf: Self.fichier)
        journal = donnees.flatMap { try? JSONDecoder().decode(Journal.self, from: $0) } ?? Journal()
    }

    func sauver() {
        nonSauve = 0
        try? FileManager.default.createDirectory(at: Self.fichier.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        if let donnees = try? JSONEncoder().encode(journal) {
            try? donnees.write(to: Self.fichier, options: .atomic)
        }
    }

    // MARK: - Lecture du journal

    var serie: Int { journal.serie(au: Date(), calendrier) }
    var enSursis: Bool { journal.enSursis(au: Date(), calendrier) }
    var part: Double { journal.part(Date(), calendrier) }
    var reussi: Bool { journal.reussi(Date(), calendrier) }
    var minutes: Int { Int(journal.jour(Date(), calendrier).secondes / 60) }
    var semaine: [(jour: Date, part: Double)] { journal.semaine(au: Date(), calendrier) }

    /// Minutes qui manquent a l'objectif du jour.
    var manque: Int {
        max(0, Int(((journal.objectif - journal.jour(Date(), calendrier).secondes) / 60).rounded(.up)))
    }

    /// La date ou un livre sera fini, au rythme des sept derniers jours.
    func fin(reste secondes: Double) -> Date? {
        guard secondes > 60 else { return nil }
        let jours = journal.joursPourFinir(reste: secondes, au: Date(), calendrier)
        return calendrier.date(byAdding: .day, value: jours, to: Date())
    }

    // MARK: - Ecriture

    func regler(objectif minutes: Int) {
        journal.objectifMinutes = minutes
        sauver()
        planifier()
    }

    func regler(echeance: Date?) {
        journal.echeance = echeance
        sauver()
    }

    /// Le plan d'echeance pour ce qu'il reste a ecouter.
    func plan(reste secondes: Double) -> (jours: Int, minutes: Int)? {
        journal.plan(reste: secondes, au: Date(), calendrier)
    }

    /// Appele par le lecteur, deux fois par seconde pendant l'ecoute.
    func ecouter(_ secondes: Double) {
        let franchi = journal.ecouter(secondes, le: Date(), calendrier)
        nonSauve += secondes
        if franchi {
            let serie = self.serie
            feter(Fete(symbole: "flame.fill", titre: "Objectif du jour atteint",
                       detail: serie > 1 ? "Série de \(serie) jours." : "Une série commence."))
            sauver()
            planifier()
        } else if nonSauve >= 30 {
            sauver()
        }
    }

    func noter() {
        journal.noter(le: Date(), calendrier)
        sauver()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    func feter(_ fete: Fete) {
        self.fete = fete
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        Task {
            try? await Task.sleep(nanoseconds: 4_500_000_000)
            if self.fete?.id == fete.id { self.fete = nil }
        }
    }

    func retenir(titre: String, extrait: String) {
        amorce = extrait.isEmpty ? nil : (titre, extrait)
    }

    // MARK: - Rappels

    static var rappelActif: Bool { UserDefaults.standard.bool(forKey: Reglage.rappel) }

    static var rappelMinute: Int {
        UserDefaults.standard.object(forKey: Reglage.minute) as? Int ?? 19 * 60 + 30
    }

    static func demanderLesRappels() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Reecrit les rappels des trois prochains jours. Celui d'aujourd'hui
    /// saute si l'objectif est deja atteint. Chacun dit quelque chose du livre
    /// plutot que « reviens » : la phrase ou l'on s'est arrete, la serie en
    /// jeu, puis une ancienne note.
    func planifier(noteAncienne: String? = nil) {
        let centre = UNUserNotificationCenter.current()
        let identifiants = (0..<3).map { "rappel-\($0)" }
        centre.removePendingNotificationRequests(withIdentifiers: identifiants)
        guard Self.rappelActif else { return }

        let maintenant = Date()
        let serie = self.serie
        for decalage in 0..<3 {
            guard let jour = calendrier.date(byAdding: .day, value: decalage, to: maintenant),
                  let moment = calendrier.date(bySettingHour: Self.rappelMinute / 60,
                                               minute: Self.rappelMinute % 60, second: 0, of: jour),
                  moment > maintenant.addingTimeInterval(60) else { continue }
            if decalage == 0, reussi { continue }

            let contenu = UNMutableNotificationContent()
            contenu.sound = .default
            let titre = amorce?.titre ?? "Marge"
            let extrait = amorce.map { "« \($0.extrait) »" }
            switch decalage {
            case 0:
                contenu.title = serie > 0 ? "\(manque) min pour garder ta série de \(serie) jours" : titre
                contenu.body = extrait.map { "Tu t'es arrêté ici : \($0)" } ?? "\(manque) min d'écoute pour l'objectif du jour."
            case 1:
                let enJeu = reussi ? serie : 0
                contenu.title = enJeu > 0 ? "Série de \(enJeu) jours en jeu" : titre
                contenu.body = extrait.map { "La suite t'attend : \($0)" } ?? "\(journal.objectifMinutes) min d'écoute aujourd'hui ?"
            default:
                contenu.title = titre
                contenu.body = noteAncienne.map { "Tu notais : « \($0) »" }
                    ?? extrait.map { "Tu en étais là : \($0)" } ?? "Ton livre t'attend."
            }
            let quand = calendrier.dateComponents([.year, .month, .day, .hour, .minute], from: moment)
            centre.add(UNNotificationRequest(
                identifier: identifiants[decalage], content: contenu,
                trigger: UNCalendarNotificationTrigger(dateMatching: quand, repeats: false)))
        }
    }
}
