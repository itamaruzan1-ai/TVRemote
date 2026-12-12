import SwiftUI
import AVFoundation
import MediaPlayer

/// Lets the iPhone's physical volume buttons control the TV volume
/// (like the side button in Apple's remote).
final class HardwareVolume: ObservableObject {
    static let shared = HardwareVolume()

    let volumeView: MPVolumeView = {
        let v = MPVolumeView(frame: CGRect(x: 0, y: 0, width: 100, height: 30))
        v.alpha = 0.0001
        v.isUserInteractionEnabled = false
        return v
    }()

    var onUp: (() -> Void)?
    var onDown: (() -> Void)?

    private var observation: NSKeyValueObservation?
    private var ignoreNext = false
    private(set) var running = false

    private var slider: UISlider? {
        volumeView.subviews.compactMap { $0 as? UISlider }.first
    }

    func start() {
        guard !running else { return }
        let session = AVAudioSession.sharedInstance()
        if Store.shared.keyboardNotify {
            try? session.setCategory(.playback, options: [.mixWithOthers])
        } else {
            try? session.setCategory(.ambient, options: [.mixWithOthers])
        }
        try? session.setActive(true)
        running = true
        // Keep room to detect both directions.
        let v = session.outputVolume
        if v > 0.9 || v < 0.1 { setVolume(0.5) }
        observation = session.observe(\.outputVolume, options: [.old, .new]) { [weak self] _, change in
            guard let self, let new = change.newValue, let old = change.oldValue else { return }
            DispatchQueue.main.async {
                if self.ignoreNext { self.ignoreNext = false; return }
                if new > old { self.onUp?() } else if new < old { self.onDown?() }
                if new > 0.9 || new < 0.1 { self.setVolume(0.5) }
            }
        }
    }

    func stop() {
        guard running else { return }
        running = false
        observation?.invalidate()
        observation = nil
        if !Store.shared.keyboardNotify {
            try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        }
    }

    private func setVolume(_ v: Float) {
        ignoreNext = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            self.slider?.setValue(v, animated: false)
            self.slider?.sendActions(for: .valueChanged)
        }
    }
}

/// Puts the (invisible) MPVolumeView on screen – that also hides the system volume HUD.
struct VolumeCatcher: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let host = UIView(frame: .zero)
        host.isUserInteractionEnabled = false
        host.addSubview(HardwareVolume.shared.volumeView)
        return host
    }
    func updateUIView(_ uiView: UIView, context: Context) {}
}
