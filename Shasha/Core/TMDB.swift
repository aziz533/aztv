import Foundation

/// A movie or series as known to TMDb (used for Arabic posters, logos, trending and curated lists).
struct TMDBTitle: Identifiable, Hashable, Sendable {
    let id: Int
    let kind: VODKind
    let title: String            // Arabic title when TMDb has one
    let originalTitle: String
    let englishTitle: String?
    let year: String?
    let posterPath: String?      // Arabic poster when available
    let backdropPath: String?
    let rating: Double?
    let overview: String?

    var key: String { "\(kind.rawValue)-\(id)" }
}

struct TMDBArtwork: Sendable {
    let arabicPoster: String?
    let logo: String?            // official title logo (Arabic first, then English)
    var logoIsArabic = false
}

struct StreamingPlatform: Identifiable, Hashable, Sendable {
    let id: Int                  // TMDb watch-provider id
    let name: String
    let logoPath: String?
}

enum TMDBError: LocalizedError {
    case missingKey, badKey, http(Int)
    var errorDescription: String? {
        switch self {
        case .missingKey: return "أضف مفتاح TMDb من الإعدادات لتظهر هذه القوائم."
        case .badKey: return "مفتاح TMDb غير صحيح."
        case .http(let c): return "TMDb رد بخطأ (\(c))."
        }
    }
}

enum TMDBSettings {
    static let keychainKey = "tmdb.apiKey"
    static var apiKey: String? {
        let k = Keychain.get(keychainKey)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (k?.isEmpty ?? true) ? nil : k
    }
    static func imageURL(_ path: String?, size: String = "w500") -> URL? {
        guard let path, !path.isEmpty else { return nil }
        return URL(string: "https://image.tmdb.org/t/p/\(size)\(path)")
    }
}

