import AVFoundation
import SwiftUI

/// Sits in place of the TV's name while its screen is being recorded; a tap asks to stop.
struct RecordingPill: View {
    let height: CGFloat
    let tap: () -> Void
    @ObservedObject private var m = Maintenance.shared
    @State private var dim = false

    var body: some View {
        Button {
            Haptics.click()
            tap()
        } label: {
            HStack(spacing: 9) {
                if m.fetchingVideo {
                    ProgressView().tint(.white).controlSize(.small)
                    Text("מעביר לטלפון…")
                } else {
                    Circle().fill(.red).frame(width: 11, height: 11)
                        .opacity(dim ? 0.3 : 1)
                        .animation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: dim)
                    if let start = m.recordStart {
                        Text("מקליט")
                        Text(timerInterval: start...start.addingTimeInterval(180), countsDown: false)
                            .monospacedDigit()
                            .fixedSize()
                    } else {
                        Text("מתחיל להקליט…")
                    }
                }
            }
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .padding(.horizontal, 18)
            .frame(height: height)
            .background(Capsule().fill(Color.red.opacity(m.fetchingVideo ? 0 : 0.22)))
            .glassKey(Capsule())
        }
        .buttonStyle(TileStyle())
        .disabled(m.fetchingVideo)
        .environment(\.layoutDirection, .rightToLeft)
        .onAppear { dim = true }
        .accessibilityLabel(m.fetchingVideo ? "ההקלטה עוברת לטלפון" : "מקליט. לחיצה עוצרת את ההקלטה")
    }
}

/// The "stop?" question, and the finished recording once it reached the phone.
struct RecordingResult: ViewModifier {
    @Binding var asking: Bool
    let covered: Bool           // another sheet is open; the maintenance page shows the clip itself
    @ObservedObject private var m = Maintenance.shared
    @State private var clip: VideoItem?

    func body(content: Content) -> some View {
        content
            .actionCard(isPresented: $asking) {
                ConfirmCard(title: "לעצור את ההקלטה?", message: "הסרטון יעבור לטלפון וייפתח כאן.",
                            confirm: "עצירה",
                            onConfirm: { asking = false; m.stopRecording() },
                            onCancel: { asking = false }) {
                    Image(systemName: "stop.circle.fill").font(.system(size: 44, weight: .semibold)).foregroundStyle(.red)
                }
            }
            .onChange(of: m.recording) { _, on in if !on { asking = false } }
            .onChange(of: m.recordedVideo) { _, _ in show() }
            .onChange(of: covered) { _, _ in show() }
            .sheet(item: $clip, onDismiss: { m.recordedVideo = nil }) { VideoResultView(url: $0.url) }
    }

    private func show() {
        guard m.recordedVideo != nil, !covered else { return }
        Task {
            try? await Task.sleep(nanoseconds: 600_000_000)     // a closing sheet has to finish first
            guard let url = m.recordedVideo, !covered else { return }
            clip = VideoItem(url: url)
        }
    }
}

/// Plays a finished recording. The player lives as long as the screen, and its bar jumps to the
/// exact frame: these files have very few key frames, which the system player can't drag through.
@MainActor
final class ClipPlayer: ObservableObject {
    let player: AVPlayer
    @Published var time: Double = 0
    @Published private(set) var length: Double = 0
    @Published private(set) var playing = false
    private var dragging = false
    private var seeking = false
    private var wanted: Double?
    private var observer: Any?

    init(url: URL) {
        player = AVPlayer(url: url)
        player.actionAtItemEnd = .pause
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 20), queue: .main) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self else { return }
                if !self.dragging && !self.seeking { self.time = t.seconds }
                self.playing = self.player.timeControlStatus != .paused
            }
        }
        Task {
            if let d = try? await player.currentItem?.asset.load(.duration), d.seconds.isFinite { length = d.seconds }
        }
    }

    func toggle() {
        if playing {
            player.pause()
            playing = false
        } else {
            if length > 0, time >= length - 0.15 { seek(0) }
            player.play()
            playing = true
        }
    }

    func drag(_ on: Bool) {
        dragging = on
        if on {
            player.pause()
            playing = false
        }
    }

    /// One jump at a time; while it runs only the newest target is kept.
    func seek(_ t: Double) {
        time = t
        wanted = t
        guard !seeking else { return }
        next()
    }

    private func next() {
        guard let t = wanted else { return }
        wanted = nil
        seeking = true
        player.seek(to: CMTime(seconds: t, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.seeking = false
                self.next()
            }
        }
    }

    func close() {
        player.pause()
        if let observer { player.removeTimeObserver(observer) }
        observer = nil
    }
}

private struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    final class LayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
    }

    func makeUIView(context: Context) -> LayerView {
        let v = LayerView()
        (v.layer as? AVPlayerLayer)?.player = player
        (v.layer as? AVPlayerLayer)?.videoGravity = .resizeAspect
        return v
    }

    func updateUIView(_ v: LayerView, context: Context) {}
}

struct VideoResultView: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @StateObject private var clip: ClipPlayer
    @State private var saved = false

    init(url: URL) {
        self.url = url
        _clip = StateObject(wrappedValue: ClipPlayer(url: url))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 22) {
                Spacer(minLength: 0)
                PlayerLayerView(player: clip.player)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .background(Color(white: 0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .onTapGesture { clip.toggle() }
                VStack(spacing: 4) {
                    Slider(value: Binding(get: { min(clip.time, max(clip.length, 0.1)) }, set: { clip.seek($0) }),
                           in: 0...max(clip.length, 0.1)) { clip.drag($0) }
                        .tint(.white)
                    HStack {
                        Text(clock(clip.time))
                        Spacer()
                        Text(clock(clip.length))
                    }
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                }
                .environment(\.layoutDirection, .leftToRight)
                Button { clip.toggle() } label: {
                    Image(systemName: clip.playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(.white)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 72, height: 72)
                        .glassKey(Circle())
                }
                .buttonStyle(TileStyle())
                Spacer(minLength: 0)
                CardButton(title: saved ? "נשמר בתמונות" : "שמירה בתמונות", primary: !saved) {
                    UISaveVideoAtPathToSavedPhotosAlbum(url.path, nil, nil, nil)
                    withAnimation { saved = true }
                }
                .disabled(saved)
            }
            .padding(20)
            .background(Color.black.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("סגירה") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { ShareLink(item: url) }
            }
        }
        .preferredColorScheme(.dark)
        .onDisappear { clip.close() }
    }

    private func clock(_ t: Double) -> String {
        let s = Int(max(0, t))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
