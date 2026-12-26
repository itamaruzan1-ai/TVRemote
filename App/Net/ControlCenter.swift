import Foundation
import AVFoundation
import MediaPlayer
import UIKit

/// Runs Control Center buttons against the TV.
@MainActor
enum ControlBridge {
    static func run(_ a: TVControlAction) async {
        guard await MediaLauncher.ensureConnected() else { return }
        let r = RemoteSession.shared
        switch a {
        case .playPause: r.press(.playPause)
        case .rewind: r.press(.rewind)
        case .forward: r.press(.fastForward)
        case .volUp: r.press(.volUp)
        case .volDown: r.press(.volDown)
        case .mute: r.press(.mute)
        case .power: await Maintenance.shared.powerToggle()
        }
        try? await Task.sleep(nanoseconds: 300_000_000)
    }

    static func openSearch() {
        UserDefaults.standard.set(true, forKey: "openMovieSearch")
        NotificationCenter.default.post(name: .openMovieSearch, object: nil)
    }
}

extension Notification.Name {
    static let openMovieSearch = Notification.Name("openMovieSearch")
}

/// One place that decides the audio session: silent audio keeps the app alive in the
/// background only when a feature that needs it is on.
final class AudioKeeper {
    static let shared = AudioKeeper()
    private var player: AVAudioPlayer?

    /// iOS draws the moving bars in the Dynamic Island from the sound an app really plays, and here the
    /// sound is on the TV. So while the movie runs, a hum too low for the phone's speaker is played instead
    /// of silence. Only on that speaker: headphones or a car could make it heard.
    private var moving = false
    private var routeWatch: NSObjectProtocol?

