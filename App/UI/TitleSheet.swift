import SwiftUI

/// The page of one title, opened from the home screen.
struct TitleSheet: View {
    let match: MediaMatch
    @Environment(\.dismiss) private var dismiss
    @StateObject private var flow = PlayFlow()

    var body: some View {
        NavigationStack {
            TitlePage(match: match, busy: flow.showing != nil, pulledDown: { dismiss() }) {
                flow.ask(match, episode: $0, always: $0 != nil)
            }
        }
        .playFlow(flow) { dismiss() }
        .preferredColorScheme(.dark)
    }
}
