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

    static let all: [Hub] = [netflix, disney, hbo, apple, prime, paramount, hulu, peacock, mgm]

    // MARK: the services

    private static var newFilms: Source { .service(since(540, .movie)) }
    private static var newSeries: Source { .service(since(540, .series)) }

    private static let peacockFilms = ["Bridget Jones: Mad About the Boy|2025", "Strung|2026", "The Killer|2024", "Megamind vs. the Doom Syndicate|2024", "Bosco|2024", "Mr. Monk's Last Case: A Monk Movie|2023", "Genie|2023", "Please Don't Destroy: The Treasure of Foggy Mountain|2023", "If You Were the Last|2023", "Shooting Stars|2023", "Praise This|2023", "Sick|2022", "They/Them|2022"]
    private static let wolf = ["Law & Order: Special Victims Unit|1999", "Chicago Fire|2012", "Chicago P.D.|2014", "Chicago Med|2015", "Law & Order|1990", "Law & Order: Organized Crime|2021", "Law & Order: Criminal Intent|2001", "FBI: International|2021", "FBI: Most Wanted|2020"]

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
            Shelf("שוברי קופות", .service("vote_count.gte=5000")),
            Shelf("קומדיות אקשן", .service("with_genres=28,35")),
            Shelf("מותחני אקשן", .service("with_genres=28,53&without_genres=35")),
            Shelf("זוכי פרסים", .service("vote_average.gte=7.6&vote_count.gte=1500&sort_by=vote_count.desc")),
            Shelf("קומדיות רומנטיות", .service("with_genres=35,10749")),
            Shelf("סרטים מרגשים", .service("with_genres=18&without_genres=28,27,53,80")),
            Shelf("לעשות מצב רוח טוב", .service("with_genres=35,10751")),
            Shelf("אנימציה", .service("with_genres=16")),
            Shelf("מדע בדיוני ופנטזיה", .service("with_genres=878|14&without_genres=16")),
            Shelf("סיפורים מההיסטוריה", .service("with_genres=36")),
            Shelf("סרטי פשע", .service("with_genres=80")),
            Shelf("מסתורין", .service("with_genres=9648")),
            Shelf("האהובים מאז", .service("primary_release_date.lte=2012-12-31&sort_by=vote_count.desc")),
            Shelf("סרטים קוריאניים", .service("with_original_language=ko&vote_count.gte=15")),
            Shelf("קולנוע הודי", .service("with_original_language=hi|ta|te&vote_count.gte=15")),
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
            Shelf("דרמות", .service("with_genres=18")),
            Shelf("ריאליטי", .service("with_genres=10764&vote_count.gte=5")),
            Shelf("מיני סדרות", .service("with_type=2&without_genres=99")),
            Shelf("מסתורין", .service("with_genres=9648&without_genres=16")),
            Shelf("אקשן והרפתקה", .service("with_genres=10759&without_genres=16")),
            Shelf("קומדיות מצוירות", .service("with_genres=16,35&without_genres=10751,10762,10759&with_original_language=en")),
            Shelf("פשע אמיתי", .service("with_genres=99,80&vote_count.gte=5")),
            Shelf("בריטיות", .service("with_origin_country=GB")),
            Shelf("טורקיות", .service("with_original_language=tr&vote_count.gte=5")),
            Shelf("יפניות", .service("with_original_language=ja&without_genres=16&vote_count.gte=5")),
            Shelf("זכו לשבחים", .service("vote_average.gte=8&vote_count.gte=300&sort_by=vote_count.desc")),
            Shelf("לילדים", .service("with_genres=10762&vote_count.gte=8")),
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
            Shelf("אנימציה", .service("with_genres=16")),
            Shelf("הנסיכות של Disney", .titles(["Snow White and the Seven Dwarfs|1937", "Cinderella|1950", "Sleeping Beauty|1959", "The Little Mermaid|1989", "Beauty and the Beast|1991", "Aladdin|1992", "Pocahontas|1995", "Mulan|1998", "The Princess and the Frog|2009", "Tangled|2010", "Brave|2012", "Frozen|2013", "Moana|2016", "Raya and the Last Dragon|2021"])),
            Shelf("פנטזיה", .service("with_genres=14&without_genres=16")),
            Shelf("מדע בדיוני", .service("with_genres=878&without_genres=16")),
            Shelf("לכל המשפחה", .service("with_genres=10751&without_genres=16")),
            Shelf("דרמות", .service("with_genres=18")),
            Shelf("מותחנים", .service("with_genres=53")),
            Shelf("סרטי אימה", .service("with_genres=27&vote_count.gte=20")),
            Shelf("קומדיות רומנטיות", .service("with_genres=35,10749")),
            Shelf("מוזיקה ומחזות זמר", .service("with_genres=10402&vote_count.gte=20")),
            Shelf("זכו לשבחים", .service("vote_average.gte=7.4&vote_count.gte=1000&sort_by=vote_count.desc")),
            Shelf("שנות ה-80 וה-90", .service("primary_release_date.gte=1980-01-01&primary_release_date.lte=1999-12-31&sort_by=vote_count.desc")),
            Shelf("סרטים תיעודיים", .service("with_genres=99&vote_count.gte=8")),
        ], series: [
            Shelf("\u{2066}Disney+\u{2069} מקורי", .lists("with_networks=2739")),
            Shelf("חדש ב-\u{2066}Disney+\u{2069}", newSeries),
            Shelf("הסדרות של Marvel", .lists("with_companies=420")),
            Shelf("Star Wars", .lists("with_companies=1&with_genres=10765")),
            Shelf("קומדיות מצוירות", .service("with_genres=16,35&without_genres=10751,10762,10759&with_original_language=en")),
            Shelf("ערוץ דיסני", .lists("with_networks=54")),
            Shelf("דרמות", .service("with_genres=18")),
            Shelf("קומדיות", .service("with_genres=35&without_genres=16")),
            Shelf("National Geographic", .lists("with_networks=43")),
            Shelf("מדע בדיוני ופנטזיה", .service("with_genres=10765&without_genres=16")),
            Shelf("פשע ומתח", .service("with_genres=80|9648&without_genres=16,99")),
            Shelf("לילדים", .service("with_genres=10762|10751")),
            Shelf("אנימציה", .service("with_genres=16&without_genres=10762")),
            Shelf("מיני סדרות", .service("with_type=2&without_genres=99")),
            Shelf("דרמות קוריאניות", .service("with_original_language=ko&without_genres=16,10762,10764&vote_count.gte=5")),
            Shelf("ריאליטי", .service("with_genres=10764&vote_count.gte=3")),
            Shelf("זכו לשבחים", .service("vote_average.gte=8&vote_count.gte=150&sort_by=vote_count.desc")),
            Shelf("תיעודי", .service("with_genres=99&without_genres=10764&vote_count.gte=4")),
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
            Brand(id: "potter", title: "Harry Potter", movies: .sagas(["Harry Potter Collection", "Fantastic Beasts Collection"]), logo: ("movie/671", "Harry Potter"), shelves: [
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
            Shelf("זוכי פרסים", .service("vote_average.gte=7.6&vote_count.gte=1000&sort_by=vote_count.desc")),
            Shelf("מבית A24", .service("with_companies=41077&vote_count.gte=20")),
            Shelf("אקשן", .service("with_genres=28")),
            Shelf("דרמות עטורות שבחים", .service("with_genres=18&vote_average.gte=7&vote_count.gte=200")),
            Shelf("לכל המשפחה", .service("with_genres=10751")),
            Shelf("מדע בדיוני ופנטזיה", .service("with_genres=878|14&without_genres=16")),
            Shelf("מותחנים", .service("with_genres=53")),
            Shelf("רומנטיקה", .service("with_genres=10749")),
            Shelf("אנימציה", .service("with_genres=16")),
            Shelf("Studio Ghibli", .service("with_companies=10342")),
            Shelf("קלאסיקות מתור הזהב", .service("primary_release_date.lte=1969-12-31&vote_count.gte=100&sort_by=vote_count.desc")),
            Shelf("קולנוע מהעולם", .service("with_original_language=es|fr|it|de|da|sv|pt|no|nl&vote_count.gte=15")),
            Shelf("סרטים תיעודיים", .service("with_genres=99&vote_count.gte=8")),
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
            Shelf("מדע בדיוני ופנטזיה", .service("with_genres=10765&without_genres=16")),
            Shelf("DC", .lists("with_companies=128064|184898|429|9993")),
            Shelf("הטובות בריאליטי", .service("with_genres=10764&vote_count.gte=5")),
            Shelf("לכל המשפחה", .service("with_genres=10751|10762")),
            Shelf("Cartoon Network", .lists("with_networks=56")),
            Shelf("קומדיות מצוירות", .service("with_genres=16,35&without_genres=10751,10762,10759&with_original_language=en")),
            Shelf("אקשן והרפתקה", .service("with_genres=10759&without_genres=16")),
            Shelf("זכו לשבחים", .service("vote_average.gte=8&vote_count.gte=200&sort_by=vote_count.desc")),
            Shelf("סדרות מהעולם", .service("with_original_language=es|fr|it|de|da|sv|pt|no|nl|tr&vote_count.gte=5")),
            Shelf("פשע אמיתי", .service("with_genres=99,80&vote_count.gte=3")),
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
            Shelf("מדע בדיוני ופנטזיה", .service("with_genres=878|14&vote_count.gte=20")),
            Shelf("רומנטיקה", .service("with_genres=10749&vote_count.gte=20")),
            Shelf("סרטי פשע", .service("with_genres=80&vote_count.gte=20")),
            Shelf("אנימציה", .service("with_genres=16&vote_count.gte=8")),
            Shelf("מוזיקה", .service("with_genres=10402&vote_count.gte=8")),
            Shelf("סיפורים אמיתיים והיסטוריה", .service("with_genres=36&vote_count.gte=8")),
            Shelf("סרטים גדולים עכשיו ב-Apple TV", .service("primary_release_date.lte=2018-12-31&sort_by=vote_count.desc")),
            Shelf("זכו לשבחים", .service("vote_average.gte=7.2&vote_count.gte=100&sort_by=vote_count.desc")),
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
            Shelf("Apple מקורי", .lists("with_networks=2552")),
            Shelf("מסתורין", .service("with_genres=9648")),
            Shelf("אקשן והרפתקה", .service("with_genres=10759&without_genres=16")),
            Shelf("אנימציה", .service("with_genres=16&vote_count.gte=4")),
            Shelf("סדרות מהעולם", .service("with_original_language=es|fr|it|de|ko|ja|he|hi&vote_count.gte=4")),
            Shelf("ריאליטי ותוכניות", .service("with_genres=10764|10767&vote_count.gte=3")),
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
            Shelf("Amazon MGM Studios", .lists("with_companies=20580|210099")),
            Shelf("שוברי קופות", .service("vote_count.gte=5000")),
            Shelf("מסתורין", .service("with_genres=9648")),
            Shelf("דרמות", .service("with_genres=18")),
            Shelf("מדע בדיוני ופנטזיה", .service("with_genres=878|14&without_genres=16")),
            Shelf("קומדיות רומנטיות", .service("with_genres=35,10749")),
            Shelf("סרטי פשע", .service("with_genres=80")),
            Shelf("סרטי מלחמה", .service("with_genres=10752")),
            Shelf("מערבונים", .service("with_genres=37")),
            Shelf("ג׳יימס בונד ורוקי", .sagas(["James Bond Collection", "Rocky Collection", "Creed Collection"])),
            Shelf("אנימציה", .service("with_genres=16")),
            Shelf("שנות ה-80 וה-90", .service("primary_release_date.gte=1980-01-01&primary_release_date.lte=1999-12-31&sort_by=vote_count.desc")),
            Shelf("קלאסיקות", .service("primary_release_date.lte=1979-12-31&vote_count.gte=100&sort_by=vote_count.desc")),
            Shelf("סרטים מהעולם", .service("with_original_language=es|fr|it|de|da|sv|pt|no|nl&vote_count.gte=15")),
            Shelf("סרטים תיעודיים", .service("with_genres=99&vote_count.gte=8")),
        ], series: [
            Shelf("Amazon Originals", .lists("with_networks=1024")),
            Shelf("נוספו לאחרונה", newSeries),
            Shelf("אקשן והרפתקה", .service("with_genres=10759&without_genres=16")),
            Shelf("דרמות", .service("with_genres=18")),
            Shelf("קומדיות", .service("with_genres=35&without_genres=16")),
            Shelf("מדע בדיוני ופנטזיה", .service("with_genres=10765&without_genres=16")),
            Shelf("פשע ומתח", .service("with_genres=80")),
            Shelf("ריאליטי", .service("with_genres=10764")),
            Shelf("זכו לשבחים", .service("vote_average.gte=8&vote_count.gte=200&sort_by=vote_count.desc")),
            Shelf("מסתורין", .service("with_genres=9648&without_genres=16")),
            Shelf("מיני סדרות", .service("with_type=2&without_genres=99")),
            Shelf("קומדיות מצוירות", .service("with_genres=16,35&without_genres=10751,10762,10759&with_original_language=en")),
            Shelf("אנימה", .service("with_genres=16&with_original_language=ja&vote_count.gte=10")),
            Shelf("לילדים ולמשפחה", .service("with_genres=10762|10751")),
            Shelf("דרמות קוריאניות", .service("with_original_language=ko&without_genres=16,10762,10764&vote_count.gte=5")),
            Shelf("בריטיות", .service("with_origin_country=GB")),
            Shelf("מערבונים", .service("with_genres=37&vote_count.gte=5")),
            Shelf("קלאסיקות", .service("first_air_date.lte=1999-12-31&sort_by=vote_count.desc")),
            Shelf("סדרות מהעולם", .service("with_original_language=es|fr|it|de|da|sv|pt|no|nl|tr&vote_count.gte=5")),
            Shelf("סדרות תיעודיות", .service("with_genres=99&without_genres=10764&vote_count.gte=4")),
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
            Shelf("דרמות", .service("with_genres=18")),
            Shelf("מותחנים", .service("with_genres=53")),
            Shelf("מדע בדיוני ופנטזיה", .service("with_genres=878|14&without_genres=16")),
            Shelf("ילדים ומשפחה", .service("with_genres=10751")),
            Shelf("מסע בין כוכבים", .sagas(["Star Trek: Alternate Reality Collection", "Star Trek: The Original Series Collection", "Star Trek: The Next Generation Collection"])),
            Shelf("פשע", .service("with_genres=80")),
            Shelf("קומדיות רומנטיות", .service("with_genres=35,10749")),
            Shelf("מבית Miramax", .service("with_companies=14")),
            Shelf("אנימציה", .service("with_genres=16")),
            Shelf("זכו לשבחים", .service("vote_average.gte=7.4&vote_count.gte=500&sort_by=vote_count.desc")),
            Shelf("שנות ה-80 וה-90", .service("primary_release_date.gte=1980-01-01&primary_release_date.lte=1999-12-31&sort_by=vote_count.desc")),
            Shelf("סרטים תיעודיים", .service("with_genres=99&vote_count.gte=8")),
        ], series: [
            Shelf("\u{2066}Paramount+\u{2069} מקורי", .lists("with_networks=4330")),
            Shelf("חדשות", newSeries),
            Shelf("הסדרות של Showtime", .lists("with_networks=67")),
            Shelf("הלהיטים של CBS", .lists("with_networks=16&without_genres=10763,10767")),
            Shelf("פשע וחקירות", .service("with_genres=80")),
            Shelf("Comedy Central", .lists("with_networks=47")),
            Shelf("Nickelodeon", .lists("with_networks=13")),
            Shelf("MTV", .lists("with_networks=33")),
            Shelf("העולם של טיילור שרידן", .titles(["Landman|2024", "Lioness|2023", "Tulsa King|2022", "Mayor of Kingstown|2021", "1923|2022", "1883|2021", "Lawmen: Bass Reeves|2023", "Yellowstone|2018", "The Madison|2026"])),
            Shelf("מסע בין כוכבים", .titles(["Star Trek: Strange New Worlds|2022", "Star Trek: Discovery|2017", "Star Trek: Picard|2020", "Star Trek: Lower Decks|2020", "Star Trek: Prodigy|2021", "Star Trek: Starfleet Academy|2026", "Star Trek|1966", "Star Trek: The Next Generation|1987", "Star Trek: Deep Space Nine|1993", "Star Trek: Voyager|1995", "Star Trek: Enterprise|2001"])),
            Shelf("דרמות", .service("with_genres=18")),
            Shelf("קומדיות", .service("with_genres=35&without_genres=16")),
            Shelf("ריאליטי", .service("with_genres=10764&vote_count.gte=4")),
            Shelf("מדע בדיוני ופנטזיה", .service("with_genres=10765&without_genres=16")),
            Shelf("ילדים ומשפחה", .service("with_genres=10762|10751")),
            Shelf("קומדיות מצוירות", .service("with_genres=16,35&without_genres=10751,10762,10759&with_original_language=en")),
            Shelf("BET", .lists("with_networks=24&vote_count.gte=4")),
            Shelf("מיני סדרות", .service("with_type=2&without_genres=99")),
            Shelf("קלאסיקות", .service("first_air_date.lte=1999-12-31&sort_by=vote_count.desc")),
            Shelf("סדרות תיעודיות", .service("with_genres=99&without_genres=10764&vote_count.gte=4")),
        ])
    }

    /// The rows of Hulu's own pages for films and series (hulu.com/hub, October 2026), without the channels sold apart, news and podcasts.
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
            Shelf("שוברי קופות", .service("vote_count.gte=4000")),
            Shelf("20th Century Studios", .lists("with_companies=127928|25")),
            Shelf("Searchlight Pictures", .lists("with_companies=127929|43")),
            Shelf("Hulu Originals", .titles(["Pizza Movie|2026", "Mike & Nick & Nick & Alice|2026", "In the Blink of an Eye|2026", "Prey|2022", "Palm Springs|2020", "Fresh|2022", "No One Will Save You|2023", "Vacation Friends|2021", "Vacation Friends 2|2023", "Predator: Killer of Killers|2025", "The Hand That Rocks the Cradle|2025", "Swiped|2025", "Eenie Meanie|2025", "Summer of 69|2025", "O'Dessa|2025", "Deep Water|2022", "Run|2020", "Boss Level|2021", "Happiest Season|2020", "Fire Island|2022", "Rosaline|2022", "Not Okay|2022", "Boston Strangler|2023", "Flamin' Hot|2023", "Quiz Lady|2023", "Self Reliance|2023", "Hold Your Breath|2024", "Hellraiser|2022", "The Princess|2022", "White Men Can't Jump|2023"])),
            Shelf("אקשן", .service("with_genres=28")),
            Shelf("קומדיות", .service("with_genres=35&without_genres=16")),
            Shelf("דרמות", .service("with_genres=18&without_genres=28,27")),
            Shelf("פשע", .service("with_genres=80")),
            Shelf("מסתורין ומתח", .service("with_genres=9648|53")),
            Shelf("סרטי אימה", .service("with_genres=27")),
            Shelf("סרטי פולחן", .titles(["Donnie Darko|2001", "Memento|2000", "Mean Girls|2004", "Clueless|1995", "Cruel Intentions|1999", "Jennifer's Body|2009", "Saltburn|2023", "Pineapple Express|2008", "Practical Magic|1998", "Labyrinth|1986", "Space Jam|1996", "Ernest Scared Stupid|1991"])),
            Shelf("עד 90 דקות", .service("with_runtime.gte=70&with_runtime.lte=92&without_genres=99")),
            Shelf("קומדיות בלי גבולות", .titles(["The 40 Year Old Virgin|2005", "We're the Millers|2013", "Anyone But You|2023", "Old School|2003", "DodgeBall: A True Underdog Story|2004", "Get Hard|2015", "Pizza Movie|2026", "Pillion|2025", "Summer of 69|2025", "Prom Dates|2024", "Vacation Friends 2|2023", "Running with Scissors|2006"])),
            Shelf("להכין ממחטות", .titles(["The Revenant|2015", "Love, Simon|2018", "The Family Man|2000", "Blue Valentine|2010", "Terms of Endearment|1983", "Robot Dreams|2023", "The Upside|2019", "Bob Trevino Likes It|2024"])),
            Shelf("רומנטיקה", .service("with_genres=10749")),
            Shelf("מדע בדיוני ופנטזיה", .service("with_genres=878|14&without_genres=16")),
            Shelf("לכל המשפחה", .service("with_genres=10751")),
            Shelf("סרטים מכל העולם", .service("with_original_language=es|fr|ko|ja|it|de|da|sv|pt|fa&without_genres=16&vote_count.gte=20")),
            Shelf("אנימה", .service("with_genres=16&with_original_language=ja&vote_count.gte=20")),
            Shelf("זכו לשבחים", .service("vote_average.gte=7.4&vote_count.gte=500&sort_by=vote_count.desc")),
            Shelf("שנות ה-80 וה-90", .service("primary_release_date.gte=1980-01-01&primary_release_date.lte=1999-12-31&sort_by=vote_count.desc")),
            Shelf("בחירות הצוות", .titles(["The Menu|2022", "Die Hard|1988", "Edward Scissorhands|1990", "Scream|1996", "The Fly|1986", "Signs|2002", "The Holiday|2006", "Arachnophobia|1990", "From Hell|2001", "The Watch|2012", "Surf's Up|2007", "The Swan Princess|1994"])),
            Shelf("סרטים תיעודיים", .service("with_genres=99&vote_count.gte=10")),
        ], series: [
            Shelf("Hulu Originals", .lists("with_networks=453")),
            Shelf("FX", .lists("with_networks=88")),
            Shelf("חדשות", newSeries),
            Shelf("קומדיות מצוירות", .service("with_genres=16,35&without_genres=10751,10762,10759&with_original_language=en")),
            Shelf("הלהיטים של ABC", .lists("with_networks=2&without_genres=10763,10767")),
            Shelf("דרמות", .service("with_genres=18")),
            Shelf("קומדיות", .service("with_genres=35&without_genres=16")),
            Shelf("פשע", .service("with_genres=80&without_genres=99")),
            Shelf("פשע אמיתי", .service("with_genres=99,80&vote_count.gte=3")),
            Shelf("מדע בדיוני ופנטזיה", .service("with_genres=10765&without_genres=16")),
            Shelf("אימה", .titles(["American Horror Story|2011", "Alien: Earth|2025", "The Beauty|2026", "Grotesquerie|2024", "Buffy the Vampire Slayer|1997", "The X-Files|1993", "The Strain|2014", "Castle Rock|2018", "Evil|2019", "American Horror Stories|2021", "Angel|1999", "Wreck|2022", "Monsterland|2020", "Helstrom|2020", "Into the Dark|2018", "Stan Against Evil|2016"])),
            Shelf("מבוסס על ספר", .titles(["The Handmaid's Tale|2017", "The Testaments|2026", "Shōgun|2024", "Normal People|2020", "Little Fires Everywhere|2020", "Tell Me Lies|2022", "Rivals|2024", "The Shards|2026", "11.22.63|2016", "Dopesick|2021", "Nine Perfect Strangers|2021", "Under the Bridge|2024", "Interior Chinatown|2024", "Conversations with Friends|2022", "Washington Black|2025", "City of Blood|2026", "High Fidelity|2020", "Looking for Alaska|2019", "Queenie|2024", "Black Cake|2023", "Agatha Christie's Poirot|1989"])),
            Shelf("עורכי דין ובתי משפט", .titles(["How to Get Away with Murder|2014", "High Potential|2024", "All's Fair|2025", "Reasonable Doubt|2022", "Boston Legal|2004", "Damages|2007", "Ally McBeal|1997", "The Practice|1997", "R.J. Decker|2026", "The Girl from Plainville|2022", "The Split|2018", "Accused|2023", "The Killing Kind|2023"])),
            Shelf("להיטי FOX", .lists("with_networks=19&without_genres=10763,10767,16")),
            Shelf("ריאליטי", .service("with_genres=10764&vote_count.gte=5")),
            Shelf("מיני סדרות", .service("with_type=2&without_genres=99")),
            Shelf("סיטקומים קלאסיים", .service("with_genres=35&without_genres=16&first_air_date.lte=2006-12-31")),
            Shelf("סדרות נוער", .titles(["Gilmore Girls|2000", "Pretty Little Liars|2010", "Love, Victor|2020", "PEN15|2019", "Cruel Summer|2021", "The Fosters|2013", "Good Trouble|2019", "Switched at Birth|2011", "Shadowhunters|2016", "grown-ish|2018", "Big Boys|2022", "Looking for Alaska|2019", "Life with Derek|2005", "Up Here|2023"])),
            Shelf("אנימה", .service("with_genres=16&with_original_language=ja&vote_count.gte=10")),
            Shelf("דרמות קוריאניות", .service("with_original_language=ko&without_genres=16,10762,10764&vote_count.gte=5")),
            Shelf("סדרות מכל העולם", .service("with_original_language=es|fr|de|da|sv|it|pt|tr&vote_count.gte=5")),
            Shelf("בחירות הצוות", .titles(["The Bear|2022", "Only Murders in the Building|2021", "Paradise|2025", "Alien: Earth|2025", "The Handmaid's Tale|2017", "Say Nothing|2024", "Reservation Dogs|2021", "Dopesick|2021", "Mid-Century Modern|2025", "Deli Boys|2025", "PEN15|2019", "The Other Two|2019"])),
            Shelf("תיעודי", .service("with_genres=99&without_genres=80,10764&vote_count.gte=5")),
        ])
    }

    /// The rows and hubs of Peacock's own pages (peacocktv.com, December 2026), without news, sports and WWE.
    static var peacock: Hub {
        Hub(id: "peacock", title: "Peacock", tint: Color(red: 0.13, green: 0.1, blue: 0.3), brands: [
            Brand(id: "originals", title: "Originals", movies: .titles(peacockFilms), series: .lists("with_networks=3353"), shelves: [
                .shows("חדשות", .lists("with_networks=3353&sort_by=first_air_date.desc&vote_count.gte=5")),
                .shows("הפופולריות", .titles(["The Paper|2025", "Love Island USA|2019", "The Miniature Wife|2026", "Ted|2024", "The 'Burbs|2026", "The Traitors|2023", "The Copenhagen Test|2025", "All Her Fault|2025", "Devil in Disguise: John Wayne Gacy|2025", "Twisted Metal|2023", "Bel-Air|2022", "Long Bright River|2025", "Lockerbie: A Search for Truth|2025", "Laid|2024"])),
                .shows("זכו לשבחים", .titles(["Dr. Death|2021", "Saved by the Bell|2020", "We Are Lady Parts|2021", "Rutherford Falls|2021", "Girls5eva|2021", "Poker Face|2023", "Mrs. Davis|2023"])),
                .shows("דרמות", .titles(["Ponies|2026", "Those About to Die|2024", "The Tattooist of Auschwitz|2024", "Apples Never Fall|2024", "The Continental: From the World of John Wick|2023", "The Best Man: The Final Chapters|2022", "Leopard Skin|2022", "A Friend of the Family|2022", "The Resort|2022", "The Girl in the Woods|2021"])),
                .shows("ריאליטי", .lists("with_networks=3353&with_genres=10764")),
                .shows("קומדיות", .lists("with_networks=3353&with_genres=35&without_genres=16,10764")),
                .shows("לילדים", .lists("with_networks=3353&with_genres=16")),
                .shows("סדרות תיעודיות", .lists("with_networks=3353&with_genres=99")),
                .films("סרטי מקור", .titles(peacockFilms)),
            ]),
            Brand(id: "nbc", title: "NBC", series: .lists("with_networks=6&without_genres=10763,10767"), logo: ("network/6", "NBC"), colored: true, shelves: [
                .shows("הפופולריות ב-NBC", .titles(["Line of Fire|2026", "The Voice|2011", "Saturday Night Live|1975", "Law & Order: Special Victims Unit|1999", "Newlyweds|2026", "Chicago Fire|2012", "Happy's Place|2024", "St. Denis Medical|2024", "Chicago P.D.|2014", "Law & Order|1990", "The Fall and Rise of Reggie Dinkins|2026", "Chicago Med|2015"])),
                .shows("קומדיות", .lists("with_networks=6&with_genres=35&without_genres=16,10763,10767&vote_count.gte=40")),
                .shows("דרמות", .lists("with_networks=6&with_genres=18&without_genres=35,10763,10767&vote_count.gte=40")),
                .shows("קלאסיקות", .lists("with_networks=6&without_genres=10763,10767&first_air_date.lte=2005-12-31&vote_count.gte=100&sort_by=vote_count.desc")),
            ]),
            Brand(id: "bravo", title: "Bravo", series: .lists("with_networks=74"), logo: ("network/74", "Bravo"), shelves: [
                .shows("The Real Housewives", .titles(["The Real Housewives of New York City|2008", "The Real Housewives of Beverly Hills|2010", "The Real Housewives of Salt Lake City|2020", "The Real Housewives of Potomac|2016", "The Real Housewives of Orange County|2006", "The Real Housewives of Atlanta|2008", "The Real Housewives of New Jersey|2009", "The Real Housewives of Miami|2011", "The Real Housewives of Dubai|2022", "The Real Housewives of Dallas|2016", "The Real Housewives of D.C.|2010"])),
                .shows("הפופולריות ב-Bravo", .titles(["Below Deck|2013", "Below Deck Mediterranean|2016", "Below Deck Sailing Yacht|2020", "Below Deck Down Under|2022", "Southern Charm|2014", "Married to Medicine|2013", "Southern Hospitality|2022", "Vanderpump Rules|2013", "Summer House|2017", "Top Chef|2006", "Sold on SLC|2025"])),
            ]),
            Brand(id: "wolf", title: "Wolf Entertainment", series: .titles(wolf), shelves: [
                .shows("One Chicago", .titles(["Chicago Fire|2012", "Chicago P.D.|2014", "Chicago Med|2015", "Chicago Justice|2017"])),
                .shows("חוק וסדר", .titles(["Law & Order|1990", "Law & Order: Special Victims Unit|1999", "Law & Order: Criminal Intent|2001", "Law & Order: Organized Crime|2021"])),
                .shows("FBI", .titles(["FBI: Most Wanted|2020", "FBI: International|2021"])),
            ]),
            Brand(id: "telemundo", title: "Telemundo", series: .titles(["El señor de los cielos|2013", "Yo soy Betty, la fea|1999", "Pasión de gavilanes|2003", "Sin senos sí hay paraíso|2016", "La Doña|2016", "Al otro lado del muro|2018", "Tierra de reyes|2014", "Una maid en Manhattan|2011", "Santa Diabla|2013", "En otra piel|2014", "El Barón|2019", "Enemigo íntimo|2018", "Velvet Colección|2017", "Velvet|2014"]), shelves: []),
        ], movies: [
            Shelf("חדשים", newFilms),
            Shelf("סרטי מקור", .titles(peacockFilms)),
            Shelf("DreamWorks", .service("with_companies=521")),
            Shelf("Universal Pictures", .service("with_companies=33")),
            Shelf("Focus Features", .service("with_companies=10146")),
            Shelf("Blumhouse", .service("with_companies=3172")),
            Shelf("הארי פוטר", .sagas(["Harry Potter Collection"])),
            Shelf("אקשן והרפתקאות", .service("with_genres=28|12")),
            Shelf("קומדיות", .service("with_genres=35&without_genres=16")),
            Shelf("דרמות", .service("with_genres=18")),
            Shelf("סרטי אימה", .service("with_genres=27")),
            Shelf("מותחנים", .service("with_genres=53")),
            Shelf("מדע בדיוני ופנטזיה", .service("with_genres=878|14")),
            Shelf("לכל המשפחה", .service("with_genres=10751")),
            Shelf("קומדיות רומנטיות", .service("with_genres=35,10749")),
            Shelf("תיעודיים", .service("with_genres=99")),
            Shelf("שנות ה-80", .service("primary_release_date.gte=1980-01-01&primary_release_date.lte=1989-12-31")),
            Shelf("שנות ה-90", .service("primary_release_date.gte=1990-01-01&primary_release_date.lte=1999-12-31")),
            Shelf("סרטי פשע", .service("with_genres=80")),
            Shelf("מסתורין", .service("with_genres=9648")),
            Shelf("אנימציה", .service("with_genres=16")),
            Shelf("רומנטיקה", .service("with_genres=10749")),
            Shelf("שנות ה-2000", .service("primary_release_date.gte=2000-01-01&primary_release_date.lte=2009-12-31&sort_by=vote_count.desc")),
            Shelf("זכו לשבחים", .service("vote_average.gte=7.4&vote_count.gte=500&sort_by=vote_count.desc")),
            Shelf("סרטים מהעולם", .service("with_original_language=es|fr|it|de|da|sv|pt|no|nl&vote_count.gte=15")),
        ], series: [
            Shelf("חדשות", newSeries),
            Shelf("Peacock Originals", .lists("with_networks=3353")),
            Shelf("קומדיות", .service("with_genres=35&without_genres=16")),
            Shelf("דרמות", .service("with_genres=18")),
            Shelf("ריאליטי", .service("with_genres=10764")),
            Shelf("מדע בדיוני ופנטזיה", .service("with_genres=10765")),
            Shelf("פשע אמיתי", .service("with_genres=99,80")),
            Shelf("העולם של דיק וולף", .titles(wolf)),
            Shelf("סדרות פשע", .service("with_genres=80&without_genres=99")),
            Shelf("שנות ה-90", .service("first_air_date.gte=1990-01-01&first_air_date.lte=1999-12-31")),
            Shelf("בישול", .titles(["Top Chef|2006", "Baking It|2021", "Hell's Kitchen|2005", "Kitchen Nightmares|2007", "Top Chef Masters|2009"])),
            Shelf("שעשועונים", .titles(["The Traitors|2023", "The Voice|2011", "American Ninja Warrior|2009", "Deal or No Deal|2005", "America's Got Talent|2006", "The Wall|2016", "Password|2022", "Jeopardy!|1984", "Wheel of Fortune|1983"])),
            Shelf("תוכניות אירוח", .titles(["The Tonight Show Starring Jimmy Fallon|2014", "Late Night with Seth Meyers|2014", "The Amber Ruffin Show|2020", "Hart to Heart|2021", "The Dick Cavett Show|1968"])),
            Shelf("לכל המשפחה", .service("with_genres=10751")),
            Shelf("בריטיות", .service("with_origin_country=GB")),
            Shelf("זכו לשבחים", .service("vote_average.gte=8&vote_count.gte=80&sort_by=vote_count.desc")),
            Shelf("מיני סדרות", .service("with_type=2&without_genres=99")),
            Shelf("מסתורין", .service("with_genres=9648")),
            Shelf("סיטקומים", .service("with_genres=35&without_genres=16,10764,10767&first_air_date.lte=2015-12-31")),
            Shelf("טלנובלות ודרמות בספרדית", .service("with_original_language=es&vote_count.gte=5")),
            Shelf("אנימציה", .service("with_genres=16&vote_count.gte=5")),
            Shelf("סדרות תיעודיות", .service("with_genres=99&without_genres=10764&vote_count.gte=4")),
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
            Shelf("דרמות", .service("with_genres=18")),
            Shelf("מדע בדיוני ופנטזיה", .service("with_genres=878|14&without_genres=16")),
            Shelf("סרטי פשע", .service("with_genres=80")),
            Shelf("רומנטיקה", .service("with_genres=10749")),
            Shelf("מערבונים", .service("with_genres=37&vote_count.gte=20")),
            Shelf("סרטי מלחמה", .service("with_genres=10752&vote_count.gte=20")),
            Shelf("לכל המשפחה", .service("with_genres=10751&vote_count.gte=20")),
            Shelf("ג׳יימס בונד", .sagas(["James Bond Collection"])),
            Shelf("רוקי וקריד", .sagas(["Rocky Collection", "Creed Collection"])),
            Shelf("שנות ה-80 וה-90", .service("primary_release_date.gte=1980-01-01&primary_release_date.lte=1999-12-31&sort_by=vote_count.desc")),
            Shelf("זכו לשבחים", .service("vote_average.gte=7.2&vote_count.gte=300&sort_by=vote_count.desc")),
            Shelf("סרטים תיעודיים", .service("with_genres=99&vote_count.gte=3")),
        ], series: [
            Shelf("\u{2066}MGM+\u{2069} מקורי", .lists("with_networks=6219|922")),
            Shelf("דרמות", .service("with_genres=18")),
            Shelf("פשע ומתח", .service("with_genres=80")),
            Shelf("מדע בדיוני ואימה", .service("with_genres=10765|9648")),
            Shelf("קומדיות", .service("with_genres=35&vote_count.gte=4")),
            Shelf("אקשן והרפתקה", .service("with_genres=10759&vote_count.gte=4")),
            Shelf("מיני סדרות", .service("with_type=2&vote_count.gte=4")),
            Shelf("מסתורין", .service("with_genres=9648&vote_count.gte=4")),
            Shelf("סדרות תיעודיות", .service("with_genres=99&vote_count.gte=2")),
        ])
    }
}
