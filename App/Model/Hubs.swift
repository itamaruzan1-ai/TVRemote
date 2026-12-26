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
        /// In its own colors. The others are painted white, which turns a logo with an inside into a blot.
        var colored = false
        /// Its own shelves, films and series together as on the service's page for it.
        var shelves: [Shelf] = []

        func source(_ kind: WatchKind) -> Source? { kind == .movie ? movies : series }
    }

    enum Source {
        case lists(String)          // a TMDB list of its own
        case service(String)        // out of what the service offers
        case sagas([String])        // series of films, by name
        case titles([String])       // these very titles, each with its year: "Andor|2022"
    }

    struct Shelf {
        let title: String
        let source: Source
        var kind: WatchKind?        // in a brand's page: films or series
        init(_ title: String, _ source: Source, _ kind: WatchKind? = nil) { self.title = title; self.source = source; self.kind = kind }
        static func films(_ title: String, _ source: Source) -> Shelf { Shelf(title, source, .movie) }
        static func shows(_ title: String, _ source: Source) -> Shelf { Shelf(title, source, .series) }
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
            Brand(id: "disney", title: "Disney", movies: .lists("with_companies=2|6125"), series: .lists("with_networks=54|44"), logo: ("company/2", "Disney"), shelves: [
                .films("הקלאסיקות המצוירות", .lists("with_companies=6125|2&with_genres=16&with_runtime.gte=60&primary_release_date.lte=2002-12-31&vote_count.gte=500&sort_by=vote_count.desc")),
                .films("האנימציה החדשה של Disney", .lists("with_companies=6125&with_runtime.gte=70&primary_release_date.gte=2008-01-01&vote_count.gte=200&sort_by=primary_release_date.desc")),
                .films("לשבור את הקרח, מואנה וזוטרופוליס", .sagas(["Frozen Collection", "Moana Collection", "Zootopia Collection"])),
                .films("Disney בלייב אקשן", .lists("with_companies=2&without_genres=16,99&vote_count.gte=500")),
                .films("שודדי הקריביים ונרניה", .sagas(["Pirates of the Caribbean Collection", "The Chronicles of Narnia Collection"])),
                .films("סרטי ערוץ דיסני", .sagas(["High School Musical Collection", "Descendants Collection", "Camp Rock Collection", "Z-O-M-B-I-E-S Collection"])),
                .shows("הסדרות של ערוץ דיסני", .lists("with_networks=54&vote_count.gte=30")),
                .shows("סדרות דיסני שגדלנו עליהן", .lists("with_networks=54|44&first_air_date.lte=2012-12-31&vote_count.gte=30&sort_by=vote_count.desc")),
            ]),
            Brand(id: "pixar", title: "Pixar", movies: .lists("with_companies=3"), series: .lists("with_companies=3"), logo: ("company/3", "Pixar"), shelves: [
                .films("כל סרטי Pixar, מהחדש לישן", .lists("with_companies=3&with_runtime.gte=70&vote_count.gte=100&sort_by=primary_release_date.desc")),
                .films("צעצוע של סיפור", .sagas(["Toy Story Collection"])),
                .films("מכוניות, נמו ומפלצות בע״מ", .sagas(["Cars Collection", "Finding Nemo Collection", "Monsters, Inc. Collection"])),
                .films("משפחת סופר-על והקול בראש", .sagas(["The Incredibles Collection", "Inside Out Collection"])),
                .films("הקצרים של Pixar", .lists("with_companies=3&with_runtime.lte=35&vote_count.gte=30&sort_by=vote_count.desc")),
                .shows("הסדרות של Pixar", .lists("with_companies=3&vote_count.gte=3")),
            ]),
            Brand(id: "marvel", title: "Marvel", movies: .lists("with_companies=420"), series: .lists("with_companies=420"), logo: ("company/420", "Marvel"), shelves: [
                .films("הנוקמים", .sagas(["The Avengers Collection"])),
                .films("היקום הקולנועי לפי סדר היציאה", .lists("with_companies=420&with_runtime.gte=70&vote_count.gte=500&sort_by=primary_release_date.asc")),
                .films("איירון מן, קפטן אמריקה ות׳ור", .sagas(["Iron Man Collection", "Captain America Collection", "Thor Collection"])),
                .films("ספיידרמן", .sagas(["Spider-Man (MCU) Collection", "Spider-Man Collection", "The Amazing Spider-Man Collection"])),
                .films("דדפול, וולברין ואקס-מן", .sagas(["Deadpool Collection", "The Wolverine Collection", "X-Men Collection"])),
                .films("שומרי הגלקסיה, אנט-מן ודוקטור סטריינג׳", .sagas(["Guardians of the Galaxy Collection", "Ant-Man Collection", "Doctor Strange Collection", "Black Panther Collection"])),
                .shows("הסדרות של Marvel Studios", .lists("with_companies=420&without_genres=16&vote_count.gte=20")),
                .shows("Marvel באנימציה", .lists("with_companies=420&with_genres=16&vote_count.gte=10")),
                .shows("גיבורי הרחוב", .titles(["Marvel's Daredevil|2015", "Daredevil: Born Again|2025", "Marvel's Jessica Jones|2015", "Marvel's Luke Cage|2016", "Marvel's Iron Fist|2017", "Marvel's The Punisher|2017", "Marvel's The Defenders|2017"])),
            ]),
            Brand(id: "starwars", title: "Star Wars", movies: .titles(["Star Wars|1977", "The Empire Strikes Back|1980", "Return of the Jedi|1983", "Star Wars: Episode I - The Phantom Menace|1999", "Star Wars: Episode II - Attack of the Clones|2002", "Star Wars: Episode III - Revenge of the Sith|2005", "Star Wars: The Clone Wars|2008", "Star Wars: The Force Awakens|2015", "Rogue One: A Star Wars Story|2016", "Star Wars: The Last Jedi|2017", "Solo: A Star Wars Story|2018", "Star Wars: The Rise of Skywalker|2019", "The Mandalorian and Grogu|2026"]), series: .lists("with_companies=1&with_genres=10765"), logo: ("movie/11", "Star Wars"), colored: true, shelves: [
                .films("כל סרטי מלחמת הכוכבים", .titles(["Star Wars|1977", "The Empire Strikes Back|1980", "Return of the Jedi|1983", "Star Wars: Episode I - The Phantom Menace|1999", "Star Wars: Episode II - Attack of the Clones|2002", "Star Wars: Episode III - Revenge of the Sith|2005", "Star Wars: The Clone Wars|2008", "Star Wars: The Force Awakens|2015", "Rogue One: A Star Wars Story|2016", "Star Wars: The Last Jedi|2017", "Solo: A Star Wars Story|2018", "Star Wars: The Rise of Skywalker|2019", "The Mandalorian and Grogu|2026"])),
                .films("סאגת סקייווקר לפי סדר הפרקים", .titles(["Star Wars: Episode I - The Phantom Menace|1999", "Star Wars: Episode II - Attack of the Clones|2002", "Star Wars: Episode III - Revenge of the Sith|2005", "Star Wars|1977", "The Empire Strikes Back|1980", "Return of the Jedi|1983", "Star Wars: The Force Awakens|2015", "Star Wars: The Last Jedi|2017", "Star Wars: The Rise of Skywalker|2019"])),
                .shows("סדרות מלחמת הכוכבים", .titles(["The Mandalorian|2019", "Andor|2022", "Ahsoka|2023", "Obi-Wan Kenobi|2022", "The Book of Boba Fett|2021", "Star Wars: Skeleton Crew|2024", "The Acolyte|2024"])),
                .shows("מלחמת הכוכבים באנימציה", .titles(["Star Wars: The Clone Wars|2008", "Star Wars Rebels|2014", "Star Wars: The Bad Batch|2021", "Star Wars: Maul - Shadow Lord|2026", "Star Wars: Visions|2021", "Star Wars: Tales of the Jedi|2022", "Star Wars: Tales of the Empire|2024", "Star Wars: Tales of the Underworld|2025", "Star Wars Resistance|2018", "Star Wars: Young Jedi Adventures|2023"])),
                .films("LEGO מלחמת הכוכבים", .lists("with_companies=1&with_genres=16&vote_count.gte=5")),
                .films("וינטג׳", .titles(["The Star Wars Holiday Special|1978", "The Ewok Adventure|1984", "Ewoks: The Battle for Endor|1985"])),
            ]),
            Brand(id: "natgeo", title: "National Geographic", movies: .lists("with_companies=7521&with_genres=99&vote_count.gte=5"), series: .lists("with_networks=43&vote_count.gte=5"), logo: ("network/43", "National Geographic"), shelves: [
                .films("סרטי התעודה של National Geographic", .lists("with_companies=7521&with_genres=99&vote_count.gte=5&sort_by=vote_count.desc")),
                .films("חדשים", .lists("with_companies=7521&with_genres=99&vote_count.gte=2&sort_by=primary_release_date.desc")),
                .shows("הסדרות הפופולריות", .lists("with_networks=43&vote_count.gte=5")),
                .shows("סדרות תיעודיות", .lists("with_networks=43&with_genres=99&vote_count.gte=5&sort_by=vote_count.desc")),
                .shows("האהובות ביותר", .lists("with_networks=43&vote_count.gte=15&sort_by=vote_average.desc")),
            ]),
            Brand(id: "star", title: "Hulu", movies: .lists("with_companies=127928|127929|25|43"), series: .lists("with_networks=453|88"), logo: ("network/453", "Hulu"), shelves: [
                .shows("Hulu Originals", .lists("with_networks=453&vote_count.gte=30")),
                .shows("הסדרות של FX", .lists("with_networks=88&vote_count.gte=50")),
                .shows("אנימציה למבוגרים", .lists("with_networks=453|19|88&with_genres=16,35&vote_count.gte=50")),
                .films("הנוסע השמיני, הטורף וכוכב הקופים", .sagas(["Alien Collection", "Predator Collection", "Planet of the Apes (Reboot) Collection"])),
                .films("מת לחיות, קינגסמן ולילה במוזיאון", .sagas(["Die Hard Collection", "Kingsman Collection", "Night at the Museum Collection"])),
                .films("עידן הקרח ואווטאר", .sagas(["Ice Age Collection", "Avatar Collection"])),
                .films("Searchlight", .lists("with_companies=127929|43&vote_count.gte=300")),
            ]),
        ], movies: [
            Shelf("חדש ב-\u{2066}Disney+\u{2069}", newFilms),
            Shelf("היקום הקולנועי של Marvel", .lists("with_companies=420")),
            Shelf("הסיפורים של Pixar", .lists("with_companies=3")),
            Shelf("Star Wars", .titles(["Star Wars|1977", "The Empire Strikes Back|1980", "Return of the Jedi|1983", "Star Wars: Episode I - The Phantom Menace|1999", "Star Wars: Episode II - Attack of the Clones|2002", "Star Wars: Episode III - Revenge of the Sith|2005", "Star Wars: The Clone Wars|2008", "Star Wars: The Force Awakens|2015", "Rogue One: A Star Wars Story|2016", "Star Wars: The Last Jedi|2017", "Solo: A Star Wars Story|2018", "Star Wars: The Rise of Skywalker|2019", "The Mandalorian and Grogu|2026"])),
            Shelf("הקלאסיקות של Disney", .lists("with_companies=6125|2&with_genres=16&primary_release_date.lte=2002-12-31")),
            Shelf("Disney בלייב אקשן", .lists("with_companies=2&without_genres=16,99")),
            Shelf("אוספים אהובים", .sagas(["Home Alone Collection", "Pirates of the Caribbean Collection", "Ice Age Collection", "Toy Story Collection"])),
            Shelf("אקשן והרפתקה", .service("with_genres=28,12")),
            Shelf("קומדיות", .service("with_genres=35&without_genres=16")),
            Shelf("National Geographic", .lists("with_companies=7521&with_genres=99&vote_count.gte=5")),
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
            Brand(id: "hbo", title: "HBO", movies: .lists("with_companies=3268"), series: .lists("with_networks=49"), logo: ("network/49", "HBO"), shelves: [
                .shows("דרמות", .lists("with_networks=49&with_genres=18&without_genres=35&vote_count.gte=20")),
                .shows("קומדיות", .lists("with_networks=49&with_genres=35&without_genres=16&vote_count.gte=20")),
                .shows("מיני סדרות", .lists("with_networks=49&with_type=2&vote_count.gte=20")),
                .shows("תיעודי", .lists("with_networks=49&with_genres=99&vote_count.gte=20")),
                .shows("האהובות ביותר", .lists("with_networks=49&vote_count.gte=100&sort_by=vote_average.desc")),
                .shows("קלאסיקות", .lists("with_networks=49&first_air_date.lte=2010-12-31&vote_count.gte=20&sort_by=vote_count.desc")),
                .films("הסרטים של HBO", .lists("with_companies=3268&without_genres=99&vote_count.gte=30")),
                .films("סרטי התעודה של HBO", .lists("with_companies=3268&with_genres=99&vote_count.gte=20")),
            ]),
            Brand(id: "max", title: "Max Originals", series: .lists("with_networks=3186"), shelves: [
                .shows("דרמות", .lists("with_networks=3186&with_genres=18&without_genres=35&vote_count.gte=8")),
                .shows("קומדיות", .lists("with_networks=3186&with_genres=35&without_genres=16&vote_count.gte=8")),
                .shows("אנימציה", .lists("with_networks=3186&with_genres=16&vote_count.gte=8")),
                .shows("תיעודי", .lists("with_networks=3186&with_genres=99&vote_count.gte=8")),
                .shows("האהובות ביותר", .lists("with_networks=3186&vote_count.gte=40&sort_by=vote_average.desc")),
                .shows("קלאסיקות", .lists("with_networks=3186&first_air_date.lte=2022-12-31&vote_count.gte=8&sort_by=vote_count.desc")),
            ]),
            Brand(id: "dc", title: "DC", movies: .lists("with_companies=128064|184898|429|9993"), series: .lists("with_companies=128064|184898|429|9993"), logo: ("company/128064", "DC"), shelves: [
                .films("באטמן", .sagas(["The Dark Knight Collection", "Batman Collection", "The Batman Collection"])),
                .films("סופרמן", .sagas(["Superman Collection", "Man of Steel Collection"])),
                .films("וונדר וומן, אקוומן ושאזאם", .sagas(["Wonder Woman Collection", "Aquaman Collection", "Shazam! Collection"])),
                .films("ליגת הצדק ויחידת המתאבדים", .titles(["Batman v Superman: Dawn of Justice|2016", "Suicide Squad|2016", "Justice League|2017", "Zack Snyder's Justice League|2021", "The Suicide Squad|2021", "Birds of Prey (and the Fantabulous Emancipation of One Harley Quinn)|2020", "Black Adam|2022", "The Flash|2023", "Blue Beetle|2023", "Superman|2025", "Supergirl|2026"])),
                .films("ג׳וקר", .sagas(["Joker Collection"])),
                .films("DC באנימציה", .lists("with_companies=128064|184898|429|9993&with_genres=16&vote_count.gte=100")),
                .shows("הסדרות של DC", .lists("with_companies=128064|184898|429|9993&without_genres=16&vote_count.gte=50")),
                .shows("סדרות DC באנימציה", .lists("with_companies=128064|184898|429|9993&with_genres=16&vote_count.gte=30")),
            ]),
            Brand(id: "potter", title: "Harry Potter", movies: .sagas(["Harry Potter Collection", "Fantastic Beasts Collection"]), shelves: [
                .films("הארי פוטר, כל הסרטים", .sagas(["Harry Potter Collection"])),
                .films("חיות הפלא", .sagas(["Fantastic Beasts Collection"])),
                .films("מאחורי הקסם", .titles(["Harry Potter 20th Anniversary: Return to Hogwarts|2022"])),
                .shows("הסדרה", .titles(["Harry Potter|2026"])),
            ]),
            Brand(id: "warner", title: "Warner Bros.", movies: .lists("with_companies=174"), logo: ("company/174", "Warner"), colored: true, shelves: [
                .films("שר הטבעות וההוביט", .sagas(["The Lord of the Rings Collection", "The Hobbit Collection"])),
                .films("מטריקס, מקס הזועם וחולית", .sagas(["The Matrix Collection", "Mad Max Collection", "Dune Collection"])),
                .films("לזמן את הרוע ו״זה״", .sagas(["The Conjuring Collection", "Annabelle Collection", "It Collection"])),
                .films("נשק קטלני, אושן ובדרך לחתונה עוצרים בווגאס", .sagas(["Lethal Weapon Collection", "Ocean's Collection", "The Hangover Collection"])),
                .films("האהובים ביותר", .lists("with_companies=174&vote_count.gte=3000&sort_by=vote_average.desc")),
                .films("קלאסיקות של Warner Bros.", .lists("with_companies=174&primary_release_date.lte=1990-12-31&vote_count.gte=300&sort_by=vote_count.desc")),
            ]),
            Brand(id: "cartoon", title: "Cartoon Network", series: .lists("with_networks=56"), logo: ("network/56", "Cartoon Network"), shelves: [
                .shows("הפופולריות", .lists("with_networks=56&with_genres=16&vote_count.gte=20")),
                .shows("הרפתקאות", .lists("with_networks=56&with_genres=16,10759&vote_count.gte=20")),
                .shows("מצחיקות", .lists("with_networks=56&with_genres=16,35&vote_count.gte=20")),
                .shows("האהובות ביותר", .lists("with_networks=56&vote_count.gte=100&sort_by=vote_average.desc")),
                .shows("קלאסיקות", .lists("with_networks=56&first_air_date.lte=2008-12-31&vote_count.gte=20&sort_by=vote_count.desc")),
            ]),
            Brand(id: "adult", title: "Adult Swim", series: .lists("with_networks=80"), logo: ("network/80", "Adult Swim"), shelves: [
                .shows("אנימציה למבוגרים", .lists("with_networks=80&with_genres=16&vote_count.gte=10")),
                .shows("לייב אקשן", .lists("with_networks=80&without_genres=16&vote_count.gte=10")),
                .shows("האהובות ביותר", .lists("with_networks=80&vote_count.gte=50&sort_by=vote_average.desc")),
                .shows("קלאסיקות", .lists("with_networks=80&first_air_date.lte=2008-12-31&vote_count.gte=10&sort_by=vote_count.desc")),
            ]),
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
            Brand(id: "pictures", title: "Paramount Pictures", movies: .lists("with_companies=4"), logo: ("company/4", "Paramount"), shelves: [
                .films("משימה בלתי אפשרית וטופ גאן", .sagas(["Mission: Impossible Collection", "Top Gun Collection"])),
                .films("אינדיאנה ג׳ונס", .sagas(["Indiana Jones Collection"])),
                .films("מסע בין כוכבים", .sagas(["Star Trek: Alternate Reality Collection", "Star Trek: The Original Series Collection", "Star Trek: The Next Generation Collection"])),
                .films("רובוטריקים וסוניק", .sagas(["Transformers Collection", "Sonic the Hedgehog Collection"])),
                .films("הסנדק", .sagas(["The Godfather Collection"])),
                .films("מקום שקט, צעקה ופעילות על-טבעית", .sagas(["A Quiet Place Collection", "Scream Collection", "Paranormal Activity Collection"])),
                .films("האהובים ביותר", .lists("with_companies=4&vote_count.gte=3000&sort_by=vote_average.desc")),
                .films("קלאסיקות", .lists("with_companies=4&primary_release_date.lte=1995-12-31&vote_count.gte=300&sort_by=vote_count.desc")),
            ]),
            Brand(id: "cbs", title: "CBS", series: .lists("with_networks=16"), logo: ("network/16", "CBS"), shelves: [
                .shows("פשע", .lists("with_networks=16&without_genres=10763,10767&with_genres=80&vote_count.gte=30")),
                .shows("קומדיות", .lists("with_networks=16&without_genres=10763,10767&with_genres=35&without_genres=16&vote_count.gte=30")),
                .shows("דרמות", .lists("with_networks=16&without_genres=10763,10767&with_genres=18&without_genres=35&vote_count.gte=30")),
                .shows("ריאליטי", .lists("with_networks=16&without_genres=10763,10767&with_genres=10764&vote_count.gte=30")),
                .shows("האהובות ביותר", .lists("with_networks=16&without_genres=10763,10767&vote_count.gte=150&sort_by=vote_average.desc")),
                .shows("קלאסיקות", .lists("with_networks=16&without_genres=10763,10767&first_air_date.lte=2008-12-31&vote_count.gte=30&sort_by=vote_count.desc")),
            ]),
            Brand(id: "showtime", title: "Showtime", series: .lists("with_networks=67"), logo: ("network/67", "Showtime"), shelves: [
                .shows("דרמות", .lists("with_networks=67&with_genres=18&without_genres=35&vote_count.gte=15")),
                .shows("קומדיות", .lists("with_networks=67&with_genres=35&without_genres=16&vote_count.gte=15")),
                .shows("פשע", .lists("with_networks=67&with_genres=80&vote_count.gte=15")),
                .shows("מיני סדרות", .lists("with_networks=67&with_type=2&vote_count.gte=15")),
                .shows("תיעודי", .lists("with_networks=67&with_genres=99&vote_count.gte=15")),
                .shows("האהובות ביותר", .lists("with_networks=67&vote_count.gte=75&sort_by=vote_average.desc")),
                .shows("קלאסיקות", .lists("with_networks=67&first_air_date.lte=2008-12-31&vote_count.gte=15&sort_by=vote_count.desc")),
            ]),
            Brand(id: "comedy", title: "Comedy Central", series: .lists("with_networks=47"), logo: ("network/47", "Comedy Central"), shelves: [
                .shows("אנימציה למבוגרים", .lists("with_networks=47&with_genres=16&vote_count.gte=8")),
                .shows("קומדיות", .lists("with_networks=47&with_genres=35&without_genres=16,10767&vote_count.gte=8")),
                .shows("האהובות ביותר", .lists("with_networks=47&vote_count.gte=40&sort_by=vote_average.desc")),
                .shows("קלאסיקות", .lists("with_networks=47&first_air_date.lte=2008-12-31&vote_count.gte=8&sort_by=vote_count.desc")),
            ]),
            Brand(id: "nick", title: "Nickelodeon", movies: .lists("with_companies=2348"), series: .lists("with_networks=13"), logo: ("network/13", "Nickelodeon"), shelves: [
                .shows("אנימציה", .lists("with_networks=13&with_genres=16&vote_count.gte=15")),
                .shows("סדרות נוער", .lists("with_networks=13&without_genres=16&vote_count.gte=15")),
                .shows("האהובות ביותר", .lists("with_networks=13&vote_count.gte=75&sort_by=vote_average.desc")),
                .shows("קלאסיקות", .lists("with_networks=13&first_air_date.lte=2008-12-31&vote_count.gte=15&sort_by=vote_count.desc")),
                .films("הסרטים של Nickelodeon", .lists("with_companies=2348&vote_count.gte=50")),
            ]),
            Brand(id: "mtv", title: "MTV", series: .lists("with_networks=33"), logo: ("network/33", "MTV"), shelves: [
                .shows("ריאליטי", .lists("with_networks=33&with_genres=10764&vote_count.gte=5")),
                .shows("סדרות נוער", .lists("with_networks=33&with_genres=18&vote_count.gte=5")),
                .shows("אנימציה", .lists("with_networks=33&with_genres=16&vote_count.gte=5")),
                .shows("קומדיות", .lists("with_networks=33&with_genres=35&without_genres=16&vote_count.gte=5")),
                .shows("האהובות ביותר", .lists("with_networks=33&vote_count.gte=25&sort_by=vote_average.desc")),
                .shows("קלאסיקות", .lists("with_networks=33&first_air_date.lte=2008-12-31&vote_count.gte=5&sort_by=vote_count.desc")),
            ]),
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
            Brand(id: "originals", title: "Hulu Originals", series: .lists("with_networks=453"), logo: ("network/453", "Hulu"), shelves: [
                .shows("דרמות", .lists("with_networks=453&with_genres=18&without_genres=35&vote_count.gte=15")),
                .shows("קומדיות", .lists("with_networks=453&with_genres=35&without_genres=16&vote_count.gte=15")),
                .shows("פשע", .lists("with_networks=453&with_genres=80&vote_count.gte=15")),
                .shows("מיני סדרות", .lists("with_networks=453&with_type=2&vote_count.gte=15")),
                .shows("תיעודי", .lists("with_networks=453&with_genres=99&vote_count.gte=15")),
                .shows("האהובות ביותר", .lists("with_networks=453&vote_count.gte=75&sort_by=vote_average.desc")),
                .shows("קלאסיקות", .lists("with_networks=453&first_air_date.lte=2018-12-31&vote_count.gte=15&sort_by=vote_count.desc")),
            ]),
            Brand(id: "fx", title: "FX", series: .lists("with_networks=88"), logo: ("network/88", "FX"), shelves: [
                .shows("דרמות", .lists("with_networks=88&with_genres=18&without_genres=35&vote_count.gte=20")),
                .shows("קומדיות", .lists("with_networks=88&with_genres=35&without_genres=16&vote_count.gte=20")),
                .shows("פשע", .lists("with_networks=88&with_genres=80&vote_count.gte=20")),
                .shows("מיני סדרות", .lists("with_networks=88&with_type=2&vote_count.gte=20")),
                .shows("אנימציה", .lists("with_networks=88&with_genres=16&vote_count.gte=20")),
                .shows("האהובות ביותר", .lists("with_networks=88&vote_count.gte=100&sort_by=vote_average.desc")),
                .shows("קלאסיקות", .lists("with_networks=88&first_air_date.lte=2012-12-31&vote_count.gte=20&sort_by=vote_count.desc")),
            ]),
            Brand(id: "abc", title: "ABC", series: .lists("with_networks=2"), logo: ("network/2", "ABC"), shelves: [
                .shows("דרמות", .lists("with_networks=2&without_genres=10763,10767&with_genres=18&without_genres=35&vote_count.gte=40")),
                .shows("קומדיות", .lists("with_networks=2&without_genres=10763,10767&with_genres=35&without_genres=16&vote_count.gte=40")),
                .shows("פשע", .lists("with_networks=2&without_genres=10763,10767&with_genres=80&vote_count.gte=40")),
                .shows("מדע בדיוני ופנטזיה", .lists("with_networks=2&without_genres=10763,10767&with_genres=10765&vote_count.gte=40")),
                .shows("האהובות ביותר", .lists("with_networks=2&without_genres=10763,10767&vote_count.gte=200&sort_by=vote_average.desc")),
                .shows("קלאסיקות", .lists("with_networks=2&without_genres=10763,10767&first_air_date.lte=2008-12-31&vote_count.gte=40&sort_by=vote_count.desc")),
            ]),
            Brand(id: "fox", title: "20th Century", movies: .lists("with_companies=127928|25"), logo: ("company/127928", "20th"), shelves: [
                .films("הנוסע השמיני והטורף", .sagas(["Alien Collection", "Predator Collection"])),
                .films("כוכב הקופים", .sagas(["Planet of the Apes (Reboot) Collection", "Planet of the Apes (Original) Collection"])),
                .films("מת לחיות וקינגסמן", .sagas(["Die Hard Collection", "Kingsman Collection"])),
                .films("עידן הקרח, ריו ולילה במוזיאון", .sagas(["Ice Age Collection", "Rio Collection", "Night at the Museum Collection"])),
                .films("אווטאר", .sagas(["Avatar Collection"])),
                .films("האהובים ביותר", .lists("with_companies=127928|25&vote_count.gte=3000&sort_by=vote_average.desc")),
                .films("קלאסיקות", .lists("with_companies=25&primary_release_date.lte=1995-12-31&vote_count.gte=300&sort_by=vote_count.desc")),
            ]),
            Brand(id: "searchlight", title: "Searchlight", movies: .lists("with_companies=127929|43"), logo: ("company/127929", "Searchlight"), shelves: [
                .films("חדשים", .lists("with_companies=127929|43&vote_count.gte=30&sort_by=primary_release_date.desc")),
                .films("האהובים ביותר", .lists("with_companies=127929|43&vote_count.gte=800&sort_by=vote_average.desc")),
                .films("קומדיות", .lists("with_companies=127929|43&with_genres=35&vote_count.gte=150")),
                .films("דרמות", .lists("with_companies=127929|43&with_genres=18&without_genres=35&vote_count.gte=150")),
            ]),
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
