import SwiftUI

/// Swiping in from the side of the screen goes back, as in every app. Both sides work: the right one,
/// where the phone has it in Hebrew, and the left one, where the hand may look for it.
struct EdgeBack: UIGestureRecognizerRepresentable {
    let edge: UIRectEdge
    /// 0 to 1 while the finger moves, and 0 when it lets go.
    let moved: (CGFloat) -> Void
    let back: () -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        /// The shelves scroll sideways too; from the very edge the way back comes first.
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer && !(other is UIScreenEdgePanGestureRecognizer)
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIScreenEdgePanGestureRecognizer {
        let g = UIScreenEdgePanGestureRecognizer()
        g.edges = edge
        g.delegate = context.coordinator
        return g
    }

    func handleUIGestureRecognizerAction(_ g: UIScreenEdgePanGestureRecognizer, context: Context) {
        let way: CGFloat = edge == .left ? 1 : -1
        let x = g.translation(in: nil).x * way, speed = g.velocity(in: nil).x * way      // the page itself moves
        switch g.state {
        case .changed: moved(min(1, max(0, x / 220)))
        case .ended:
            moved(0)
            if x > 70 || (x > 20 && speed > 500) { back() }
        case .cancelled, .failed: moved(0)
        default: break
        }
    }
}

extension View {
    func swipeBack(moved: @escaping (CGFloat) -> Void = { _ in }, _ back: @escaping () -> Void) -> some View {
        gesture(EdgeBack(edge: .left, moved: moved, back: back))
            .gesture(EdgeBack(edge: .right, moved: moved, back: back))
    }
}
