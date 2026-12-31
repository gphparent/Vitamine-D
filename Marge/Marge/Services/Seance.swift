import AVFoundation
import Foundation
import MediaPlayer
import Observation

/// Une note en train d'etre dictee, ou tapee au clavier.
struct Brouillon: Identifiable {
    let id = UUID()
    /// Ou l'on en etait dans le texte quand le micro a ete ouvert.
    var position: Int
    var instant: (indice: Int, temps: Double)
    var reprendre: Bool
    var fichier: String
    /// Vrai quand la note s'ecrit au clavier : le micro reste ferme.
    var auClavier = false
}

/// Le livre ouvert : sa lecture, sa mise en voix et ses notes. Vit au niveau
/// de l'appli pour que le son continue quand on revient a la bibliotheque.
@MainActor
@Observable
final class Seance {

    private(set) var livre: Livre
    let texte: TexteLivre
    let natives: [Bool]
    let phrases: [Range<Int>]
    let passages: [Range<Int>]

    /// Vrai des que l'on veut entendre le livre, meme si le son attend encore.
    private(set) var enLecture = false
    /// La lecture attend que le passage courant soit mis en voix.
    private(set) var enAttente = false
    private(set) var position = 0
    private(set) var enGeneration: Set<Int> = []
    private(set) var toutGenerer = false
    /// Le sommaire : titres reperes dans le texte et reperes poses a la main.
    private(set) var chapitres: [Chapitre] = []
    /// Compte les deplacements voulus (sommaire, note) : le texte s'y recale.
    private(set) var sauts = 0
    /// Minuterie : la lecture s'arrete a cette heure, ou a cet endroit du texte.
    private(set) var arretLe: Date?
    private(set) var arretAuTexte: Int?
    var erreur: String?
    var brouillon: Brouillon?
    let dictee = Dictee()

    private let magasin: Magasin
    private let habitudes: Habitudes
    private let titresReperes: [Chapitre]
    private var dernierBattement = Date()
    private let lecteur = AVPlayer()
    private var observateur: Any?
    private var finDePiste: NSObjectProtocol?
    private var interruption: NSObjectProtocol?
    private var pisteChargee: Int?
    private var battements = 0
    private var echecs: [Int: Int] = [:]
    private var index: IndexLivre?
    private var reperageEnCours = false
    private var dernierReperage = -1000.0
    /// Ou en etait l'ecoute au dernier battement, dans l'unite de `entendu`.
    private var dernierPoint: Double?

