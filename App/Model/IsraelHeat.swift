import Foundation

/// What Israel watches now. The movie database is worldwide and doesn't know, so two local signs are added:
/// what was read yesterday on the Hebrew Wikipedia, and what the press reported as most watched.
enum IsraelHeat {
    struct Sign { var weight: Double; var sure: Bool }          // sure: certainly a show, worth searching for

    /// 2026: Google's most searched series in Israel, the yearly ratings and yes' most watched. Fades by itself; it is only a start.
    private static let press: [(String, Double)] = [
        ("הבריחה", 7), ("גולסטאר", 6.5), ("ריסט", 6.5), ("פאודה", 6.5), ("קופה ראשית", 6.5), ("ארץ נהדרת", 6), ("הפשוטע", 5.5),
        ("זגורי אימפריה", 5.5), ("רצח בים המלח", 4.5), ("כל האמהות משקרות", 4.5), ("הבת", 4), ("המירוץ למיליון", 4), ("הישרדות", 4),
        ("הכוכב הבא לאירוויזיון", 3.5), ("תוצרת בית", 4), ("בודקת", 4), ("מטכליסטים", 4), ("מטכ\"ליסטים", 4), ("הבוזגלוס", 3.5),
        ("מזוודות ורודות", 3.5), ("לא קרה כלום", 3.5), ("כשהגלים מתחזקים", 2.5), ("אל עצמי", 3),
    ]
    // MARK: year by year

    /// What was big in each year: Google's lists, ratings, tickets sold. The years after these come by themselves:
    /// Google publishes such a page every December, and the ticket list on Wikipedia goes on.
    private static let seriesOf: [Int: [(String, Double)]] = [
        2026: press,
        2025: [("אור ראשון", 7), ("ארץ נהדרת", 7), ("הראש", 6.5), ("טהרן", 6.5), ("גולסטאר", 6), ("קופה ראשית", 5.5), ("יהיה טוב", 5), ("שבאבניקים", 5),
               ("חוליגנים", 5), ("פטריק", 4.5), ("נוטוק", 4.5), ("מקום שמח", 4.5), ("חתונה ממבט ראשון", 4.5), ("האח הגדול", 4.5), ("המזח", 4),
               ("הבוזגלוס", 4), ("הישרדות", 4), ("אופרוד", 3.5)],
        2024: [("ארץ נהדרת", 7), ("בלקספייס", 7), ("מנאייכ", 6.5), ("בקרוב אצלי", 6.5), ("חולי אהבה", 6), ("אינדל", 6), ("שנות ה-90", 5.5), ("גולסטאר", 5.5),
               ("קופה ראשית", 5.5), ("המירוץ למיליון", 5), ("זגורי אימפריה", 4.5), ("אף אחד לא עוזב את פאלו אלטו", 4.5), ("מקיף מילאנו", 4.5),
               ("רפאליס", 4), ("האיש שרצה לדעת הכל", 4), ("רוח צפונית", 4), ("משחקי השף", 4), ("מאסטר שף", 4), ("טאבו", 3.5)],
    ]
    private static let filmsOf: [Int: [(String, Double)]] = [
        2026: films.filter { $0.0 != "לשחרר את שולי סאן" && !$0.0.hasPrefix("ההילולה 2") },
        2025: [("לשחרר את שולי סאן", 7), ("ההילולה 2 – החתונה", 6), ("ההילולה 2", 6), ("הבוזגלוס", 4.5), ("באש ובמים", 4), ("פול ספיד 2", 4)],
        2024: [("בחורים טובים 2", 7), ("הטבעת", 6.5), ("מרוסקים: גולסטאר, הסרט", 6.5), ("גולסטאר הסרט", 6.5), ("קרב אוויר", 5), ("קרוב אלי", 4.5), ("מזל חתולה", 4)],
        2023: [("ההילולה", 7), ("שבע ברכות", 6.5), ("גן קופים", 5.5), ("לרוץ על החול", 5), ("העיר הזאת", 4.5), ("המזח", 4)],
        2022: [("בחורים טובים", 7), ("עולה לראש", 5), ("הסיפור שלנו", 4.5), ("חומוס פול טריילר", 4.5), ("אוהב אותך צ'רלי", 4)],
        2021: [("לשחרר את שולי", 7), ("זרים מושלמים", 6), ("תמונת הניצחון", 5.5), ("תמונת הנצחון", 5.5), ("עוד סיפור אחד", 4.5), ("אחד בלב", 4.5),
               ("אגדת חורבן", 4.5), ("פול ספיד", 4), ("הרפסודה", 4), ("בגידה", 3.5), ("הברך", 3.5), ("שמלת השבת של חנה'לה", 3), ("נתראה בשמחות", 3)],
        2020: [("הנה אנחנו", 5), ("אסיה", 4.5), ("מאמי", 4), ("מותו של הקולנוע ושל אבא שלי גם", 4), ("אפריקה", 3)],
    ]

