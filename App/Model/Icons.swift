import SwiftUI
import UIKit

/// Saves / loads custom icon images in Documents/icons.
enum ImageStore {
    static var folder: URL {
        let u = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("icons")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    private static var cache: [String: UIImage] = [:]

    static func save(_ image: UIImage) -> String? {
        let img = image.resized(maxSide: 512)
        guard let data = img.pngData() else { return nil }
        let name = UUID().uuidString + ".png"
        do {
            try data.write(to: folder.appendingPathComponent(name))
            cache[name] = img
            return name
        } catch { return nil }
    }

    static func load(_ name: String?) -> UIImage? {
        guard let name else { return nil }
        if let c = cache[name] { return c }
        let img = UIImage(contentsOfFile: folder.appendingPathComponent(name).path)
        if let img { cache[name] = img }
        return img
    }

    static func delete(_ name: String?) {
        guard let name else { return }
        cache[name] = nil
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
    }
}

extension UIImage {
    func resized(maxSide: CGFloat) -> UIImage {
        let m = max(size.width, size.height)
        guard m > maxSide else { return self }
        let s = maxSide / m
        let newSize = CGSize(width: (size.width * s).rounded(), height: (size.height * s).rounded())
        let fmt = UIGraphicsImageRendererFormat.default()
        fmt.scale = 1
        return UIGraphicsImageRenderer(size: newSize, format: fmt).image { _ in
            draw(in: CGRect(origin: .zero, size: newSize))
        }
    }
}

struct IconResult: Identifiable, Hashable {
    var id: String { package }
    let package: String
    let name: String
    let imageURL: URL
}

/// Finds app icons on Google Play (by package name, or by searching a name).
enum IconService {
    /// Popcorn is the owner's own and isn't on Google Play, so its icon comes with the remote.
    static func own(_ package: String?) -> UIImage? { package == MediaLauncher.popcorn ? UIImage(named: "PopcornIcon") : nil }

    static let aliases: [String: [String]] = [
        "com.nuvio.tv": ["com.nuvio.app"],
        "com.google.android.youtube.tv": ["com.google.android.youtube"],
        "com.netflix.ninja": ["com.netflix.mediaclient"],
    ]

    private static func fetchHTML(_ url: URL) async -> String? {
        var req = URLRequest(url: url, timeoutInterval: 12)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
                     forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func firstMatch(_ pattern: String, in s: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
              m.numberOfRanges > 1, let r = Range(m.range(at: 1), in: s) else { return nil }
        return String(s[r])
    }

    /// Icon + name of one Play Store app.
    static func lookup(package: String) async -> IconResult? {
        let candidates = [package] + (aliases[package] ?? [])
        for pkg in candidates {
            guard let url = URL(string: "https://play.google.com/store/apps/details?id=\(pkg)&hl=en") else { continue }
            guard let html = await fetchHTML(url),
                  var img = firstMatch("<meta property=\"og:image\" content=\"([^\"]+)\"", in: html) else { continue }
            img = img.replacingOccurrences(of: "&amp;", with: "&")
            if img.contains("googleusercontent.com"), let eq = img.lastIndex(of: "=") {
                img = String(img[..<eq]) + "=s256"
            }
            var name = firstMatch("<meta property=\"og:title\" content=\"([^\"]+)\"", in: html) ?? pkg
            if let r = name.range(of: " - Apps on Google Play") { name = String(name[..<r.lowerBound]) }
            name = name.replacingOccurrences(of: "&amp;", with: "&")
            if let u = URL(string: img) { return IconResult(package: package, name: name, imageURL: u) }
        }
        return nil
    }

    /// Search Google Play by name and return a few icons to choose from.
    static func search(_ query: String) async -> [IconResult] {
        let q = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        guard let url = URL(string: "https://play.google.com/store/search?q=\(q)&c=apps&hl=en"),
              let html = await fetchHTML(url),
              let re = try? NSRegularExpression(pattern: "/store/apps/details\\?id=([A-Za-z0-9_.]+)") else { return [] }
        var ids: [String] = []
        for m in re.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            if let r = Range(m.range(at: 1), in: html) {
                let id = String(html[r])
                if !ids.contains(id) { ids.append(id) }
            }
            if ids.count >= 9 { break }
        }
        return await withTaskGroup(of: (Int, IconResult?).self) { group in
            for (i, id) in ids.enumerated() {
                group.addTask { (i, await lookup(package: id)) }
            }
            var out: [(Int, IconResult)] = []
            for await (i, r) in group { if let r { out.append((i, r)) } }
            return out.sorted { $0.0 < $1.0 }.map { $0.1 }
        }
    }