/// TMDb client. Accepts either a v3 API key or a v4 "read access token".
actor TMDB {
    static let shared = TMDB()

    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.urlCache = URLCache(memoryCapacity: 16 << 20, diskCapacity: 200 << 20)
        config.requestCachePolicy = .returnCacheDataElseLoad
        config.timeoutIntervalForRequest = 15
        return URLSession(configuration: config)
    }()
    private var artworkCache: [String: TMDBArtwork] = [:]
    private var heroCache: [String: HeroInfo] = [:]
    private var searchCache: [String: TMDBTitle?] = [:]

    // At most 16 requests in flight: fast, but a screen full of posters won't trip TMDb's rate limit.
    private var inFlight = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private func acquire() async {
        if inFlight < 16 { inFlight += 1; return }
        await withCheckedContinuation { waiters.append($0) }
    }
    private func release() {
        if waiters.isEmpty { inFlight -= 1 } else { waiters.removeFirst().resume() }
    }

    private func get(_ path: String, _ params: [String: String] = [:]) async throws -> Data {
        await acquire()
        defer { release() }
        // The poster scrolled away while waiting: skip the request.
        if Task.isCancelled { throw CancellationError() }
        var attempt = 0
        while true {
            do { return try await getOnce(path, params) }
            catch TMDBError.http(429) where attempt < 4 {
                attempt += 1
                try? await Task.sleep(for: .milliseconds(600 * attempt))   // back off, then retry
            }
        }
    }

    private func getOnce(_ path: String, _ params: [String: String]) async throws -> Data {
        guard let key = TMDBSettings.apiKey else { throw TMDBError.missingKey }
        var c = URLComponents(string: "https://api.themoviedb.org/3\(path)")!
        var items = params.map { URLQueryItem(name: $0.key, value: $0.value) }
        let isBearer = key.hasPrefix("eyJ")
        if !isBearer { items.append(URLQueryItem(name: "api_key", value: key)) }
        c.queryItems = items.sorted { $0.name < $1.name }
        var req = URLRequest(url: c.url!)
        if isBearer { req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: req)
        if let http = response as? HTTPURLResponse {
            if http.statusCode == 401 { throw TMDBError.badKey }
            guard (200..<300).contains(http.statusCode) else { throw TMDBError.http(http.statusCode) }
        }
        return data
    }

    // MARK: Decoding

    private struct Page: Decodable { let results: [Raw] }
    private struct Raw: Decodable {
        let id: Int
        let title: String?; let name: String?
        let original_title: String?; let original_name: String?
        let release_date: String?; let first_air_date: String?
        let poster_path: String?; let backdrop_path: String?
        let vote_average: Double?; let overview: String?
        let media_type: String?
    }

    private func convert(_ r: Raw, kind: VODKind, english: String? = nil) -> TMDBTitle {
        let date = r.release_date ?? r.first_air_date
        return TMDBTitle(id: r.id, kind: kind,
                         title: r.title ?? r.name ?? "",
                         originalTitle: r.original_title ?? r.original_name ?? "",
                         englishTitle: english,
                         year: date.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil },
                         posterPath: r.poster_path, backdropPath: r.backdrop_path,
                         rating: r.vote_average.flatMap { $0 > 0 ? $0 : nil }, overview: r.overview)
    }

    private func page(_ path: String, kind: VODKind, params: [String: String] = [:]) async throws -> [TMDBTitle] {
        // Arabic titles/posters, with English titles fetched alongside for matching your library.
        async let arData = get(path, params.merging(["language": "ar-SA"]) { $1 })
        async let enData = get(path, params.merging(["language": "en-US"]) { $1 })
        let ar = try JSONDecoder().decode(Page.self, from: try await arData).results
        let en = (try? JSONDecoder().decode(Page.self, from: try await enData).results) ?? []
        let english = Dictionary(en.map { ($0.id, $0.title ?? $0.name ?? "") }, uniquingKeysWith: { a, _ in a })
        return ar.map { convert($0, kind: kind, english: english[$0.id]) }
    }

    // MARK: Lists

    func trending(_ kind: VODKind) async throws -> [TMDBTitle] {
        try await page("/trending/\(kind == .movie ? "movie" : "tv")/week", kind: kind)
    }

    /// "Most watched right now" when Trakt is not linked: TMDb popularity.
    func popular(_ kind: VODKind) async throws -> [TMDBTitle] {
        try await page("/\(kind == .movie ? "movie" : "tv")/popular", kind: kind, params: ["region": "SA"])
    }

    func byPlatform(_ providerId: Int, kind: VODKind) async throws -> [TMDBTitle] {
        try await discover(kind, filters: ["with_watch_providers": String(providerId), "watch_region": "SA"],
                           sort: .popular, page: 1)
    }

    enum DiscoverSort: String, CaseIterable, Identifiable {
        case popular, newest, rating, alphabetical
        var id: String { rawValue }
        var label: String {
            switch self {
            case .popular: return "الأكثر شعبية"
            case .newest: return "الأحدث"
            case .rating: return "الأعلى تقييمًا"
            case .alphabetical: return "حسب الحرف"
            }
        }
        func param(_ kind: VODKind) -> [String: String] {
            switch self {
            case .popular: return ["sort_by": "popularity.desc"]
            case .newest:
                let today = ISO8601DateFormatter().string(from: Date()).prefix(10)
                return kind == .movie
                    ? ["sort_by": "primary_release_date.desc", "primary_release_date.lte": String(today), "vote_count.gte": "20"]
                    : ["sort_by": "first_air_date.desc", "first_air_date.lte": String(today), "vote_count.gte": "20"]
            case .rating: return ["sort_by": "vote_average.desc", "vote_count.gte": "300"]
            case .alphabetical: return ["sort_by": kind == .movie ? "original_title.asc" : "original_name.asc", "vote_count.gte": "50"]
            }
        }
    }

    /// Discover with filters (platform / studio), a chosen order and paging.
    func discover(_ kind: VODKind, filters: [String: String], sort: DiscoverSort, page number: Int) async throws -> [TMDBTitle] {
        var params = filters.merging(sort.param(kind)) { $1 }
        params["page"] = String(number)
        return try await page("/discover/\(kind == .movie ? "movie" : "tv")", kind: kind, params: params)
    }

    /// IMDb id of a film or series (for subtitle sites).
    func imdbId(_ id: Int, kind: VODKind) async -> String? {
        struct E: Decodable { let imdb_id: String? }
        guard let data = try? await get("/\(kind == .movie ? "movie" : "tv")/\(id)/external_ids"),
              let e = try? JSONDecoder().decode(E.self, from: data), let imdb = e.imdb_id, imdb.hasPrefix("tt") else { return nil }
        return imdb
    }

    /// Running time in seconds of a film, or of one episode.
    func runtime(_ id: Int, kind: VODKind, season: Int?, episode: Int?) async -> Double? {
        struct R: Decodable { let runtime: Int?; let episode_run_time: [Int]? }
        let path: String
        if kind == .movie { path = "/movie/\(id)" }
        else if let season, let episode { path = "/tv/\(id)/season/\(season)/episode/\(episode)" }
        else { path = "/tv/\(id)" }
        guard let data = try? await get(path), let r = try? JSONDecoder().decode(R.self, from: data),
              let minutes = r.runtime ?? r.episode_run_time?.first, minutes > 0 else { return nil }
        return Double(minutes) * 60
    }

    func companyLogo(_ id: Int) async -> String? {
        struct C: Decodable { let logo_path: String? }
        guard let data = try? await get("/company/\(id)") else { return nil }
        return (try? JSONDecoder().decode(C.self, from: data))?.logo_path
    }

    func details(_ id: Int, kind: VODKind) async throws -> TMDBTitle {
        let path = "/\(kind == .movie ? "movie" : "tv")/\(id)"
        async let ar = get(path, ["language": "ar-SA"])
        async let en = get(path, ["language": "en-US"])
        let a = try JSONDecoder().decode(Raw.self, from: try await ar)
        let e = try? JSONDecoder().decode(Raw.self, from: try await en)
        return convert(a, kind: kind, english: e?.title ?? e?.name)
    }

    /// Finds a title by name/year (to match curated lists like award winners).
    func search(_ query: String, year: String?, kind: VODKind) async -> TMDBTitle? {
        let cacheKey = "\(kind)|\(query)|\(year ?? "")"
        if let cached = searchCache[cacheKey] { return cached }
        var params = ["query": query]
        if let year { params[kind == .movie ? "year" : "first_air_date_year"] = year }
        // Prefer an exact title match (English or original), then TMDb's first result.
        let results = (try? await page("/search/\(kind == .movie ? "movie" : "tv")", kind: kind, params: params)) ?? []
        let wanted = query.lowercased()
        let result = results.first { ($0.englishTitle ?? "").lowercased() == wanted || $0.originalTitle.lowercased() == wanted }
            ?? results.first { ($0.englishTitle ?? "").lowercased().hasPrefix(wanted) }
            ?? results.first
        searchCache[cacheKey] = result
        return result
    }

    /// The title's original spoken language (ISO 639-1, e.g. "en", "ko"), used to pick the audio track.
    func originalLanguage(tmdb: Int?, imdb: String?, series: Bool) async -> String? {
        struct L: Decodable { let original_language: String? }
        if let tmdb, let data = try? await get("/\(series ? "tv" : "movie")/\(tmdb)"),
           let lang = (try? JSONDecoder().decode(L.self, from: data))?.original_language { return lang }
        struct R: Decodable { let movie_results: [L]; let tv_results: [L] }
        if let imdb, let data = try? await get("/find/\(imdb)", ["external_source": "imdb_id"]),
           let r = try? JSONDecoder().decode(R.self, from: data) {
            return (series ? r.tv_results.first : r.movie_results.first)?.original_language
                ?? r.movie_results.first?.original_language ?? r.tv_results.first?.original_language
        }
        return nil
    }

    /// Looks a title up by its IMDb id (your server provides these).
    func find(imdb: String) async -> TMDBTitle? {
        struct R: Decodable { let movie_results: [Raw]; let tv_results: [Raw] }
        guard let data = try? await get("/find/\(imdb)", ["external_source": "imdb_id", "language": "ar-SA"]),
              let r = try? JSONDecoder().decode(R.self, from: data) else { return nil }
        if let m = r.movie_results.first { return convert(m, kind: .movie) }
        if let t = r.tv_results.first { return convert(t, kind: .series) }
        return nil
    }

    /// Arabic poster + official title logo (Arabic, else English, else none). nil = lookup failed (retry later).
    func artwork(_ id: Int, kind: VODKind) async -> TMDBArtwork? {
        let key = "\(kind.rawValue)-\(id)"
        if let cached = artworkCache[key] { return cached }
        struct Images: Decodable {
            struct Img: Decodable { let file_path: String; let iso_639_1: String?; let vote_average: Double? }
            let posters: [Img]; let logos: [Img]
        }
        guard let data = try? await get("/\(kind == .movie ? "movie" : "tv")/\(id)/images",
                                         ["include_image_language": "ar,en,null"]),
              let images = try? JSONDecoder().decode(Images.self, from: data) else {
            return nil
        }
        func best(_ list: [Images.Img], _ lang: String?) -> String? {
            list.filter { $0.iso_639_1 == lang }.max { ($0.vote_average ?? 0) < ($1.vote_average ?? 0) }?.file_path
        }
        let arLogo = best(images.logos, "ar")
        let art = TMDBArtwork(arabicPoster: best(images.posters, "ar"),
                              logo: arLogo ?? best(images.logos, "en"), logoIsArabic: arLogo != nil)
        artworkCache[key] = art
        return art
    }

    func platforms() async throws -> [StreamingPlatform] {
        struct R: Decodable { struct P: Decodable { let provider_id: Int; let provider_name: String; let logo_path: String? }; let results: [P] }
        // English names (the Arabic list renames providers, which broke matching), Saudi region.
        let data = try await get("/watch/providers/movie", ["watch_region": "SA", "language": "en-US"])
        let all = try JSONDecoder().decode(R.self, from: data).results
        let wanted = ["Netflix", "Apple TV", "Apple TV Plus", "Amazon Prime Video", "Disney Plus", "Shahid VIP", "Shahid",
                      "OSN+", "OSNplus", "STARZPLAY", "HBO Max", "Max", "Paramount Plus", "Crunchyroll", "MUBI", "Weyyak", "TOD"]
        var picked: [StreamingPlatform] = []
        for w in wanted {
            if let p = all.first(where: { $0.provider_name.caseInsensitiveCompare(w) == .orderedSame }),
               !picked.contains(where: { $0.id == p.provider_id }) {
                picked.append(StreamingPlatform(id: p.provider_id, name: p.provider_name, logoPath: p.logo_path))
            }
        }
        return picked
    }
}