    /// The names that were big in a year, cleaned, with how big.
    static func yearly(_ kind: WatchKind, _ year: Int, sales: [Sale] = []) async -> [String: Double] {
        var out: [String: Double] = [:]
        func add(_ name: String, _ w: Double) { let k = key(name); if k.count > 1 { out[k] = max(out[k] ?? 0, w) } }
        for (name, w) in (kind == .series ? seriesOf : filmsOf)[year] ?? [] { add(name, w) }
        for s in sales where s.year == year { add(s.name, min(7.5, 7 + 1.5 * log10(s.sold / 1_000_000))) }
        for (i, name) in (await google(year, kind)).enumerated() { add(name, 7 - 0.3 * Double(i)) }
        return out
    }

    /// "Year in Search": the ten series (or films) Israel looked up most in a year. Published in December.
    private static func google(_ year: Int, _ kind: WatchKind) async -> [String] {
        guard let html = await page("https://trends.withgoogle.com/year-in-search/\(year)/il/") else { return [] }
        let heads = kind == .series ? [">\\s*סדרות\\s*<", ">\\s*Series\\s*<"] : [">\\s*סרטים\\s*<", ">\\s*קולנוע\\s*<", ">\\s*Movies\\s*<"]
        for h in heads {
            guard let at = html.range(of: h, options: .regularExpression) else { continue }
            let rest = html[at.upperBound...]
            let end = rest.index(rest.startIndex, offsetBy: 30000, limitedBy: rest.endIndex) ?? rest.endIndex
            var names: [String] = []
            for q in matches("google\\.com/search\\?q=([^\"&]+)", in: String(rest[..<end])) {
                let n = (q.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? "").trimmingCharacters(in: .whitespaces)
                if !n.isEmpty, !names.contains(n) { names.append(n) }
                if names.count == 10 { break }
            }
            if !names.isEmpty { return names }
        }
        return []
    }

    /// The cinema of 2025-2026: the box office, the Ophir awards (best film: "עצמאות") and Israeli cinema day.
    private static let films: [(String, Double)] = [
        ("קופה ראשית – הסרט", 5), ("עצמאות", 5), ("האהבות שלנו", 3), ("לשחרר את שולי סאן", 5), ("חינה אמריקאית", 3), ("הבדחן", 2),
        ("ההילולה 2", 3.5), ("ההילולה 2: החתונה", 3.5), ("גבעה 338", 3), ("שמים וארץ", 1.5), ("תמונות יפואיות 2", 1.5), ("מאמא", 1),
        ("הביתה!", 1), ("ואהבת", 1.5), ("בחורים טובים 3", 2), ("פינק ליידי", 1.5), ("לקרוא את לוליטה בטהרן", 1.5), ("ליגה של גדולים", 1),
    ]
    /// What everyone in Israel knows, best known first. No site says that, and without it the page fills with strangers.
    private static let everyoneSeries = [
        "פאודה", "קופה ראשית", "ארץ נהדרת", "גולסטאר", "טהרן", "שטיסל", "מנאייכ", "סברי מרנן", "הפיג'מות", "החיים זה לא הכל", "רמזור",
        "כפולים", "בשבילה גיבורים עפים", "הבורר", "גוף שלישי", "הבריחה", "ריסט", "הראש", "חטופים", "אור ראשון", "השיר שלנו",
        "צומת מילר", "מסודרים", "שעת נעילה", "זגורי אימפריה", "היהודים באים", "הנערים", "בטיפול", "סרוגים", "עספור", "תאג\"ד",
        "איש חשוב מאוד", "פולישוק", "עבודה ערבית", "המשרד", "הבוזגלוס", "שנות ה-80", "שנות ה-90", "היא איתי", "גאליס", "השמינייה",
        "החממה", "שכונת חיים", "האחיות המוצלחות שלי", "תיק נעדר", "בלקספייס", "עיר מקלט", "המפקדת", "אלף", "בני אור", "להב 433",
        "נשואים פלוס", "מתי כבר 2.0", "הפרלמנט", "זהו זה!", "קרובים קרובים", "החמישייה הקאמרית", "בודקת", "מטכליסטים",
    ]
    private static let everyoneFilms = [
        "קופה ראשית – הסרט", "לשחרר את שולי סאן", "לשחרר את שולי", "גבעת חלפון אינה עונה", "ואלס עם באשיר", "בופור", "מבצע סבתא",
        "אסקימו לימון", "מציצים", "אפס ביחסי אנוש", "סוף העולם שמאלה", "האושפיזין", "ביקור התזמורת", "ההילולה", "הערת שוליים",
        "לבנון", "עג'מי", "סיפור גדול", "זוהר", "מבצע יונתן", "צ'רלי וחצי", "חגיגה בסנוקר", "אלכס חולה אהבה", "הלהקה",
        "פעם הייתי", "איים אבודים", "תמונת הנצחון", "פוקסטרוט", "בחורים טובים", "כלבת", "מי מפחד מהזאב הרע", "כנפיים שבורות",
        "זוג יונים", "קזבלן", "סאלח שבתי", "השוטר אזולאי", "קריוקי", "הבודדים", "אבא גנוב", "ההילולה 2",
    ]

