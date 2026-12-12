import SwiftUI

@main
struct TVRemoteApp: App {
    @StateObject private var store = Store.shared
    @StateObject private var remote = RemoteSession.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(remote)
                .preferredColorScheme(.dark)
                .environment(\.layoutDirection, .rightToLeft)
                .tint(Color(red: 0.36, green: 0.62, blue: 1.0))
        }
    }
}

struct RootView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var remote: RemoteSession
    @Environment(\.scenePhase) private var phase

    var body: some View {
        RemoteView()
            .onAppear {
                remote.connect(to: store.defaultDevice)
                MovieLibrary.shared.refreshIfNeeded()
                BackgroundKeyboard.shared.setup()
                BackgroundKeyboard.shared.setKeepAlive(store.keyboardNotify)
            }
            .onChange(of: store.shortcuts) { _, _ in
                RemoteShortcuts.updateAppShortcutParameters()
            }
            .onChange(of: phase) { _, p in
                switch p {
                case .active: remote.ensureConnected()
                case .background:
                    if !AudioKeeper.shared.wantsKeepAlive { remote.suspend() }
                default: break
                }
            }
    }
}
