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
        case .playPause:
            r.press(.playPause)
            NowPlaying.shared.playPausePressed(remote: r)
            NowPlayingCenter.shared.update(NowPlaying.shared.item)
        case .rewind, .forward:
            r.press(a == .rewind ? .rewind : .fastForward)
            await NowPlaying.shared.refreshSoon(remote: r)
        case .volUp: r.press(.volUp)
        case .volDown: r.press(.volDown)
        case .mute: r.press(.mute)
        case .power: await Maintenance.shared.powerToggle()
        case .nextEpisode: Task { await NowPlaying.shared.nextEpisode(remote: r) }      // it takes a few seconds
        }
        try? await Task.sleep(nanoseconds: 300_000_000)
    }

    /// The tile in Control Center. With nothing on, it goes on from where you stopped.
    static func setPlaying(_ on: Bool) async {
        guard WidgetFeed.shared.somethingIsOn else {
            if on { await WidgetFeed.shared.playNext() }
            return
        }
        guard await MediaLauncher.ensureConnected() else { return }
        let r = RemoteSession.shared
        r.press(on ? .play : .pause)
        NowPlaying.shared.playPausePressed(remote: r, playing: on)
        WidgetFeed.shared.paused(!on)
        NowPlayingCenter.shared.update(NowPlaying.shared.item)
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

    private var holding = false
    /// The Now Playing card is on screen (something is really being watched).
    private(set) var cardActive = false
    /// The island is on. Its silent track mixes with other sound, so it neither stops music on the phone
    /// nor has to stop with the movie: the app stays awake through a pause and keeps the time right.
    private(set) var islandActive = false
    var wantsKeepAlive: Bool { holding || Store.shared.keyboardNotify || cardActive || islandActive }

    func setIsland(_ on: Bool) {
        guard on != islandActive else { return }
        islandActive = on
        apply()
    }

    /// iOS draws the card's button from what this app really does with sound, not from what it says:
    /// while the TV is paused the silent track has to be paused too, or the button turns back by itself.
    private var cardPaused = false

    func setCard(_ on: Bool, paused: Bool = false) {
        guard on != cardActive || paused != cardPaused else { return }
        cardActive = on
        cardPaused = on && paused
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
        } else if Store.shared.keyboardNotify || holding || islandActive {
            try? s.setCategory(.playback, options: [.mixWithOthers])
        } else {
            try? s.setCategory(.ambient, options: [.mixWithOthers])
        }
        if wantsKeepAlive {
            try? s.setActive(true)
            if cardPaused && !holding {
                player?.pause()
            } else if player == nil, let p = try? AVAudioPlayer(data: Self.silentWAV()) {
                p.numberOfLoops = -1
                p.volume = 0
                p.play()
                player = p
            } else {
                player?.play()
            }
        } else {
            player?.stop()
            player = nil
        }
    }

    /// 1 second of silence, 8 kHz mono 16-bit WAV.
    static func silentWAV() -> Data {
        let samples = 8000
        var d = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        d.append(contentsOf: Array("RIFF".utf8)); u32(UInt32(36 + samples * 2))
        d.append(contentsOf: Array("WAVE".utf8)); d.append(contentsOf: Array("fmt ".utf8))
        u32(16); u16(1); u16(1); u32(8000); u32(16000); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(UInt32(samples * 2))
        d.append(Data(count: samples * 2))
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
        if !NowPlaying.shared.isPlaying {
            if pausedSince == nil { pausedSince = Date() }
        } else {
            pausedSince = nil
        }
    }

    func update(_ item: NowPlayingItem?) {
        WidgetFeed.shared.playing(item)
        let center = MPNowPlayingInfoCenter.default()
        watchPause()
        guard Store.shared.nowPlayingCenter, let item, !pausedTooLong else {
            if registered {
                center.nowPlayingInfo = nil
                center.playbackState = .stopped
                unregister()
            }
            Island.shared.end()
            AudioKeeper.shared.setIsland(false)
            AudioKeeper.shared.setCard(false)
            return
        }
        if Island.shared.wanted {
            AudioKeeper.shared.setIsland(true)
            if registered {
                center.nowPlayingInfo = nil
                center.playbackState = .stopped
                unregister()
            }
            AudioKeeper.shared.setCard(false)
            Island.shared.show(item, NowPlaying.shared.playback, playing: NowPlaying.shared.isPlaying)
            return
        }
        Island.shared.end()
        AudioKeeper.shared.setIsland(false)
        let playing = NowPlaying.shared.isPlaying
        AudioKeeper.shared.setCard(true, paused: !playing)
        register()
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: item.title,
            MPMediaItemPropertyArtist: item.subtitle ?? (Store.shared.defaultDevice?.name ?? "טלוויזיה"),
            MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0,
        ]
        let position = NowPlaying.shared.playback
        if let position {
            info[MPMediaItemPropertyPlaybackDuration] = position.duration
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = position.current
        }
        MPRemoteCommandCenter.shared().changePlaybackPositionCommand.isEnabled = position != nil
        if let a = artwork, artworkKey == item.key { info[MPMediaItemPropertyArtwork] = a }
        center.nowPlayingInfo = info
        center.playbackState = playing ? .playing : .paused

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
                // While paused the app may be asleep; this gives it the seconds it needs.
                let time = UIApplication.shared.beginBackgroundTask(withName: "card")
                defer { UIApplication.shared.endBackgroundTask(time) }
                guard await MediaLauncher.ensureConnected() else { return }
                let r = RemoteSession.shared
                r.press(key)
                switch key {
                case .playPause: NowPlaying.shared.playPausePressed(remote: r)
                case .play: NowPlaying.shared.playPausePressed(remote: r, playing: true)
                case .pause: NowPlaying.shared.playPausePressed(remote: r, playing: false)
                default: break
                }
                await NowPlaying.shared.refreshSoon(remote: r)
            }
            return .success
        }
        c.togglePlayPauseCommand.isEnabled = true
        c.togglePlayPauseCommand.addTarget { _ in press(.playPause) }
        c.playCommand.isEnabled = true
        c.playCommand.addTarget { _ in press(.play) }
        c.pauseCommand.isEnabled = true
        c.pauseCommand.addTarget { _ in press(.pause) }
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