    /// What people grew up on, best loved first.
    static func nostalgia(_ kind: WatchKind) -> [Listed] {
        (kind == .series ? [
            "קרובים קרובים", "זהו זה!", "החמישייה הקאמרית", "רמת אביב ג'", "שמש", "הבורגנים", "פלורנטין", "קצרים", "הפיג'מות", "השמינייה",
            "האי", "הכל דבש", "שבתות וחגים", "טירונות", "פרפר נחמד", "רחוב סומסום", "ניקוי ראש", "עניין של זמן", "לחיי האהבה",
            "משחק החיים", "האלופה", "אהבה מעבר לפינה", "דני הוליווד", "מסעודה משדרות", "בנות בראון", "בטיפול", "הבורר",
        ] : [
            "גבעת חלפון אינה עונה", "אסקימו לימון", "מציצים", "צ'רלי וחצי", "חגיגה בסנוקר", "מבצע סבתא", "השוטר אזולאי", "סאלח שבתי",
            "קזבלן", "אלכס חולה אהבה", "הלהקה", "מבצע יונתן", "ספיחס", "כץ וקרסו", "תעלת בלאומילך", "ארבינקא", "שני קוני למל",
            "קוני למל בתל אביב", "משפחת צנעני", "נורית", "בלוז לחופש הגדול", "הקיץ של אביה", "מאחורי הסורגים", "שתי אצבעות מצידון",
            "סוף העולם שמאלה", "האושפיזין", "חתונה מאוחרת", "הכוכבים של שלומי",
        ]).map { Listed(hebrew: $0, english: "") }
    }

    /// 6 for the best known, 4 for the last of the list. nil: not on it.
    static func familiarity(_ names: [String], _ kind: WatchKind) -> Double? {
        let list = kind == .series ? seriesKeys : filmKeys
        return names.compactMap { list[$0] }.min().map { 6 - 2 * Double($0) / Double(max(1, list.count)) }
    }
    private static let seriesKeys = places(everyoneSeries), filmKeys = places(everyoneFilms)
    private static func places(_ l: [String]) -> [String: Int] {
        Dictionary(l.enumerated().map { (key($0.element), $0.offset) }, uniquingKeysWith: min)
    }

    /// TMDB numbers of shows that a search by name could miss.
    static let known: [String: Int] = ["הבריחה": 336913, "גולסטאר": 64064]
    private static let pressSince = Date(timeIntervalSince1970: 1_798_243_200)      // 26.12.2026

