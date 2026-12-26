import SwiftUI

/// A page for one streaming service, arranged the way its own app is: the leaders, its brands, and its kinds of shelves.
struct Hub: Identifiable {
    let id: String              // as in Taste.services
    let title: String
    let tint: Color
    var brands: [Brand] = []
    let movies: [Shelf]
    let series: [Shelf]

    /// A studio or a channel inside the service: Pixar, HBO, Nickelodeon.
    struct Brand: Identifiable {
        let id: String
        let title: String
        var movies: Source?
        var series: Source?
        /// Where its logo is, and a word that must be in the name there; otherwise the title is written.
        var logo: (path: String, name: String)?

        func source(_ kind: WatchKind) -> Source? { kind == .movie ? movies : series }
    }

    enum Source {
        case lists(String)          // a TMDB list of its own
        case service(String)        // out of what the service offers
        case sagas([String])        // series of films, by name
    }

    struct Shelf {
        let title: String
        let source: Source
        init(_ title: String, _ source: Source) { self.title = title; self.source = source }
    }

    func shelves(_ kind: WatchKind) -> [Shelf] { kind == .movie ? movies : series }

    static func find(_ id: String?) -> Hub? { id.flatMap { id in all.first { $0.id == id } } }

    /// Days back from today, for "new".
    static func since(_ days: Double, _ kind: WatchKind) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return (kind == .movie ? "primary_release_date" : "first_air_date") + ".gte=" + f.string(from: Date().addingTimeInterval(-days * 86400))
    }

    static let all: [Hub] = [netflix, disney, hbo, apple, prime, paramount, hulu, mgm]

    // MARK: the services

    private static var newFilms: Source { .service(since(540, .movie)) }
    private static var newSeries: Source { .service(since(540, .series)) }

    static var netflix: Hub {
        Hub(id: "netflix", title: "Netflix", tint: Color(red: 0.36, green: 0.02, blue: 0.05), movies: [
            Shelf("חדש ב-Netflix", newFilms),
            Shelf("סרטי אקשן", .service("with_genres=28")),
            Shelf("קומדיות", .service("with_genres=35&without_genres=16")),
            Shelf("מותחנים", .service("with_genres=53&without_genres=27")),
            Shelf("רומנטיקה", .service("with_genres=10749")),
            Shelf("סרטי אימה", .service("with_genres=27")),
            Shelf("סרטים שזכו לשבחים", .service("vote_average.gte=7.8&vote_count.gte=1500")),
            Shelf("לילדים ולמשפחה", .service("with_genres=10751")),
            Shelf("סרטים תיעודיים", .service("with_genres=99")),
            Shelf("סרטים מהעולם", .service("without_original_language=en")),
        ], series: [
            Shelf("Netflix מקורי", .lists("with_networks=213")),
            Shelf("חדש ב-Netflix", newSeries),
            Shelf("סדרות קוריאניות", .service("with_original_language=ko")),
            Shelf("סדרות פשע", .service("with_genres=80&without_genres=16")),
            Shelf("בינג׳ של סוף שבוע", .service("with_type=2")),
            Shelf("קומדיות", .service("with_genres=35&without_genres=16")),
            Shelf("מדע בדיוני ופנטזיה", .service("with_genres=10765&without_genres=16")),
            Shelf("סדרות בספרדית", .service("with_original_language=es")),
            Shelf("אנימה", .service("with_genres=16&with_original_language=ja")),
            Shelf("סדרות תיעודיות", .service("with_genres=99")),
        ])
    }

    static var disney: Hub {
        Hub(id: "disney", title: "Disney+", tint: Color(red: 0.04, green: 0.16, blue: 0.42), brands: [
            Brand(id: "disney", title: "Disney", movies: .lists("with_companies=2|6125"), series: .lists("with_networks=54|44"), logo: ("company/2", "Disney")),
            Brand(id: "pixar", title: "Pixar", movies: .lists("with_companies=3"), series: .lists("with_companies=3"), logo: ("company/3", "Pixar")),
            Brand(id: "marvel", title: "Marvel", movies: .lists("with_companies=420"), series: .lists("with_companies=420"), logo: ("company/420", "Marvel")),
            Brand(id: "starwars", title: "Star Wars", movies: .lists("with_companies=1&with_genres=878"), series: .lists("with_companies=1&with_genres=10765")),
            Brand(id: "natgeo", title: "National Geographic", movies: .lists("with_companies=7521"), series: .lists("with_networks=43"), logo: ("network/43", "National Geographic")),
            Brand(id: "star", title: "Hulu", movies: .lists("with_companies=127928|127929|25|43"), series: .lists("with_networks=453|88"), logo: ("network/453", "Hulu")),
        ], movies: [
            Shelf("חדש ב-\u{2066}Disney+\u{2069}", newFilms),
            Shelf("היקום הקולנועי של Marvel", .lists("with_companies=420")),
            Shelf("הסיפורים של Pixar", .lists("with_companies=3")),
            Shelf("Star Wars", .lists("with_companies=1&with_genres=878")),
            Shelf("הקלאסיקות של Disney", .lists("with_companies=6125|2&with_genres=16&primary_release_date.lte=2002-12-31")),
            Shelf("Disney בלייב אקשן", .lists("with_companies=2&without_genres=16,99")),
            Shelf("אוספים אהובים", .sagas(["Home Alone Collection", "Pirates of the Caribbean Collection", "Ice Age Collection", "Toy Story Collection"])),
            Shelf("אקשן והרפתקה", .service("with_genres=28,12")),
            Shelf("קומדיות", .service("with_genres=35&without_genres=16")),
            Shelf("National Geographic", .lists("with_companies=7521")),
        ], series: [
            Shelf("\u{2066}Disney+\u{2069} מקורי", .lists("with_networks=2739")),
            Shelf("חדש ב-\u{2066}Disney+\u{2069}", newSeries),
            Shelf("הסדרות של Marvel", .lists("with_companies=420")),
            Shelf("Star Wars", .lists("with_companies=1&with_genres=10765")),
            Shelf("אנימציה למבוגרים", .service("with_genres=16,35&without_genres=10751,10762")),
            Shelf("ערוץ דיסני", .lists("with_networks=54")),
            Shelf("דרמות", .service("with_genres=18")),
            Shelf("קומדיות", .service("with_genres=35&without_genres=16")),
            Shelf("National Geographic", .lists("with_networks=43")),
        ])
    }

    static var hbo: Hub {
        Hub(id: "hbo", title: "HBO Max", tint: Color(red: 0.22, green: 0.06, blue: 0.36), brands: [
            Brand(id: "hbo", title: "HBO", movies: .lists("with_companies=3268"), series: .lists("with_networks=49"), logo: ("network/49", "HBO")),
            Brand(id: "max", title: "Max Originals", series: .lists("with_networks=3186")),
            Brand(id: "dc", title: "DC", movies: .lists("with_companies=128064|184898|429|9993"), series: .lists("with_companies=128064|184898|429|9993"), logo: ("company/128064", "DC")),
            Brand(id: "potter", title: "Harry Potter", movies: .sagas(["Harry Potter Collection", "Fantastic Beasts Collection"])),
            Brand(id: "warner", title: "Warner Bros.", movies: .lists("with_companies=174"), logo: ("company/174", "Warner")),
            Brand(id: "cartoon", title: "Cartoon Network", series: .lists("with_networks=56"), logo: ("network/56", "Cartoon Network")),
            Brand(id: "adult", title: "Adult Swim", series: .lists("with_networks=80"), logo: ("network/80", "Adult Swim")),
        ], movies: [
            Shelf("נוספו לאחרונה", newFilms),
            Shelf("עולם הקוסמים", .sagas(["Harry Potter Collection", "Fantastic Beasts Collection"])),
            Shelf("היקום של DC", .lists("with_companies=128064|184898|429|9993")),
            Shelf("הגדולים של Warner Bros.", .lists("with_companies=174")),
            Shelf("סרטי HBO", .lists("with_companies=3268")),
            Shelf("אוספים אהובים", .sagas(["The Lord of the Rings Collection", "The Matrix Collection", "The Dark Knight Collection", "Dune Collection"])),
            Shelf("סרטי אימה", .service("with_genres=27")),
            Shelf("קומדיות", .service("with_genres=35&without_genres=16")),
            Shelf("קלאסיקות", .service("primary_release_date.lte=1999-12-31")),
        ], series: [
            Shelf("הסדרות של HBO", .lists("with_networks=49")),
            Shelf("Max Originals", .lists("with_networks=3186")),
            Shelf("נוספו לאחרונה", newSeries),
            Shelf("דרמות", .service("with_genres=18")),
            Shelf("קומדיות", .service("with_genres=35&without_genres=16")),
            Shelf("פשע ומתח", .service("with_genres=80")),
            Shelf("מיני סדרות", .service("with_type=2")),
            Shelf("Adult Swim", .lists("with_networks=80")),
            Shelf("סדרות תיעודיות", .service("with_genres=99")),
        ])
    }

    static var apple: Hub {
        Hub(id: "apple", title: "Apple TV", tint: Color(white: 0.2), movies: [
            Shelf("מהדורות אחרונות", newFilms),
            Shelf("סרטי דרמה", .service("with_genres=18")),
            Shelf("אקשן ומתח", .service("with_genres=28|53")),
            Shelf("קומדיה", .service("with_genres=35&without_genres=16")),
            Shelf("ילדים ומשפחה", .service("with_genres=10751")),
            Shelf("סרטים תיעודיים", .service("with_genres=99")),
        ], series: [
            Shelf("מהדורות אחרונות", newSeries),
            Shelf("חובה לראות", .service("vote_average.gte=7.8&vote_count.gte=250")),
            Shelf("מדע בדיוני", .service("with_genres=10765&without_genres=16")),
            Shelf("סדרות דרמה", .service("with_genres=18")),
            Shelf("סדרות קומדיה", .service("with_genres=35&without_genres=16")),
            Shelf("פשע ומתח", .service("with_genres=80|9648")),
            Shelf("מיני סדרות", .service("with_type=2")),
            Shelf("ילדים ומשפחה", .service("with_genres=10751|10762")),
            Shelf("סדרות תיעודיות", .service("with_genres=99")),
        ])
    }

    static var prime: Hub {
        Hub(id: "prime", title: "Prime Video", tint: Color(red: 0.0, green: 0.24, blue: 0.4), movies: [
            Shelf("נוספו לאחרונה", newFilms),
            Shelf("אקשן והרפתקה", .service("with_genres=28|12")),
            Shelf("קומדיות", .service("with_genres=35&without_genres=16")),
            Shelf("מותחנים", .service("with_genres=53")),
            Shelf("סרטים רומנטיים", .service("with_genres=10749")),
            Shelf("סרטי אימה", .service("with_genres=27")),
            Shelf("הטובים לפי הצופים", .service("vote_average.gte=7.8&vote_count.gte=2000")),
            Shelf("ילדים ומשפחה", .service("with_genres=10751")),
        ], series: [
            Shelf("Amazon Originals", .lists("with_networks=1024")),
            Shelf("נוספו לאחרונה", newSeries),
            Shelf("אקשן והרפתקה", .service("with_genres=10759&without_genres=16")),
            Shelf("דרמות", .service("with_genres=18")),
            Shelf("קומדיות", .service("with_genres=35&without_genres=16")),
            Shelf("מדע בדיוני ופנטזיה", .service("with_genres=10765&without_genres=16")),
            Shelf("פשע ומתח", .service("with_genres=80")),
            Shelf("ריאליטי", .service("with_genres=10764")),
        ])
    }

    static var paramount: Hub {
        Hub(id: "paramount", title: "Paramount+", tint: Color(red: 0.0, green: 0.16, blue: 0.5), brands: [
            Brand(id: "pictures", title: "Paramount Pictures", movies: .lists("with_companies=4"), logo: ("company/4", "Paramount")),
            Brand(id: "cbs", title: "CBS", series: .lists("with_networks=16"), logo: ("network/16", "CBS")),
            Brand(id: "showtime", title: "Showtime", series: .lists("with_networks=67"), logo: ("network/67", "Showtime")),
            Brand(id: "comedy", title: "Comedy Central", series: .lists("with_networks=47"), logo: ("network/47", "Comedy Central")),
            Brand(id: "nick", title: "Nickelodeon", movies: .lists("with_companies=2348"), series: .lists("with_networks=13"), logo: ("network/13", "Nickelodeon")),
            Brand(id: "mtv", title: "MTV", series: .lists("with_networks=33"), logo: ("network/33", "MTV")),
        ], movies: [
            Shelf("חדשים", newFilms),
            Shelf("שוברי הקופות של Paramount", .lists("with_companies=4&sort_by=vote_count.desc")),
            Shelf("אוספים אהובים", .sagas(["Mission: Impossible Collection", "Indiana Jones Collection", "Transformers Collection", "Scream Collection"])),
            Shelf("אקשן", .service("with_genres=28")),
            Shelf("קומדיות", .service("with_genres=35&without_genres=16")),
            Shelf("סרטי אימה", .service("with_genres=27")),
            Shelf("Nickelodeon", .lists("with_companies=2348")),
            Shelf("קלאסיקות", .lists("with_companies=4&primary_release_date.lte=1995-12-31")),
        ], series: [
            Shelf("\u{2066}Paramount+\u{2069} מקורי", .lists("with_networks=4330")),
            Shelf("חדשות", newSeries),
            Shelf("הסדרות של Showtime", .lists("with_networks=67")),
            Shelf("הלהיטים של CBS", .lists("with_networks=16&without_genres=10763,10767")),
            Shelf("פשע וחקירות", .service("with_genres=80")),
            Shelf("Comedy Central", .lists("with_networks=47")),
            Shelf("Nickelodeon", .lists("with_networks=13")),
            Shelf("MTV", .lists("with_networks=33")),
        ])
    }

    static var hulu: Hub {
        Hub(id: "hulu", title: "Hulu", tint: Color(red: 0.03, green: 0.3, blue: 0.2), brands: [
            Brand(id: "originals", title: "Hulu Originals", series: .lists("with_networks=453"), logo: ("network/453", "Hulu")),
            Brand(id: "fx", title: "FX", series: .lists("with_networks=88"), logo: ("network/88", "FX")),
            Brand(id: "abc", title: "ABC", series: .lists("with_networks=2"), logo: ("network/2", "ABC")),
            Brand(id: "fox", title: "20th Century", movies: .lists("with_companies=127928|25"), logo: ("company/127928", "20th")),
            Brand(id: "searchlight", title: "Searchlight", movies: .lists("with_companies=127929|43"), logo: ("company/127929", "Searchlight")),
        ], movies: [
            Shelf("חדשים", newFilms),
            Shelf("20th Century", .lists("with_companies=127928|25")),
            Shelf("Searchlight", .lists("with_companies=127929|43")),
            Shelf("קומדיות", .service("with_genres=35&without_genres=16")),
            Shelf("מותחנים", .service("with_genres=53")),
            Shelf("סרטי אימה", .service("with_genres=27")),
            Shelf("רומנטיקה", .service("with_genres=10749")),
        ], series: [
            Shelf("Hulu Originals", .lists("with_networks=453")),
            Shelf("FX", .lists("with_networks=88")),
            Shelf("חדשות", newSeries),
            Shelf("אנימציה למבוגרים", .service("with_genres=16,35&without_genres=10751,10762")),
            Shelf("הלהיטים של ABC", .lists("with_networks=2&without_genres=10763,10767")),
            Shelf("דרמות", .service("with_genres=18")),
            Shelf("קומדיות", .service("with_genres=35&without_genres=16")),
            Shelf("פשע אמיתי ותיעודי", .service("with_genres=99")),
        ])
    }

    static var mgm: Hub {
        Hub(id: "mgm", title: "MGM+", tint: Color(red: 0.32, green: 0.23, blue: 0.06), movies: [
            Shelf("חדשים", newFilms),
            Shelf("אקשן", .service("with_genres=28")),
            Shelf("מותחנים", .service("with_genres=53")),
            Shelf("קומדיות", .service("with_genres=35")),
            Shelf("סרטי אימה", .service("with_genres=27")),
            Shelf("קלאסיקות", .service("primary_release_date.lte=1999-12-31")),
        ], series: [
            Shelf("\u{2066}MGM+\u{2069} מקורי", .lists("with_networks=6219|922")),
            Shelf("דרמות", .service("with_genres=18")),
            Shelf("פשע ומתח", .service("with_genres=80")),
            Shelf("מדע בדיוני ואימה", .service("with_genres=10765|9648")),
        ])
    }
}
