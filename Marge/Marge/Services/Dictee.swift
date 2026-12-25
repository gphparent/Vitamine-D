import AVFoundation
import Observation
import Speech

/// La dictee d'une note : le micro est transcrit au fil de l'eau, sur
/// l'appareil quand la langue le permet, et la voix est gardee dans un
/// fichier au cas ou la transcription se serait trompee.
@MainActor
@Observable
final class Dictee {

    private(set) var texte = ""
    private(set) var active = false
    var erreur: String?

    /// Ce que le fil audio a le droit de toucher.
    private final class Tuyau: @unchecked Sendable {
        private let verrou = NSLock()
        private var requete: SFSpeechAudioBufferRecognitionRequest?
        private var fichier: AVAudioFile?

        func brancher(_ requete: SFSpeechAudioBufferRecognitionRequest?) {
            verrou.lock(); self.requete = requete; verrou.unlock()
        }
        func ouvrir(_ fichier: AVAudioFile?) {
            verrou.lock(); self.fichier = fichier; verrou.unlock()
        }
        func recevoir(_ tampon: AVAudioPCMBuffer) {
            verrou.lock()
            requete?.append(tampon)
            try? fichier?.write(from: tampon)
            verrou.unlock()
        }
    }

    private let moteur = AVAudioEngine()
    private let tuyau = Tuyau()
    private var reconnaisseur: SFSpeechRecognizer?
    private var tache: SFSpeechRecognitionTask?
    private var acquis = ""
    private var partiel = ""
    private var generation = 0

    static func autorisations() async -> String? {
        let micro = await AVAudioApplication.requestRecordPermission()
        guard micro else { return "Autorise le micro pour Marge dans Réglages." }
        let parole = await withCheckedContinuation { suite in
            SFSpeechRecognizer.requestAuthorization { suite.resume(returning: $0) }
        }
        return parole == .authorized ? nil : "Autorise la reconnaissance vocale pour Marge dans Réglages."
    }

    func demarrer(langue: String, fichier: URL) async {
        guard !active else { return }
        texte = ""; acquis = ""; partiel = ""; erreur = nil
        if let refus = await Self.autorisations() { erreur = refus; return }
        do {
            try Son.sessionDeDictee()
            let entree = moteur.inputNode
            let format = entree.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                erreur = "Le micro n'est pas disponible."
                return
            }
            tuyau.ouvrir(try? AVAudioFile(forWriting: fichier, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: format.sampleRate,
                AVNumberOfChannelsKey: format.channelCount,
                AVEncoderBitRateKey: 32_000,
            ]))
            let tuyau = self.tuyau
            entree.removeTap(onBus: 0)
            entree.installTap(onBus: 0, bufferSize: 2048, format: format) { tampon, _ in
                tuyau.recevoir(tampon)
            }
            moteur.prepare()
            try moteur.start()
            active = true
            reconnaisseur = SFSpeechRecognizer(locale: Locale(identifier: langue))
            if reconnaisseur?.isAvailable != true {
                erreur = "La dictée n'est pas disponible en ce moment : ta voix est enregistrée, tu pourras écrire la note à la main."
            } else {
                ecouter()
            }
        } catch {
            erreur = "Le micro n'a pas pu démarrer : \(error.localizedDescription)"
            arreterLeMoteur()
        }
    }

    /// Une reconnaissance s'arrete d'elle-meme apres un silence ou une minute :
    /// on garde ce qu'elle a compris et on en relance une autre tant que la
    /// note n'est pas terminee.
    private func ecouter() {
        guard active, let reconnaisseur else { return }
        generation += 1
        let courante = generation
        let requete = SFSpeechAudioBufferRecognitionRequest()
        requete.shouldReportPartialResults = true
        requete.addsPunctuation = true
        if reconnaisseur.supportsOnDeviceRecognition { requete.requiresOnDeviceRecognition = true }
        tuyau.brancher(requete)
        tache = reconnaisseur.recognitionTask(with: requete) { [weak self] resultat, erreur in
            let entendu = resultat?.bestTranscription.formattedString
            let fini = resultat?.isFinal == true || erreur != nil
            Task { @MainActor in
                guard let self, courante == self.generation else { return }
                if let entendu { self.partiel = entendu }
                if fini {
                    self.acquis = self.assemble()
                    self.partiel = ""
                    if self.active { self.ecouter() }
                }
                self.texte = self.assemble()
            }
        }
    }

    private func assemble() -> String {
        [acquis, partiel].filter { !$0.isEmpty }.joined(separator: " ")
    }

    private func arreterLeMoteur() {
        if moteur.isRunning { moteur.stop() }
        moteur.inputNode.removeTap(onBus: 0)
        tuyau.brancher(nil)
        tuyau.ouvrir(nil)
        active = false
    }

    /// Arrete le micro et rend la transcription. Attend un court instant que
    /// la reconnaissance rende ses derniers mots.
    func arreter() async -> String {
        guard active else { return texte }
        let requeteEnCours = tache
        arreterLeMoteur()
        requeteEnCours?.finish()
        try? await Task.sleep(nanoseconds: 700_000_000)
        generation += 1
        tache?.cancel()
        tache = nil
        texte = assemble()
        Son.sessionDeLecture()
        return texte
    }

    func annuler() {
        generation += 1
        tache?.cancel()
        tache = nil
        arreterLeMoteur()
        Son.sessionDeLecture()
    }
}
