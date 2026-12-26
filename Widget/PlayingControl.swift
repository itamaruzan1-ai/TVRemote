import AppIntents
import SwiftUI
import WidgetKit

/// A tile for Control Center: the name of what plays and when it ends; a tap pauses or goes on.
/// Apple's own player card can't be used together with the island: each of them would shrink to a dot.
struct PlayingControl: ControlWidget {
    struct Value: Sendable {
        var title = "הטלוויזיה"
        var detail = "לא מתנגן כלום"
        var playing = false
    }

    struct Provider: ControlValueProvider {
        var previewValue: Value { Value(title: "מתנגן בטלוויזיה", detail: "מסתיים ב-22:48", playing: true) }

        func currentValue() async throws -> Value {
            let board = WidgetBoard.load(), entry = BoardEntry(date: Date(), board: board)
            if let n = entry.now {
                return Value(title: n.title, detail: n.playing ? "מסתיים ב-\(Self.time(n.end))" : "בהשהיה", playing: n.playing)
            }
            if entry.starting, let next = board.next { return Value(title: next.title.title, detail: "מפעיל…") }
            if let next = board.next {
                let part = next.season.flatMap { s in next.episode.map { "עונה \(s) · פרק \($0)" } }
                return Value(title: next.title.title, detail: "להמשיך" + (part.map { " · " + $0 } ?? ""))
            }
            return Value()
        }

        private static func time(_ d: Date) -> String {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "H:mm"
            return f.string(from: d)
        }
    }

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: WidgetBoard.control, provider: Provider()) { v in
            ControlWidgetToggle(v.title, isOn: v.playing, action: SetPlayingIntent()) { on in
                Label(v.detail, systemImage: on ? "pause.fill" : "play.fill")
            }
            .tint(.blue)
        }
        .displayName("מתנגן בטלוויזיה")
        .description("שם הסרט, שעת הסיום, ולחיצה להשהיה או להמשך.")
    }
}
