import SwiftUI

/// The page of one title, opened from the home screen.
struct TitleSheet: View {
    struct Order { let episode: Episode?; var at: Double? }

    let match: MediaMatch
    var order: Order?           // to start without another tap
    @Environment(\.dismiss) private var dismiss
    @StateObject private var flow = PlayFlow()

    var body: some View {
        NavigationStack {
            TitlePage(match: match, busy: flow.showing != nil, pulledDown: { dismiss() }) {
                flow.ask(match, episode: $0, always: $0 != nil)
            }
        }
        .playFlow(flow) { dismiss() }
        .task {
            guard let order else { return }
            try? await Task.sleep(nanoseconds: 500_000_000)
            // As with every start: it asks first when something else is on.
            if !Task.isCancelled && flow.showing == nil { flow.ask(match, episode: order.episode, at: order.at) }
        }
        .preferredColorScheme(.dark)
    }
}
