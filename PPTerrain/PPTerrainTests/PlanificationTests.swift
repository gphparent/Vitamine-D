import XCTest
@testable import PPTerrain

final class PlanificationTests: XCTestCase {

    private func date(_ texte: String) -> Date {
        let f = ISO8601DateFormatter()
        return f.date(from: texte)!
    }

    private func seance(_ id: Int, _ debut: String, _ fin: String, ville: String, statut: String = "confirmee") -> RendezVous {
        let json = """
        {"id": \(id), "statut": "\(statut)", "debut": "\(debut)", "fin": "\(fin)", "adresse": "1 rue A", "unite": null, "ville": "\(ville)",
         "latitude": null, "longitude": null, "google_event_id": null, "forfait": null, "ajouts": [], "prix": null,
         "precisions": null, "note_planification": null, "client": {"nom": null, "telephone": null, "courriel": null},
         "proprietaire": null, "sur_place": null, "qui_sur_place": null, "code_recu": false, "pieces": []}
        """
        return try! Format.decodeur.decode(RendezVous.self, from: Data(json.utf8))
    }

    func testLeDepartComprendLaMargeEtSArrondit() {
        // 9 h - 37 min de route - 10 min de marge = 8 h 13, arrondi à 8 h 10.
        let depart = Planification.depart(debut: date("2026-11-26T09:00:00-05:00"), routeMinutes: 37)
        XCTAssertEqual(Format.heure(depart), "8 h 10")
    }

    func testLesAvisDeLaJournee() {
        let premiere = seance(1, "2026-11-26T09:00:00-05:00", "2026-11-26T10:00:00-05:00", ville: "Sainte-Sophie")
        let seconde = seance(2, "2026-11-26T10:30:00-05:00", "2026-11-26T11:30:00-05:00", ville: "Sainte-Agathe-des-Monts")
        let attente = seance(3, "2026-11-26T14:00:00-05:00", "2026-11-26T15:00:00-05:00", ville: "Oka", statut: "en_attente")
        let journee = Planification.journee([seconde, attente, premiere], le: date("2026-11-26T12:00:00-05:00"))
        XCTAssertEqual(journee.map(\.id), [1, 2], "Une séance à confirmer ne compte pas.")

        let rappels = Planification.rappels(
            journee: journee,
            routes: [1: Trajet(minutes: 14, km: 10.4), 2: Trajet(minutes: 32, km: 30)],
            faites: [],
            maintenant: date("2026-11-26T06:00:00-05:00")
        )

        XCTAssertEqual(rappels.map(\.id), ["avant-1", "partir-1", "partir-2"])
        XCTAssertEqual(rappels.map { Format.heure($0.quand) }, ["8 h 05", "8 h 35", "10 h 00"])
        XCTAssertEqual(rappels[0].titre, "Départ dans 30 min")
        XCTAssertEqual(rappels[0].corps, "9 h 00 à Sainte-Sophie : 14 min de route.")
        // 10 h 30 - 32 - 10 = 9 h 48, avant la fin de la première (10 h) : l'avis attend 10 h et le dit.
        XCTAssertEqual(rappels[2].titre, "Pars pour la prochaine séance, c’est serré")
    }

    func testRienQuiEstDejaPasseNiFait() {
        let premiere = seance(1, "2026-11-26T09:00:00-05:00", "2026-11-26T10:00:00-05:00", ville: "Oka")
        let rappels = Planification.rappels(journee: [premiere], routes: [1: Trajet(minutes: 14, km: 10)], faites: [], maintenant: date("2026-11-26T08:20:00-05:00"))
        XCTAssertEqual(rappels.map(\.id), ["partir-1"])
        XCTAssertTrue(Planification.rappels(journee: [premiere], routes: [1: Trajet(minutes: 14, km: 10)], faites: [1], maintenant: date("2026-11-26T06:00:00-05:00")).isEmpty)
    }

