import XCTest
@testable import Marge

final class TexteTests: XCTestCase {

    private let livre = TexteLivre(pages: [
        "Il était une fois un roi. Il avait trois fils ; l'aîné s'appe-\nlait Jean.",
        "Le cadet partit « au loin ». Reviendra-t-il ? Nul ne le sait…\n\nChapitre deux\n12",
    ])

    func testLesPositionsSontCellesDePDFKit() {
        // Les positions comptent en UTF-16, page par page, avec un saut de
        // ligne entre deux pages.
        XCTAssertEqual(livre.debutsPages, [0, livre.pages[0].utf16.count + 1])
        XCTAssertEqual(livre.page(de: 0), 0)
        XCTAssertEqual(livre.page(de: livre.debutsPages[1]), 1)
        XCTAssertEqual(livre.page(de: livre.longueur), 1)
        XCTAssertEqual(livre.extrait(0..<16), "Il était une foi")
    }

    func testLesPhrases() {
        let phrases = livre.phrases().map { livre.extrait($0) }
        XCTAssertEqual(phrases, [
            "Il était une fois un roi.",
            "Il avait trois fils ; l'aîné s'appe-\nlait Jean.",
            "Le cadet partit « au loin ».",
            "Reviendra-t-il ?",
            "Nul ne le sait…",
            "Chapitre deux\n12",
        ])
    }

    func testUnePhrasePeutEnjamberDeuxPages() {
        let t = TexteLivre(pages: ["La phrase commence ici et", "finit sur la page suivante. Fin."])
        XCTAssertEqual(t.phrases().count, 2)
        XCTAssertEqual(t.lisible(t.phrases()[0]), "La phrase commence ici et finit sur la page suivante.")
    }

    func testUnTexteSansPonctuationEstCoupe() {
        let t = TexteLivre(pages: [String(repeating: "mot ", count: 500)])
        let phrases = t.phrases(plafond: 100)
        XCTAssertGreaterThan(phrases.count, 10)
        XCTAssertTrue(phrases.allSatisfy { $0.count <= 105 })
    }

    func testLesPassagesCouvrentToutSansChevauchement() {
        let t = TexteLivre(pages: [String(repeating: "Une phrase assez courte. ", count: 200)])
        let phrases = t.phrases()
        let passages = TexteLivre.passages(phrases, maximum: 300)
        XCTAssertGreaterThan(passages.count, 10)
        XCTAssertEqual(passages.first?.lowerBound, phrases.first?.lowerBound)
        XCTAssertEqual(passages.last?.upperBound, phrases.last?.upperBound)
        for (a, b) in zip(passages, passages.dropFirst()) {
            XCTAssertLessThanOrEqual(a.upperBound, b.lowerBound)
            XCTAssertLessThanOrEqual(a.count, 300)
        }
        XCTAssertEqual(TexteLivre.indice(dans: passages, de: passages[3].lowerBound + 5), 3)
        XCTAssertEqual(TexteLivre.indice(dans: passages, de: 0), 0)
    }

    func testLeTexteLisibleRecolleLesMotsEtRetireLesFolios() {
        XCTAssertEqual(TexteLivre.lisible("s'appe-\nlait Jean,\n  12 \nvingt-\nDeux ans"),
                       "s'appelait Jean, vingt- Deux ans")
    }

    func testLesMotsGardentLeurPlace() {
        let mots = livre.mots()
        XCTAssertEqual(mots.prefix(4).map(\.forme), ["il", "etait", "une", "fois"])
        let aine = mots.first { $0.forme == "aine" }!
        XCTAssertEqual(livre.extrait(aine.debut..<aine.fin), "aîné")
        let cadet = mots.first { $0.forme == "cadet" }!
        XCTAssertEqual(livre.extrait(cadet.debut..<cadet.fin), "cadet")
        XCTAssertEqual(livre.page(de: cadet.debut), 1)
    }

    func testDansSaPage() {
        let debut = livre.debutsPages[1] + 3
        let (page, local) = livre.dansSaPage(debut..<(debut + 5))
        XCTAssertEqual(page, 1)
        XCTAssertEqual(local, 3..<8)
        // Une plage qui deborde sur la page suivante est rognee a la premiere.
        let (p0, l0) = livre.dansSaPage(10..<(livre.longueur))
        XCTAssertEqual(p0, 0)
        XCTAssertEqual(l0, 10..<livre.pages[0].utf16.count)
    }
}

