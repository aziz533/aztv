import Foundation
import Observation

/// Trakt.tv: most-watched lists, watchlist, continue watching and automatic scrobbling.
/// Needs a free Trakt API app (Client ID + Secret) created by the user.
enum TraktSettings {
    static let clientIdKey = "trakt.clientId"
    static let clientSecretKey = "trakt.clientSecret"
    static let tokenKey = "trakt.token"

    /// Phase 4: the token lives under a per-profile key, so each
    /// profile links its own Trakt account (history, watchlist,
    /// favourites and scrobbling follow that account). The legacy
    /// shared token is migrated into the current profile once, by
    /// `ProfileData.activate` on first launch after the update, and
    /// left as a backup.
    static func tokenKey(for profile: UUID? = ProfileData.currentId) -> String {
        ProfileData.scopedSecretKey(tokenKey, profile: profile)
    }

    static var clientId: String? { nonEmpty(Keychain.get(clientIdKey)) }
    static var clientSecret: String? { nonEmpty(Keychain.get(clientSecretKey)) }

    private static func nonEmpty(_ s: String?) -> String? {
        let t = s?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (t?.isEmpty ?? true) ? nil : t
    }
}

struct TraktToken: Codable {
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date
}

struct TraktIDs: Decodable, Hashable, Sendable {
    let trakt: Int?
    let imdb: String?
    let tmdb: Int?
}

struct TraktEntry: Identifiable, Hashable, Sendable {
    let id: String
    let kind: VODKind
    let title: String
    let year: String?
    let ids: TraktIDs
    var watchers: Int?
    var progress: Double?          // 0…100, for continue watching
    var episode: String?           // "S01E04" for shows in progress
    var pausedAt: Date?            // when it was stopped (continue watching)
    var season: Int?
    var number: Int?
    var playbackId: Int?           // Trakt's id for a paused spot (to remove it)
    /// When the next episode first airs (Phase 2: the calendar groups by
    /// this date). Set only by upcoming(); nil everywhere else.
    var firstAired: Date? = nil
}

enum TraktDate {
    /// Trakt sends "2026-12-04T21:10:05.000Z" (fractional seconds), which the default parser rejects.
    static func parse(_ text: String?) -> Date? {
        guard let text else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: text) { return d }
        return ISO8601DateFormatter().date(from: text)
    }
}

enum TraktError: LocalizedError {
    case notConfigured, notLinked, http(Int)
    var errorDescription: String? {
        switch self {
        case .notConfigured: return "أدخل Client ID الخاص بـ Trakt في الإعدادات."
        case .notLinked: return "اربط حساب Trakt من الإعدادات."
        case .http(let c): return "Trakt رد بخطأ (\(c))."
        }
    }
}

@Observable
@MainActor
final class TraktService {
    static let shared = TraktService()

    private(set) var token: TraktToken?
    private(set) var userName: String?
    var isLinked: Bool { token != nil }

    /// Device-login state shown in Settings.
    private(set) var pendingCode: String?
    private(set) var pendingURL: String?
    private(set) var linkError: String?

