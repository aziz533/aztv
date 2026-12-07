import Foundation

/// Arabic poster + title logo for a server item.
/// Poster: TMDb Arabic poster (via IMDb id) → server poster. Logo: TMDb Arabic logo → server logo.
struct ResolvedArt: Sendable {
    let poster: URL?
    let logo: URL?
    let tmdb: TMDBTitle?
    /// The poster already carries the Arabic title, so no logo is laid over it.
    var posterIsArabic = false
    var logoIsArabic = false

    /// Arabic title from TMDb, when it really is Arabic text.
    var arabicTitle: String? {
        guard let t = tmdb?.title, t.range(of: "\\p{Arabic}", options: .regularExpression) != nil else { return nil }
        return t
    }
}

actor ArtResolver {
    static let shared = ArtResolver()
    private var cache: [String: ResolvedArt] = [:]

    /// Saved between launches so Arabic posters appear instantly next time.
    private struct Stored: Codable { let poster: URL?; let logo: URL?; let arabic: Bool; let title: String?; let overview: String?; var logoArabic: Bool? }
    private var disk: [String: Stored] = {
        guard let data = try? Data(contentsOf: ArtResolver.diskURL) else { return [:] }
        return (try? JSONDecoder().decode([String: Stored].self, from: data)) ?? [:]
    }()
    private var saveTask: Task<Void, Never>?
    private static let diskURL: URL = {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("aztv-artwork.json")
    }()

    private func remember(_ key: String, _ art: ResolvedArt) {
        disk[key] = Stored(poster: art.poster, logo: art.logo, arabic: art.posterIsArabic,
                           title: art.tmdb?.title, overview: art.tmdb?.overview, logoArabic: art.logoIsArabic)
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let data = try? JSONEncoder().encode(disk) else { return }
            try? data.write(to: Self.diskURL, options: .atomic)
        }
    }

    static var arabicEnabled: Bool {
        UserDefaults.standard.object(forKey: "arabicPosters") as? Bool ?? true
    }

    func art(for item: JellyfinItem, client: JellyfinClient) async -> ResolvedArt {
        let serverPoster = client.imageURL(item.id, maxHeight: 900)
        let serverLogo = client.logoURL(for: item)
        guard Self.arabicEnabled, TMDBSettings.apiKey != nil,
              let imdb = item.imdbId ?? item.tmdbId.map({ "tmdb:\(item.isSeries ? "tv" : "movie"):\($0)" }) else {
            return ResolvedArt(poster: serverPoster, logo: serverLogo, tmdb: nil)
        }
        if let cached = cache[imdb] { return cached }
        if let stored = disk[imdb] {
            let t = stored.title.map { TMDBTitle(id: 0, kind: item.isSeries ? .series : .movie, title: $0, originalTitle: $0,
                                                  englishTitle: nil, year: nil, posterPath: nil, backdropPath: nil,
                                                  rating: nil, overview: stored.overview) }
            let r = ResolvedArt(poster: stored.poster ?? serverPoster, logo: stored.logo ?? serverLogo, tmdb: t,
                                posterIsArabic: stored.arabic, logoIsArabic: stored.logoArabic ?? false)
            cache[imdb] = r
            return r
        }
        var result = ResolvedArt(poster: serverPoster, logo: serverLogo, tmdb: nil)
        let found: TMDBTitle?
        if item.imdbId == nil, let tmdb = item.tmdbId {
            found = try? await TMDB.shared.details(tmdb, kind: item.isSeries ? .series : .movie)
        } else {
            found = await TMDB.shared.find(imdb: imdb)
        }
        guard let t = found else { return result }   // not cached: retry next time
        if let art = await TMDB.shared.artwork(t.id, kind: t.kind) {
            // Arabic poster → TMDb poster → server poster (some servers refuse their own images).
            result = ResolvedArt(
                poster: TMDBSettings.imageURL(art.arabicPoster, size: "w500")
                    ?? TMDBSettings.imageURL(t.posterPath, size: "w500") ?? serverPoster,
                logo: TMDBSettings.imageURL(art.logo, size: "w500").flatMap { url in
                    // Prefer an Arabic logo from TMDb; otherwise keep the server's own logo.
                    art.logoIsArabic ? url : (serverLogo ?? url)
                } ?? serverLogo,
                tmdb: t,
                posterIsArabic: art.arabicPoster != nil,
                logoIsArabic: art.logoIsArabic)
            cache[imdb] = result
            remember(imdb, result)
        }
        return result
    }

    func art(for t: TMDBTitle) async -> ResolvedArt {
        let key = t.key
        if let cached = cache[key] { return cached }
        guard let art = await TMDB.shared.artwork(t.id, kind: t.kind) else {
            return ResolvedArt(poster: TMDBSettings.imageURL(t.posterPath), logo: nil, tmdb: t)
        }
        let result = ResolvedArt(poster: TMDBSettings.imageURL(art.arabicPoster ?? t.posterPath),
                                 logo: TMDBSettings.imageURL(art.logo), tmdb: t,
                                 posterIsArabic: art.arabicPoster != nil)
        cache[key] = result
        return result
    }
}