/// Curated award lists (titles + years), resolved through TMDb search.
enum AwardLists {
    struct Award: Identifiable, Hashable {
        let id: String
        let title: String
        let subtitle: String
        let entries: [(String, String)]
        static func == (a: Award, b: Award) -> Bool { a.id == b.id }
        func hash(into h: inout Hasher) { h.combine(id) }
    }

    static let oscars = Award(id: "oscar", title: "أوسكار أفضل فيلم", subtitle: "Academy Award — Best Picture", entries: [
        ("Anora", "2024"), ("Oppenheimer", "2023"), ("Everything Everywhere All at Once", "2022"), ("CODA", "2021"),
        ("Nomadland", "2020"), ("Parasite", "2019"), ("Green Book", "2018"), ("The Shape of Water", "2017"),
        ("Moonlight", "2016"), ("Spotlight", "2015"), ("Birdman", "2014"), ("12 Years a Slave", "2013"),
        ("Argo", "2012"), ("The Artist", "2011"), ("The King's Speech", "2010"), ("The Hurt Locker", "2008"),
        ("Slumdog Millionaire", "2008"), ("No Country for Old Men", "2007"), ("The Departed", "2006"),
        ("Million Dollar Baby", "2004"), ("The Lord of the Rings: The Return of the King", "2003"),
        ("Chicago", "2002"), ("A Beautiful Mind", "2001"), ("Gladiator", "2000"), ("American Beauty", "1999"),
        ("Titanic", "1997"), ("Braveheart", "1995"), ("Forrest Gump", "1994"), ("Schindler's List", "1993"),
        ("The Silence of the Lambs", "1991"), ("The Godfather Part II", "1974"), ("The Godfather", "1972"),
    ])

