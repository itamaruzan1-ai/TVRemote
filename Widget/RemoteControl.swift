import AppIntents
import SwiftUI
import WidgetKit

/// The key in Control Center: one touch, and the remote itself is there.
struct RemoteControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.gabriel.tvremote.open") {
            ControlWidgetButton(action: OpenRemote(destination: .remote)) {
                Label("שלט", systemImage: RemoteSymbols.coconut)
            }
        }
        .displayName("שלט")
        .description("פתיחת מסך השלט ב־TVRemote")
    }
}

private enum RemoteSymbols {
    static let coconut = "appletvremote.gen4.fill"
}
