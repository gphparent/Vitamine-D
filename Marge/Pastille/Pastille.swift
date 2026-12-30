import SwiftUI
import WidgetKit

// La pastille de l'ecran d'accueil et de l'ecran verrouille : un seul geste
// pour reprendre la lecture. Elle ouvre l'appli par « marge://reprendre », qui
// rouvre le dernier livre et relance la voix.
//
// Elle ne montre ni le titre ni l'avancement : une pastille vit dans un
// processus a part et ne lit les donnees de l'appli que par un groupe
// d'applications, que la signature actuelle (sans appareil enregistre dans le
// compte developpeur) ne permet pas de declarer.

struct Entree: TimelineEntry {
    let date: Date
}

struct Fournisseur: TimelineProvider {

    func placeholder(in context: Context) -> Entree { Entree(date: Date()) }

    func getSnapshot(in context: Context, completion: @escaping (Entree) -> Void) {
        completion(Entree(date: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entree>) -> Void) {
        // Rien ne change d'une heure a l'autre : une seule entree, jamais rafraichie.
        completion(Timeline(entries: [Entree(date: Date())], policy: .never))
    }
}

struct VuePastille: View {

    @Environment(\.widgetFamily) private var famille
    /// La couleur d'accent de l'appli, recopiee : la pastille n'a pas son catalogue.
    private let accent = Color(red: 0.72, green: 0.36, blue: 0.16)

    var body: some View {
        contenu
            .widgetURL(URL(string: "marge://reprendre"))
            .containerBackground(.fill.tertiary, for: .widget)
    }

    @ViewBuilder
    private var contenu: some View {
        switch famille {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "play.fill").font(.title2)
            }
        case .accessoryRectangular:
            HStack(spacing: 8) {
                Image(systemName: "play.fill").font(.title3)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Marge").font(.headline)
                    Text("Reprendre ma lecture").font(.caption)
                }
                Spacer(minLength: 0)
            }
        default:
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: "play.fill")
                    .font(.title2)
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(accent, in: Circle())
                Spacer(minLength: 0)
                Text("Reprendre").font(.headline)
                Text("ma lecture").font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

@main
struct PastilleReprendre: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ca.gphparent.Marge.Reprendre", provider: Fournisseur()) { _ in
            VuePastille()
        }
        .configurationDisplayName("Reprendre ma lecture")
        .description("Relance le dernier livre là où tu t'es arrêté.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
    }
}
