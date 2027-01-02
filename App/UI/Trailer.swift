import SwiftUI
import WebKit

struct Trailer: Identifiable, Equatable {
    let id: String          // YouTube key
    let hebrew: Bool

    /// Hebrew trailer first; otherwise the official one, with Hebrew captions when YouTube has them.
    static func find(kind: String, id: Int) async -> Trailer? {
        guard let j = await TMDB.get("/\(kind)/\(id)/videos?language=he-IL&include_video_language=he,en,null"),
              let all = j["results"] as? [[String: Any]] else { return nil }
        /// Marked as Hebrew, or its name says so: then the words are in the picture already.
        func inHebrew(_ v: [String: Any]) -> Bool {
            if (v["iso_639_1"] as? String) == "he" { return true }
            let name = v["name"] as? String ?? ""
            return name.contains("טריילר") || name.contains("מתורגם") || name.contains("תרגום")
        }
        func score(_ v: [String: Any]) -> Int {
            var s = 0
            if inHebrew(v) { s += 100 }
            switch v["type"] as? String {
            case "Trailer": s += 40
            case "Teaser": s += 20
            default: break
            }
            if (v["official"] as? Bool) == true { s += 5 }
            return s
        }
        let playable = all.filter { ($0["site"] as? String) == "YouTube" && score($0) >= 20 }
        guard let best = playable.max(by: { score($0) < score($1) }), let key = best["key"] as? String else { return nil }
        return Trailer(id: key, hebrew: inHebrew(best))
    }
}

struct TrailerSheet: View {
    let trailer: Trailer
    let title: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var volumeWasOn = false

    var body: some View {
        VStack(spacing: 16) {
            Text(title).font(.headline).lineLimit(1).padding(.top, 22)
            YouTubePlayer(key: trailer.id, words: !trailer.hebrew)
                .aspectRatio(16 / 9, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            HStack(spacing: 10) {
                CardButton(title: "סגירה", primary: true) { dismiss() }
                CardButton(title: "פתיחה ב-YouTube") {
                    if let u = URL(string: "https://www.youtube.com/watch?v=\(trailer.id)") { openURL(u) }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
        .presentationDetents([.height(390)])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
        .onAppear {
            // Meanwhile the phone's volume buttons belong to the trailer, not to the TV.
            volumeWasOn = HardwareVolume.shared.running
            HardwareVolume.shared.stop()
        }
        .onDisappear { if volumeWasOn { HardwareVolume.shared.start() } }
    }
}

private struct YouTubePlayer: UIViewRepresentable {
    let key: String
    let words: Bool

    func makeUIView(context: Context) -> WKWebView {
        let c = WKWebViewConfiguration()
        c.allowsInlineMediaPlayback = true
        c.mediaTypesRequiringUserActionForPlayback = []
        let w = WKWebView(frame: .zero, configuration: c)
        w.isOpaque = false
        w.backgroundColor = .black
        w.scrollView.isScrollEnabled = false
        let url = "https://www.youtube.com/embed/\(key)?playsinline=1&autoplay=1&rel=0&hl=he" + (words ? "&cc_lang_pref=he&cc_load_policy=1" : "")
        if let u = URL(string: url) {
            var r = URLRequest(url: u)
            // YouTube refuses to play in apps that don't say who they are (error 153).
            r.setValue("https://com.gabriel.tvremote", forHTTPHeaderField: "Referer")
            w.load(r)
        }
        return w
    }

    func updateUIView(_ w: WKWebView, context: Context) {}

    static func dismantleUIView(_ w: WKWebView, coordinator: ()) {
        w.stopLoading()
        w.loadHTMLString("", baseURL: nil)
    }
}