    func testLaTuileSuitLaJournee() {
        let premiere = seance(1, "2026-11-26T09:00:00-05:00", "2026-11-26T10:00:00-05:00", ville: "Sainte-Sophie")
        let seconde = seance(2, "2026-11-26T11:00:00-05:00", "2026-11-26T12:00:00-05:00", ville: "Mirabel")
        let routes = [1: Trajet(minutes: 14, km: 10), 2: Trajet(minutes: 20, km: 18)]

        // Départ à 8 h 35 : rien avant 8 h 05.
        XCTAssertNil(Planification.etat(journee: [premiere, seconde], routes: routes, arrivees: [:], fins: [:], maintenant: date("2026-11-26T08:00:00-05:00")))

        let avant = Planification.etat(journee: [premiere, seconde], routes: routes, arrivees: [:], fins: [:], maintenant: date("2026-11-26T08:10:00-05:00"))
        XCTAssertEqual(avant?.etape, .partir)
        XCTAssertEqual(avant?.titre, "Départ à 8 h 35")
        XCTAssertEqual(avant?.detail, "Sainte-Sophie · 14 min de route · 1 autre séance ensuite")

        let surPlace = Planification.etat(journee: [premiere, seconde], routes: routes, arrivees: [1: date("2026-11-26T08:55:00-05:00")], fins: [:], maintenant: date("2026-11-26T09:10:00-05:00"))
        XCTAssertEqual(surPlace?.etape, .surPlace)
        XCTAssertEqual(surPlace?.titre, "Sur place, fin prévue 10 h 00")

        let ensuite = Planification.etat(journee: [premiere, seconde], routes: routes, arrivees: [1: date("2026-11-26T08:55:00-05:00")], fins: [1: date("2026-11-26T09:50:00-05:00")], maintenant: date("2026-11-26T10:40:00-05:00"))
        XCTAssertEqual(ensuite?.ville, "Mirabel")
        XCTAssertEqual(ensuite?.etape, .enRoute)
        XCTAssertEqual(ensuite?.ensuite, 0)

        XCTAssertNil(Planification.etat(journee: [premiere, seconde], routes: routes, arrivees: [:], fins: [1: .now, 2: .now], maintenant: date("2026-11-26T12:10:00-05:00")))
    }

    func testLeBoutonDeLaTuileSuitLEtape() {
        let premiere = seance(1, "2026-11-26T09:00:00-05:00", "2026-11-26T10:00:00-05:00", ville: "Oka")
        let routes = [1: Trajet(minutes: 14, km: 10)]
        let enRoute = Planification.etat(journee: [premiere], routes: routes, arrivees: [:], fins: [:], maintenant: date("2026-11-26T08:50:00-05:00"))
        XCTAssertEqual(enRoute?.seance, 1)
        XCTAssertEqual(enRoute?.bouton, "Arrivé")
        let surPlace = Planification.etat(journee: [premiere], routes: routes, arrivees: [1: date("2026-11-26T08:55:00-05:00")], fins: [:], maintenant: date("2026-11-26T09:10:00-05:00"))
        XCTAssertEqual(surPlace?.bouton, "Terminé")
    }

    func testLeGpsNeNoteQueDansLaBonneFenetre() {
        let s = seance(1, "2026-11-26T10:00:00-05:00", "2026-11-26T11:00:00-05:00", ville: "Oka")

        XCTAssertFalse(Planification.arriveeAuto(s, arrivee: nil, fin: nil, maintenant: date("2026-11-25T16:00:00-05:00")), "Passer devant la veille.")
        XCTAssertFalse(Planification.arriveeAuto(s, arrivee: nil, fin: nil, maintenant: date("2026-11-26T08:50:00-05:00")))
        XCTAssertTrue(Planification.arriveeAuto(s, arrivee: nil, fin: nil, maintenant: date("2026-11-26T09:50:00-05:00")))
        XCTAssertFalse(Planification.arriveeAuto(s, arrivee: date("2026-11-26T09:50:00-05:00"), fin: nil, maintenant: date("2026-11-26T09:55:00-05:00")), "Déjà arrivé.")
        XCTAssertFalse(Planification.arriveeAuto(seance(2, "2026-11-26T10:00:00-05:00", "2026-11-26T11:00:00-05:00", ville: "Oka", statut: "en_attente"), arrivee: nil, fin: nil, maintenant: date("2026-11-26T09:50:00-05:00")))

        let arrive = date("2026-11-26T09:50:00-05:00")
        XCTAssertFalse(Planification.finAuto(s, arrivee: nil, fin: nil, maintenant: date("2026-11-26T11:00:00-05:00")), "Jamais de fin sans arrivée.")
        XCTAssertFalse(Planification.finAuto(s, arrivee: arrive, fin: nil, maintenant: date("2026-11-26T09:55:00-05:00")), "Un aller-retour au camion.")
        XCTAssertTrue(Planification.finAuto(s, arrivee: arrive, fin: nil, maintenant: date("2026-11-26T10:52:00-05:00")))
        XCTAssertFalse(Planification.finAuto(s, arrivee: arrive, fin: date("2026-11-26T10:50:00-05:00"), maintenant: date("2026-11-26T10:52:00-05:00")))
    }