final class AlignementTests: XCTestCase {

    private func phrasesDuLivre() -> [String] {
        var phrases: [String] = []
        let sujets = ["Le meunier", "La bergère", "Un vieux soldat", "Le forgeron", "Une marchande",
                      "Le curé du village", "Un colporteur", "La fille du roi"]
        let verbes = ["traversa", "contempla", "quitta", "retrouva", "longea", "évita"]
        let lieux = ["la forêt profonde", "le pont de pierre", "la grande place", "le vieux moulin",
                     "la rivière gelée", "le chemin des crêtes", "la chapelle abandonnée"]
        for i in 0..<400 {
            phrases.append("\(sujets[i % 8]) \(verbes[(i / 3) % 6]) \(lieux[(i / 5) % 7]) au jour \(i) de son voyage.")
        }
        return phrases
    }

    private func livre() -> (TexteLivre, IndexLivre) {
        let phrases = phrasesDuLivre()
        var pages: [String] = []
        for debut in stride(from: 0, to: phrases.count, by: 20) {
            pages.append(phrases[debut..<debut + 20].joined(separator: " "))
        }
        let texte = TexteLivre(pages: pages)
        return (texte, IndexLivre(mots: texte.mots()))
    }

    func testRetrouveUnPassageMalgreLesFautes() {
        let (texte, index) = livre()
        // Phrases 250 et 251, avec les erreurs habituelles d'une dictee.
        let entendu = (phrasesDuLivre()[250] + " " + phrasesDuLivre()[251]).lowercased()
            .replacingOccurrences(of: ".", with: "")
            .replacingOccurrences(of: "soldat", with: "solda")
            .replacingOccurrences(of: "forgeron", with: "forgerons")
        let trouve = index.localiser(entendu)
        XCTAssertNotNil(trouve)
        let extrait = texte.extrait(index.mots[trouve!.premier].debut..<index.mots[trouve!.dernier].fin)
        XCTAssertTrue(extrait.contains("jour 250"), extrait)
        XCTAssertTrue(extrait.contains("jour 251"), extrait)
        XCTAssertEqual(texte.page(de: index.mots[trouve!.dernier].fin), 12)
    }

    func testRefuseCeQuiNEstPasDansLeLivre() {
        let (_, index) = livre()
        XCTAssertNil(index.localiser("la bourse a clôturé en hausse aujourd'hui après l'annonce de la banque centrale"))
        XCTAssertNil(index.localiser("trop court"))
    }

    func testDepartageDeuxPassagesIdentiquesParLaProximite() {
        let refrain = "Ainsi va la vie des hommes sur la terre et nul ne peut y échapper."
        let remplissage = (0..<60).map { "Phrase de remplissage numéro \($0) sans rapport aucun." }
        let pages = [refrain + " " + remplissage.joined(separator: " "), refrain]
        let texte = TexteLivre(pages: pages)
        let index = IndexLivre(mots: texte.mots())
        let pres = index.localiser("ainsi va la vie des hommes sur la terre", attendu: 5)!
        let loin = index.localiser("ainsi va la vie des hommes sur la terre", attendu: index.mots.count - 1)!
        XCTAssertEqual(texte.page(de: index.mots[pres.premier].debut), 0)
        XCTAssertEqual(texte.page(de: index.mots[loin.premier].debut), 1)
    }

    func testIndiceDuMot() {
        let texte = TexteLivre(pages: ["un deux  trois"])
        let index = IndexLivre(mots: texte.mots())
        XCTAssertEqual(index.indiceDuMot(a: 0), 0)
        XCTAssertEqual(index.indiceDuMot(a: 4), 1)
        XCTAssertEqual(index.indiceDuMot(a: 7), 2)
        XCTAssertEqual(index.indiceDuMot(a: 999), 2)
    }
}

final class ReperesTests: XCTestCase {

    func testSansAncreLaLectureEstSupposeeReguliere() {
        let r = Reperes(ancres: [], duree: 1000, longueur: 50_000)
        XCTAssertEqual(r.position(a: 0), 0)
        XCTAssertEqual(r.position(a: 500), 25_000)
        XCTAssertEqual(r.position(a: 2000), 50_000)
        XCTAssertEqual(r.temps(a: 25_000), 500, accuracy: 0.01)
    }

