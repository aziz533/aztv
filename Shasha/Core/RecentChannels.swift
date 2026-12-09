import Foundation

/// Last IPTV channels actually played on this device, newest first
/// (2026-12-08: feeds the "آخر القنوات اللي شفتها" row on the
/// Channels tab and the watch-history section of the TV Dashboard).
///
/// Only real plays are recorded — nothing is invented here, ever.
/// Per profile, like `WatchProgress` (same `ProfileData.scopedKey`),
/// capped at the last 10 so the list stays small. A channel that is
/// no longer in any loaded playlist is simply skipped when the row
/// resolves ids back to live `Channel` values — never rebuilt from
/// stale stored data, so a tap always plays the current stream URL.
enum RecentChannels {
    static let didChange = Notification.Name("AZRecentChannelsChanged")
    static let maxCount = 10

    private static var key: String { ProfileData.scopedKey("recentChannels.v1") }

    private struct Entry: Codable {
        var playedAt: Date
    }

    /// Channel ids, newest play first.
    static var orderedIDs: [String] {
        all.sorted { $0.value.playedAt > $1.value.playedAt }.map(\.key)
    }

    static func record(_ channel: Channel) {
        var entries = all
        entries[channel.id] = Entry(playedAt: Date())
        all = entries
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    private static var all: [String: Entry] {
        get {
            guard let data = UserDefaults.standard.data(forKey: key) else { return [:] }
            return (try? JSONDecoder().decode([String: Entry].self, from: data)) ?? [:]
        }
        set {
            var trimmed = newValue
            if trimmed.count > maxCount {
                let keep = trimmed.sorted { $0.value.playedAt > $1.value.playedAt }.prefix(maxCount).map(\.key)
                trimmed = trimmed.filter { keep.contains($0.key) }
            }
            UserDefaults.standard.set(try? JSONEncoder().encode(trimmed), forKey: key)
        }
    }
}
