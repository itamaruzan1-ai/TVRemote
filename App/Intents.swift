import AppIntents
import Foundation

/// "היי סירי, הפעל סרט בשלט" → "איזה סרט?" → "המיניונים והמפלצות"
struct PlayMovieIntent: AppIntent {
    static var title: LocalizedStringResource = "הפעל סרט ב-Nuvio"
    static var description = IntentDescription("מחפש סרט או סדרה ומפעיל אותם ב-Nuvio בטלוויזיה")
    static var openAppWhenRun = false

    @Parameter(title: "סרט או סדרה", requestValueDialog: "איזה סרט או סדרה להפעיל?")
    var name: String

    static var parameterSummary: some ParameterSummary {
        Summary("הפעל את \(\.$name) ב-Nuvio")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let msg = await MediaLauncher.play(query: name)
        return .result(dialog: IntentDialog(stringLiteral: msg))
    }
}

/// A quick-access app, so Siri can say "פתח Nuvio בשלט".
struct ShortcutAppEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "אפליקציה"
    static var defaultQuery = ShortcutAppQuery()
    let id: UUID
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct ShortcutAppQuery: EntityQuery {
    func entities(for identifiers: [UUID]) async throws -> [ShortcutAppEntity] {
        Store.shared.shortcuts.filter { identifiers.contains($0.id) }.map { ShortcutAppEntity(id: $0.id, name: $0.name) }
    }
    func suggestedEntities() async throws -> [ShortcutAppEntity] {
        Store.shared.shortcuts.map { ShortcutAppEntity(id: $0.id, name: $0.name) }
    }
}

struct OpenTVAppIntent: AppIntent {
    static var title: LocalizedStringResource = "פתח אפליקציה בטלוויזיה"
    static var openAppWhenRun = false

    @Parameter(title: "אפליקציה")
    var app: ShortcutAppEntity

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let s = Store.shared.shortcuts.first(where: { $0.id == app.id }) else {
            return .result(dialog: "לא מצאתי את האפליקציה")
        }
        guard await MediaLauncher.ensureConnected() else {
            return .result(dialog: "השלט לא מצליח להתחבר לטלוויזיה")
        }
        RemoteSession.shared.open(s)
        return .result(dialog: IntentDialog(stringLiteral: "פותח את \(s.name)"))
    }
}

struct TVKeyIntent: AppIntent {
    static var title: LocalizedStringResource = "כפתור בשלט"
    static var openAppWhenRun = false

    @Parameter(title: "כפתור")
    var key: TVKeyEnum

    @MainActor
    func perform() async throws -> some IntentResult {
        guard await MediaLauncher.ensureConnected() else { return .result() }
        RemoteSession.shared.press(key.key)
        return .result()
    }
}

enum TVKeyEnum: String, AppEnum {
    case playPause, power, home, back, mute, volUp, volDown

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "כפתור"
    static var caseDisplayRepresentations: [TVKeyEnum: DisplayRepresentation] = [
        .playPause: "נגן/השהה", .power: "הדלקה/כיבוי", .home: "בית", .back: "חזרה",
        .mute: "השתקה", .volUp: "הגבר", .volDown: "הנמך",
    ]

    var key: Key {
        switch self {
        case .playPause: return .playPause
        case .power: return .power
        case .home: return .home
        case .back: return .back
        case .mute: return .mute
        case .volUp: return .volUp
        case .volDown: return .volDown
        }
    }
}

struct RemoteShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppIntents.AppShortcut] {
        AppIntents.AppShortcut(intent: PlayTitleIntent(),
                    phrases: ["תפעילי \(\.$movie) ב\(.applicationName)",
                              "תפעיל \(\.$movie) ב\(.applicationName)",
                              "הפעל \(\.$movie) ב\(.applicationName)",
                              "תשימי \(\.$movie) ב\(.applicationName)",
                              "Play \(\.$movie) on \(.applicationName)"],
                    shortTitle: "הפעל ב-Nuvio",
                    systemImageName: "play.tv")
        AppIntents.AppShortcut(intent: PlayMovieIntent(),
                    phrases: ["הפעל סרט ב\(.applicationName)",
                              "תפעיל סרט ב\(.applicationName)",
                              "תפעילי סרט ב\(.applicationName)",
                              "Play a movie on \(.applicationName)"],
                    shortTitle: "הפעל סרט",
                    systemImageName: "film")
        AppIntents.AppShortcut(intent: OpenTVAppIntent(),
                    phrases: ["פתח את \(\.$app) ב\(.applicationName)",
                              "תפתח \(\.$app) ב\(.applicationName)",
                              "Open \(\.$app) on \(.applicationName)"],
                    shortTitle: "פתח אפליקציה",
                    systemImageName: "app.badge")
        AppIntents.AppShortcut(intent: TVKeyIntent(),
                    phrases: ["\(\.$key) ב\(.applicationName)",
                              "לחץ \(\.$key) ב\(.applicationName)"],
                    shortTitle: "כפתור בשלט",
                    systemImageName: "av.remote")
    }
}