    func testInterpoleEntreDeuxAncres() {
        // Dix minutes de generique : le texte ne commence qu'a 600 s.
        var r = Reperes(ancres: [], duree: 3600, longueur: 60_000)
        r.ajouter(Ancre(temps: 600, position: 1000, manuelle: false))
        r.ajouter(Ancre(temps: 1600, position: 21_000, manuelle: false))
        XCTAssertEqual(r.position(a: 1100), 11_000)
        XCTAssertEqual(r.temps(a: 11_000), 1100, accuracy: 0.01)
        XCTAssertEqual(r.position(a: 300), 500)
    }

    func testUneAncreContrediteEstRemplacee() {
        var r = Reperes(ancres: [], duree: 3600, longueur: 60_000)
        r.ajouter(Ancre(temps: 1000, position: 30_000, manuelle: false))
        // Plus tard dans l'audio mais plus tot dans le texte : la premiere etait fausse.
        XCTAssertTrue(r.ajouter(Ancre(temps: 1200, position: 20_000, manuelle: false)))
        XCTAssertEqual(r.ancres.count, 1)
        XCTAssertEqual(r.ancres[0].position, 20_000)
    }

    func testUneAncreManuellePrime() {
        var r = Reperes(ancres: [], duree: 3600, longueur: 60_000)
        r.ajouter(Ancre(temps: 1000, position: 30_000, manuelle: true))
        XCTAssertFalse(r.ajouter(Ancre(temps: 1200, position: 20_000, manuelle: false)))
        XCTAssertTrue(r.ajouter(Ancre(temps: 1200, position: 33_000, manuelle: false)))
        XCTAssertEqual(r.ancres.count, 2)
        // Une nouvelle ancre manuelle l'emporte sur tout.
        XCTAssertTrue(r.ajouter(Ancre(temps: 1100, position: 40_000, manuelle: true)))
        XCTAssertEqual(r.ancres.map(\.position), [30_000, 40_000])
    }
}

final class ModelesTests: XCTestCase {

    func testLeTempsGlobalTraverseLesPistes() {
        var livre = Livre(titre: "Essai", mode: .enregistrement)
        livre.pistes = [Piste(fichier: "a", duree: 100), Piste(fichier: "b", duree: 200),
                        Piste(fichier: "c", duree: 50)]
        livre.indice = 1
        livre.temps = 30
        XCTAssertEqual(livre.tempsGlobal, 130)
        XCTAssertEqual(livre.avancement, 130.0 / 350.0, accuracy: 0.0001)
        XCTAssertEqual(livre.piste(a: 130).indice, 1)
        XCTAssertEqual(livre.piste(a: 130).temps, 30, accuracy: 0.001)
        XCTAssertEqual(livre.piste(a: 100).indice, 1)
        XCTAssertEqual(livre.piste(a: 9999).indice, 2)
        XCTAssertEqual(livre.piste(a: 9999).temps, 50, accuracy: 0.001)
    }

    func testUnLivreSurvitALaSauvegarde() throws {
        var livre = Livre(titre: "Essai", mode: .narration)
        livre.durees = [0: 61.5, 7: 58]
        livre.notes = [Note(texte: "À relire", debut: 10, fin: 40, enregistrement: "n.caf")]
        livre.ancres = [Ancre(temps: 3, position: 9, manuelle: true)]
        let relu = try JSONDecoder().decode(Livre.self, from: JSONEncoder().encode(livre))
        XCTAssertEqual(relu, livre)
    }

    func testLaDuree() {
        XCTAssertEqual(Duree.texte(59.6), "1:00")
        XCTAssertEqual(Duree.texte(3725), "1:02:05")
    }
}

final class ExportsTests: XCTestCase {

