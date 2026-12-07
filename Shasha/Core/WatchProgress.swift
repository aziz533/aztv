import Foundation

/// Where you stopped in each film/episode, kept on this device (the server doesn't store it).
/// Phase 4: scoped per profile — each profile has its own positions
/// and its own hidden-titles list (see `ProfileData`). The legacy
/// shared keys were migrated into the default profile once, on update.
enum WatchProgress {
    private static var key: String { ProfileData.scopedKey("watchProgress.v1") }
    private struct Entry: Codable {
        var position: Double; var duration: Double; var updated: Date
        // What it was (for "continue watching" on the home page).
        var title: String? = nil; var tmdb: Int? = nil; var isSeries: Bool? = nil
        var season: Int? = nil; var episode: Int? = nil; var episodeTitle: String? = nil
    }

    /// A title in progress, newest first.
    struct Recent: Sendable {
        let itemId: String; let title: String; let tmdb: Int; let isSeries: Bool
        let season: Int?; let episode: Int?; let episodeTitle: String?; let fraction: Double; let updated: Date
    }

    static var recents: [Recent] {
        all.compactMap { id, e -> Recent? in
            guard let tmdb = e.tmdb, let title = e.title else { return nil }
            let fraction = e.duration > 0 ? min(1, e.position / e.duration) : 0
            return Recent(itemId: id, title: title, tmdb: tmdb, isSeries: e.isSeries ?? false, season: e.season,
                          episode: e.episode, episodeTitle: e.episodeTitle, fraction: fraction, updated: e.updated)
        }.sorted { $0.updated > $1.updated }
    }

    /// Notes what is being played (title, TMDb id, episode) so it can show on the home page.
    static func remember(id: String, title: String, tmdb: Int?, isSeries: Bool, season: Int?, episode: Int?, episodeTitle: String?) {
        guard let tmdb else { return }
        var entries = all
        var e = entries[id] ?? Entry(position: 0, duration: 0, updated: Date())
        e.title = title; e.tmdb = tmdb; e.isSeries = isSeries
        e.season = season; e.episode = episode; e.episodeTitle = episodeTitle; e.updated = Date()
        entries[id] = e
        all = entries
        hidden["\(isSeries ? "series" : "movie")-\(tmdb)"] = nil
    }

    static let didChange = Notification.Name("AZWatchProgressChanged")

    // Titles you removed from "continue watching" (TMDbTitle keys); playing one again brings it back.
    // Watching it after that (here or on another device) brings it back.
    // Phase 4: per profile, like the progress itself.
    private static var hiddenKey: String { ProfileData.scopedKey("continueHidden.v2") }
    static var hidden: [String: Date] {
        get { (UserDefaults.standard.dictionary(forKey: hiddenKey) as? [String: Date]) ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: hiddenKey) }
    }
    static func hide(_ key: String) { var h = hidden; h[key] = Date(); hidden = h }
    /// Removed by you, and not watched since.
    static func isHidden(_ key: String, watchedAt: Date?) -> Bool {
        guard let at = hidden[key] else { return false }
        return (watchedAt ?? .distantPast) <= at
    }

    /// Forgets every saved position of a film / all episodes of a series.
    static func forget(tmdb: Int, isSeries: Bool) {
        all = all.filter { !($0.value.tmdb == tmdb && ($0.value.isSeries ?? false) == isSeries) }
    }

    private static var all: [String: Entry] {
        get {
            guard let data = UserDefaults.standard.data(forKey: key) else { return [:] }
            return (try? JSONDecoder().decode([String: Entry].self, from: data)) ?? [:]
        }
        set {
            var trimmed = newValue
            if trimmed.count > 400 {     // keep the most recent ones
                let keep = trimmed.sorted { $0.value.updated > $1.value.updated }.prefix(400).map(\.key)
                trimmed = trimmed.filter { keep.contains($0.key) }
            }
            UserDefaults.standard.set(try? JSONEncoder().encode(trimmed), forKey: key)
        }
    }

    static func save(id: String, position: Double, duration: Double) {
        guard position.isFinite, position >= 0 else { return }
        var entries = all
        // Finished (last 5%): forget the position so it starts from the beginning next time.
        if duration > 0 && position >= duration * 0.95 {
            entries[id] = nil
        } else if position >= 30 {
            var e = entries[id] ?? Entry(position: 0, duration: 0, updated: Date())
            e.position = position; e.duration = duration; e.updated = Date()
            entries[id] = e
        }
        all = entries
    }

    /// When this item's position was last saved here.
    static func updated(id: String) -> Date? { all[id]?.updated }
    /// The length measured the last time it played here.
    static func duration(id: String) -> Double? { all[id].flatMap { $0.duration > 0 ? $0.duration : nil } }

    /// A newer stopping point from another device (via Trakt): taken only if it is newer than ours.
    static func importRemote(id: String, position: Double, duration: Double, at date: Date) {
        guard position >= 30, duration > 0, position < duration * 0.95 else { return }
        var entries = all
        if let local = entries[id], local.updated >= date { return }
        var e = entries[id] ?? Entry(position: 0, duration: 0, updated: date)
        e.position = position; e.duration = duration; e.updated = date
        entries[id] = e
        all = entries
    }

    /// Saved position worth resuming from (at least 30 s in, not finished).
    static func position(id: String) -> Double? {
        guard let p = all[id]?.position, p >= 30 else { return nil }
        return p
    }

    static func fraction(id: String, runtime: Double) -> Double? {
        guard let e = all[id], e.position >= 30 else { return nil }
        let total = e.duration > 0 ? e.duration : runtime
        return total > 0 ? min(1, e.position / total) : nil
    }
}
