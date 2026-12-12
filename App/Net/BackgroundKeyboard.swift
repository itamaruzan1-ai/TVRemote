import Foundation
import AVFoundation
import UserNotifications
import UIKit

/// Keeps the remote connected while the app is in the background (silent audio),
/// so the TV opening its keyboard can pop a notification you can type into –
/// on the iPhone or on the Apple Watch.
final class BackgroundKeyboard: NSObject, UNUserNotificationCenterDelegate {
    static let shared = BackgroundKeyboard()
    static let category = "TV_KEYBOARD"

    private var player: AVAudioPlayer?

    func setup() {
        let type = UNTextInputNotificationAction(identifier: "type", title: "הקלדה",
                                                 options: [],
                                                 textInputButtonTitle: "שלח",
                                                 textInputPlaceholder: "מה לחפש?")
        let cat = UNNotificationCategory(identifier: Self.category, actions: [type],
                                         intentIdentifiers: [], options: [])
        let center = UNUserNotificationCenter.current()
        center.setNotificationCategories([cat])
        center.delegate = self
    }

    func requestPermission(_ done: @escaping (Bool) -> Void) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { ok, _ in
            DispatchQueue.main.async { done(ok) }
        }
    }

    /// Silent looping audio keeps the app (and the TV connection) alive in the background.
    func setKeepAlive(_ on: Bool) {
        if on {
            guard player == nil else { return }
            let s = AVAudioSession.sharedInstance()
            try? s.setCategory(.playback, options: [.mixWithOthers])
            try? s.setActive(true)
            if let p = try? AVAudioPlayer(data: Self.silentWAV()) {
                p.numberOfLoops = -1
                p.volume = 0
                p.play()
                player = p
            }
        } else {
            player?.stop()
            player = nil
        }
    }

    func notifyKeyboard(app: String?) {
        let c = UNMutableNotificationContent()
        c.title = "מקלדת נפתחה בטלוויזיה"
        c.body = app.map { "ב-\($0) · לחץ לחיצה ארוכה כדי להקליד" } ?? "לחץ לחיצה ארוכה כדי להקליד"
        c.categoryIdentifier = Self.category
        c.sound = .default
        let req = UNNotificationRequest(identifier: "tv-keyboard", content: c, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }

    // Text typed in the notification → TV
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if let r = response as? UNTextInputNotificationResponse, !r.userText.isEmpty {
            let text = r.userText
            DispatchQueue.main.async {
                let remote = RemoteSession.shared
                if !remote.isConnected { remote.connect(to: Store.shared.defaultDevice) }
                DispatchQueue.main.asyncAfter(deadline: .now() + (remote.isConnected ? 0 : 2.5)) {
                    remote.sendText(text)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { remote.press(.enter) }
                }
            }
        }
        completionHandler()
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([])   // in the app the keyboard sheet opens instead
    }

    /// 1 second of silence, 8 kHz mono 16-bit WAV.
    private static func silentWAV() -> Data {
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
