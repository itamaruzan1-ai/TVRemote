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

    func setKeepAlive(_ on: Bool) {
        AudioKeeper.shared.apply()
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

}
