import AVFoundation
import Speech

/// Pour un enregistrement existant : transcrit quelques secondes de la voix du
/// narrateur afin de retrouver ou il en est dans le texte.
enum Reperage {

    private final class Unique: @unchecked Sendable {
        private let verrou = NSLock()
        private var fait = false
        func premier() -> Bool {
            verrou.lock(); defer { verrou.unlock() }
            if fait { return false }
            fait = true
            return true
        }
    }

    static func transcrire(_ fichier: URL, de debut: Double, a fin: Double, langue: String) async -> String? {
        guard fin - debut >= 4,
              await withCheckedContinuation({ suite in
                  SFSpeechRecognizer.requestAuthorization { suite.resume(returning: $0 == .authorized) }
              }),
              let reconnaisseur = SFSpeechRecognizer(locale: Locale(identifier: langue)),
              reconnaisseur.isAvailable else { return nil }

        // La reconnaissance ne sait pas viser un intervalle : on decoupe
        // l'extrait dans un fichier temporaire.
        let extrait = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a")
        defer { try? FileManager.default.removeItem(at: extrait) }
        guard let export = AVAssetExportSession(asset: AVURLAsset(url: fichier),
                                                presetName: AVAssetExportPresetAppleM4A) else { return nil }
        export.outputURL = extrait
        export.outputFileType = .m4a
        export.timeRange = CMTimeRange(start: CMTime(seconds: debut, preferredTimescale: 600),
                                       end: CMTime(seconds: fin, preferredTimescale: 600))
        await export.export()
        guard export.status == .completed else { return nil }

        let requete = SFSpeechURLRecognitionRequest(url: extrait)
        requete.shouldReportPartialResults = false
        if reconnaisseur.supportsOnDeviceRecognition { requete.requiresOnDeviceRecognition = true }
        let unique = Unique()
        return await withCheckedContinuation { (suite: CheckedContinuation<String?, Never>) in
            reconnaisseur.recognitionTask(with: requete) { resultat, erreur in
                if let resultat, resultat.isFinal {
                    if unique.premier() { suite.resume(returning: resultat.bestTranscription.formattedString) }
                } else if erreur != nil {
                    if unique.premier() { suite.resume(returning: nil) }
                }
            }
        }
    }
}
