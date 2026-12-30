import Foundation

/// Hebrew for a synopsis that exists only in English (MyMemory, a free public translation service).
enum HebrewText {
    static func isHebrew(_ s: String) -> Bool {
        s.range(of: "\\p{Hebrew}", options: .regularExpression) != nil
    }

    /// nil when it can't be translated right now. Every text is translated once and remembered.
    static func translate(_ english: String) async -> String? {
        let key = "hebrewTexts"
        let saved = UserDefaults.standard.dictionary(forKey: key) as? [String: String] ?? [:]
        if let hit = saved[english] { return hit }
        var out: [String] = []
        for part in parts(english) {
            guard let he = await one(part) else { return nil }
            out.append(he)
        }
        let text = out.joined(separator: " ")
        guard isHebrew(text) else { return nil }
        var all = UserDefaults.standard.dictionary(forKey: key) as? [String: String] ?? [:]
        if all.count > 150 { all.removeAll() }
        all[english] = text
        UserDefaults.standard.set(all, forKey: key)
        return text
    }

    /// A short name, such as an episode's.
    static func name(_ english: String) async -> String? {
        let plain = english.trimmingCharacters(in: .whitespaces)
        if let s = ["pilot": "פיילוט", "finale": "פינאלה"][plain.lowercased()] { return s }
        let key = "hebrewNames"
        if let hit = (UserDefaults.standard.dictionary(forKey: key) as? [String: String])?[plain] { return hit }
        guard var he = await one(plain)?.trimmingCharacters(in: .whitespacesAndNewlines), he.count < 90 else { return nil }
        while he.hasSuffix("."), !plain.hasSuffix(".") { he.removeLast() }
        guard !he.isEmpty else { return nil }
        await MainActor.run {
            var all = UserDefaults.standard.dictionary(forKey: key) as? [String: String] ?? [:]
            if all.count > 1500 { all.removeAll() }
            all[plain] = he
            UserDefaults.standard.set(all, forKey: key)
        }
        return he
    }

    /// The service takes up to 500 bytes at a time, so long texts go sentence by sentence.
    private static func parts(_ text: String) -> [String] {
        var out: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { s, _, _, _ in
            guard let s = s?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return }
            if let last = out.last, last.utf8.count + s.utf8.count < 440 { out[out.count - 1] = last + " " + s } else { out.append(s) }
        }
        return out
    }

    private static func one(_ text: String) async -> String? {
        guard text.utf8.count <= 500 else { return nil }
        var c = URLComponents(string: "https://api.mymemory.translated.net/get")!
        c.queryItems = [URLQueryItem(name: "q", value: text), URLQueryItem(name: "langpair", value: "en|he")]
        guard let url = c.url,
              let (data, _) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 8)),
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              "\(j["responseStatus"] ?? "")" == "200",
              let t = (j["responseData"] as? [String: Any])?["translatedText"] as? String, isHebrew(t) else { return nil }
        return t.replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&amp;", with: "&")
    }
}
