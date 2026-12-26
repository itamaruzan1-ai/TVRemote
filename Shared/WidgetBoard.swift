import AppIntents
import Foundation
import WidgetKit

/// What the home screen widgets show. The app writes it to the shared folder, the widgets only read.
struct WidgetBoard: Codable, Equatable {
    struct Title: Codable, Equatable, Identifiable {
        var id: String { "\(type):\(tmdb)" }
        var title: String
        var type: String            // movie / series
        var tmdb: Int
        var year: String?
        var poster: URL?
        var file: String { "w-\(type)-\(tmdb).jpg" }
        var logo: String { "w-logo-\(type)-\(tmdb).png" }        // there only when it has one in Hebrew
    }

    struct Now: Codable, Equatable {
        var title: String
        var subtitle: String?
        var playing: Bool
        var start: Date
        var end: Date
        var progress: Double
        var left: Int
        var series: Bool
        var file: String?
        var logo: String?
        var date = Date()
    }

    /// Where to go on: the next episode, or the one (or the movie) that was left in the middle.
    struct Next: Codable, Equatable {
        var title: Title
        var season: Int?
        var episode: Int?
        var progress: Double        // 0 = from the beginning
        var date = Date()
    }

    var now: Now?
    var series: Next?
    var movie: Next?
    var starting: Date?             // "Play" was pressed on the widget
    var picks: [Title] = []
    var picksDate: Date?
    var picksFrom: String?          // how they were chosen; another way means choosing again

    var next: Next? { [series, movie].compactMap { $0 }.max { $0.date < $1.date } }

    static let playing = "TVPlaying", tonight = "TVTonight", control = "TVPlayingControl"
    private static var url: URL? { PlayingAttributes.file("board.json") }

    static func load() -> WidgetBoard {
        guard let url, let d = try? Data(contentsOf: url), let b = try? JSONDecoder().decode(WidgetBoard.self, from: d) else { return WidgetBoard() }
        return b
    }

    func save() {
        guard let url = Self.url, let d = try? JSONEncoder().encode(self) else { return }
        try? d.write(to: url, options: .atomic)
    }

    /// Which picks are on show. Kept apart, because the widget itself turns the page.
    static var page: Int {
        get { UserDefaults(suiteName: SharedGroup.name)?.integer(forKey: "boardPage") ?? 0 }
        set { UserDefaults(suiteName: SharedGroup.name)?.set(newValue, forKey: "boardPage") }
    }
}

/// The tile in Control Center. Runs inside the app, like the other keys.
struct SetPlayingIntent: SetValueIntent, AudioPlaybackIntent {
    static var title: LocalizedStringResource = "נגינה או השהיה בטלוויזיה"
    static var isDiscoverable: Bool = false

    @Parameter(title: "מתנגן")
    var value: Bool

    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        await ControlBridge.setPlaying(value)
        #endif
        return .result()
    }
}

/// Runs inside the widget; the app is not needed.
struct TurnPicksIntent: AppIntent {
    static var title: LocalizedStringResource = "הצעות אחרות"
    static var isDiscoverable: Bool = false

    func perform() async throws -> some IntentResult {
        WidgetBoard.page += 1
        return .result()
    }
}

/// Runs inside the app, in the background, where the connection to the TV lives.
struct PlayNextIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "ממשיכים לראות"
    static var isDiscoverable: Bool = false

    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        await WidgetFeed.shared.playNext()
        #endif
        return .result()
    }
}