    static let palmeDor = Award(id: "palme", title: "السعفة الذهبية — كان", subtitle: "Palme d'Or", entries: [
        ("Anora", "2024"), ("Anatomy of a Fall", "2023"), ("Triangle of Sadness", "2022"), ("Titane", "2021"),
        ("Parasite", "2019"), ("Shoplifters", "2018"), ("The Square", "2017"), ("I, Daniel Blake", "2016"),
        ("Dheepan", "2015"), ("Winter Sleep", "2014"), ("Blue Is the Warmest Color", "2013"), ("Amour", "2012"),
        ("The Tree of Life", "2011"), ("The White Ribbon", "2009"), ("The Class", "2008"),
        ("4 Months, 3 Weeks and 2 Days", "2007"), ("The Wind That Shakes the Barley", "2006"),
        ("Fahrenheit 9/11", "2004"), ("Elephant", "2003"), ("The Pianist", "2002"), ("Dancer in the Dark", "2000"),
        ("Pulp Fiction", "1994"), ("The Piano", "1993"), ("Taxi Driver", "1976"), ("Apocalypse Now", "1979"),
    ])

    static let all = [oscars, palmeDor]

    static func resolve(_ award: Award) async -> [TMDBTitle] {
        await withTaskGroup(of: (Int, TMDBTitle?).self) { group in
            for (i, entry) in award.entries.enumerated() {
                group.addTask {
                    // Festival/ceremony years can differ from release years by one: retry without the year.
                    if let hit = await TMDB.shared.search(entry.0, year: entry.1, kind: .movie) { return (i, hit) }
                    return (i, await TMDB.shared.search(entry.0, year: nil, kind: .movie))
                }
            }
            var found: [(Int, TMDBTitle)] = []
            for await (i, t) in group { if let t { found.append((i, t)) } }
            return found.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }
}

/// Film studios (production companies) for "by studio" lists.
struct Studio: Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    static let all: [Studio] = [
        .init(id: 420, name: "Marvel Studios"), .init(id: 3, name: "Pixar"), .init(id: 2, name: "Walt Disney Pictures"),
        .init(id: 174, name: "Warner Bros."), .init(id: 33, name: "Universal"), .init(id: 41077, name: "A24"),
        .init(id: 4, name: "Paramount"), .init(id: 5, name: "Columbia"), .init(id: 521, name: "DreamWorks Animation"),
        .init(id: 1, name: "Lucasfilm"), .init(id: 923, name: "Legendary"), .init(id: 3172, name: "Blumhouse"),
        .init(id: 127928, name: "20th Century Studios"), .init(id: 10342, name: "Studio Ghibli"),
        .init(id: 7505, name: "Marvel Entertainment"), .init(id: 9993, name: "DC"),
    ]
}

