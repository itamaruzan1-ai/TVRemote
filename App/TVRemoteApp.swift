import SwiftUI

@main
struct TVRemoteApp: App {
    @StateObject private var store = Store.shared
    @StateObject private var remote = RemoteSession.shared

    @ViewBuilder private var root: some View {
        #if DEBUG
        if let screen = UserDefaults.standard.string(forKey: "demo") { DemoRoot(screen: screen) } else { RootView() }
        #else
        RootView()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            root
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
            // The key in Control Center. In a fresh start the remote is what is seen anyway.
            .onChange(of: RemoteRequests.shared.pending, initial: true) { _, asked in
                guard asked != nil else { return }
                RemoteRequests.shared.pending = nil
                NotificationCenter.default.post(name: .showRemote, object: nil)
            }
            .onChange(of: store.shortcuts) { _, _ in
                RemoteShortcuts.updateAppShortcutParameters()
            }
            .onChange(of: phase) { _, p in
                switch p {
                case .active: remote.ensureConnected()
                case .background:
                    if !AudioKeeper.shared.wantsKeepAlive { remote.leave() }
                default: break
                }
            }
    }
}

#if DEBUG
/// Screens for the simulator screenshots (-demo main|banner|search|results|keyboard|settings|confirm).
struct DemoRoot: View {
    let screen: String
    @State private var sheet = false

    private static func poster() -> URL {
        let img = UIGraphicsImageRenderer(size: CGSize(width: 342, height: 513)).image { c in
            UIColor(red: 0.15, green: 0.13, blue: 0.4, alpha: 1).setFill(); c.fill(CGRect(x: 0, y: 0, width: 342, height: 513))
            UIColor.orange.setFill(); c.cgContext.fillEllipse(in: CGRect(x: 90, y: 90, width: 160, height: 160))
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("poster.png")
        try? img.pngData()?.write(to: url)
        return url
    }

    var body: some View {
        RemoteView()
            .onAppear {
                Store.shared.appleStyle = true
                RemoteSession.shared.demo()
                NowPlaying.shared.demo()
                for (t, id) in [("שובר שורות", 1396), ("הנוקמים", 24428), ("אסקימו לימון", 56339)] {
                    RecentTitles.shared.add(MediaMatch(title: t, year: "2012", type: "movie", tmdb: id, imdb: nil, poster: nil, overview: nil))
                }
                if screen == "launch" {
                    RecentTitles.shared.add(MediaMatch(title: "גולסטאר", year: "2008", type: "series", tmdb: 64064, imdb: nil,
                                                       poster: Self.poster(), overview: nil))
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    if screen == "banner" { NowPlaying.shared.demoBanner() }
                    if screen == "confirm" { AppLauncher.shared.pending = Store.shared.shortcuts.last }
                    if ["search", "results", "keyboard", "settings", "launch"].contains(screen) { sheet = true }
                }
            }
            .sheet(isPresented: $sheet) {
                switch screen {
                case "search", "launch": MovieSearchView()
                case "results": MovieSearchView(demoQuery: "הנוקמים")
                case "keyboard": KeyboardSheet().presentationDetents([.height(170)])
                default: SettingsView()
                }
            }
    }
}
#endif
