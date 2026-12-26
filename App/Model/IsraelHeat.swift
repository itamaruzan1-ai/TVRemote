import Foundation

/// What Israel watches now. The movie database is worldwide and doesn't know, so two local signs are added:
/// what was read yesterday on the Hebrew Wikipedia, and what the press reported as most watched.
enum IsraelHeat {
    struct Sign { var weight: Double; var sure: Bool }          // sure: certainly a show, worth searching for

    /// yes' most watched of 2026 and the ratings of late 2026. Fades by itself; it is only a start.
    private static let press: [(String, Double)] = [
        ("הבריחה", 6), ("ארץ נהדרת", 6), ("ריסט", 5.5), ("פאודה", 5.5), ("מזוודות ורודות", 4.5), ("תוצרת בית", 4.5),
        ("בודקת", 4), ("מטכליסטים", 4), ("מטכ\"ליסטים", 4), ("הבוזגלוס", 3.5), ("חיים של קוקו", 3), ("אל עצמי", 3),
        ("לא קרה כלום", 3), ("הישרדות", 3),
    ]
    /// TMDB numbers of shows that a search by name could miss.
    static let known: [String: Int] = ["הבריחה": 336913]
    private static let pressSince = Date(timeIntervalSince1970: 1_798_243_200)      // 26.12.2026

    /// Name → how hot. Names are cleaned with `key`.
    static func signs(_ kind: WatchKind) async -> [String: Sign] {
        var out: [String: Sign] = [:]
        if kind == .series {
            let fade = max(0, 1 - Date().timeIntervalSince(pressSince) / (200 * 86400))
            for (name, w) in press where fade > 0 { out[key(name)] = Sign(weight: w * fade, sure: true) }
        }
        async let read = wikipedia(kind)
        async let rated = kind == .series ? ratings() : [:]
        for (name, w) in await rated { out[name] = Sign(weight: max(out[name]?.weight ?? 0, w), sure: true) }
        for (name, s) in await read {
            out[name] = Sign(weight: (out[name]?.weight ?? 0) + s.weight, sure: s.sure || (out[name]?.sure ?? false))
        }
        return out
    }

    /// Without punctuation and doubled spaces, so that small differences in writing don't matter.
    static func key(_ s: String) -> String {
        s.replacingOccurrences(of: "[\"'׳״.,:!?–-]", with: "", options: .regularExpression)
            .split(separator: " ").joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }

    // MARK: pages

    private static func page(_ address: String) async -> String? {
        guard let url = URL(string: address) else { return nil }
        var r = URLRequest(url: url, timeoutInterval: 12)
        r.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
                   forHTTPHeaderField: "User-Agent")
        guard let (d, resp) = try? await URLSession.shared.data(for: r), (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return String(decoding: d, as: UTF8.self)
    }

    private static func plain(_ html: String) -> String {
        var t = html.replacingOccurrences(of: "(?s)<(script|style)\\b.*?</\\1>", with: "\n", options: .regularExpression)
            .replacingOccurrences(of: "<[^>]*>", with: "\n", options: .regularExpression)
        for (a, b) in [("&quot;", "\""), ("&#34;", "\""), ("&#39;", "'"), ("&#x27;", "'"), ("&apos;", "'"), ("&nbsp;", " "),
                       ("\u{201C}", "\""), ("\u{201D}", "\""), ("\u{05F4}", "\""), ("&amp;", "&")] {
            t = t.replacingOccurrences(of: a, with: b)
        }
        return t
    }