// MARK: - Home hero

/// Everything the big home header shows for one title (and, for series, one episode).
struct HeroInfo: Sendable {
    var backdrop: URL?
    var still: URL?               // the episode's own picture (cards)
    var year: String?
    var genres: [String] = []
    var certification: String?
    var tmdbRating: Double?
    var ratings: [ExternalRating] = []
    var episodeLine: String?      // "S02E01 · title"
    var overview: String?
    var cast: [CastMember] = []
    var nextAirNote: String?      // "حلقة جديدة بعد ٧ أيام"

    struct CastMember: Sendable, Hashable { let name: String; let photo: URL? }
}

struct ExternalRating: Sendable, Hashable {
    let source: String            // imdb, tomatoes, popcorn, metacritic, letterboxd, tmdb, trakt
    let value: String
}

extension TMDB {
    /// Details for the home header: backdrop, genres, certification, cast, the episode and the next air date.
    func heroInfo(id: Int, kind: VODKind, season: Int?, episode: Int?) async -> HeroInfo {
        let key = "\(kind.rawValue)-\(id)-\(season ?? 0)-\(episode ?? 0)"
        if let cached = heroCache[key] { return cached }
        var info = HeroInfo()
        struct Genre: Decodable { let name: String }
        struct Cast: Decodable { let name: String; let profile_path: String? }
        struct Credits: Decodable { let cast: [Cast] }
        struct RatingTV: Decodable { struct R: Decodable { let iso_3166_1: String; let rating: String }; let results: [R] }
        struct RatingMovie: Decodable {
            struct C: Decodable { struct D: Decodable { let certification: String }; let iso_3166_1: String; let release_dates: [D] }
            let results: [C]
        }
        struct NextEp: Decodable { let air_date: String?; let season_number: Int; let episode_number: Int }
        struct Detail: Decodable {
            let backdrop_path: String?; let genres: [Genre]?; let vote_average: Double?
            let release_date: String?; let first_air_date: String?; let overview: String?
            let credits: Credits?; let content_ratings: RatingTV?; let release_dates: RatingMovie?
            let next_episode_to_air: NextEp?
        }
        let path = "/\(kind == .movie ? "movie" : "tv")/\(id)"
        let append = kind == .movie ? "credits,release_dates" : "credits,content_ratings"
        if let data = try? await get(path, ["language": "ar-SA", "append_to_response": append]),
           let d = try? JSONDecoder().decode(Detail.self, from: data) {
            info.backdrop = TMDBSettings.imageURL(d.backdrop_path, size: "original")
            info.genres = (d.genres ?? []).prefix(2).map(\.name)
            info.tmdbRating = d.vote_average.flatMap { $0 > 0 ? $0 : nil }
            info.year = (d.release_date ?? d.first_air_date).map { String($0.prefix(4)) }
            info.overview = d.overview?.isEmpty == false ? d.overview : nil
            info.cast = (d.credits?.cast ?? []).prefix(3).map {
                HeroInfo.CastMember(name: $0.name, photo: TMDBSettings.imageURL($0.profile_path, size: "w185"))
            }
            if let r = d.content_ratings?.results {
                info.certification = (r.first { $0.iso_3166_1 == "US" } ?? r.first)?.rating
            }
            if let r = d.release_dates?.results {
                info.certification = (r.first { $0.iso_3166_1 == "US" } ?? r.first)?
                    .release_dates.first { !$0.certification.isEmpty }?.certification
            }
            if let next = d.next_episode_to_air, let air = next.air_date,
               let date = ISO8601DateFormatter.dayOnly.date(from: air) {
                let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: date).day ?? 0
                if days >= 0 && days <= 60 {
                    info.nextAirNote = days == 0 ? "حلقة جديدة اليوم" : days == 1 ? "حلقة جديدة غدًا" : "حلقة جديدة بعد \(days) أيام"
                }
            }
        }
        if kind == .series, let season, let episode {
            struct Ep: Decodable { let name: String?; let overview: String?; let still_path: String? }
            let epPath = "/tv/\(id)/season/\(season)/episode/\(episode)"
            async let arData = try? await get(epPath, ["language": "ar-SA"])
            async let enData = try? await get(epPath, ["language": "en-US"])
            let ar = (await arData).flatMap { try? JSONDecoder().decode(Ep.self, from: $0) }
            let en = (await enData).flatMap { try? JSONDecoder().decode(Ep.self, from: $0) }
            let name = [ar?.name, en?.name].compactMap { $0 }.first { !$0.isEmpty && !$0.hasPrefix("الحلقة") && !$0.hasPrefix("Episode") }
                ?? ar?.name ?? en?.name
            info.episodeLine = String(format: "S%02dE%02d", season, episode) + (name.map { " · \($0)" } ?? "")
            if let o = ar?.overview, !o.isEmpty { info.overview = o } else if let o = en?.overview, !o.isEmpty { info.overview = o }
            info.still = TMDBSettings.imageURL(ar?.still_path ?? en?.still_path, size: "w780")
        }
        info.ratings = await MDBList.ratings(tmdb: id, kind: kind)
        heroCache[key] = info
        return info
    }
}

