import AVFoundation

enum Son {

    /// Session de lecture : le son continue ecran verrouille. Pendant une
    /// dictee, la session passe en lecture-enregistrement puis revient.
    static func sessionDeLecture() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio)
        try? session.setActive(true)
    }

    static func sessionDeDictee() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default,
                                options: [.defaultToSpeaker, .allowBluetooth])
        try session.setActive(true)
    }

    /// Compresse le WAV rendu par Gemini en AAC : un livre de dix heures passe
    /// d'un gigaoctet et demi a une centaine de megaoctets. Rend la duree.
    static func compresser(wav: Data, vers sortie: URL) throws -> Double {
        let temporaire = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".wav")
        try wav.write(to: temporaire)
        defer { try? FileManager.default.removeItem(at: temporaire) }

        let source = try AVAudioFile(forReading: temporaire)
        let format = source.processingFormat
        let images = AVAudioFrameCount(source.length)
        guard images > 0, let tampon = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: images) else {
            throw Gemini.Erreur.refus("Le son reçu est vide.")
        }
        try source.read(into: tampon)

        try? FileManager.default.removeItem(at: sortie)
        // Le fichier doit etre libere pour que l'en-tete AAC soit ecrit.
        do {
            let cible = try AVAudioFile(forWriting: sortie, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: format.sampleRate,
                AVNumberOfChannelsKey: format.channelCount,
                AVEncoderBitRateKey: 48_000,
            ])
            try cible.write(from: tampon)
        }
        return Double(source.length) / format.sampleRate
    }

    static func duree(de fichier: URL) async -> Double {
        let duree = try? await AVURLAsset(url: fichier).load(.duration)
        let secondes = duree.map { CMTimeGetSeconds($0) } ?? 0
        return secondes.isFinite ? max(0, secondes) : 0
    }
}
