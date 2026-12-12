import WidgetKit
import SwiftUI
import AppIntents

@main
struct TVControlsBundle: WidgetBundle {
    var body: some Widget {
        PlayPauseControl()
        RewindControl()
        ForwardControl()
        VolumeUpControl()
        VolumeDownControl()
        MuteControl()
        PowerControl()
        SearchControl()
        ProbeControl()
    }
}

/// Diagnostic: an intent that lives only in this extension and does nothing.
/// If this one shows an icon and the others don't, the shared intents are the problem.
struct ControlProbeIntent: AppIntent {
    static var title: LocalizedStringResource = "בדיקת פקד"
    func perform() async throws -> some IntentResult { .result() }
}

struct ProbeControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.gabriel.tvremote.probe") {
            ControlWidgetButton(action: ControlProbeIntent()) {
                Label("בדיקה", systemImage: "checkmark.circle")
            }
        }
        .displayName("בדיקת פקד (שלט)")
    }
}

struct PlayPauseControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.gabriel.tvremote.playpause") {
            ControlWidgetButton(action: TVControlIntent(.playPause)) {
                Label("נגן/השהה", systemImage: "playpause.fill")
            }
        }
        .displayName("נגן/השהה בטלוויזיה")
    }
}

struct RewindControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.gabriel.tvremote.rewind") {
            ControlWidgetButton(action: TVControlIntent(.rewind)) {
                Label("אחורה 10", systemImage: "gobackward.10")
            }
        }
        .displayName("אחורה 10 בטלוויזיה")
    }
}

struct ForwardControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.gabriel.tvremote.forward") {
            ControlWidgetButton(action: TVControlIntent(.forward)) {
                Label("קדימה 10", systemImage: "goforward.10")
            }
        }
        .displayName("קדימה 10 בטלוויזיה")
    }
}

struct VolumeUpControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.gabriel.tvremote.volup") {
            ControlWidgetButton(action: TVControlIntent(.volUp)) {
                Label("הגבר", systemImage: "speaker.plus.fill")
            }
        }
        .displayName("הגבר בטלוויזיה")
    }
}

struct VolumeDownControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.gabriel.tvremote.voldown") {
            ControlWidgetButton(action: TVControlIntent(.volDown)) {
                Label("הנמך", systemImage: "speaker.minus.fill")
            }
        }
        .displayName("הנמך בטלוויזיה")
    }
}

struct MuteControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.gabriel.tvremote.mute") {
            ControlWidgetButton(action: TVControlIntent(.mute)) {
                Label("השתקה", systemImage: "speaker.slash.fill")
            }
        }
        .displayName("השתקת הטלוויזיה")
    }
}

struct PowerControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.gabriel.tvremote.power") {
            ControlWidgetButton(action: TVControlIntent(.power)) {
                Label("הדלקה/כיבוי", systemImage: "power")
            }
        }
        .displayName("הדלקה/כיבוי טלוויזיה")
    }
}

struct SearchControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.gabriel.tvremote.search") {
            ControlWidgetButton(action: OpenMovieSearchIntent()) {
                Label("חיפוש סרט", systemImage: "popcorn.fill")
            }
        }
        .displayName("חיפוש סרט")
    }
}
