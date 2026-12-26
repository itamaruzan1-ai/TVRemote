import SwiftUI

/// A quiet placeholder with a band of light passing over it: something is on its way.
struct Shimmer: View {
    var corner: CGFloat = 8

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60)) { t in
            let p = t.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.5) / 1.5
            GeometryReader { g in
                let band = max(70, g.size.width * 0.5)
                LinearGradient(colors: [.clear, .white.opacity(0.22), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: band, height: g.size.height)
                    .offset(x: -band + (g.size.width + band) * p)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .background(Color.white.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .accessibilityLabel("טוען")
    }
}

/// The title as its own logo, only when there is one in Hebrew. Otherwise the Hebrew name, as text.
struct TitleLogo: View {
    struct Art: Equatable {
        let path: String
    }

    let title: String
    let art: Art?
    /// Until it is known whether there is a logo, nothing is written, so text never flashes first.
    let decided: Bool

    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: 290, maxHeight: 112, alignment: .bottomLeading)
                    .shadow(color: .black.opacity(0.55), radius: 8, y: 2)
                    .accessibilityLabel(title)
                    .transition(.opacity)
            } else if failed || (decided && art == nil) {
                Text(title).font(.title.bold()).lineLimit(3).minimumScaleFactor(0.7)
                    .shadow(color: .black.opacity(0.6), radius: 6, y: 1)
                    .transition(.opacity)
            } else {
                Shimmer(corner: 14).frame(width: 190, height: 56).transition(.opacity)
            }
        }
        .task(id: art) {
            guard let art, image == nil else { return }
            let i = await Self.load(art.path)
            withAnimation(.easeOut(duration: 0.25)) {
                image = i
                failed = i == nil
            }
        }
    }

    /// From TMDB's "images" of a title. SVG files can't be drawn, here or on the TV.
    /// `orEnglish` is for the TV, where Nuvio shows its own loading screen.
    static func pick(_ images: Any?, orEnglish: Bool = false) -> Art? {
        let logos = ((images as? [String: Any])?["logos"] as? [[String: Any]] ?? [])
            .filter { ($0["file_path"] as? String)?.hasSuffix(".png") == true }
        func first(_ language: String) -> String? {
            logos.first { $0["iso_639_1"] as? String == language }?["file_path"] as? String
        }
        if let p = first("he") { return Art(path: p) }
        return orEnglish ? (first("en") ?? logos.first?["file_path"] as? String).map { Art(path: $0) } : nil
    }

    private static let drawn = NSCache<NSString, UIImage>()
    private static var known: [String: Art] = [:]

    static func remember(_ art: Art?, for m: MediaMatch) { if let art { known[m.id] = art } }

    /// The logo of a title, ready to draw. nil: it has none in Hebrew.
    static func image(for m: MediaMatch) async -> UIImage? {
        if known[m.id] == nil, let id = m.tmdb {
            let j = await TMDB.get("/\(m.type == "series" ? "tv" : "movie")/\(id)/images?include_image_language=he,en,null")
            remember(pick(j), for: m)
        }
        guard let art = known[m.id] else { return nil }
        return await load(art.path)
    }

    private static func load(_ path: String) async -> UIImage? {
        if let i = drawn.object(forKey: path as NSString) { return i }
        guard let url = URL(string: "https://image.tmdb.org/t/p/original\(path)"),
              let (d, _) = try? await URLSession.shared.data(from: url), let full = UIImage(data: d), full.size.width > 0 else { return nil }
        // As sharp as the largest place needs, not more.
        let k = min(1, 900 / max(full.size.width, full.size.height))
        let raw = k < 1 ? await full.byPreparingThumbnail(ofSize: CGSize(width: full.size.width * k, height: full.size.height * k)) ?? full : full
        let i = isDark(raw) ? whitened(raw) : raw
        drawn.setObject(i, forKey: path as NSString)
        return i
    }

    /// Many logos are black, made for a white page; here they would disappear.
    private static func isDark(_ i: UIImage) -> Bool {
        guard let cg = i.cgImage else { return false }
        let w = 40, h = 20
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let c = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        c.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        var light = 0.0, cover = 0.0
        for n in stride(from: 0, to: px.count, by: 4) {
            light += Double(px[n]) * 0.3 + Double(px[n + 1]) * 0.59 + Double(px[n + 2]) * 0.11
            cover += Double(px[n + 3])
        }
        return cover > 0 && light / cover < 0.22
    }

    private static func whitened(_ i: UIImage) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = i.scale
        return UIGraphicsImageRenderer(size: i.size, format: format).image { r in
            let all = CGRect(origin: .zero, size: i.size)
            UIColor.white.setFill()
            r.fill(all)
            i.draw(in: all, blendMode: .destinationIn, alpha: 1)
        }
    }
}
