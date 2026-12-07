import Foundation

/// Per-profile data scope (Phase 4).
///
/// Phase 3 left profiles as identity + PIN only: Jellyfin, Trakt, the
/// watch history and favourites were still shared by the whole household.
/// Phase 4 scopes the *local* viewing data and the *account tokens* to
/// the active profile, so switching profile switches all of them:
///
/// Scoped (a different value per profile):
/// - Watch progress / "continue watching" (`WatchProgress`) and the
///   titles hidden from it, channel favourites (`IPTVStore`), and the
///   cache-first home snapshot (`HomeSnapshot`) — namespaced UserDefaults
///   keys, one namespace per profile id.
/// - Trakt token (Keychain, `trakt.token.<profile>`): each profile links
///   its own Trakt account, so Trakt history, watchlist, favourites and
///   scrobbling follow that profile's account, not the household's.
/// - Jellyfin session (Keychain, `jellyfin.session.<profile>`): each
///   profile links its own Jellyfin user, so the server-side watched
///   state and resume rows follow that profile's Jellyfin user.
///
/// Still shared on purpose (household-level, not personal):
/// - the IPTV playlist list itself (one household subscription),
///   the home-row layout, and the app appearance settings.
/// - Top Shelf is derived from the scoped "continue watching", so it
///   follows the active profile automatically.
///
/// Migration (once, ever): the first launch after this update copies
/// the old shared values into the then-current profile's namespace
/// (usually the default "الأساسي" profile) and leaves the legacy keys
/// in place as a backup. A profile created later starts empty, as it
/// should. Nothing is deleted by the migration.
enum ProfileData {
    /// Posted on the main thread whenever the active profile changes.
    /// `TraktService`, `AppStore` and `IPTVStore` observe it and reload
    /// their scoped state; `WatchProgress` and `HomeSnapshot` read the
    /// id below at access time, so they need no observer.
    static let didChange = Notification.Name("AZProfileDidChange")

    /// The profile whose data the scoped stores currently read.
    /// Set by `ProfileStore` (init / switch / add / remove). Nil only
    /// before the first `ProfileStore` exists, in which case the scoped
    /// keys fall back to the legacy shared keys.
    private(set) static var currentId: UUID?

    private static let migrationFlag = "az.profiles.migrated.v1"

    /// Legacy shared UserDefaults keys migrated into the default
    /// profile's namespace on first launch after the update.
    private static let legacyKeys = [
        "watchProgress.v1", "continueHidden.v2",
        "az.channels.favorites.v1", "home.snapshot.v1",
    ]

    /// Namespaced key for a value: "<base>.profile.<uuid>", or the
    /// plain base key when there is no active profile yet.
    static func scopedKey(_ base: String, profile: UUID? = currentId) -> String {
        guard let profile else { return base }
        return "\(base).profile.\(profile.uuidString)"
    }

    /// Makes `id` the active profile, and — once, ever — copies the
    /// legacy shared values into that profile's namespace. Callers
    /// that change the profile post `didChange` themselves after this.
    /// The account tokens (Trakt, Jellyfin) migrate here too, for the
    /// same reason: the migration must run exactly once, in one place.
    /// (It deliberately does NOT live in `scopedSecretKey`: a
    /// per-call migration would resurrect a token the user just
    /// unlinked, by copying the legacy backup back over the empty
    /// scoped key.)
    static func activate(_ id: UUID?, migrateLegacy: Bool = false) {
        currentId = id
        guard migrateLegacy, !UserDefaults.standard.bool(forKey: migrationFlag),
              let id else { return }
        for key in legacyKeys {
            let scoped = scopedKey(key, profile: id)
            if UserDefaults.standard.object(forKey: scoped) == nil,
               let value = UserDefaults.standard.object(forKey: key) {
                UserDefaults.standard.set(value, forKey: scoped)
            }
        }
        for base in legacySecretKeys {
            let scoped = "\(base).\(id.uuidString)"
            if Keychain.get(scoped) == nil, let legacy = Keychain.get(base) {
                Keychain.set(legacy, for: scoped)
            }
        }
        UserDefaults.standard.set(true, forKey: migrationFlag)
    }

    /// Legacy shared Keychain keys migrated into the default
    /// profile's namespace on first launch after the update.
    private static let legacySecretKeys = ["trakt.token", "jellyfin.session"]

    /// The Keychain key for a value under a profile: "<base>.<uuid>",
    /// or the plain base key when there is no active profile yet.
    /// Pure key building — no migration happens here (see `activate`).
    static func scopedSecretKey(_ base: String, profile: UUID? = currentId) -> String {
        profile.map { "\(base).\($0.uuidString)" } ?? base
    }
}