    /// Name → how hot. Names are cleaned with `key`.
    static func signs(_ kind: WatchKind) async -> [String: Sign] {
        var out: [String: Sign] = [:]
        do {
            let fade = max(0, 1 - Date().timeIntervalSince(pressSince) / (200 * 86400))
            for (name, w) in kind == .series ? press : films where fade > 0 { out[key(name)] = Sign(weight: w * fade, sure: true) }
        }
        async let read = wikipedia(kind)
        async let rated = kind == .series ? ratings() : [:]
        async let keshet = kind == .series ? mako() : []
        async let public11 = kind == .series ? kan() : []
        async let reshet = kind == .series ? reshet13() : []
        async let sold = kind == .movie ? tickets() : [:]
        async let showing = kind == .movie ? inCinemas() : []
        async let wanted = kind == .movie ? lookedUp() : []
        async let latest = kind == .series ? newSeries() : []
        async let searched = trends()
        for (name, w) in await rated { out[name] = Sign(weight: max(out[name]?.weight ?? 0, w), sure: true) }
        // First place 5.5, tenth 3. Kan's list is of a small site, with children's shows: it counts for half.
        for (list, share) in await [(keshet, 1.0), (public11, 0.5)] {
            for (i, name) in list.enumerated() where !name.isEmpty {
                out[name] = Sign(weight: max(out[name]?.weight ?? 0, share * (5.5 - 0.28 * Double(min(i, 9)))), sure: true)
            }
        }
        // On air now, not ranked: less than a place among the most watched.
        for name in await reshet { out[name] = Sign(weight: max(out[name]?.weight ?? 0, 0.8), sure: true) }
        for (name, s) in await sold { out[name] = Sign(weight: (out[name]?.weight ?? 0) + s.weight, sure: s.sure || (out[name]?.sure ?? false)) }
        for (i, t) in (await wanted).enumerated() {
            let k = key(t.hebrew)
            out[k] = Sign(weight: (out[k]?.weight ?? 0) + 3.5 - 0.1 * Double(i), sure: out[k]?.sure ?? false)
        }
        for t in (await latest).prefix(15) {
            let k = key(t.hebrew)
            out[k] = Sign(weight: max(out[k]?.weight ?? 0, 0.8), sure: true)
        }
        // Every film on show in the country, so only names that are known to be Israeli gain from it.
        for name in await showing { out[name] = Sign(weight: (out[name]?.weight ?? 0) + 2, sure: out[name]?.sure ?? false) }
        // Actors and singers are in it too, so it lifts titles that are there and never looks one up by itself.
        for (name, volume) in await searched {
            out[name] = Sign(weight: (out[name]?.weight ?? 0) + min(4, 1 + 0.8 * log10(max(1, Double(volume) / 100))), sure: out[name]?.sure ?? false)
        }
        for (name, s) in await read {
            out[name] = Sign(weight: (out[name]?.weight ?? 0) + s.weight, sure: s.sure || (out[name]?.sure ?? false))
        }
        for name in (kind == .series ? seriesKeys : filmKeys).keys where out[name]?.sure != true {
            out[name] = Sign(weight: out[name]?.weight ?? 0, sure: true)            // looked up even when nothing is said of it today
        }
        return out
    }