    func testLaSemaineCommenceLeLundi() {
        // Le mercredi 25 novembre 2026 : lundi 23. Le dimanche 29 aussi.
        XCTAssertEqual(Format.calendrier.component(.day, from: Format.lundi(de: date("2026-11-25T15:00:00-05:00"))), 23)
        XCTAssertEqual(Format.calendrier.component(.day, from: Format.lundi(de: date("2026-11-29T23:30:00-05:00"))), 23)
        XCTAssertEqual(Format.calendrier.component(.day, from: Format.lundi(de: date("2026-11-30T00:10:00-05:00"))), 30)
    }

    func testLesTachesSeLisent() throws {
        let json = """
        {"photos": [{"id": 4, "debut": "2026-11-20T10:00:00-05:00", "adresse": "9 Rue des Pins", "ville": "Oka", "forfait": null,
          "etapes": [{"cle": "televersees", "nom": "Photos téléversées", "faite": true}, {"cle": "hdr", "nom": "HDR effectué", "faite": false}]}],
         "retouches": [{"id": 2, "adresse": "9 Rue des Pins", "ville": "Oka", "soumise_at": "2026-11-24T08:00:00-05:00", "message": null,
          "photos": [{"nom": "03.jpg", "note": "Retirer la poubelle"}]}],
         "equipe": [{"id": 7, "titre": "Rapporter le drone", "details": null, "echeance": "2026-11-23"}]}
        """
        let taches = try Format.decodeur.decode(Taches.self, from: Data(json.utf8))
        XCTAssertEqual(taches.nombre, 3)
        XCTAssertEqual(taches.photos[0].faites, 1)
        XCTAssertTrue(taches.equipe[0].enRetard(maintenant: date("2026-11-25T09:00:00-05:00")))
        XCTAssertFalse(taches.equipe[0].enRetard(maintenant: date("2026-11-23T09:00:00-05:00")))
    }

    func testLesRetouchesProposeesSeLisentEtComptent() throws {
        let json = """
        {"photos": [], "retouches": [], "equipe": [],
         "suggestions": [{"id": 12, "seance": "a1b2c3d4e5f6", "ville": "Saint-Donat", "adresse": "12 rue Principale", "debut": "2026-12-12T10:00:00-05:00",
          "type": "crepuscule", "libelle": "Façade au crépuscule", "photo": "IMG_0012.jpg", "image": true},
          {"id": 13, "seance": "a1b2c3d4e5f6", "ville": "Saint-Donat", "adresse": null, "debut": null,
          "type": "saison", "libelle": "Cour en été", "photo": null, "image": false}]}
        """
        let taches = try Format.decodeur.decode(Taches.self, from: Data(json.utf8))
        XCTAssertEqual(taches.nombre, 2)
        XCTAssertEqual(taches.proposees.map(\.genre), ["Crépuscule", "Saison"])
        XCTAssertTrue(taches.proposees[0].image)
    }

    func testUnGesteSeRelit() throws {
        let geste = Geste(rendezVous: 46, sorte: .arrivee, a: date("2026-11-26T08:58:00-05:00"), km: 10.4, minutes: 14)
        let relu = try Format.decodeur.decode([Geste].self, from: Format.encodeur.encode([geste]))
        XCTAssertEqual(relu, [geste])
    }
}
