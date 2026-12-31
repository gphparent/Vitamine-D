import XCTest
@testable import Marge

final class EcouteTests: XCTestCase {

    func testLesPlagesSeSoudent() {
        var plages = Plages()
        plages.ajouter(100..<200)
        plages.ajouter(150..<300)
        plages.ajouter(300..<350)
        XCTAssertEqual(plages.bornes, [100, 350])
        XCTAssertEqual(plages.total, 250)
        // Une plage vide ne compte pas, une plage deja entendue non plus.
        plages.ajouter(400..<400)
        plages.ajouter(120..<130)
        XCTAssertEqual(plages.bornes, [100, 350])
    }

    func testEcouterPlusLoinNeCochePasCeQuiPrecede() {
        var plages = Plages()
        plages.ajouter(600..<900)
        XCTAssertEqual(plages.total, 300)
        XCTAssertEqual(plages.part(de: 0..<300), 0)
        XCTAssertEqual(plages.part(de: 600..<900), 1)
        XCTAssertEqual(plages.part(de: 300..<900), 0.5, accuracy: 0.0001)
        // Revenir au debut garde ce qui a ete entendu plus loin.
        plages.ajouter(0..<100)
        XCTAssertEqual(plages.bornes, [0, 100, 600, 900])
        XCTAssertEqual(plages.total, 400)
    }

    func testLaToleranceCombleLesPetitsTrous() {
        var plages = Plages()
        plages.ajouter(3..<100, tolerance: 5)
        XCTAssertEqual(plages.bornes, [0, 100])
        plages.ajouter(104..<200, tolerance: 5)
        XCTAssertEqual(plages.bornes, [0, 200])
        plages.ajouter(210..<300, tolerance: 5)
        XCTAssertEqual(plages.bornes, [0, 200, 210, 300])
        // Une plage qui en relie plusieurs les fond toutes.
        plages.ajouter(400..<500, tolerance: 5)
        plages.ajouter(190..<405, tolerance: 5)
        XCTAssertEqual(plages.bornes, [0, 500])
    }

    func testRetirerDecoupe() {
        var plages = Plages(0..<1000)
        plages.retirer(200..<300)
        XCTAssertEqual(plages.bornes, [0, 200, 300, 1000])
        plages.retirer(250..<400)
        XCTAssertEqual(plages.bornes, [0, 200, 400, 1000])
        plages.retirer(0..<200)
        XCTAssertEqual(plages.bornes, [400, 1000])
        XCTAssertEqual(plages.couvert(dans: 0..<500), 100)
    }

    func testLAvancementSuitCeQuiEstEntendu() {
        var livre = Livre(titre: "Essai", mode: .narration)
        livre.longueurTexte = 1000
        // Un livre d'avant le suivi : la position tient lieu d'ecoute.
        livre.position = 400
        XCTAssertEqual(livre.avancement, 0.4, accuracy: 0.0001)
        // Avec le suivi, sauter a la fin ne fait pas avancer le livre.
        livre.entendu = Plages(900..<1000)
        livre.position = 1000
        XCTAssertEqual(livre.avancement, 0.1, accuracy: 0.0001)
        XCTAssertEqual(livre.resteEstime, 900.0 / 15, accuracy: 0.0001)
    }

    func testLAvancementDUnEnregistrement() {
        var livre = Livre(titre: "Essai", mode: .enregistrement)
        livre.pistes = [Piste(fichier: "a", duree: 100), Piste(fichier: "b", duree: 300)]
        livre.indice = 1
        livre.temps = 200
        livre.vitesse = 2
        livre.entendu = Plages(100..<300)
        XCTAssertEqual(livre.avancement, 0.5, accuracy: 0.0001)
        XCTAssertEqual(livre.resteEstime, 100, accuracy: 0.0001)
    }

    func testLesPlagesSurviventALEnregistrement() throws {
        var livre = Livre(titre: "Essai", mode: .narration)
        livre.entendu = Plages(10..<20)
        let relu = try JSONDecoder().decode(Livre.self, from: JSONEncoder().encode(livre))
        XCTAssertEqual(relu.entendu?.bornes, [10, 20])
        // Un livre enregistre avant le suivi se relit sans ce champ.
        var ancien = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(livre)) as? [String: Any])
        ancien["entendu"] = nil
        let vieux = try JSONDecoder().decode(Livre.self, from: JSONSerialization.data(withJSONObject: ancien))
        XCTAssertNil(vieux.entendu)
    }
}