    /// The other way round: for titles already in hand, how much Israel reads about each in two weeks, and is it rising.
    static func interest(_ names: [String], _ kind: WatchKind) async -> [String: Double] {
        let year = Calendar.current.component(.year, from: Date())
        let kinds = kind == .series ? ["סדרת טלוויזיה", "תוכנית טלוויזיה", "תכנית טלוויזיה"] : ["סרט", "סרט, \(year)", "סרט, \(year - 1)"]
        let words = kind == .series ? ["סדרת", "תוכנית", "תכנית", "סדרה", "television", "TV "] : ["סרט", "film"]
        let titles = Array(Set(names.filter { !$0.contains("|") && !$0.contains("&") && !$0.isEmpty })).flatMap { n in [n] + kinds.map { "\(n) (\($0))" } }
        var days: [String: [Double]] = [:], told: [String: String] = [:]
        await withTaskGroup(of: [[String: Any]].self) { group in
            for start in stride(from: 0, to: titles.count, by: 50) {
                let part = titles[start..<min(start + 50, titles.count)].joined(separator: "|")
                group.addTask {
                    // The views come a few at a time, with a mark where to go on.
                    var out: [[String: Any]] = [], more = ""
                    for _ in 0..<6 {
                        guard let j = await answer("prop=pageviews|description&pvipdays=15&titles=" + part + more) else { break }
                        out += (j["query"] as? [String: Any])?["pages"] as? [[String: Any]] ?? []
                        guard let next = j["continue"] as? [String: Any], !next.isEmpty else { break }
                        more = next.map { "&\($0.key)=\($0.value)" }.joined()
                    }
                    return out
                }
            }
            for await pages in group {
                for page in pages where page["missing"] == nil {
                    guard let title = page["title"] as? String else { continue }
                    if let d = page["description"] as? String { told[title] = d }
                    if let v = page["pageviews"] as? [String: Any] {
                        // By date; a day with no count yet is left out.
                        days[title] = v.sorted { $0.key < $1.key }.compactMap { ($0.value as? NSNumber)?.doubleValue }
                    }
                }
            }
        }
        var out: [String: Double] = [:]
        for (title, views) in days where views.count >= 4 {
            let open = title.range(of: " (")
            // A plain name can be anything ("הבריחה" is also a word), unless it is described as a show.
            if open == nil, !words.contains(where: { told[title]?.contains($0) == true }) { continue }
            let name = key(open.map { String(title[..<$0.lowerBound]) } ?? title)
            let week = views.suffix(7), before = views.dropLast(7)
            let now = week.reduce(0, +) / Double(week.count)
            let then = before.isEmpty ? now : before.reduce(0, +) / Double(before.count)
            let rise = now > 40 ? max(-0.5, min(1.5, log((now + 30) / (then + 30)))) : 0
            out[name] = max(out[name] ?? 0, min(5, 1.4 * log(1 + now / 100)) + rise)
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
        if let s = String(data: d, encoding: .utf8) { return s }
        // Older Israeli sites still write in the Windows alphabet.
        let hebrew = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.windowsHebrew.rawValue)))
        return String(data: d, encoding: hebrew) ?? String(decoding: d, as: UTF8.self)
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
        return count.filter { !$0.key.isEmpty }.mapValues { min(2, 0.8 + 0.3 * Double($0)) }
    }

    /// "עונה 3", "לצפייה ישירה" and the site's name are not part of a show's name.
    private static func showName(_ s: String) -> String {
        key(s.replacingOccurrences(of: "\\s*(\\||–| - |לצפייה|עונה|לכל הפרקים|פרקים מלאים).*$", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\s+\\d{1,2}$", with: "", options: .regularExpression))
    }

    /// 12+ names its most watched by address only; the names of the others are read from their pages.
    private static let makoNames = ["the_escape": "הבריחה", "a_body_that_works": "גוף שלישי", "reset": "ריסט", "our_song": "השיר שלנו",
                                    "sabri-maranan": "סברי מרנן", "when_heroes_fly": "בשבילה גיבורים עפים"]

    private static func mako() async -> [String] {
        guard let html = await page("https://www.mako.co.il/mako-vod"), let start = html.range(of: "הכי נצפות") else { return [] }
        let rest = html[start.upperBound...]
        let end = rest.range(of: "ערוצים ללא הפסקה")?.lowerBound ?? rest.index(rest.startIndex, offsetBy: 40000, limitedBy: rest.endIndex) ?? rest.endIndex
        var paths: [String] = []
        for p in matches("(/mako-vod-[a-z0-9-]+/[A-Za-z0-9_-]+)[\"'?#]", in: String(rest[..<end])) where !paths.contains(p) { paths.append(p) }
        return await withTaskGroup(of: (Int, String).self) { group in
            for (i, path) in paths.prefix(10).enumerated() {
                group.addTask {
                    let slug = (path.split(separator: "/").last.map(String.init) ?? "")
                        .replacingOccurrences(of: "-s\\d+$", with: "", options: .regularExpression)
                    if let known = makoNames[slug] { return (i, key(known)) }
                    guard let show = await page("https://www.mako.co.il" + path),
                          let title = matches("<title[^>]*>(.*?)</title>", in: show).first else { return (i, "") }
                    return (i, showName(plain(title)))
                }
            }
            var got: [Int: String] = [:]
            for await (i, name) in group { got[i] = name }
            return got.sorted { $0.key < $1.key }.map(\.value)
        }
    }

    /// Kan BOX: "most watched this week".
    private static func kan() async -> [String] {
        guard let html = await page("https://www.kan.org.il/lobby/kan-box/"), let start = html.range(of: "הכי נצפות השבוע") else { return [] }
        let rest = html[start.upperBound...]
        let end = rest.index(rest.startIndex, offsetBy: 40000, limitedBy: rest.endIndex) ?? rest.endIndex
        let part = String(rest[..<end])
        // The names are in the links' texts or in the posters' descriptions.
        var out: [String] = []
        for raw in matches("(?:alt=\"|title=\"|>)\\s*(\\p{Hebrew}[^<>\"]{1,40})", in: part) {
            let name = showName(plain(raw))
            if name.count > 1, !["דרמה", "לצפייה", "הבא", "הקודם", "פרק"].contains(name), !out.contains(name) { out.append(name) }
            if out.count == 12 { break }
        }
        return out
    }

    /// Reshet 13 has no list of most watched, only what aired lately: "הישרדות, עונה 8, פרק 25: …".
    private static func reshet13() async -> [String] {
        guard let html = await page("https://13tv.co.il/allshows/") else { return [] }
        var out: [String] = []
        for raw in matches("(\\p{Hebrew}[^<>\"\\n,|:]{1,40}),\\s*עונה\\s*\\d+\\s*,\\s*פרק", in: html) {
            let name = key(plain(raw))
            if !out.contains(name) { out.append(name) }
        }
        return Array(out.prefix(8))
    }

    struct Sale: Sendable { let name: String; let year: Int; let sold: Double }

    /// The hundred Israeli films with the most tickets sold, kept up to date on the Hebrew Wikipedia. Most first.
    static func sales() async -> [Sale] {
        let name = "מאה_הסרטים_הישראליים_הנצפים_ביותר_בכל_הזמנים"
        guard let path = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let html = await page("https://he.wikipedia.org/wiki/" + path) else { return [] }
        let now = Calendar.current.component(.year, from: Date())
        var out: [Sale] = []
        for row in matches("<tr[^>]*>(.*?)</tr>", in: html) {
            let cells = matches("<td[^>]*>(.*?)</td>", in: row).map {
                plain($0).split(separator: "\n").joined().trimmingCharacters(in: .whitespacesAndNewlines)
            }
            // number, name, director, year, tickets
            guard cells.count >= 5, let year = Int(cells[3].prefix(4)), year > 1930, year <= now + 1,
                  let sold = Double(cells[4].prefix { $0.isNumber || $0 == "," }.filter(\.isNumber)), sold > 1000 else { continue }
            out.append(Sale(name: cells[1], year: year, sold: sold))
        }
        return out.sorted { $0.sold > $1.sold }
    }

    /// A million tickets weigh about 4, a hundred thousand 1.5; an old success counts for half.
    private static func tickets() async -> [String: Sign] {
        let now = Calendar.current.component(.year, from: Date())
        var out: [String: Sign] = [:]
        for s in await sales() {
            let w = max(0, 2.2 * log10(s.sold / 20000)) * (now - s.year > 10 ? 0.5 : 1)
            out[key(s.name)] = Sign(weight: w, sure: now - s.year <= 10)
        }
        return out
    }

    /// A title on seret.co.il, under its two names.
    struct Listed: Sendable { let hebrew: String; let english: String }

    /// What visitors of the site looked up most in the past week: films that are on now, or soon. First to last.
    static func lookedUp() async -> [Listed] {
        Array(await listed("https://www.seret.co.il/movies/index.asp?catCase=19", "s_movies\\.asp\\?MID=").prefix(20))
    }

    /// The Israeli series, newest first.
    static func newSeries() async -> [Listed] {
        Array(await listed("https://www.seret.co.il/series/israeliseries.asp", "s_series\\.asp\\?SID=").prefix(28))
    }

    /// In the lists each title is linked twice, once in each language. The menus have only the Hebrew name.
    private static func listed(_ address: String, _ link: String) async -> [Listed] {
        guard let html = await page(address),
              let re = try? NSRegularExpression(pattern: "<a\\b[^>]*" + link + "(\\d+)[^>]*>(.*?)</a>", options: [.dotMatchesLineSeparators, .caseInsensitive]) else { return [] }
        var order: [String] = [], hebrew: [String: String] = [:], english: [String: String] = [:]
        for m in re.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            guard let a = Range(m.range(at: 1), in: html), let b = Range(m.range(at: 2), in: html) else { continue }
            let id = String(html[a])
            let name = plain(String(html[b])).split(separator: "\n").joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            guard name.count > 1, name.count < 80 else { continue }
            if name.range(of: "\\p{Hebrew}", options: .regularExpression) != nil {
                if hebrew[id] == nil { hebrew[id] = name }
            } else if name.range(of: "[A-Za-z]", options: .regularExpression) != nil, english[id] == nil {
                english[id] = name
                order.append(id)
            }
        }
        return order.compactMap { id in hebrew[id].map { Listed(hebrew: $0, english: english[id] ?? "") } }
    }

    // MARK: dubbed

    /// Titles dubbed into Hebrew. Films: on now in the cinemas with a Hebrew voice, Disney's dubbed ones, and the yearly
    /// animation pages of the Hebrew Wikipedia, which say of each title whether it was dubbed. Series: those pages.
    static func dubbed(_ kind: WatchKind) async -> [Listed] {
        async let years = animationYears(kind)
        async let cinema = kind == .movie ? dubbedInCinemas() : []
        async let disney = kind == .movie ? dubbedDisney() : []
        var once = Set<String>()
        return (await cinema + (await years) + (await disney)).filter { once.insert(key($0.hebrew)).inserted }
    }

    private static func dubbedInCinemas() async -> [Listed] {
        guard let html = await page("https://hotcinema.co.il/ShowingNow?subdub=dubHEB") else { return [] }
        return plain(html).split(separator: "\n").compactMap { line -> Listed? in
            guard let r = line.range(of: "מדובב לעברית") else { return nil }
            let name = line[..<r.lowerBound].replacingOccurrences(of: "סינמה נוסטלגיה", with: "")
                .replacingOccurrences(of: "\\b(19|20)\\d\\d\\s*$", with: "", options: .regularExpression)
                .trimmingCharacters(in: CharacterSet(charactersIn: " -–:|"))
            return name.count > 1 && name.count < 50 ? Listed(hebrew: name, english: "") : nil
        }
    }

    private static func dubbedDisney() async -> [Listed] {
        var out: [Listed] = []
        for n in 1...3 {
            guard let html = await page("https://www.edb.co.il/movies/disney.php?view=hebrewdubbed&page=\(n)") else { break }
            for raw in matches("<a\\b[^>]*/title/t\\d+/[^>]*>(.*?)</a>", in: html) {
                let name = plain(raw).split(separator: "\n").joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
                if name.count > 1, name.count < 50, !out.contains(where: { $0.hebrew == name }) { out.append(Listed(hebrew: name, english: "")) }
            }
        }
        return out
    }

    private static func animationYears(_ kind: WatchKind) async -> [Listed] {
        let now = Calendar.current.component(.year, from: Date())
        var out: [Listed] = []
        for year in stride(from: now, through: now - 3, by: -1) {
            guard let path = "\(year)_בהנפשה".addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
                  let html = await page("https://he.wikipedia.org/wiki/" + path) else { continue }
            for table in matches("<table\\b[^>]*>(.*?)</table>", in: html) {
                let head = matches("<th\\b[^>]*>(.*?)</th>", in: table).map(plain).joined(separator: " ")
                guard head.contains("דיבוב"), head.contains(kind == .series ? "הסדרה" : "הסרט") else { continue }
                for row in matches("<tr\\b[^>]*>(.*?)</tr>", in: table) {
                    let cells = matches("<td\\b[^>]*>(.*?)</td>", in: row).map {
                        plain($0).split(separator: "\n").joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                    // Dates may be shared by several rows, so the names are found by their letters: Hebrew, then Latin.
                    guard cells.contains(where: { $0 == "כן" || $0.hasPrefix("כן ") }),
                          let i = cells.indices.dropFirst().first(where: {
                              cells[$0].range(of: "[A-Za-z]{2}", options: .regularExpression) != nil
                                  && cells[$0].range(of: "\\p{Hebrew}", options: .regularExpression) == nil
                                  && cells[$0 - 1].range(of: "\\p{Hebrew}", options: .regularExpression) != nil
                          }) else { continue }
                    out.append(Listed(hebrew: cells[i - 1], english: cells[i]))
                }
            }
        }
        return out
    }

    /// Names on the page of what is on in the cinemas. Everything written there comes along; only exact names count.
    private static func inCinemas() async -> [String] {
        guard let html = await page("https://www.seret.co.il/movies/index.asp?catCase=2") else { return [] }
        let names = plain(html).split(separator: "\n").map { key(String($0)) }.filter { $0.count > 1 && $0.count < 45 }
        return Array(Set(names))
    }

    /// What Israel searched for on Google this week, entertainment only: name → how many searches.
    /// It is the call behind Google's own "Trending now" page; the addresses with `cat` were closed.
    private static func trends() async -> [String: Int] {
        let entertainment = 4
        guard let url = URL(string: "https://trends.google.com/_/TrendsUi/data/batchexecute?rpcids=i0OFE&source-path=/trending&hl=he&rt=c") else { return [:] }
        var r = URLRequest(url: url, timeoutInterval: 12)
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded;charset=UTF-8", forHTTPHeaderField: "Content-Type")
        let ask = "[[[\"i0OFE\",\"[null,null,\\\"IL\\\",0,\\\"he\\\",168,1]\",null,\"generic\"]]]"
        r.httpBody = Data(("f.req=" + (ask.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")).utf8)
        guard let (d, _) = try? await URLSession.shared.data(for: r) else { return [:] }
        for line in String(decoding: d, as: UTF8.self).split(separator: "\n") where line.contains("i0OFE") {
            guard let outer = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [Any],
                  let row = outer.compactMap({ $0 as? [Any] }).first(where: { $0.count > 2 && $0[1] as? String == "i0OFE" }),
                  let text = row[2] as? String,
                  let inner = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [Any],
                  let items = inner.compactMap({ $0 as? [[Any]] }).max(by: { $0.count < $1.count }) else { continue }
            var out: [String: Int] = [:]
            for t in items where t.count > 10 {
                guard (t[10] as? [Int] ?? []).contains(entertainment), let title = t[0] as? String else { continue }
                let volume = t[6] as? Int ?? 100
                // The other wordings people used: "הבריחה פרק 8" is about the show too.
                for name in [title] + (t[9] as? [String] ?? []).prefix(12) {
                    let k = key(name.replacingOccurrences(of: "\\s*(עונה|פרק|לצפייה|סדרה|סדרת|הסדרה|סרט|הסרט).*$", with: "", options: .regularExpression))
                    if k.count > 1 { out[k] = max(out[k] ?? 0, volume) }
                }
            }
            return out
        }
        return [:]
    }

    static func chartNote(_ service: String) -> String { UserDefaults.standard.string(forKey: "chartNote." + service) ?? "אין חיבור" }
    private static func note(_ service: String, _ s: String) { UserDefaults.standard.set(s, forKey: "chartNote." + service) }

    private static func chartPage(_ service: String) async -> String? {
        guard let url = URL(string: "https://flixpatrol.com/top10/\(service)/") else { return nil }
        guard let (d, r) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 15)) else {
            note(service, "אין תשובה מהאתר")
            return nil
        }
        let code = (r as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            note(service, "האתר סירב, \(code)")
            return nil
        }
        return String(decoding: d, as: UTF8.self)
    }

    struct Charted: Sendable { let place: Int; let name: String; let year: Int? }

    /// The day's top ten of a streaming service in the world, as FlixPatrol publishes it.
    /// Empty when the page can't be read or is not of these days.
    static func chart(_ service: String, _ kind: WatchKind) async -> [Charted] {
        guard let html = await chartPage(service) else { return [] }
        note(service, "הדף הגיע, אבל המבנה שלו אחר")
        guard let day = matches("\\bon\\s+(?:<[^>]*>\\s*)*([A-Z][a-z]+ \\d{1,2}, 20\\d\\d)", in: html).first else { return [] }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "MMMM d, yyyy"
        guard let date = f.date(from: day), Date().timeIntervalSince(date) < 6 * 86400 else {
            note(service, "הדירוג באתר ישן")
            return []
        }
        // From the heading of this kind to the next heading.
        let head = kind == .movie ? "Movies" : "TV Shows"
        for part in matches("TOP\\s+\(head)\\s*(?:<[^>]*>\\s*)*on\\b(.*?)(?=TOP\\s+(?:Movies|TV Shows)|$)", in: html) {
            var out: [Charted] = [], met = Set<String>()
            for link in matches("(href=\"(?:https://flixpatrol\\.com)?/title/[^\"]+\"[^>]*>.*?)</a>", in: part) {
                guard let slug = matches("/title/([^\"/]+)", in: link).first, met.insert(slug).inserted else { continue }
                let text = plain(link.replacingOccurrences(of: "^[^>]*>", with: "", options: .regularExpression))
                    .split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.last { !$0.isEmpty }
                // A number after the name tells it from an older one of the same name.
                let year = matches("-((?:19[3-9]|20[0-3])\\d)(?:-\\d)?$", in: slug).first.flatMap(Int.init)
                out.append(Charted(place: out.count + 1, name: text ?? slug.replacingOccurrences(of: "-(?:19[3-9]|20[0-3])\\d(?:-\\d)?$", with: "", options: .regularExpression)
                    .replacingOccurrences(of: "-", with: " "), year: year))
                if out.count == 10 { break }
            }
            if out.count >= 5 { return out }
        }
        return []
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

    private static func api(_ query: String) async -> [String: Any]? { await answer(query)?["query"] as? [String: Any] }

    private static func answer(_ query: String) async -> [String: Any]? {
        guard let q = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://he.wikipedia.org/w/api.php?format=json&formatversion=2&action=query&" + q) else { return nil }
        var r = URLRequest(url: url, timeoutInterval: 10)
        r.setValue("TVRemote/1.0 (personal iPhone app)", forHTTPHeaderField: "User-Agent")
        guard let (d, _) = try? await URLSession.shared.data(for: r) else { return nil }
        return try? JSONSerialization.jsonObject(with: d) as? [String: Any]
    }

    /// Yesterday's thousand most read articles that are a show (or a film). It finds names; `interest` weighs them.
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
            out[k] = Sign(weight: max(out[k]?.weight ?? 0, 0.5 * log(1 + Double(views) / 300)), sure: true)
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
