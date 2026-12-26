import ActivityKit
import Foundation

/// What the Dynamic Island and the lock screen show while something plays on the TV.
struct PlayingAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var title: String
        var subtitle: String?
        var playing: Bool
        var start: Date             // when it would have begun, without pauses
        var end: Date               // when it ends if nobody stops it
        var left: Int               // seconds to go; what counts while it is paused
        var progress: Double        // 0...1, for a paused bar
        var poster: Data?           // a tiny picture: all of this may weigh 4 KB at most
        var posterFile: String?     // a sharper one, in the folder shared with the app
        var logoFile: String?       // the title as its own logo, in the same folder
        var series = false          // there may be a next episode
        var showLeft = false        // the small island counts down instead of telling the time
    }

    static func file(_ name: String) -> URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: SharedGroup.name)?.appendingPathComponent(name)
    }
}
