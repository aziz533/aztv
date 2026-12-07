import Foundation

/// What the Apple TV home screen shows above the AZ TV icon (Phase 3,
/// from Strand's Top Shelf).
///
/// How it works: `TopShelfData.refresh()` resolves your "continue
/// watching" titles to their backdrops and caches them (title + image
/// URL) in UserDefaults. `AZTopShelfProvider` (tvOS only, below) reads
/// that cache synchronously — the Top Shelf API is synchronous, so it
/// can never wait on the network.
///
/// XCODE STEP STILL NEEDED — read this before testing:
/// tvOS finds the provider only if the app tells it where it is. In
/// current Xcode this means adding a "TV Top Shelf Extension" target to
/// the project, moving this file into that target, and setting the
/// extension point to `com.apple.tv-top-shelf` (the classic route,
/// documented in Apple's "Top Shelf" guide). If Top Shelf stays empty
/// after that, the cached entries below are the first thing to check
/// (`az.topshelf.v1` in UserDefaults) — the provider itself only
/// mirrors the cache, it never fetches. The in-app part (the cache and
/// its refresh) is done and testable on its own: after watching
/// something, relaunch and check the cache holds your titles.
struct TopShelfEntry: Codable {
    var id: String
    var title: String
    var imageURL: String?
}

enum TopShelfData {
    private static let key = "az.topshelf.v1"
    private static let maxItems = 10

    static func cached() -> [TopShelfEntry] {
        guard let data = UserDefaults.standard.data(forKey: key),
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
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

#if os(tvOS)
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