    static func download(_ url: URL) async -> UIImage? {
        guard let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
        return UIImage(data: data)
    }
}

/// Icons of apps running on the TV (by package), cached on disk.
@MainActor
final class PackageIcons: ObservableObject {
    static let shared = PackageIcons()
    @Published private(set) var images: [String: UIImage] = [:]
    private var diskCache: [String: UIImage] = [:]
    private var pending = Set<String>()
    private var failed = Set<String>()

    private var folder: URL {
        let u = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("pkgicons")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    func image(for pkg: String) -> UIImage? {
        if let i = IconService.own(pkg) { return i }
        if let i = images[pkg] ?? diskCache[pkg] { return i }
        let file = folder.appendingPathComponent(pkg + ".png")
        if let i = UIImage(contentsOfFile: file.path) {
            diskCache[pkg] = i
            return i
        }
        DispatchQueue.main.async { self.fetch(pkg) }
        return nil
    }

    private func fetch(_ pkg: String) {
        guard !pending.contains(pkg), !failed.contains(pkg) else { return }
        pending.insert(pkg)
        Task {
            var got: UIImage?
            if let r = await IconService.lookup(package: pkg) {
                got = await IconService.download(r.imageURL)
            }
            pending.remove(pkg)
            if let got {
                let small = got.resized(maxSide: 256)
                try? small.pngData()?.write(to: folder.appendingPathComponent(pkg + ".png"))
                images[pkg] = small
            } else {
                failed.insert(pkg)
            }
        }
    }
}

/// Fills in Play Store icons for shortcuts that have a package but no image yet.
@MainActor
enum AutoIcons {
    static func fill(_ store: Store) {
        // The purple square of before gives its place to the bucket alone. A picture the owner chose himself stays.
        if !UserDefaults.standard.bool(forKey: "popcornIconBare") {
            UserDefaults.standard.set(true, forKey: "popcornIconBare")
            for i in store.shortcuts.indices where store.shortcuts[i].effectivePackage == MediaLauncher.popcorn {
                guard let old = ImageStore.load(store.shortcuts[i].imageFile), let c = old.corner, c.alpha > 250,
                      abs(c.red - 37) < 14, c.green < 14, abs(c.blue - 66) < 18 else { continue }
                store.shortcuts[i].imageFile = nil
            }
        }
        for i in store.shortcuts.indices where store.shortcuts[i].imageFile == nil {
            if let own = IconService.own(store.shortcuts[i].effectivePackage) { store.shortcuts[i].imageFile = ImageStore.save(own) }
        }
        for s in store.shortcuts where s.imageFile == nil && !UserDefaults.standard.bool(forKey: "autoIconTried-\(s.id)") {
            guard let pkg = s.effectivePackage else { continue }
            UserDefaults.standard.set(true, forKey: "autoIconTried-\(s.id)")
            Task {
                guard let r = await IconService.lookup(package: pkg),
                      let img = await IconService.download(r.imageURL),
                      let file = ImageStore.save(img),
                      let i = store.shortcuts.firstIndex(where: { $0.id == s.id }),
                      store.shortcuts[i].imageFile == nil else { return }
                store.shortcuts[i].imageFile = file
            }
        }
    }
}

extension UIImage {
    /// The color near its upper left corner, 0...255.
    var corner: (red: Int, green: Int, blue: Int, alpha: Int)? {
        guard let cg = cgImage?.cropping(to: CGRect(x: 3, y: 3, width: 1, height: 1)) else { return nil }
        var p = [UInt8](repeating: 0, count: 4)
        let drawn = p.withUnsafeMutableBytes { b -> Bool in
            guard let c = CGContext(data: b.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            c.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        return drawn ? (Int(p[0]), Int(p[1]), Int(p[2]), Int(p[3])) : nil
    }
    /// A picture with nothing behind it.
    var seeThrough: Bool { corner.map { $0.alpha < 10 } ?? false }
}