    init(livre: Livre, stocke: TexteStocke, magasin: Magasin, habitudes: Habitudes) {
        self.livre = livre
        self.magasin = magasin
        self.habitudes = habitudes
        let texte = TexteLivre(pages: stocke.pages.map { $0 ?? "" })
        self.texte = texte
        self.natives = stocke.natives
        let phrases = texte.phrases()
        self.phrases = phrases
        self.passages = TexteLivre.passages(phrases)
        self.titresReperes = Plan.reperer(texte, souple: !livre.aDesPages)
        self.chapitres = Plan.fusionner(titresReperes, manuels: livre.chapitres ?? [],
                                        ecartes: livre.titresEcartes ?? [])
        self.position = min(livre.position, texte.longueur)
        self.livre.indice = min(livre.indice, max(0, nombreDePistes - 1))
        // Un livre d'avant le suivi : tout ce qui precede l'arret est tenu
        // pour ecoute, comme l'appli le montrait jusque-la.
        if self.livre.entendu == nil {
            let acquis = livre.mode == .narration ? Double(self.position) : self.livre.tempsGlobal
            self.livre.entendu = Plages(0..<max(0, acquis))
        }
        // Un livre deja entame ne fete pas apres coup les quarts deja passes.
        if self.livre.palier == nil { self.livre.palier = min(4, Int(avancement * 4)) }

        observateur = lecteur.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main
        ) { [weak self] instant in
            MainActor.assumeIsolated { self?.battre(instant.seconds) }
        }
        finDePiste = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main
        ) { [weak self] avis in
            let objet = avis.object as AnyObject?
            MainActor.assumeIsolated {
                guard let self, objet === self.lecteur.currentItem else { return }
                self.avancer()
            }
        }
        interruption = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] avis in
            let brut = avis.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            MainActor.assumeIsolated {
                guard let self, brut == AVAudioSession.InterruptionType.began.rawValue,
                      self.brouillon == nil else { return }
                self.pause()
            }
        }
        brancherTelecommande()
    }

    /// A appeler avant d'abandonner la seance (autre livre ouvert).
    func fermer() {
        pause()
        dictee.annuler()
        if let observateur { lecteur.removeTimeObserver(observateur) }
        observateur = nil
        for abonnement in [finDePiste, interruption] {
            if let abonnement { NotificationCenter.default.removeObserver(abonnement) }
        }
        lecteur.replaceCurrentItem(with: nil)
        let centre = MPRemoteCommandCenter.shared()
        for commande in [centre.playCommand, centre.pauseCommand, centre.togglePlayPauseCommand,
                         centre.skipForwardCommand, centre.skipBackwardCommand,
                         centre.nextTrackCommand, centre.previousTrackCommand] {
            commande.removeTarget(nil)
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    // MARK: - Reperes

    var nombreDePistes: Int {
        livre.mode == .narration ? passages.count : livre.pistes.count
    }

    private var reperes: Reperes {
        Reperes(ancres: livre.ancres, duree: livre.dureeTotale, longueur: texte.longueur)
    }

    private func positionCalculee() -> Int {
        switch livre.mode {
        case .narration:
            guard passages.indices.contains(livre.indice) else { return 0 }
            let passage = passages[livre.indice]
            let duree = livre.durees[livre.indice] ?? 0
            let part = duree > 0 ? min(1, max(0, livre.temps / duree)) : 0
            return passage.lowerBound + Int(Double(passage.count) * part)
        case .enregistrement:
            return reperes.position(a: livre.tempsGlobal)
        }
    }

    var passageCourant: Int { TexteLivre.indice(dans: passages, de: position) }

    /// La phrase que l'on est en train d'entendre.
    var phraseCourante: Range<Int>? {
        phrases.isEmpty ? nil : phrases[TexteLivre.indice(dans: phrases, de: position)]
    }

    var pageCourante: Int { texte.page(de: position) }

    /// Duree de la piste ou du passage en cours.
    var dureeCourante: Double {
        switch livre.mode {
        case .narration: livre.durees[livre.indice] ?? 0
        case .enregistrement: livre.pistes.indices.contains(livre.indice) ? livre.pistes[livre.indice].duree : 0
        }
    }

    var passagesPrets: Int { livre.durees.count }

    // MARK: - Lecture

    private func urlCourante() -> URL? {
        switch livre.mode {
        case .narration:
            guard livre.durees[livre.indice] != nil else { return nil }
            return Magasin.passage(livre.id, livre.indice)
        case .enregistrement:
            guard livre.pistes.indices.contains(livre.indice) else { return nil }
            return Magasin.audio(livre.id).appendingPathComponent(livre.pistes[livre.indice].fichier)
        }
    }

    private func preparerPiste() -> Bool {
        if livre.mode == .narration {
            // Un passage sans texte lisible (page blanche, image) n'a pas de son.
            while let duree = livre.durees[livre.indice], duree <= 0, livre.indice < passages.count - 1 {
                let muet = passages[livre.indice]
                retenir(Double(muet.lowerBound)..<Double(muet.upperBound))
                livre.indice += 1
                livre.temps = 0
            }
        }
        guard let url = urlCourante() else { return false }
        if pisteChargee != livre.indice {
            lecteur.replaceCurrentItem(with: AVPlayerItem(url: url))
            pisteChargee = livre.indice
        }
        lecteur.seek(to: CMTime(seconds: livre.temps, preferredTimescale: 600),
                     toleranceBefore: .zero, toleranceAfter: .zero)
        return true
    }

    func jouer() {
        guard nombreDePistes > 0 else { return }
        erreur = nil
        // Une minuterie deja echue pendant une pause ne coupe pas la reprise.
        if minuterieEchue(Date()) {
            arretLe = nil
            arretAuTexte = nil
        }
        Son.sessionDeLecture()
        prevoir()
        enLecture = true
        guard preparerPiste() else {
            // Narration : le passage n'est pas encore mis en voix.
            enAttente = livre.mode == .narration
            if !enAttente { enLecture = false }
            return
        }
        enAttente = false
        dernierBattement = Date()
        dernierPoint = point
        lecteur.playImmediately(atRate: livre.vitesse)
        annoncer()
    }

    func pause() {
        lecteur.pause()
        let ecoutait = enLecture
        if ecoutait { livre.ecoute = Date() }
        enLecture = false
        enAttente = false
        sauver()
        if ecoutait { habitudes.retenir(titre: livre.titre, extrait: livre.extrait ?? "") }
        habitudes.sauver()
        habitudes.planifier()
        annoncer()
    }

    func basculer() { enLecture ? pause() : jouer() }

    private func battre(_ secondes: Double) {
        guard enLecture, !enAttente, secondes.isFinite, lecteur.currentItem != nil,
              pisteChargee == livre.indice else { return }
        livre.temps = secondes
        position = positionCalculee()
        noter(point)
        battements += 1
        // Le temps d'ecoute se compte a l'horloge, pas au compteur du fichier :
        // vingt minutes a vitesse double restent vingt minutes.
        let maintenant = Date()
        let ecoule = maintenant.timeIntervalSince(dernierBattement)
        dernierBattement = maintenant
        if ecoule > 0, ecoule < 3 { habitudes.ecouter(ecoule) }
        feterLePalier()
        if minuterieEchue(maintenant) {
            arretLe = nil
            arretAuTexte = nil
            pause()
            return
        }
        if battements % 20 == 0 { sauver(); annoncer() }
        if livre.mode == .enregistrement, brouillon == nil,
           abs(livre.tempsGlobal - dernierReperage) >= 90 {
            dernierReperage = livre.tempsGlobal
            let instant = (livre.indice, livre.temps)
            Task { _ = await reperer(instant) }
        }
    }

    private func avancer() {
        // La piste est allee au bout : ses dernieres fractions de seconde
        // comptent aussi.
        let bout = livre.mode == .narration ? Double(texte.longueur) : livre.dureeTotale
        noter(livre.indice < nombreDePistes - 1 ? finDePisteCourante : bout)
        guard livre.indice < nombreDePistes - 1 else {
            pause()
            return
        }
        livre.indice += 1
        livre.temps = 0
        position = positionCalculee()
        if enLecture { jouer() }
    }

    // MARK: - Ce qui est entendu

    /// L'endroit ou l'on est, dans l'unite de `entendu`.
    private var point: Double {
        livre.mode == .narration ? Double(positionCalculee()) : livre.tempsGlobal
    }

    private var finDePisteCourante: Double {
        switch livre.mode {
        case .narration:
            return passages.indices.contains(livre.indice) ? Double(passages[livre.indice].upperBound) : point
        case .enregistrement:
            return livre.pistes.prefix(livre.indice + 1).reduce(0) { $0 + $1.duree }
        }
    }

    /// Un blanc entre deux passages ou quelques secondes ne font pas un trou.
    private var tolerance: Double { livre.mode == .narration ? 200 : 5 }

    private func retenir(_ plage: Range<Double>) {
        var plages = livre.entendu ?? Plages()
        plages.ajouter(plage, tolerance: tolerance)
        livre.entendu = plages
    }

    /// Retient ce qui vient d'etre entendu depuis le dernier battement. Un
    /// ecart plus grand que ce que la voix a pu dire dans l'intervalle n'est
    /// pas de l'ecoute : c'est un deplacement.
    private func noter(_ nouveau: Double) {
        defer { dernierPoint = nouveau }
        guard let depuis = dernierPoint, nouveau > depuis else { return }
        let ecoule = min(30, max(0, Date().timeIntervalSince(dernierBattement)))
        // Unites parcourues par seconde : des secondes pour un enregistrement,
        // des caracteres pour une narration.
        var allure = Double(max(0.5, livre.vitesse))
        if livre.mode == .narration {
            let duree = livre.durees[livre.indice] ?? 0
            let taille = passages.indices.contains(livre.indice) ? Double(passages[livre.indice].count) : 0
            allure *= duree > 0 && taille > 0 ? taille / duree : 20
        }
        guard nouveau - depuis <= (ecoule + 1) * allure else { return }
        retenir(depuis..<nouveau)
    }

    /// La part de ce chapitre reellement entendue, de 0 a 1.
    func part(entendueDuChapitre indice: Int) -> Double {
        guard chapitres.indices.contains(indice) else { return 0 }
        return livre.entendu?.part(de: etendue(duChapitre: indice)) ?? 0
    }

    /// Coche ou decoche un chapitre a la main : lu sur papier, ou a reecouter.
    func marquer(chapitre indice: Int, entendu: Bool) {
        guard chapitres.indices.contains(indice) else { return }
        let plage = etendue(duChapitre: indice)
        if entendu {
            retenir(plage)
        } else {
            var plages = livre.entendu ?? Plages()
            plages.retirer(plage)
            livre.entendu = plages
        }
        sauver()
    }

    private func etendue(duChapitre indice: Int) -> Range<Double> {
        let debut = chapitres[indice].debut
        let terme = max(debut, Plan.fin(chapitres, indice, longueur: texte.longueur))
        switch livre.mode {
        case .narration:
            return Double(debut)..<Double(terme)
        case .enregistrement:
            let depart = reperes.temps(a: debut)
            return depart..<max(depart, reperes.temps(a: terme))
        }
    }

    // MARK: - Deplacements

    private func deplacer(indice: Int, temps: Double) {
        livre.indice = max(0, min(indice, nombreDePistes - 1))
        livre.temps = max(0, temps)
        position = positionCalculee()
        dernierReperage = -1000
        if enLecture {
            jouer()
        } else {
            sauver()
        }
    }

    /// Avance ou recule de quelques secondes, en traversant au besoin les
    /// pistes et les passages.
    func sauter(_ secondes: Double) {
        switch livre.mode {
        case .enregistrement:
            let cible = livre.piste(a: livre.tempsGlobal + secondes)
            deplacer(indice: cible.indice, temps: cible.temps)
        case .narration:
            var indice = livre.indice
            var temps = livre.temps + secondes
            while temps < 0, indice > 0 {
                guard let precedente = livre.durees[indice - 1] else { temps = 0; break }
                indice -= 1
                temps += precedente
            }
            while let duree = livre.durees[indice], temps >= duree, indice < passages.count - 1 {
                temps -= duree
                indice += 1
            }
            if livre.durees[indice] == nil { temps = 0 }
            deplacer(indice: indice, temps: temps)
        }
    }

    /// Reprend la lecture a cet endroit du texte.
    func aller(auTexte cible: Int) {
        sauts += 1
        switch livre.mode {
        case .narration:
            let indice = TexteLivre.indice(dans: passages, de: cible)
            guard passages.indices.contains(indice) else { return }
            let passage = passages[indice]
            let part = Double(max(0, cible - passage.lowerBound)) / Double(max(1, passage.count))
            deplacer(indice: indice, temps: (livre.durees[indice] ?? 0) * min(part, 0.98))
        case .enregistrement:
            let piste = livre.piste(a: reperes.temps(a: cible))
            deplacer(indice: piste.indice, temps: piste.temps)
        }
    }

    func regler(vitesse: Float) {
        livre.vitesse = vitesse
        if enLecture, !enAttente { lecteur.rate = vitesse }
        sauver()
    }

    func modifier(_ changement: (inout Livre) -> Void) {
        changement(&livre)
        sauver()
    }

    /// Temps d'ecoute qu'il reste, a la vitesse choisie.
    var reste: Double {
        let vitesse = Double(max(0.5, livre.vitesse))
        let acquis = livre.entendu?.total ?? 0
        switch livre.mode {
        case .enregistrement:
            return max(0, livre.dureeTotale - acquis) / vitesse
        case .narration:
            return max(0, Double(texte.longueur) - acquis) / debit / vitesse
        }
    }

    /// Caracteres lus par seconde : mesure sur les passages deja mis en voix ;
    /// a defaut, le debit d'une lecture posee (environ quinze).
    private var debit: Double {
        var caracteres = 0, secondes = 0.0
        for (indice, duree) in livre.durees where duree > 0 && passages.indices.contains(indice) {
            caracteres += passages[indice].count
            secondes += duree
        }
        return secondes > 30 ? Double(caracteres) / secondes : 15
    }

    // MARK: - Sommaire

    /// Le titre sous lequel on se trouve.
    var chapitreCourant: Int? { Plan.courant(chapitres, a: position) }

    func fin(duChapitre indice: Int) -> Int {
        Plan.fin(chapitres, indice, longueur: texte.longueur)
    }

    /// Temps d'ecoute d'un endroit du texte a un autre, a vitesse normale.
    /// Pour un enregistrement, c'est une estimation tant que les reperes sont
    /// rares.
    func duree(de debut: Int, a fin: Int) -> Double {
        switch livre.mode {
        case .enregistrement:
            return max(0, reperes.temps(a: fin) - reperes.temps(a: debut))
        case .narration:
            return Double(max(0, fin - debut)) / debit
        }
    }

    func aller(auChapitre indice: Int) {
        guard chapitres.indices.contains(indice) else { return }
        aller(auTexte: chapitres[indice].debut)
    }

    /// Titre suivant (+1) ou precedent (-1). Reculer ramene d'abord au debut
    /// du chapitre en cours, comme la touche « precedent » d'un lecteur.
    func changerDeChapitre(_ pas: Int) {
        guard !chapitres.isEmpty else { return }
        let courant = chapitreCourant ?? -1
        var cible = courant + 1
        if pas < 0 {
            let entame = courant >= 0 && position - chapitres[courant].debut > 400
            cible = entame ? courant : courant - 1
        }
        if cible < 0 {
            aller(auTexte: 0)
        } else {
            aller(auChapitre: cible)
        }
    }

    private func refaireLeSommaire() {
        chapitres = Plan.fusionner(titresReperes, manuels: livre.chapitres ?? [],
                                   ecartes: livre.titresEcartes ?? [])
    }

    /// Pose un repere a la phrase qui contient cette position.
    func ajouterChapitre(_ titre: String, a cible: Int) {
        let net = titre.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !net.isEmpty, !phrases.isEmpty else { return }
        let debut = phrases[TexteLivre.indice(dans: phrases, de: cible)].lowerBound
        var manuels = (livre.chapitres ?? []).filter { $0.debut != debut }
        manuels.append(Chapitre(titre: net, niveau: 1, debut: debut, fin: debut, manuel: true))
        livre.chapitres = manuels
        refaireLeSommaire()
        sauver()
    }

    /// Retire un titre du sommaire : un repere pose a la main disparait, un
    /// titre repere a tort est ecarte.
    func retirer(_ chapitre: Chapitre) {
        if chapitre.manuel {
            livre.chapitres?.removeAll { $0.debut == chapitre.debut }
        } else {
            livre.titresEcartes = (livre.titresEcartes ?? []) + [chapitre.debut]
        }
        refaireLeSommaire()
        sauver()
    }

    // MARK: - Minuterie

    private func minuterieEchue(_ maintenant: Date) -> Bool {
        if let arretLe, maintenant >= arretLe { return true }
        if let arretAuTexte, position >= arretAuTexte { return true }
        return false
    }

    /// Arrete la lecture dans tant de minutes ; `nil` annule.
    func arreter(dans minutes: Int?) {
        arretAuTexte = nil
        arretLe = minutes.map { Date().addingTimeInterval(Double($0) * 60) }
        if arretLe != nil, !enLecture { jouer() }
    }

    /// Arrete la lecture a la fin du chapitre en cours.
    func arreterEnFinDeChapitre() {
        guard let courant = chapitreCourant else { return }
        arretLe = nil
        arretAuTexte = fin(duChapitre: courant)
        if !enLecture { jouer() }
    }

    /// La part du livre reellement ecoutee.
    var avancement: Double {
        let total = livre.mode == .narration ? Double(texte.longueur) : livre.dureeTotale
        return total > 0 ? min(1, (livre.entendu?.total ?? 0) / total) : 0
    }

    private func feterLePalier() {
        guard let palier = Journal.palier(avant: livre.palier ?? 0, avancement: avancement) else { return }
        livre.palier = palier
        let titres = [1: "Un quart du livre", 2: "La moitié du livre", 3: "Les trois quarts", 4: "Livre terminé"]
        let notes = livre.notes.count
        habitudes.feter(Fete(
            symbole: palier == 4 ? "checkmark.seal.fill" : "flag.fill",
            titre: titres[palier] ?? "",
            detail: notes > 0 ? "\(notes) note\(notes > 1 ? "s" : "") en marge jusqu'ici." : livre.titre))
    }

    func sauver() {
        livre.position = position
        if let phrase = phraseCourante {
            livre.extrait = String(texte.lisible(phrase).prefix(160))
        }
        magasin.enregistrer(livre)
    }

    // MARK: - Ecran verrouille

    private func brancherTelecommande() {
        let centre = MPRemoteCommandCenter.shared()
        centre.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.jouer() }
            return .success
        }
        centre.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        centre.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.basculer() }
            return .success
        }
        centre.skipBackwardCommand.preferredIntervals = [30]
        centre.skipBackwardCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.sauter(-30) }
            return .success
        }
        centre.skipForwardCommand.preferredIntervals = [30]
        centre.skipForwardCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.sauter(30) }
            return .success
        }
        // « Piste suivante » des ecouteurs et de l'auto : le titre suivant.
        centre.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.changerDeChapitre(1) }
            return .success
        }
        centre.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.changerDeChapitre(-1) }
            return .success
        }
    }

    private func annoncer() {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: livre.titre,
            MPMediaItemPropertyArtist: chapitreCourant.map { chapitres[$0].titre }
                ?? (livre.aDesPages ? "Page \(pageCourante + 1) sur \(livre.nombrePages)" : "Marge"),
            MPMediaItemPropertyPlaybackDuration: dureeCourante,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: livre.temps,
            MPNowPlayingInfoPropertyPlaybackRate: enLecture && !enAttente ? Double(livre.vitesse) : 0,
        ]
    }

    // MARK: - Mise en voix

    /// Met en voix les passages a venir, deux a la fois : assez d'avance pour
    /// ne jamais attendre, sans payer d'un coup un livre qu'on ne finira
    /// peut-etre pas. `toutGenerer` leve la limite (ecoute hors ligne).
    func prevoir() {
        guard livre.mode == .narration else { return }
        let horizon = toutGenerer ? passages.count : min(passages.count, livre.indice + 8)
        var candidats = Array(min(livre.indice, horizon)..<horizon)
        if toutGenerer { candidats += Array(0..<min(livre.indice, passages.count)) }
        for indice in candidats where enGeneration.count < 2 {
            if livre.durees[indice] == nil, !enGeneration.contains(indice) { mettreEnVoix(indice) }
        }
        if toutGenerer, livre.durees.count >= passages.count { toutGenerer = false }
    }

    private func mettreEnVoix(_ indice: Int) {
        enGeneration.insert(indice)
        let contenu = texte.lisible(passages[indice])
        let (voix, style, id) = (livre.voix, livre.style, livre.id)
        Task {
            do {
                var duree = 0.0
                if contenu.contains(where: \.isLetter) {
                    let wav = try await Gemini.dire(contenu, voix: voix, style: style)
                    let sortie = Magasin.passage(id, indice)
                    duree = try await Task.detached { try Son.compresser(wav: wav, vers: sortie) }.value
                }
                enGeneration.remove(indice)
                livre.durees[indice] = duree
                sauver()
                if enAttente, livre.indice == indice { jouer() }
                prevoir()
            } catch {
                enGeneration.remove(indice)
                echecs[indice, default: 0] += 1
                if error is GeminiFormats.Erreur, echecs[indice, default: 0] >= 2 {
                    // Gemini refuse ce passage precis : on le saute plutot que
                    // de bloquer tout le livre.
                    livre.durees[indice] = 0
                    sauver()
                    erreur = "Un passage de la page \(texte.page(de: passages[indice].lowerBound) + 1) n'a pas pu être mis en voix ; il est sauté."
                    if enAttente, livre.indice == indice { jouer() }
                    prevoir()
                } else if error is GeminiFormats.Erreur {
                    prevoir()
                } else {
                    erreur = error.localizedDescription
                    toutGenerer = false
                    if enAttente { enAttente = false; enLecture = false }
                }
            }
        }
    }

    /// Met tout le livre en voix d'une traite, pour l'ecouter hors ligne.
    func genererTout(_ actif: Bool) {
        toutGenerer = actif
        if actif { prevoir() }
    }

    /// Efface la narration deja produite (pour changer de voix).
    func refaireLaNarration() {
        pause()
        lecteur.replaceCurrentItem(with: nil)
        pisteChargee = nil
        try? FileManager.default.removeItem(at: Magasin.audio(livre.id))
        try? FileManager.default.createDirectory(at: Magasin.audio(livre.id), withIntermediateDirectories: true)
        livre.durees = [:]
        livre.temps = 0
        echecs = [:]
        sauver()
    }

    // MARK: - Reperage d'un enregistrement

    private func indexDuLivre() async -> IndexLivre {
        if let index { return index }
        let texte = self.texte
        let neuf = await Task.detached { IndexLivre(mots: texte.mots()) }.value
        index = neuf
        return neuf
    }

    /// Ecoute les vingt-cinq dernieres secondes du narrateur et les retrouve
    /// dans le texte. Pose une ancre et rend la position, ou rien.
    private func reperer(_ instant: (indice: Int, temps: Double)) async -> Int? {
        guard livre.mode == .enregistrement, !reperageEnCours, !dictee.active,
              livre.pistes.indices.contains(instant.indice) else { return nil }
        reperageEnCours = true
        defer { reperageEnCours = false }
        let index = await indexDuLivre()
        let fichier = Magasin.audio(livre.id).appendingPathComponent(livre.pistes[instant.indice].fichier)
        guard let entendu = await Reperage.transcrire(
            fichier, de: max(0, instant.temps - 25), a: instant.temps, langue: livre.langue) else { return nil }
        let global = livre.pistes.prefix(instant.indice).reduce(0) { $0 + $1.duree } + instant.temps
        let attendu = index.indiceDuMot(a: reperes.position(a: global))
        guard let trouve = index.localiser(entendu, attendu: attendu) else { return nil }
        let cible = index.mots[trouve.dernier].fin
        var nouveaux = reperes
        if nouveaux.ajouter(Ancre(temps: global, position: cible, manuelle: false)) {
            livre.ancres = nouveaux.ancres
            position = positionCalculee()
            sauver()
        }
        return cible
    }

    /// « Je suis ici » : le narrateur en est a cet endroit du texte.
    func recaler(sur cible: Int) {
        guard livre.mode == .enregistrement else { return }
        var nouveaux = reperes
        nouveaux.ajouter(Ancre(temps: livre.tempsGlobal, position: cible, manuelle: true))
        livre.ancres = nouveaux.ancres
        position = positionCalculee()
        sauver()
    }

    // MARK: - Notes

    private var langueDesNotes: String {
        UserDefaults.standard.string(forKey: "langueNotes") ?? "fr-CA"
    }

    private func phrase(pour position: Int) -> Range<Int> {
        // On reagit toujours un peu apres avoir entendu : on recule de deux
        // ou trois secondes de texte avant de choisir la phrase.
        phrases.isEmpty ? 0..<0 : phrases[TexteLivre.indice(dans: phrases, de: max(0, position - 40))]
    }

    /// Met le livre en pause et ouvre le micro — ou, au clavier, une simple
    /// zone de texte.
    func commencerNote(auClavier: Bool = false) {
        guard brouillon == nil, !phrases.isEmpty else { return }
        let reprendre = enLecture
        pause()
        let nom = UUID().uuidString + ".m4a"
        brouillon = Brouillon(position: position, instant: (livre.indice, livre.temps),
                              reprendre: reprendre, fichier: nom, auClavier: auClavier)
        if auClavier { return }
        let fichier = Magasin.voix(livre.id).appendingPathComponent(nom)
        let langue = langueDesNotes
        Task { await dictee.demarrer(langue: langue, fichier: fichier) }
    }

    /// Garde la note. `tape` est le texte d'une note ecrite au clavier ; une
    /// note tapee restee vide est abandonnee.
    func garderNote(tape: String = "") async {
        guard let brouillon else { return }
        let dicte: String
        if brouillon.auClavier {
            dicte = tape.trimmingCharacters(in: .whitespacesAndNewlines)
            if dicte.isEmpty { annulerNote(); return }
        } else {
            dicte = await dictee.arreter().trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let plage = phrase(pour: brouillon.position)
        let fichier = Magasin.voix(livre.id).appendingPathComponent(brouillon.fichier)
        let taille = (try? fichier.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        let note = Note(texte: dicte.isEmpty ? "(note vocale)" : dicte,
                        debut: plage.lowerBound, fin: plage.upperBound,
                        approximative: livre.mode == .enregistrement,
                        enregistrement: taille > 2000 ? brouillon.fichier : nil)
        livre.notes.append(note)
        sauver()
        habitudes.noter()
        self.brouillon = nil

        if livre.mode == .enregistrement {
            // L'endroit exact est cherche apres coup, pour ne pas faire
            // attendre le micro.
            let instant = brouillon.instant
            Task {
                guard let cible = await reperer(instant),
                      let i = livre.notes.firstIndex(where: { $0.id == note.id }) else { return }
                let precise = phrase(pour: cible)
                livre.notes[i].debut = precise.lowerBound
                livre.notes[i].fin = precise.upperBound
                livre.notes[i].approximative = false
                sauver()
            }
        }
        if brouillon.reprendre { jouer() }
    }

    func annulerNote() {
        guard let brouillon else { return }
        dictee.annuler()
        try? FileManager.default.removeItem(at: Magasin.voix(livre.id).appendingPathComponent(brouillon.fichier))
        self.brouillon = nil
        if brouillon.reprendre { jouer() }
    }

    func corriger(_ note: Note, texte nouveau: String) {
        guard let i = livre.notes.firstIndex(where: { $0.id == note.id }) else { return }
        livre.notes[i].texte = nouveau
        sauver()
    }

    /// Accroche la note a la phrase precedente (-1) ou suivante (+1).
    func decaler(_ note: Note, de pas: Int) {
        guard let i = livre.notes.firstIndex(where: { $0.id == note.id }), !phrases.isEmpty else { return }
        let actuelle = TexteLivre.indice(dans: phrases, de: note.debut)
        let cible = phrases[max(0, min(phrases.count - 1, actuelle + pas))]
        livre.notes[i].debut = cible.lowerBound
        livre.notes[i].fin = cible.upperBound
        livre.notes[i].approximative = false
        sauver()
    }

    func supprimer(_ note: Note) {
        if let nom = note.enregistrement {
            try? FileManager.default.removeItem(at: Magasin.voix(livre.id).appendingPathComponent(nom))
        }
        livre.notes.removeAll { $0.id == note.id }
        sauver()
    }

    func voix(de note: Note) -> URL? {
        note.enregistrement.map { Magasin.voix(livre.id).appendingPathComponent($0) }
    }

    /// Les notes accrochees a un passage, dans l'ordre du texte.
    func notes(du passage: Range<Int>) -> [Note] {
        livre.notes.filter { passage.contains($0.debut) }.sorted { $0.debut < $1.debut }
    }
}
