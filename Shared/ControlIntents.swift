import AppIntents
import Foundation

/// Buttons for Control Center / lock screen. As AudioPlaybackIntent they run
/// inside the app (in the background), where the TV connection lives.
enum TVControlAction: String, AppEnum {
    case playPause, rewind, forward, volUp, volDown, mute, power, nextEpisode, play, pause

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "פעולה"
    static var caseDisplayRepresentations: [TVControlAction: DisplayRepresentation] = [
        .playPause: "נגן/השהה", .rewind: "אחורה 10", .forward: "קדימה 10",
        .volUp: "הגבר", .volDown: "הנמך", .mute: "השתקה", .power: "הדלקה/כיבוי", .nextEpisode: "פרק הבא", .play: "נגינה", .pause: "השהיה",
    ]
}

struct TVControlIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "שלט – כפתור"
    static var isDiscoverable: Bool = false

    @Parameter(title: "פעולה")
    var action: TVControlAction

    init() {}
    init(_ a: TVControlAction) { action = a }

    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        await ControlBridge.run(action)
        #endif
        return .result()
    }
}

struct OpenMovieSearchIntent: AppIntent {
    static var title: LocalizedStringResource = "חיפוש סרט בשלט"
    static var description = IntentDescription("פותח את השלט ישר במסך חיפוש הסרטים")
    static var openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        await ControlBridge.openSearch()
        #endif
        return .result()
    }
}
