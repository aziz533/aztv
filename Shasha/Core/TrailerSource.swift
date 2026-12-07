import Foundation

/// Where a silent background trailer comes from (Phase 4).
///
/// The search order is honest about what can actually play in
/// AVPlayer — a URL is only ever returned when the app can play it:
///
/// 1. **A local trailer on your Jellyfin server** — files named
///    `trailer.*` kept next to the film/series on the server, fetched
///    through `JellyfinClient.localTrailers` and played through the
///    server's own playback plan (direct play, or a transcode when
///    the file needs it), exactly like any other title. This is the
///    only source that returns a URL today.
/// 2. Nothing else. TMDb's videos endpoint returns YouTube links,
///    which AVPlayer cannot play directly — and extracting them would
///    need a new dependency and would break YouTube's terms — so
///    YouTube is *never* returned and never played inside the player.
///    There is no other trailer source in the app.
///
/// When this returns nil, the Hero falls back to the slow Ken Burns
/// drift (and "still" / Reduce Motion stop all motion), exactly as
/// before. Results are cached per title for the launch, including
/// the "no trailer" answer, so the Hero does not re-search the
/// server on every card.
actor TrailerSource {
    static let shared = TrailerSource()

    private var cache: [String: URL?] = [:]

    /// A playable, muted trailer URL for a title, or nil when there
    /// is none. `jellyfin` is nil when no profile has signed in to a
    /// Jellyfin server — then there is simply no source to ask.
    func url(for title: TMDBTitle, jellyfin: JellyfinClient?) async -> URL? {
        if let hit = cache[title.key] { return hit }
        var found: URL? = nil
        if let jellyfin {
            found = await jellyfinTrailer(for: title, client: jellyfin)
        }
        cache[title.key] = found
        return found
    }

    private func jellyfinTrailer(for title: TMDBTitle, client: JellyfinClient) async -> URL? {
        // Resolve the title on the server the same way Hero Play does:
        // English title first, then the original title, year ±1.
        let query = (title.englishTitle?.isEmpty == false ? title.englishTitle : nil)
            ?? (title.originalTitle.isEmpty ? title.title : title.originalTitle)
        guard let items = try? await client.searchTitles(query, kind: title.kind), !items.isEmpty else { return nil }
        let year = title.year.flatMap(Int.init)
        let match = items.first { item in
            guard let year, let itemYear = item.year else { return false }
            return abs(itemYear - year) <= 1
        } ?? items.first
        guard let match,
              let trailer = await client.localTrailers(for: match).first else { return nil }
        // The server's own playback plan: a direct-play or transcode
        // URL the player can actually open (never a YouTube link).
        let plan = await client.playbackPlan(for: trailer, maxBitrate: 20_000_000)
        guard ["http", "https"].contains(plan.url.scheme?.lowercased() ?? "") else { return nil }
        return plan.url
    }
}