    func testLeMarkdownSuitLOrdreDuTexte() {
        let texte = TexteLivre(pages: ["Première phrase. Deuxième phra-\nse, plus longue.", "Troisième phrase."])
        let phrases = texte.phrases()
        var livre = Livre(titre: "Les \"Confessions\"", mode: .narration)
        livre.nombrePages = 2
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        livre.notes = [
            Note(date: date, texte: "Note sur la fin ", debut: phrases[2].lowerBound, fin: phrases[2].upperBound,
                 approximative: true),
            Note(date: date, texte: "Note sur le milieu", debut: phrases[1].lowerBound, fin: phrases[1].upperBound),
        ]
        let md = ExportMarkdown.texte(livre: livre, texte: texte, maintenant: date)
        XCTAssertTrue(md.contains("titre: \"Les 'Confessions'\""))
        XCTAssertTrue(md.contains("## Page 1\n\n> Deuxième phrase, plus longue.\n\nNote sur le milieu\n"))
        XCTAssertTrue(md.contains("## Page 2\n\n> Troisième phrase.\n\nNote sur la fin\n"))
        XCTAssertTrue(md.contains("endroit approximatif"))
        XCTAssertLessThan(md.range(of: "milieu")!.lowerBound, md.range(of: "la fin")!.lowerBound)
    }

    func testUnLivreSansPagesNEnAnnoncePas() {
        // Un livre ajoute a partir d'un fichier texte : pas de PDF, pas de pages.
        let texte = TexteLivre(pages: ["Première phrase. Deuxième phrase."])
        let phrases = texte.phrases()
        var livre = Livre(titre: "La Trinité, livre VIII", mode: .enregistrement)
        livre.notes = [Note(texte: "Ma note", debut: phrases[1].lowerBound, fin: phrases[1].upperBound)]
        let md = ExportMarkdown.texte(livre: livre, texte: texte)
        XCTAssertFalse(livre.aDesPages)
        XCTAssertFalse(md.contains("## Page"))
        XCTAssertTrue(md.contains("> Deuxième phrase.\n\nMa note\n"))
    }

    func testUnFichierTexteSeLitQuelQueSoitSonEncodage() {
        let attendu = "Évêque pieux.\nEt savant."
        XCTAssertEqual(TexteLivre.dechiffrer(Data("Évêque pieux.\r\nEt savant.".utf8)), attendu)
        XCTAssertEqual(TexteLivre.dechiffrer(Data([0xEF, 0xBB, 0xBF]) + Data(attendu.utf8)), attendu)
        // « Évêque » ecrit par un outil Windows : C9 n'est pas de l'UTF-8.
        XCTAssertEqual(TexteLivre.dechiffrer(Data([0xC9, 0x76, 0xEA, 0x71, 0x75, 0x65])), "Évêque")
    }

    func testLeNomDeFichier() {
        XCTAssertEqual(ExportMarkdown.nomDeFichier("Qui: quoi? / où"), "Qui  quoi    où")
        XCTAssertEqual(ExportMarkdown.nomDeFichier("///"), "Livre")
    }

    func testLEmballageWav() {
        let brut = Data(repeating: 7, count: 480)
        let wav = Wav.emballer(brut, typeMime: "audio/L16;codec=pcm;rate=16000")
        XCTAssertEqual(wav.count, 44 + 480)
        XCTAssertEqual(wav.prefix(4), Data("RIFF".utf8))
        XCTAssertEqual(wav[24], 0x80)       // 16000 = 0x3E80, petit-boutiste
        XCTAssertEqual(wav[25], 0x3E)
        XCTAssertEqual(wav.suffix(480), brut)
        // Un WAV deja complet n'est pas emballe deux fois.
        XCTAssertEqual(Wav.emballer(wav, typeMime: "audio/wav"), wav)
    }
}

final class GeminiFormatsTests: XCTestCase {

    private func json(_ texte: String) -> Any {
        try! JSONSerialization.jsonObject(with: Data(texte.utf8))
    }

    func testLaDemandeDeVoixSepareLeTexteDeLaConsigne() throws {
        let demande = GeminiFormats.demandeVoix(texte: "Bonjour.", voix: "Kore", style: " posée ")
        let relu = json(String(data: try JSONSerialization.data(withJSONObject: demande), encoding: .utf8)!) as! [String: Any]
        let partie = ((relu["contents"] as! [[String: Any]])[0]["parts"] as! [[String: Any]])[0]
        XCTAssertEqual(partie["text"] as? String, "Bonjour.")
        XCTAssertEqual((partie["speechMetadata"] as? [String: String])?["style"], "posée")
        let config = relu["generationConfig"] as! [String: Any]
        XCTAssertEqual(config["responseModalities"] as? [String], ["AUDIO"])
        let voix = (((config["speechConfig"] as! [String: Any])["voiceConfig"] as! [String: Any])["prebuiltVoiceConfig"] as! [String: Any])["voiceName"]
        XCTAssertEqual(voix as? String, "Kore")
        // Sans consigne, pas de metadonnees du tout.
        let nue = GeminiFormats.demandeVoix(texte: "x", voix: "Kore", style: "  ")
        XCTAssertNil(((nue["contents"] as! [[String: Any]])[0]["parts"] as! [[String: Any]])[0]["speechMetadata"])
    }

