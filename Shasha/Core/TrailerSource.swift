import Foundation

/// Where a silent background trailer would come from (Phase 3, item 9).
///
/// Today this always returns nil, on purpose and documented, not by
/// omission: the two sources the app already has cannot give a
/// playable trailer URL.
/// - TMDb's videos endpoint returns YouTube links, which AVPlayer
///   cannot play directly (and extracting them would need a new
///   dependency and would break YouTube's terms).
/// - The Jellyfin client in this app does not expose trailers
///   (no "Trailer" item fetching), so a server-side trailer cannot
///   be reached either.
///
/// What the Hero does meanwhile: the "trailer" motion setting falls
/// back to the slow Ken Burns drift, and "still" / Reduce Motion
/// stop all motion. When a playable source exists (for example a
/// Jellyfin trailer item, or a direct mp4 URL), implement `url(for:)`
/// here — the Hero already reads the motion setting and will use the
/// returned URL automatically once this returns one.
enum TrailerSource {
    static func url(for tmdb: Int, kind: VODKind) async -> URL? {
        nil
    }
}
