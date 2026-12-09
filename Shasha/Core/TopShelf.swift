import Foundation

/// What the Apple TV home screen shows above the AZ TV icon (Phase 3,
/// from Strand's Top Shelf; Phase 4: per-profile cache + App Group).
///
/// How it works: `TopShelfData.refresh()` resolves your "continue
/// watching" titles to their backdrops and caches them (title + image
/// URL). `AZTopShelfProvider` (tvOS only, below) reads that cache
/// synchronously — the Top Shelf API is synchronous, so it can never
/// wait on the network.
///
/// The cache lives in the App Group `group.aztv` when the group is
/// configured (see the Xcode step below), because an extension cannot
/// read the app's own UserDefaults. Until the group exists it falls
/// back to standard defaults — the in-app refresh still works, the
/// extension just cannot see it yet.
///
/// XCODE STEP STILL NEEDED — read this before testing:
/// tvOS finds the provider only if the app tells it where it is. In
/// current Xcode this means adding a "TV Top Shelf Extension" target
/// to the project, moving this file into that target, and setting the
/// extension point to `com.apple.tv-top-shelf` (the classic route,
/// documented in Apple's "Top Shelf" guide). A ready-to-use
/// `Info.plist` for that target is staged at
/// `copy-v2/TopShelfExtension/Info.plist` — point the new target at
/// it, and enable the App Group capability `group.aztv` on BOTH the
/// app target and the extension target (otherwise the extension
/// reads an empty cache). The `project.pbxproj` was deliberately NOT
/// hand-edited for this: adding a target means ~60 lines of linked
/// UUIDs (target, build phases, configurations, embed phase,
/// dependency) with no Xcode here to validate them, and a wrong
/// UUID breaks the whole project. The exact clicks are in
/// SHASHA-CHANGES.md (Phase 4, item 3). If Top Shelf stays empty
/// after that, the cached entries below are the first thing to check
/// (key `az.topshelf.v1` in the group defaults) — the provider
/// itself only mirrors the cache, it never fetches. The in-app part
/// (the cache and its refresh) is done and testable on its own: after
/// watching something, relaunch and check the cache holds your titles.
struct TopShelfEntry: Codable {
    var id: String
    var title: String
    var imageURL: String?
}

enum TopShelfData {
    /// Phase 4: one cache per profile (it mirrors that profile's
    /// "continue watching"), in the shared App Group when available.
    private static var key: String { ProfileData.scopedKey("az.topshelf.v1") }
    private static let maxItems = 10

    /// The App Group defaults the extension can also read. Nil (and
    /// therefore standard defaults) until the group capability is
    /// enabled in Xcode — see the note above.
    private static var defaults: UserDefaults {
        UserDefaults(suiteName: "group.aztv") ?? .standard
    }

    static func cached() -> [TopShelfEntry] {
        guard let data = defaults.data(forKey: key),
              let entries = try? JSONDecoder().decode([TopShelfEntry].self, from: data) else { return [] }
        return entries
    }

    /// Refresh the cache from "continue watching" on this device
    /// (WatchProgress) — the same titles the home Hero shows, newest
    /// first. Backdrops come from TMDb; a title without a backdrop is
    /// kept with no image rather than dropped.
    static func refresh() async {
        let recents = Array(WatchProgress.recents.prefix(maxItems))
        var entries: [TopShelfEntry] = []
        for recent in recents {
            var image: String? = nil
            if let details = try? await TMDB.shared.details(recent.tmdb, kind: recent.isSeries ? .series : .movie) {
                image = TMDBSettings.imageURL(details.backdropPath, size: "w1280")?.absoluteString
                    ?? TMDBSettings.imageURL(details.posterPath, size: "w780")?.absoluteString
            }
            entries.append(TopShelfEntry(id: "tmdb-\(recent.tmdb)", title: recent.title, imageURL: image))
        }
        if let data = try? JSONEncoder().encode(entries) {
            defaults.set(data, forKey: key)
        }
    }
}

// 2026-12-09: the legacy TVTopShelfProvider API is gone from the
// current tvOS SDK; the Top Shelf Extension target provides the shelf.
#if os(tvOS) && AZ_LEGACY_TOPSHELF
import TVServices

/// The tvOS Top Shelf provider: "Continue watching" above the AZ TV
/// icon, in the sectioned style (one row of wide artwork). See the
/// Xcode note at the top of this file — the class alone is not enough;
/// it must live in a Top Shelf Extension target (or the app's provider
/// registration) before tvOS will call it.
final class AZTopShelfProvider: TVTopShelfProvider {
    override var topShelfStyle: TVTopShelfStyle { .sectioned }

    override var topShelfItems: [TVTopShelfItem] {
        TopShelfData.cached().map { entry in
            let item = TVTopShelfItem(identifier: entry.id, title: entry.title)
            item.imageURL = entry.imageURL.flatMap(URL.init(string:))
            item.displayStyle = .sectioned
            return item
        }
    }
}
#endif