    private init() {
        if let json = Keychain.get(TraktSettings.tokenKey()), let data = json.data(using: .utf8) {
            token = try? JSONDecoder.trakt.decode(TraktToken.self, from: data)
        }
        // Phase 4: switching profile swaps the Trakt account — drop
        // every in-memory trace of the old account and load the new
        // one's watched state. The token itself is read per profile
        // (see `applyProfile`).
        NotificationCenter.default.addObserver(forName: ProfileData.didChange, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.applyProfile(ProfileData.currentId) }
        }
    }

    /// Switches this service to another profile's Trakt account:
    /// forgets the old account's token, user, watched marks, watchlist
    /// keys and playback cache, then loads the new account's watched
    /// state (a profile with no linked Trakt simply stays unlinked).
    func applyProfile(_ profile: UUID?) {
        token = nil; userName = nil
        pendingCode = nil; linkError = nil
        playbackCache = nil
        watchedMovieIMDB = []; watchedMovieTMDB = []
        watchedEpisodes = [:]; followedShows = []; episodePlays = 0
        watchlistKeys = []
        if let json = Keychain.get(TraktSettings.tokenKey(for: profile)), let data = json.data(using: .utf8) {
            token = try? JSONDecoder.trakt.decode(TraktToken.self, from: data)
        }
        guard token != nil else { return }
        Task {
            await loadUser()
            await loadWatched()
            await loadWatchlistKeys()
        }
    }

    // MARK: HTTP

    func request(_ path: String, method: String = "GET", body: [String: Any]? = nil, auth: Bool = false) async throws -> Data {
        guard let clientId = TraktSettings.clientId else { throw TraktError.notConfigured }
        var req = URLRequest(url: URL(string: "https://api.trakt.tv\(path)")!)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("2", forHTTPHeaderField: "trakt-api-version")
        req.setValue(clientId, forHTTPHeaderField: "trakt-api-key")
        if auth {
            try await refreshIfNeeded()
            guard let token else { throw TraktError.notLinked }
            req.setValue("Bearer \(token.accessToken)", forHTTPHeaderField: "Authorization")
        }
        if let body { req.httpBody = try JSONSerialization.data(withJSONObject: body) }
        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw TraktError.http(http.statusCode)
        }
        return data
    }

    // MARK: Device login (code shown on screen, entered at trakt.tv/activate)

    func startLink() async {
        linkError = nil
        // New Trakt apps (PKCE) have no Client Secret: the device login works with the Client ID alone.
        guard let clientId = TraktSettings.clientId else {
            linkError = TraktError.notConfigured.localizedDescription; return
        }
        let secret = TraktSettings.clientSecret
        do {
            struct Code: Decodable { let device_code: String; let user_code: String; let verification_url: String; let expires_in: Int; let interval: Int }
            let code = try JSONDecoder().decode(Code.self, from: try await request("/oauth/device/code", method: "POST", body: ["client_id": clientId]))
            pendingCode = code.user_code
            pendingURL = code.verification_url
            let deadline = Date().addingTimeInterval(TimeInterval(code.expires_in))
            while Date() < deadline, pendingCode != nil {
                try await Task.sleep(for: .seconds(code.interval))
                struct Tok: Decodable { let access_token: String; let refresh_token: String; let expires_in: Int }
                var body: [String: Any] = ["code": code.device_code, "client_id": clientId]
                if let secret { body["client_secret"] = secret }
                if let data = try? await request("/oauth/device/token", method: "POST", body: body),
                   let tok = try? JSONDecoder().decode(Tok.self, from: data) {
                    save(TraktToken(accessToken: tok.access_token, refreshToken: tok.refresh_token,
                                    expiresAt: Date().addingTimeInterval(TimeInterval(tok.expires_in))))
                    pendingCode = nil
                    await loadUser()
                    return
                }
            }
            if pendingCode != nil { linkError = "انتهت صلاحية الرمز، حاول مرة أخرى." }
            pendingCode = nil
        } catch {
            pendingCode = nil
            linkError = error.localizedDescription
        }
    }

    func cancelLink() { pendingCode = nil }

    func unlink() {
        token = nil; userName = nil
        Keychain.set(nil, for: TraktSettings.tokenKey())
    }

    private func save(_ t: TraktToken) {
        token = t
        if let data = try? JSONEncoder.trakt.encode(t) { Keychain.set(String(data: data, encoding: .utf8), for: TraktSettings.tokenKey()) }
    }

    private func refreshIfNeeded() async throws {
        guard let t = token, t.expiresAt < Date().addingTimeInterval(86_400),
              let clientId = TraktSettings.clientId else { return }
        struct Tok: Decodable { let access_token: String; let refresh_token: String; let expires_in: Int }
        var req = URLRequest(url: URL(string: "https://api.trakt.tv/oauth/token")!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: Any] = [
            "refresh_token": t.refreshToken, "client_id": clientId,
            "redirect_uri": "urn:ietf:wg:oauth:2.0:oob", "grant_type": "refresh_token",
        ]
        if let secret = TraktSettings.clientSecret { body["client_secret"] = secret }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, _) = try await URLSession.shared.data(for: req)
        if let tok = try? JSONDecoder().decode(Tok.self, from: data) {
            save(TraktToken(accessToken: tok.access_token, refreshToken: tok.refresh_token,
                            expiresAt: Date().addingTimeInterval(TimeInterval(tok.expires_in))))
        }
    }

    func loadUser() async {
        struct S: Decodable { struct U: Decodable { let username: String; let name: String? }; let user: U }
        if let data = try? await request("/users/settings", auth: true), let s = try? JSONDecoder().decode(S.self, from: data) {
            userName = s.user.name?.isEmpty == false ? s.user.name : s.user.username
        }
    }

    // MARK: Lists

    struct Media: Decodable, Sendable { let title: String?; let year: Int?; let ids: TraktIDs }

    /// Most watched this week (real Trakt viewing data).
    func mostWatched(_ kind: VODKind, limit: Int = 10) async throws -> [TraktEntry] {
        struct Row: Decodable { let watcher_count: Int?; let movie: Media?; let show: Media? }
        let path = kind == .movie ? "/movies/watched/weekly" : "/shows/watched/weekly"
        let rows = try JSONDecoder().decode([Row].self, from: try await request("\(path)?limit=\(limit)"))
        return rows.compactMap { r in
            guard let m = r.movie ?? r.show else { return nil }
            return entry(m, kind: kind, watchers: r.watcher_count)
        }
    }

    func trending(_ kind: VODKind, limit: Int = 20) async throws -> [TraktEntry] {
        struct Row: Decodable { let watchers: Int?; let movie: Media?; let show: Media? }
        let path = kind == .movie ? "/movies/trending" : "/shows/trending"
        let rows = try JSONDecoder().decode([Row].self, from: try await request("\(path)?limit=\(limit)"))
        return rows.compactMap { r in (r.movie ?? r.show).map { entry($0, kind: kind, watchers: r.watchers) } }
    }

    /// Paused movies/episodes on any device (continue watching).
    func playback() async throws -> [TraktEntry] {
        struct Ep: Decodable { let season: Int; let number: Int; let title: String? }
        struct Row: Decodable { let id: Int?; let progress: Double; let type: String; let paused_at: String?; let movie: Media?; let show: Media?; let episode: Ep? }
        let rows = try JSONDecoder().decode([Row].self, from: try await request("/sync/playback?limit=50", auth: true))
        let out: [TraktEntry] = rows.compactMap { r in
            if let m = r.movie {
                var e = entry(m, kind: .movie); e.progress = r.progress; e.pausedAt = TraktDate.parse(r.paused_at)
                e.playbackId = r.id; return e
            }
            if let s = r.show, let ep = r.episode {
                var e = entry(s, kind: .series); e.progress = r.progress; e.pausedAt = TraktDate.parse(r.paused_at)
                e.season = ep.season; e.number = ep.number; e.playbackId = r.id
                e.episode = String(format: "S%02dE%02d", ep.season, ep.number); return e
            }
            return nil
        }
        playbackCache = (Date(), out)
        return out
    }

    @ObservationIgnored private var playbackCache: (at: Date, rows: [TraktEntry])?

    /// Paused spots, reused for a minute (opening a title shouldn't wait on Trakt every time).
    func playbackCached(maxAge: TimeInterval = 60) async -> [TraktEntry] {
        if let c = playbackCache, Date().timeIntervalSince(c.at) < maxAge { return c.rows }
        return (try? await playback()) ?? playbackCache?.rows ?? []
    }

    func watchlist(_ kind: VODKind) async throws -> [TraktEntry] {
        struct Row: Decodable { let movie: Media?; let show: Media? }
        let path = kind == .movie ? "/sync/watchlist/movies" : "/sync/watchlist/shows"
        let rows = try JSONDecoder().decode([Row].self, from: try await request("\(path)?sort=added", auth: true))
        return rows.compactMap { r in (r.movie ?? r.show).map { entry($0, kind: kind) } }
    }

    func entry(_ m: Media, kind: VODKind, watchers: Int? = nil) -> TraktEntry {
        TraktEntry(id: "\(kind.rawValue)-\(m.ids.trakt ?? m.ids.tmdb ?? 0)", kind: kind, title: m.title ?? "",
                   year: m.year.map(String.init), ids: m.ids, watchers: watchers)
    }

    // MARK: Up next / upcoming

    /// Next unwatched episode of the shows you watched most recently.
    func upNext(limit: Int = 15) async throws -> [TraktEntry] {
        struct W: Decodable { let last_watched_at: String?; let show: Media }
        let watched = try JSONDecoder().decode([W].self, from: try await request("/sync/watched/shows?extended=noseasons", auth: true))
        let recent = watched.sorted { ($0.last_watched_at ?? "") > ($1.last_watched_at ?? "") }.prefix(limit)
        return await withTaskGroup(of: (Int, TraktEntry?).self) { group in
            for (i, w) in recent.enumerated() {
                group.addTask { [weak self] in
                    struct P: Decodable { struct E: Decodable { let season: Int; let number: Int; let title: String? }; let next_episode: E? }
                    guard let self, let id = w.show.ids.trakt,
                          let data = try? await self.request("/shows/\(id)/progress/watched?hidden=false&specials=false", auth: true),
                          let p = try? JSONDecoder().decode(P.self, from: data), let next = p.next_episode else { return (i, nil) }
                    var e = await self.entry(w.show, kind: .series)
                    e.episode = String(format: "S%02dE%02d", next.season, next.number) + (next.title.map { " · \($0)" } ?? "")
                    return (i, e)
                }
            }
            var out: [(Int, TraktEntry)] = []
            for await (i, e) in group { if let e { out.append((i, e)) } }
            return out.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    /// Episodes airing in the next 30 days for the shows you follow.
    func upcoming(days: Int = 30) async throws -> [TraktEntry] {
        struct Row: Decodable {
            struct E: Decodable { let season: Int; let number: Int; let title: String? }
            let first_aired: String?; let episode: E; let show: Media
        }
        let start = String(ISO8601DateFormatter().string(from: Date()).prefix(10))
        let rows = try JSONDecoder().decode([Row].self, from: try await request("/calendars/my/shows/\(start)/\(days)", auth: true))
        var seen = Set<Int>()
        return rows.compactMap { r in
            guard let id = r.show.ids.trakt, seen.insert(id).inserted else { return nil }
            var e = entry(r.show, kind: .series)
            // Keep the real air date (for the calendar) as well as the
            // formatted day string the old note already carried.
            let aired = r.first_aired.flatMap { ISO8601DateFormatter().date(from: $0) }
            e.firstAired = aired
            let day = aired
                .map { $0.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "ar"))) } ?? ""
            e.episode = String(format: "S%02dE%02d", r.episode.season, r.episode.number) + (day.isEmpty ? "" : " · \(day)")
            return e
        }
    }

    // MARK: Watched marks

    private(set) var watchedMovieIMDB: Set<String> = []
    private(set) var watchedMovieTMDB: Set<Int> = []
    /// show imdb (or "tmdb:<id>") → watched "season-episode" keys (fetched per show on demand)
    private(set) var watchedEpisodes: [String: Set<String>] = [:]
    /// Shows you have watched at least one episode of (imdb and "tmdb:<id>" keys).
    private(set) var followedShows: Set<String> = []
    private(set) var episodePlays = 0

    func loadWatched() async {
        guard isLinked else { return }
        struct M: Decodable { let movie: Media }
        struct S: Decodable {
            struct Season: Decodable { struct Ep: Decodable { let number: Int }; let number: Int; let episodes: [Ep] }
            let show: Media; let seasons: [Season]?
        }
        if let data = try? await request("/sync/watched/movies", auth: true),
           let movies = try? JSONDecoder().decode([M].self, from: data) {
            watchedMovieIMDB = Set(movies.compactMap(\.movie.ids.imdb))
            watchedMovieTMDB = Set(movies.compactMap(\.movie.ids.tmdb))
        }
        // Trakt no longer lists episodes here: keep the shows (for 👁) and play counts; episodes load per show.
        struct S2: Decodable { let plays: Int?; let show: Media }
        if let data = try? await request("/sync/watched/shows?extended=noseasons", auth: true),
           let shows = try? JSONDecoder().decode([S2].self, from: data) {
            var keys = Set<String>()
            for s in shows {
                if let imdb = s.show.ids.imdb { keys.insert(imdb) }
                if let tmdb = s.show.ids.tmdb { keys.insert("tmdb:\(tmdb)") }
            }
            followedShows = keys
            episodePlays = shows.reduce(0) { $0 + ($1.plays ?? 0) }
        }
    }

    /// Key for a show/movie: IMDb id, or "tmdb:<id>" when the server only knows the TMDb id.
    static func key(imdb: String?, tmdb: Int?) -> String? { imdb ?? tmdb.map { "tmdb:\($0)" } }

    func isWatched(movie item: JellyfinItem) -> Bool {
        (item.imdbId.map { watchedMovieIMDB.contains($0) } ?? false) || (item.tmdbId.map { watchedMovieTMDB.contains($0) } ?? false)
    }
    func isFollowing(show item: JellyfinItem) -> Bool {
        (item.imdbId.map { followedShows.contains($0) } ?? false) || (item.tmdbId.map { followedShows.contains("tmdb:\($0)") } ?? false)
    }
    func isWatched(show item: JellyfinItem, season: Int?, episode: Int?) -> Bool {
        guard let key = Self.key(imdb: item.imdbId, tmdb: item.tmdbId), let season, let episode else { return false }
        return watchedEpisodes[key]?.contains("\(season)-\(episode)") ?? false
    }

    /// Furthest episode you've watched of a show (season, episode), from Trakt.
    func lastWatched(show item: JellyfinItem) -> (season: Int, episode: Int)? {
        guard let key = Self.key(imdb: item.imdbId, tmdb: item.tmdbId), let set = watchedEpisodes[key] else { return nil }
        return set.compactMap { k -> (Int, Int)? in
            let p = k.split(separator: "-").compactMap { Int($0) }
            return p.count == 2 && p[0] > 0 ? (p[0], p[1]) : nil
        }.max { $0.0 != $1.0 ? $0.0 < $1.0 : $0.1 < $1.1 }
    }

    /// Watched episodes of a show from Trakt progress (by IMDb id, or via a TMDb→Trakt lookup).
    func loadEpisodes(show item: JellyfinItem) async {
        guard isLinked, let key = Self.key(imdb: item.imdbId, tmdb: item.tmdbId), watchedEpisodes[key] == nil else { return }
        var showId = item.imdbId
        if showId == nil, let tmdb = item.tmdbId {
            struct Hit: Decodable { let show: Media? }
            if let data = try? await request("/search/tmdb/\(tmdb)?type=show"),
               let hit = try? JSONDecoder().decode([Hit].self, from: data).first, let trakt = hit.show?.ids.trakt {
                showId = String(trakt)
            }
        }
        guard let showId else { return }
        await loadEpisodes(showID: showId, key: key)
    }

    private func loadEpisodes(showID imdb: String, key: String) async {
        struct P: Decodable {
            struct Season: Decodable { struct Ep: Decodable { let number: Int; let completed: Bool }; let number: Int; let episodes: [Ep] }
            let seasons: [Season]?
        }
        guard let data = try? await request("/shows/\(imdb)/progress/watched?hidden=false&specials=false", auth: true),
              let p = try? JSONDecoder().decode(P.self, from: data) else { return }
        var keys = Set<String>()
        for season in p.seasons ?? [] { for ep in season.episodes where ep.completed { keys.insert("\(season.number)-\(ep.number)") } }
        watchedEpisodes[key] = keys
    }

    func isWatched(movieIMDB imdb: String?) -> Bool { imdb.map { watchedMovieIMDB.contains($0) } ?? false }
    func isFollowing(showIMDB imdb: String?) -> Bool { imdb.map { followedShows.contains($0) } ?? false }
    func isWatched(showIMDB imdb: String?, season: Int?, episode: Int?) -> Bool {
        guard let imdb, let season, let episode else { return false }
        return watchedEpisodes[imdb]?.contains("\(season)-\(episode)") ?? false
    }
    func isWatched(_ t: TMDBTitle) -> Bool {
        t.kind == .movie ? watchedMovieTMDB.contains(t.id) : followedShows.contains("tmdb:\(t.id)")
    }

    // MARK: My Space

    struct Stats: Decodable {
        struct Part: Decodable { let watched: Int?; let minutes: Int?; let plays: Int? }
        let movies: Part?; let episodes: Part?; let shows: Part?
    }

    func stats() async throws -> Stats {
        try JSONDecoder().decode(Stats.self, from: try await request("/users/me/stats", auth: true))
    }

    func history(limit: Int = 40) async throws -> [TraktEntry] {
        struct Row: Decodable {
            struct E: Decodable { let season: Int; let number: Int; let title: String? }
            let watched_at: String?; let type: String; let movie: Media?; let show: Media?; let episode: E?
        }
        let rows = try JSONDecoder().decode([Row].self, from: try await request("/sync/history?limit=\(limit)", auth: true))
        return rows.compactMap { r in
            let when = r.watched_at.flatMap { ISO8601DateFormatter().date(from: $0) }?
                .formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "ar"))) ?? ""
            if let m = r.movie { var e = entry(m, kind: .movie); e.episode = when; return e }
            if let s = r.show, let ep = r.episode {
                var e = entry(s, kind: .series)
                e.episode = String(format: "S%02dE%02d", ep.season, ep.number) + (when.isEmpty ? "" : " · \(when)")
                return e
            }
            return nil
        }
    }

    func favorites() async throws -> [TraktEntry] {
        struct Row: Decodable { let movie: Media?; let show: Media? }
        var out: [TraktEntry] = []
        for (path, kind) in [("/sync/favorites/movies", VODKind.movie), ("/sync/favorites/shows", .series)] {
            if let data = try? await request(path, auth: true), let rows = try? JSONDecoder().decode([Row].self, from: data) {
                out += rows.compactMap { r in (r.movie ?? r.show).map { entry($0, kind: kind) } }
            }
        }
        return out
    }

    // MARK: Watchlist / continue watching edits

    /// "movie-<tmdb>" / "series-<tmdb>" of everything on your watchlist.
    private(set) var watchlistKeys: Set<String> = []
    static let listsChanged = Notification.Name("AZTraktListsChanged")

    static func listKey(_ kind: VODKind, tmdb: Int) -> String { "\(kind == .movie ? "movie" : "series")-\(tmdb)" }
    func onWatchlist(_ kind: VODKind, tmdb: Int) -> Bool { watchlistKeys.contains(Self.listKey(kind, tmdb: tmdb)) }

    func loadWatchlistKeys() async {
        guard isLinked else { return }
        let movies = (try? await watchlist(.movie)) ?? []
        let shows = (try? await watchlist(.series)) ?? []
        watchlistKeys = Set((movies + shows).compactMap { e in e.ids.tmdb.map { Self.listKey(e.kind, tmdb: $0) } })
    }

    private func body(_ kind: VODKind, tmdb: Int) -> [String: Any] {
        [kind == .movie ? "movies" : "shows": [["ids": ["tmdb": tmdb]]]]
    }

    /// Adds to (or takes off) your Trakt watchlist. Returns false if Trakt refused.
    @discardableResult
    func setWatchlist(_ kind: VODKind, tmdb: Int, on: Bool) async -> Bool {
        guard isLinked else { return false }
        let ok = (try? await request(on ? "/sync/watchlist" : "/sync/watchlist/remove", method: "POST",
                                     body: body(kind, tmdb: tmdb), auth: true)) != nil
        if ok {
            let key = Self.listKey(kind, tmdb: tmdb)
            if on { watchlistKeys.insert(key) } else { watchlistKeys.remove(key) }
            NotificationCenter.default.post(name: Self.listsChanged, object: nil)
        }
        return ok
    }

    /// Drops a title from continue watching on Trakt (so Strand and the other devices drop it too):
    /// its paused spots are deleted and, for a series, it is hidden from "up next".
    func dropFromContinue(_ kind: VODKind, tmdb: Int) async {
        guard isLinked else { return }
        let spots = (try? await playback()) ?? []
        for spot in spots where spot.kind == kind && spot.ids.tmdb == tmdb {
            if let id = spot.playbackId { _ = try? await request("/sync/playback/\(id)", method: "DELETE", auth: true) }
        }
        if kind == .series {
            _ = try? await request("/users/hidden/progress_watched", method: "POST", body: body(.series, tmdb: tmdb), auth: true)
        }
        playbackCache = nil
    }

    /// Is this film / episode in your Trakt history (as far as already loaded)?
    func isWatched(_ kind: VODKind, tmdb: Int, season: Int?, episode: Int?) -> Bool {
        if kind == .movie { return watchedMovieTMDB.contains(tmdb) }
        guard let season, let episode else { return false }
        return watchedEpisodes["tmdb:\(tmdb)"]?.contains("\(season)-\(episode)") ?? false
    }

    /// Marks a film, one episode, or a whole series as watched on Trakt (or takes it back off),
    /// and removes it from continue watching. Returns false if Trakt refused.
    @discardableResult
    func setWatched(_ kind: VODKind, tmdb: Int, season: Int? = nil, episode: Int? = nil, watched: Bool) async -> Bool {
        guard isLinked else { return false }
        var item: [String: Any] = ["ids": ["tmdb": tmdb]]
        if kind == .series, let season, let episode {
            item["seasons"] = [["number": season, "episodes": [["number": episode]]]]
        }
        let ok = (try? await request(watched ? "/sync/history" : "/sync/history/remove", method: "POST",
                                     body: [kind == .movie ? "movies" : "shows": [item]], auth: true)) != nil
        guard ok else { return false }
        if watched {
            // Its paused spots go too (the whole series, or just that episode).
            for spot in (try? await playback()) ?? [] where spot.kind == kind && spot.ids.tmdb == tmdb
                && (season == nil || (spot.season == season && spot.number == episode)) {
                if let id = spot.playbackId { _ = try? await request("/sync/playback/\(id)", method: "DELETE", auth: true) }
            }
        }
        playbackCache = nil
        // Fresh ✓ marks: films and followed shows now, a series' episodes when it is opened next.
        watchedEpisodes = watchedEpisodes.filter { $0.key != "tmdb:\(tmdb)" }
        if kind == .series { watchedEpisodes = [:] }
        await loadWatched()
        NotificationCenter.default.post(name: Self.listsChanged, object: nil)
        return true
    }

    // MARK: Scrobble (what you watch is recorded on Trakt automatically)

    enum ScrobbleAction: String { case start, pause, stop }

    func scrobble(_ action: ScrobbleAction, imdb: String? = nil, movieTMDB: Int? = nil, showTMDB: Int? = nil,
                  season: Int? = nil, episode: Int? = nil, progress: Double) async {
        guard isLinked else { return }
        var body: [String: Any] = ["progress": max(0, min(100, progress))]
        if let imdb {
            body["movie"] = ["ids": ["imdb": imdb]]
        } else if let movieTMDB {
            body["movie"] = ["ids": ["tmdb": movieTMDB]]
        } else if let showTMDB, let season, let episode {
            body["show"] = ["ids": ["tmdb": showTMDB]]
            body["episode"] = ["season": season, "number": episode]
        } else { return }
        _ = try? await request("/scrobble/\(action.rawValue)", method: "POST", body: body, auth: true)
        playbackCache = nil
        if action == .stop, progress >= 80 { await loadWatched() }     // ✓ shows up right away
    }
}

extension JSONDecoder {
    static let trakt: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()
}
extension JSONEncoder {
    static let trakt: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }()
}
