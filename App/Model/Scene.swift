import CoreGraphics
import ImageIO
import Foundation
import Vision

/// The wide picture over the page of a title. The usual one is mostly the poster itself, only wider: the same people in the same pose.
/// So the others that have no text on them are compared with the poster, and the one that people voted for among the less similar ones is taken.
enum SceneChoice {
    /// What `likeness` says of each (0 is the same picture) and how bright it is, best voted first. nil: nothing better than the usual one.
    static func best(_ all: [(distance: Float, light: Double)]) -> Int? {
        let fit = all.indices.filter { all[$0].light > 0.07 }          // a black picture is no picture
        guard fit.count >= 3 else { return nil }
        let middle = fit.map { all[$0].distance }.sorted()[fit.count / 2]
        return fit.first { all[$0].distance >= middle }
    }

    static func print(_ i: CGImage) -> VNFeaturePrintObservation? {
        let r = VNGenerateImageFeaturePrintRequest()
        r.imageCropAndScaleOption = .scaleFill
        try? VNImageRequestHandler(cgImage: i).perform([r])
        return r.results?.first
    }
    static func light(_ i: CGImage) -> Double {
        var p = [UInt8](repeating: 0, count: 256)
        let drawn = p.withUnsafeMutableBytes { b -> Bool in
            guard let c = CGContext(data: b.baseAddress, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 16, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            c.interpolationQuality = .medium
            c.draw(i, in: CGRect(x: 0, y: 0, width: 16, height: 16))
            return true
        }
        return drawn ? Double(p.reduce(0) { $0 + Int($1) }) / 256 / 255 : 1
    }
    static func picture(_ d: Data) -> CGImage? { CGImageSourceCreateWithData(d as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) } }
}

/// Chosen once for a title and remembered.
@MainActor
enum Scenes {
    private static let key = "scenesOfTitles"
    private(set) static var settled: Set<String> = []
    private static var asked: Set<String> = []

    /// A path of TMDB; "" when the usual picture stays.
    static func known(_ id: String) -> String? { (UserDefaults.standard.dictionary(forKey: key) as? [String: String])?[id] }

    static func choose(_ m: MediaMatch, _ path: String) async {
        guard asked.insert(m.id).inserted else { return }
        defer { settled.insert(m.id) }
        guard let poster = m.poster, let d = await TMDB.get(path + "/images?include_image_language=null") else { asked.remove(m.id); return }
        let list = (d["backdrops"] as? [[String: Any]] ?? []).filter { ($0["width"] as? Int ?? 0) >= 1280 && $0["iso_639_1"] as? String == nil }.compactMap { $0["file_path"] as? String }.prefix(7)
        guard list.count >= 3 else { return save(m.id, "") }
        let paths = Array(list)
        let addresses = paths.compactMap { URL(string: "https://image.tmdb.org/t/p/w300\($0)") }
        guard addresses.count == paths.count, let front = Poster.sized(poster, 342) else { return }
        let answer: (ok: Bool, best: Int?) = await Task.detached(priority: .userInitiated) {
            func fetch(_ u: URL) async -> CGImage? { (await Net.shared.get(URLRequest(url: u))).flatMap { SceneChoice.picture($0.data) } }
            guard let p = await fetch(front), let mine = SceneChoice.print(p) else { return (false, nil) }
            var found: [(place: Int, distance: Float, light: Double)] = []
            await withTaskGroup(of: (Int, CGImage?).self) { g in
                for (n, u) in addresses.enumerated() { g.addTask { (n, await fetch(u)) } }
                for await (n, i) in g {
                    guard let i, let other = SceneChoice.print(i) else { continue }
                    var far: Float = 0
                    guard (try? mine.computeDistance(&far, to: other)) != nil else { continue }
                    found.append((n, far, SceneChoice.light(i)))
                }
            }
            guard found.count * 2 >= addresses.count else { return (false, nil) }      // the net was gone
            found.sort { $0.place < $1.place }
            return (true, SceneChoice.best(found.map { ($0.distance, $0.light) }).map { found[$0].place })
        }.value
        guard answer.ok else { asked.remove(m.id); return }
        save(m.id, answer.best.map { paths[$0] } ?? "")
    }

    private static func save(_ id: String, _ path: String) {
        var all = UserDefaults.standard.dictionary(forKey: key) as? [String: String] ?? [:]
        if all.count > 800 { all.removeAll() }
        all[id] = path
        UserDefaults.standard.set(all, forKey: key)
    }
}