    private static func matches(_ pattern: String, in s: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return [] }
        return re.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap { m in Range(m.range(at: 1), in: s).map { String(s[$0]) } }
    }

    /// The daily ratings news: the shows it names, by how often. News and talk shows are dropped later by genre.
    private static func ratings() async -> [String: Double] {
        guard let html = await page("https://www.ice.co.il/tv-rating") else { return [:] }
        var count: [String: Int] = [:]
        for name in matches("\"(\\p{Hebrew}[^\"\\n]{1,28})\"(?!\\p{Hebrew})", in: plain(html)) { count[key(name), default: 0] += 1 }
        return count.filter { !$0.key.isEmpty }.mapValues { min(4.5, 2 + 0.5 * Double($0)) }
    }

    /// Netflix's own weekly top ten in Israel, in English, first to last. Empty when the page can't be read.
    static func netflix(_ kind: WatchKind) async -> [String] {
        guard let html = await page("https://www.netflix.com/tudum/top10/israel" + (kind == .series ? "/tv" : "")) else { return [] }
        var out: [String] = []
        for cell in matches("data-uia=\"top10-table-row-title\"[^>]*>(.*?)</td>", in: html) {
            guard let name = plain(cell).split(separator: "\n").map({ $0.trimmingCharacters(in: .whitespaces) })
                .last(where: { !$0.isEmpty && Int($0) == nil }) else { continue }
            let clean = name.replacingOccurrences(of: ":\\s*(Season|Part|Volume|Book) \\d+.*$|:\\s*Limited Series$", with: "", options: .regularExpression)
            if !out.contains(clean) { out.append(clean) }
        }
        return Array(out.prefix(10))
    }

    private static func api(_ query: String) async -> [String: Any]? {
        guard let q = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://he.wikipedia.org/w/api.php?format=json&formatversion=2&action=query&" + q) else { return nil }
        var r = URLRequest(url: url, timeoutInterval: 10)
        r.setValue("TVRemote/1.0 (personal iPhone app)", forHTTPHeaderField: "User-Agent")
        guard let (d, _) = try? await URLSession.shared.data(for: r) else { return nil }
        return (try? JSONSerialization.jsonObject(with: d) as? [String: Any])?["query"] as? [String: Any]
    }

    /// Yesterday's thousand most read articles that are a show (or a film).
    private static func wikipedia(_ kind: WatchKind) async -> [String: Sign] {
        async let a = api("list=mostviewed&pvimlimit=500")
        async let b = api("list=mostviewed&pvimlimit=500&pvimoffset=500")
        let rows = (await [a, b]).flatMap { $0?["mostviewed"] as? [[String: Any]] ?? [] }
        let marks = kind == .series ? ["סדרת", "תוכנית", "תכנית", "סדרה", "טלוויזיה"] : ["סרט"]
        var out: [String: Sign] = [:]
        var plain: [(title: String, views: Int)] = []
        for row in rows {
            guard (row["ns"] as? Int ?? 0) == 0, let title = row["title"] as? String, let views = row["count"] as? Int else { continue }
            if let open = title.range(of: " (") {
                // "הבריחה (סדרת טלוויזיה)": the title itself says what it is.
                let what = title[open.upperBound...]
                if marks.contains(where: what.contains) { add(String(title[..<open.lowerBound]), views) }
            } else {
                plain.append((title, views))
            }
        }
        func add(_ name: String, _ views: Int) {
            let k = key(name)
            out[k] = Sign(weight: max(out[k]?.weight ?? 0, 2.2 * log(1 + Double(views) / 300)), sure: true)
        }
        // "ארץ נהדרת" says nothing about itself: ask for the short descriptions.
        for start in stride(from: 0, to: min(plain.count, 700), by: 50) {
            let part = plain[start..<min(start + 50, plain.count)]
            guard let j = await api("prop=description&titles=" + part.map(\.title).joined(separator: "|")) else { break }
            for page in j["pages"] as? [[String: Any]] ?? [] {
                guard let title = page["title"] as? String, let text = page["description"] as? String,
                      let row = part.first(where: { $0.title == title }) else { continue }
                let words = kind == .series ? ["סדרת", "תוכנית", "תכנית", "סדרה", "television", "TV "] : ["סרט", "film"]
                let person = ["שחקן", "שחקנית", "במאי", "מגיש", "דמות", "actor", "actress"].contains(where: text.contains)
                if !person && words.contains(where: text.contains) { add(title, row.views) }
            }
        }
        return out
    }
}