    func setMoving(_ on: Bool) {
        moving = on
        if routeWatch == nil {
            routeWatch = NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification,
                                                                object: nil, queue: .main) { [weak self] _ in self?.applyVolume() }
        }
        applyVolume()
    }

    private func applyVolume() {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        let speaker = !outputs.isEmpty && outputs.allSatisfy { $0.portType == .builtInSpeaker }
        player?.volume = moving && cardActive && speaker ? 1 : 0
    }

    private var holding = false
    /// The Now Playing card is on screen (something is really being watched).
    private(set) var cardActive = false
    var wantsKeepAlive: Bool { holding || Store.shared.keyboardNotify || cardActive }

    func setCard(_ on: Bool) {
        guard on != cardActive else { return }
        cardActive = on
        apply()
        if !on && !wantsKeepAlive {
            // Lets go of the audio session – that is what removes the card.
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    /// Keeps the app running (silent audio) only while a play job is in progress.
    func hold(_ on: Bool) {
        holding = on
        apply()
    }

    func apply() {
        let s = AVAudioSession.sharedInstance()
        if cardActive {
            try? s.setCategory(.playback)                       // needed to own the Now Playing card
        } else if Store.shared.keyboardNotify || holding {
            try? s.setCategory(.playback, options: [.mixWithOthers])
        } else {
            try? s.setCategory(.ambient, options: [.mixWithOthers])
        }
        if wantsKeepAlive {
            try? s.setActive(true)
            if player == nil, let p = try? AVAudioPlayer(data: Self.humWAV()) {
                p.numberOfLoops = -1
                p.volume = 0
                p.play()
                player = p
            } else {
                player?.play()
            }
            applyVolume()
        } else {
            player?.stop()
            player = nil
        }
    }

    /// Eight seconds that loop without a seam: three tones of 21-39 Hz that swell unevenly, over a trace of
    /// noise about 60 dB down. Heard only as far as `volume` lets it: normally 0.
    static func humWAV() -> Data {
        let rate = 16000, seconds = 8
        let samples = rate * seconds
        var d = Data(capacity: 44 + samples * 2)
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        d.append(contentsOf: Array("RIFF".utf8)); u32(UInt32(36 + samples * 2))
        d.append(contentsOf: Array("WAVE".utf8)); d.append(contentsOf: Array("fmt ".utf8))
        u32(16); u16(1); u16(1); u32(UInt32(rate)); u32(UInt32(rate * 2)); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(UInt32(samples * 2))
        // Every frequency is a whole number of turns in eight seconds.
        let tones: [(hz: Double, swell: Double, phase: Double)] = [(21, 0.875, 0), (30, 1.375, 2), (39, 2.125, 4)]
        var out = [Int16](repeating: 0, count: samples)
        for i in 0..<samples {
            let t = Double(i) / Double(rate)
            var v = 0.0
            for x in tones {
                let level = 0.5 + 0.5 * sin(2 * .pi * x.swell * t + x.phase)
                v += 0.09 * level * level * sin(2 * .pi * x.hz * t)
            }
            v += Double.random(in: -0.0012...0.0012)
            out[i] = Int16(max(-1, min(1, v)) * 32000).littleEndian
        }
        out.withUnsafeBytes { d.append(contentsOf: $0) }
        return d
    }
}

/// The "Now Playing" card in Control Center and on the lock screen.
@MainActor
final class NowPlayingCenter {
    static let shared = NowPlayingCenter()
    private var registered = false
    private var artworkKey: String?
    private var artwork: MPMediaItemArtwork?

    // Paused for 15 minutes = not watching any more.
    private var pausedSince: Date?
    private var pausedTooLong: Bool { pausedSince.map { Date().timeIntervalSince($0) > 15 * 60 } ?? false }

    private func watchPause() {
        if NowPlaying.shared.playback?.playing == false {
            if pausedSince == nil { pausedSince = Date() }
        } else {
            pausedSince = nil
        }
    }

    func update(_ item: NowPlayingItem?) {
        let center = MPNowPlayingInfoCenter.default()
        watchPause()
        guard Store.shared.nowPlayingCenter, let item, !pausedTooLong else {
            if registered {
                center.nowPlayingInfo = nil
                center.playbackState = .stopped
                unregister()
            }
            AudioKeeper.shared.setMoving(false)
            AudioKeeper.shared.setCard(false)
            return
        }
        AudioKeeper.shared.setCard(true)
        AudioKeeper.shared.setMoving(NowPlaying.shared.playback?.playing ?? NowPlaying.shared.isPlaying)
        register()
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: item.title,
            MPMediaItemPropertyArtist: item.subtitle ?? (Store.shared.defaultDevice?.name ?? "טלוויזיה"),
            MPNowPlayingInfoPropertyPlaybackRate: 1.0,
        ]
        let position = NowPlaying.shared.playback
        if let position {
            info[MPMediaItemPropertyPlaybackDuration] = position.duration
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = position.current
            info[MPNowPlayingInfoPropertyPlaybackRate] = position.playing ? 1.0 : 0.0
        }
        MPRemoteCommandCenter.shared().changePlaybackPositionCommand.isEnabled = position != nil
        if let a = artwork, artworkKey == item.key { info[MPMediaItemPropertyArtwork] = a }
        center.nowPlayingInfo = info
        center.playbackState = position?.playing == false ? .paused : .playing

        if artworkKey != item.key, let url = item.posterURL {
            artworkKey = item.key
            Task {
                guard let img = await IconService.download(url) else { return }
                let art = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
                self.artwork = art
                guard var i = MPNowPlayingInfoCenter.default().nowPlayingInfo else { return }
                i[MPMediaItemPropertyArtwork] = art
                MPNowPlayingInfoCenter.default().nowPlayingInfo = i
            }
        }
    }

    private func register() {
        guard !registered else { return }
        registered = true
        let c = MPRemoteCommandCenter.shared()
        let press: (Key) -> MPRemoteCommandHandlerStatus = { key in
            Task { @MainActor in
                guard await MediaLauncher.ensureConnected() else { return }
                let r = RemoteSession.shared
                r.press(key)
                if key == .playPause {
                    NowPlaying.shared.playPausePressed(remote: r)
                } else {
                    await NowPlaying.shared.refreshSoon(remote: r)
                }
            }
            return .success
        }
        c.togglePlayPauseCommand.isEnabled = true
        c.togglePlayPauseCommand.addTarget { _ in press(.playPause) }
        c.playCommand.isEnabled = true
        c.playCommand.addTarget { _ in press(.playPause) }
        c.pauseCommand.isEnabled = true
        c.pauseCommand.addTarget { _ in press(.playPause) }
        c.skipForwardCommand.isEnabled = true
        c.skipForwardCommand.preferredIntervals = [10]
        c.skipForwardCommand.addTarget { _ in press(.fastForward) }
        c.skipBackwardCommand.isEnabled = true
        c.skipBackwardCommand.preferredIntervals = [10]
        c.skipBackwardCommand.addTarget { _ in press(.rewind) }
        c.changePlaybackPositionCommand.addTarget { event in
            guard let e = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let seconds = e.positionTime
            Task { @MainActor in
                guard await MediaLauncher.ensureConnected() else { return }
                await NowPlaying.shared.seek(to: seconds, remote: RemoteSession.shared)
            }
            return .success
        }
        c.nextTrackCommand.isEnabled = false
        c.previousTrackCommand.isEnabled = false
    }

    private func unregister() {
        guard registered else { return }
        registered = false
        let c = MPRemoteCommandCenter.shared()
        [c.togglePlayPauseCommand, c.playCommand, c.pauseCommand, c.skipForwardCommand, c.skipBackwardCommand,
         c.changePlaybackPositionCommand]
            .forEach { $0.removeTarget(nil); $0.isEnabled = false }
    }
}