extension ISO8601DateFormatter {
    static let dayOnly: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withFullDate]
        return f
    }()
}

/// IMDb, Rotten Tomatoes, Metacritic … ratings through MDBList (free key from mdblist.com).
enum MDBList {
    static let keychainKey = "mdblist.apiKey"
    static var apiKey: String? {
        let k = Keychain.get(keychainKey)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (k?.isEmpty ?? true) ? nil : k
    }

    static func ratings(tmdb: Int, kind: VODKind) async -> [ExternalRating] {
        guard let key = apiKey,
              let url = URL(string: "https://api.mdblist.com/tmdb/\(kind == .movie ? "movie" : "show")/\(tmdb)?apikey=\(key)") else { return [] }
        struct R: Decodable { struct Rating: Decodable { let source: String; let value: Double?; let score: Double? }; let ratings: [Rating]? }
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.setValue("AZTV/1.0", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let r = try? JSONDecoder().decode(R.self, from: data) else { return [] }
        let order = ["imdb", "tomatoes", "popcorn", "metacritic", "letterboxd", "trakt", "tmdb"]
        return (r.ratings ?? []).compactMap { rating -> ExternalRating? in
            guard let v = rating.value, v > 0, order.contains(rating.source) else { return nil }
            let text: String
            switch rating.source {
            case "tomatoes", "popcorn", "trakt": text = "\(Int(v))%"
            case "metacritic": text = "\(Int(v))"
            case "letterboxd": text = String(format: "%.1f", v)
            case "tmdb": text = String(format: "%.1f", v > 10 ? v / 10 : v)
            default: text = String(format: "%.1f", v)
            }
            return ExternalRating(source: rating.source, value: text)
        }.sorted { (order.firstIndex(of: $0.source) ?? 9) < (order.firstIndex(of: $1.source) ?? 9) }
    }
}