    func testLAudioEstExtraitEtAssemble() throws {
        let a = Data([1, 2, 3, 4]).base64EncodedString(), b = Data([5, 6]).base64EncodedString()
        let reponse = json("""
            {"candidates":[{"content":{"parts":[
              {"inlineData":{"mimeType":"audio/L16;codec=pcm;rate=24000","data":"\(a)"}},
              {"inlineData":{"mimeType":"audio/L16;codec=pcm;rate=24000","data":"\(b)"}}]}}]}
            """)
        let (donnees, type) = try GeminiFormats.audio(de: reponse)
        XCTAssertEqual(donnees, Data([1, 2, 3, 4, 5, 6]))
        XCTAssertEqual(type, "audio/L16;codec=pcm;rate=24000")
    }

    func testLesRefusSontDits() {
        XCTAssertThrowsError(try GeminiFormats.audio(de: json(#"{"error":{"code":400,"message":"API key not valid."}}"#))) {
            XCTAssertEqual($0 as? GeminiFormats.Erreur, .refus("API key not valid."))
        }
        XCTAssertThrowsError(try GeminiFormats.texte(de: json(#"{"candidates":[{"finishReason":"RECITATION"}]}"#))) {
            XCTAssertEqual($0 as? GeminiFormats.Erreur, .vide("Gemini n'a rien rendu (RECITATION)."))
        }
        XCTAssertThrowsError(try GeminiFormats.texte(de: json(#"{"promptFeedback":{"blockReason":"SAFETY"}}"#)))
    }

    func testLeTexteDUnePage() throws {
        let page = json(#"{"candidates":[{"content":{"parts":[{"text":"pensée","thought":true},{"text":"Chapitre un\n\n"},{"text":"Il pleuvait."}]}}]}"#)
        XCTAssertEqual(try GeminiFormats.texte(de: page), "Chapitre un\n\nIl pleuvait.")
        let vide = json(#"{"candidates":[{"content":{"parts":[{"text":" VIDE\n"}]}}]}"#)
        XCTAssertEqual(try GeminiFormats.texte(de: vide), "")
    }

    func testLeChoixDesModeles() {
        let liste = GeminiFormats.modeles(de: json("""
            {"models":[
              {"name":"models/gemini-3.8-flash-tts","supportedGenerationMethods":["generateContent"]},
              {"name":"models/gemini-3.8-flash-lite-tts","supportedGenerationMethods":["generateContent"]},
              {"name":"models/gemini-3.8-flash","supportedGenerationMethods":["generateContent","countTokens"]},
              {"name":"models/gemini-3.8-flash-lite","supportedGenerationMethods":["generateContent"]},
              {"name":"models/gemini-3.1-flash-image","supportedGenerationMethods":["generateContent"]},
              {"name":"models/gemini-embedding-001","supportedGenerationMethods":["embedContent"]}]}
            """))
        XCTAssertEqual(GeminiFormats.voix(parmi: liste), ["gemini-3.8-flash-tts", "gemini-3.8-flash-lite-tts"])
        XCTAssertEqual(GeminiFormats.lecteurs(parmi: liste), ["gemini-3.8-flash-lite", "gemini-3.8-flash"])
        // Le modele voulu s'il existe ; sinon le plus recent qui n'est pas a eviter.
        XCTAssertEqual(GeminiFormats.choisir(prefere: "gemini-3.8-flash", parmi: GeminiFormats.lecteurs(parmi: liste)), "gemini-3.8-flash")
        XCTAssertEqual(GeminiFormats.choisir(prefere: "gemini-9-flash", parmi: GeminiFormats.lecteurs(parmi: liste), eviter: ["lite"]), "gemini-3.8-flash")
        XCTAssertEqual(GeminiFormats.choisir(prefere: "disparu-tts", parmi: GeminiFormats.voix(parmi: liste), eviter: ["lite"]), "gemini-3.8-flash-tts")
        XCTAssertEqual(GeminiFormats.choisir(prefere: "hors-ligne", parmi: []), "hors-ligne")
    }

    // MARK: - Import groupe

    func testLesFichiersSeRangentEnLivresParLeurNom() {
        let noms = ["Scully - Nativitas.mp3", "Hilaire - Livre VIII.txt", "Scully - Nativitas.txt",
                    "Hilaire - Livre VIII.mp3", "Hilaire - Livre II.txt", "notes.docx", "Orphelin.mp3"]
        let rendu = Appariement.grouper(noms)
        XCTAssertEqual(rendu.lots.map(\.titre), ["Hilaire - Livre II", "Hilaire - Livre VIII", "Scully - Nativitas"])
        XCTAssertEqual(rendu.lots[0], Appariement.Lot(titre: "Hilaire - Livre II", document: 4, audios: []))
        XCTAssertEqual(rendu.lots[1].audios, [3])
        XCTAssertEqual(rendu.lots[2], Appariement.Lot(titre: "Scully - Nativitas", document: 2, audios: [0]))
        XCTAssertEqual(rendu.ecartes, [5, 6])
    }

    func testLesPartiesDUnEnregistrementSuiventLeurLivre() {
        let noms = ["Roman - 10.mp3", "Roman - 2.mp3", "roman.PDF", "Romance.m4b", "Roman.txt", "Roman - 1.MP3"]
        let rendu = Appariement.grouper(noms)
        // Le texte l'emporte sur le PDF du meme nom ; « Romance » n'est pas une partie de « Roman ».
        XCTAssertEqual(rendu.lots, [Appariement.Lot(titre: "Roman", document: 4, audios: [5, 1, 0])])
        XCTAssertEqual(rendu.ecartes, [2, 3])
    }

    func testLaLangueDUnTexteSeDevine() {
        XCTAssertEqual(Appariement.langue(de: "Le bienheureux apôtre est celui qui, dans les lettres, enseigne que la foi et les vertus ne sont pas pour une seule Église."), "fr")
        XCTAssertEqual(Appariement.langue(de: "In the previous chapters we examined the nature of the Son and that which is said of the Father, with respect to the Spirit, as not for the reader to guess."), "en")
        XCTAssertNil(Appariement.langue(de: "12345 — ???"))
        XCTAssertEqual(Appariement.region("fr", defaut: "fr-FR"), "fr-FR")
        XCTAssertEqual(Appariement.region("en", defaut: "fr-CA"), "en-US")
    }
}

final class JournalTests: XCTestCase {

    private let calendrier: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Toronto")!
        return c
    }()

    private func jour(_ n: Int) -> Date {
        calendrier.date(from: DateComponents(year: 2026, month: 12, day: n, hour: 21))!
    }

    private func journal(reussis: [Int]) -> Journal {
        var j = Journal()
        for n in reussis { j.ecouter(20 * 60, le: jour(n), calendrier) }
        return j
    }

    func testLObjectifNEstFeteQuUneFois() {
        var j = Journal()
        XCTAssertFalse(j.ecouter(19 * 60, le: jour(10), calendrier))
        XCTAssertEqual(j.part(jour(10), calendrier), 0.95, accuracy: 0.001)
        XCTAssertTrue(j.ecouter(90, le: jour(10), calendrier))
        XCTAssertFalse(j.ecouter(600, le: jour(10), calendrier))
        XCTAssertEqual(j.part(jour(10), calendrier), 1)
        XCTAssertTrue(j.reussi(jour(10), calendrier))
    }

    func testLeJourChangeAMinuitHeureLocale() {
        var j = Journal()
        let tard = calendrier.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 23, minute: 59))!
        j.ecouter(60, le: tard, calendrier)
        j.ecouter(60, le: tard.addingTimeInterval(120), calendrier)
        XCTAssertEqual(j.jours["2026-12-10"]?.secondes, 60)
        XCTAssertEqual(j.jours["2026-12-11"]?.secondes, 60)
    }

    func testLaSerie() {
        XCTAssertEqual(journal(reussis: []).serie(au: jour(10), calendrier), 0)
        XCTAssertEqual(journal(reussis: [8, 9, 10]).serie(au: jour(10), calendrier), 3)
        // Aujourd'hui pas encore ecoute : la serie d'hier tient toujours.
        XCTAssertEqual(journal(reussis: [8, 9]).serie(au: jour(10), calendrier), 2)
    }

    func testUnJourManqueEstPardonneParSemaine() {
        // Le 7 manque, mais le 6 etait reussi : la serie continue, sans compter le 7.
        let j = journal(reussis: [4, 5, 6, 8, 9, 10])
        XCTAssertEqual(j.serie(au: jour(10), calendrier), 6)
        // Deux manques dans la meme semaine : le second casse la serie.
        XCTAssertEqual(journal(reussis: [3, 4, 6, 8, 9, 10]).serie(au: jour(10), calendrier), 4)
        // Deux jours manques de suite : rien a sauver.
        XCTAssertEqual(journal(reussis: [4, 5, 6, 9, 10]).serie(au: jour(10), calendrier), 2)
    }

    func testLeSursis() {
        // Hier manque, avant-hier reussi : la serie tient par la grace.
        let j = journal(reussis: [7, 8])
        XCTAssertEqual(j.serie(au: jour(10), calendrier), 2)
        XCTAssertTrue(j.enSursis(au: jour(10), calendrier))
        XCTAssertFalse(journal(reussis: [8, 9]).enSursis(au: jour(10), calendrier))
        // Un jour de plus sans ecouter, et elle est perdue.
        XCTAssertEqual(j.serie(au: jour(11), calendrier), 0)
    }

    func testLaSemaineEtLeRythme() {
        var j = journal(reussis: [9, 10])
        j.ecouter(10 * 60, le: jour(7), calendrier)
        let semaine = j.semaine(au: jour(10), calendrier)
        XCTAssertEqual(semaine.map(\.part), [0, 0, 0, 0.5, 0, 1, 1])
        XCTAssertEqual(j.rythme(au: jour(10), calendrier), 50 * 60 / 7, accuracy: 0.01)
        // Trois heures a 50 min par semaine : vingt-six jours.
        XCTAssertEqual(j.joursPourFinir(reste: 3 * 3600, au: jour(10), calendrier), 26)
        // Sans ecoute recente, on compte au rythme de l'objectif.
        XCTAssertEqual(Journal().joursPourFinir(reste: 3600, au: jour(10), calendrier), 3)
    }

    func testLesPaliers() {
        XCTAssertNil(Journal.palier(avant: 0, avancement: 0.2))
        XCTAssertEqual(Journal.palier(avant: 0, avancement: 0.25), 1)
        XCTAssertEqual(Journal.palier(avant: 1, avancement: 0.76), 3)
        XCTAssertNil(Journal.palier(avant: 3, avancement: 0.9))
        XCTAssertEqual(Journal.palier(avant: 3, avancement: 1), 4)
    }

    func testLeJournalSurvitALaSauvegarde() throws {
        var j = journal(reussis: [9])
        j.noter(le: jour(9), calendrier)
        j.objectifMinutes = 30
        XCTAssertEqual(try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(j)), j)
    }
}

final class PlanTests: XCTestCase {

    private let texte = TexteLivre(pages: [
        "LIVRE II\n\nExposé bref de la doctrine\n\nLa foi tient en peu de mots. Elle se reçoit au baptême.\n\n"
            + "I. Les hérétiques nient l'unité\n\nLeurs arguments\n\nIls disent ceci. Ils disent cela.\n\n"
            + "II. Réponse\n\nVoici la réponse.",
    ])

    func testLesTitresDUnFichierTexteSontReperes() {
        let plan = Plan.reperer(texte, souple: true)
        XCTAssertEqual(plan.map(\.titre), [
            "LIVRE II", "Exposé bref de la doctrine", "I. Les hérétiques nient l'unité",
            "Leurs arguments", "II. Réponse",
        ])
        XCTAssertEqual(plan.map(\.niveau), [1, 2, 1, 2, 1])
        // Chaque titre commence une phrase : c'est la qu'on reprend la lecture.
        let debuts = Set(texte.phrases().map(\.lowerBound))
        XCTAssertTrue(plan.allSatisfy { debuts.contains($0.debut) })
        XCTAssertEqual(texte.extrait(plan[2].debut..<plan[2].fin), "I. Les hérétiques nient l'unité")
        // Une partie englobe ses intertitres ; un intertitre s'arrete au titre suivant.
        XCTAssertEqual(Plan.fin(plan, 0, longueur: texte.longueur), plan[2].debut)
        XCTAssertEqual(Plan.fin(plan, 2, longueur: texte.longueur), plan[4].debut)
        XCTAssertEqual(Plan.fin(plan, 3, longueur: texte.longueur), plan[4].debut)
        XCTAssertEqual(Plan.fin(plan, 4, longueur: texte.longueur), texte.longueur)
    }

    func testUnPDFNeRetientQueCeQuiSAnnonce() {
        // Les lignes d'un PDF sont coupees au hasard : une ligne courte n'y
        // prouve rien, et le titre courant revient a chaque page.
        let pdf = TexteLivre(pages: [
            "SAINT HILAIRE\nChapitre 3\nUne ligne coupée au hasard par la mise en\npage du livre.",
            "SAINT HILAIRE\nLa suite du texte, sans titre\nici.",
            "SAINT HILAIRE\nConclusion\nFin.",
        ])
        XCTAssertEqual(Plan.reperer(pdf, souple: false).map(\.titre), ["Chapitre 3", "Conclusion"])
    }

    func testLeSommaireMeleReperesEtCorrections() {
        let reperes = Plan.reperer(texte, souple: true)
        let ici = reperes[3].debut + 20
        let pose = Chapitre(titre: "Mon repère", niveau: 1, debut: ici, fin: ici, manuel: true)
        let plan = Plan.fusionner(reperes, manuels: [pose], ecartes: [reperes[1].debut])
        XCTAssertEqual(plan.map(\.titre), [
            "LIVRE II", "I. Les hérétiques nient l'unité", "Leurs arguments", "Mon repère", "II. Réponse",
        ])
        XCTAssertNil(Plan.courant(Array(plan.dropFirst()), a: 0))
        XCTAssertEqual(Plan.courant(plan, a: plan[2].debut + 3), 2)
        XCTAssertEqual(Plan.courant(plan, a: texte.longueur), 4)
    }

    func testLesNotesSExportentSousLeurTitre() {
        let texte = TexteLivre(pages: ["Première partie\n\nUne phrase ici.\n\nSeconde partie\n\nUne autre phrase."])
        let phrases = texte.phrases()
        var livre = Livre(titre: "Essai", mode: .narration)
        livre.notes = [
            Note(texte: "B", debut: phrases[3].lowerBound, fin: phrases[3].upperBound),
            Note(texte: "A", debut: phrases[1].lowerBound, fin: phrases[1].upperBound),
        ]
        let md = ExportMarkdown.texte(livre: livre, texte: texte)
        XCTAssertTrue(md.contains("## Première partie\n\n> Une phrase ici.\n\nA\n"))
        XCTAssertTrue(md.contains("## Seconde partie\n\n> Une autre phrase.\n\nB\n"))
    }

    func testLePlanDEcheance() {
        var calendrier = Calendar(identifier: .gregorian)
        calendrier.timeZone = TimeZone(identifier: "UTC")!
        let jour = calendrier.date(from: DateComponents(year: 2027, month: 1, day: 5, hour: 15))!
        var journal = Journal()
        XCTAssertNil(journal.plan(reste: 3600, au: jour, calendrier))
        // Cinq heures a ecouter en dix jours : trente minutes par jour.
        journal.echeance = calendrier.date(byAdding: .day, value: 10, to: jour)
        XCTAssertEqual(journal.plan(reste: 5 * 3600, au: jour, calendrier)?.jours, 10)
        XCTAssertEqual(journal.plan(reste: 5 * 3600, au: jour, calendrier)?.minutes, 30)
        // Le jour meme, ou une fois l'echeance passee, il reste aujourd'hui.
        journal.echeance = jour
        XCTAssertEqual(journal.plan(reste: 1800, au: jour, calendrier)?.jours, 1)
        XCTAssertEqual(journal.plan(reste: 1800, au: jour, calendrier)?.minutes, 30)
    }
}
