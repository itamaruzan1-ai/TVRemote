import SwiftUI
import UIKit

/// A pull from the top downward that works together with the scrolling and with the sheet itself.
struct PullDown: UIGestureRecognizerRepresentable {
    /// Is the page scrolled to its very top?
    let atTop: Bool
    /// How far, 0...1, while the finger is down; then whether to go.
    let changed: (CGFloat) -> Void
    let ended: (Bool) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var counts = false
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let g = UIPanGestureRecognizer()
        g.delegate = context.coordinator
        g.cancelsTouchesInView = false
        g.maximumNumberOfTouches = 1
        return g
    }

    func handleUIGestureRecognizerAction(_ g: UIPanGestureRecognizer, context: Context) {
        // Measured in the window: the page itself moves under the finger.
        let move = g.translation(in: nil), speed = g.velocity(in: nil)
        switch g.state {
        case .began:
            context.coordinator.counts = atTop && speed.y > abs(speed.x)
        case .changed:
            if context.coordinator.counts { changed(min(1, max(0, move.y / 260))) }
        case .ended:
            guard context.coordinator.counts else { return }
            context.coordinator.counts = false
            ended(move.y > 110 || (move.y > 30 && speed.y > 900))
        case .cancelled, .failed:
            if context.coordinator.counts { ended(false) }
            context.coordinator.counts = false
        default: break
        }
    }
}
