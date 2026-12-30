import AppIntents

/// « Reprendre ma lecture », offert a Siri, a Raccourcis et a ses
/// automatisations : la voix repart sans qu'on ouvre l'appli. Branchee sur
/// « quand mes ecouteurs se connectent » ou « quand l'auto demarre », elle
/// retire la seule decision qui coute — celle de commencer.
struct ReprendreLaLecture: AudioPlaybackIntent {

    static let title: LocalizedStringResource = "Reprendre ma lecture"
    static let description: IntentDescription? =
        IntentDescription("Relance le dernier livre écouté, là où tu t'es arrêté.")
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let livre = Appli.partagee.reprendre() else {
            return .result(dialog: "Aucun livre à reprendre dans Marge.")
        }
        return .result(dialog: "Je reprends \(livre.titre).")
    }
}

struct RaccourcisMarge: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ReprendreLaLecture(),
            phrases: [
                "Reprendre ma lecture dans \(.applicationName)",
                "Continuer mon livre dans \(.applicationName)",
            ],
            shortTitle: "Reprendre ma lecture",
            systemImageName: "play.fill")
    }
}
