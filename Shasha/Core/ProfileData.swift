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

    // MARK: - Rescue of orphaned profile data (دمج إصلاح كلود)
    //
    // Until this fix the default profile got a fresh random id on every
    // launch and was never saved, so each launch left its Jellyfin login,
    // Trakt token and watch history under an id nobody used again. These
    // helpers run once — only when no profile list was ever saved — to
    // bring that data back under the (now saved) default profile.

    private static let profileMarker = ".profile."

    /// Profile ids that own scoped data on this device.
    private static func orphanedIds() -> Set<UUID> {
        var ids = Set<UUID>()
        for key in UserDefaults.standard.dictionaryRepresentation().keys {
            guard let r = key.range(of: profileMarker) else { continue }
            if let id = UUID(uuidString: String(key[r.upperBound...])) { ids.insert(id) }
        }
        for key in Keychain.allKeys() {
            for base in legacySecretKeys where key.hasPrefix(base + ".") {
                if let id = UUID(uuidString: String(key.dropFirst(base.count + 1))) { ids.insert(id) }
            }
        }
        return ids
    }

    /// When the Trakt token expires (later = linked more recently).
    private static func traktExpiry(_ id: UUID) -> Date? {
        guard let json = Keychain.get("trakt.token.\(id.uuidString)"),
              let obj = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] else { return nil }
        if let s = obj["expiresAt"] as? String { return ISO8601DateFormatter().date(from: s) }
        if let n = obj["expiresAt"] as? Double { return Date(timeIntervalSinceReferenceDate: n) }
        return nil
    }

    private static func newestTrakt(_ ids: Set<UUID>) -> UUID? {
        ids.compactMap { id in traktExpiry(id).map { (id, $0) } }.max { $0.1 < $1.1 }?.0
    }

    /// The orphaned profile most worth keeping: the one with the most
    /// recently linked Trakt account, else one with a Jellyfin login,
    /// else one with watch history. Nil on a fresh install.
    static func bestOrphanedProfile() -> UUID? {
        let ids = orphanedIds()
        if let id = newestTrakt(ids) { return id }
        if let id = ids.first(where: { Keychain.get("jellyfin.session.\($0.uuidString)") != nil }) { return id }
        return ids.first { UserDefaults.standard.data(forKey: scopedKey("watchProgress.v1", profile: $0)) != nil }
    }

    /// Copies what the orphaned profiles hold into `target`: missing
    /// Trakt / Jellyfin logins (newest Trakt first), the union of their
    /// watch history (newest position per title, legacy shared history
    /// included), hidden titles and channel favourites. Nothing is deleted.
    static func mergeOrphanedData(into target: UUID) {
        let others = orphanedIds().subtracting([target])
        guard !others.isEmpty else { return }
        let d = UserDefaults.standard

        // Account logins: only fill what the target lacks.
        let traktKey = scopedSecretKey("trakt.token", profile: target)
        if Keychain.get(traktKey) == nil, let src = newestTrakt(others),
           let token = Keychain.get(scopedSecretKey("trakt.token", profile: src)) {
            Keychain.set(token, for: traktKey)
        }
        let jfKey = scopedSecretKey("jellyfin.session", profile: target)
        if Keychain.get(jfKey) == nil,
           let session = others.lazy.compactMap({ Keychain.get(scopedSecretKey("jellyfin.session", profile: $0)) }).first
            ?? Keychain.get("jellyfin.session") {
            Keychain.set(session, for: jfKey)
        }

        // Watch history: newest entry per title wins.
        func progress(_ key: String) -> [String: [String: Any]] {
            guard let data = d.data(forKey: key),
                  let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: [String: Any]] else { return [:] }
            return obj
        }
        let progressKey = scopedKey("watchProgress.v1", profile: target)
        var merged = progress(progressKey)
        for key in others.map({ scopedKey("watchProgress.v1", profile: $0) }) + ["watchProgress.v1"] {
            for (item, entry) in progress(key) {
                let new = entry["updated"] as? Double ?? 0
                let old = merged[item]?["updated"] as? Double ?? -Double.infinity
                if new > old { merged[item] = entry }
            }
        }
        if !merged.isEmpty, let data = try? JSONSerialization.data(withJSONObject: merged) {
            d.set(data, forKey: progressKey)
        }

        // Hidden titles (later date wins) and channel favourites (union).
        let hiddenKey = scopedKey("continueHidden.v2", profile: target)
        var hidden = (d.dictionary(forKey: hiddenKey) as? [String: Date]) ?? [:]
        for id in others {
            for (k, v) in (d.dictionary(forKey: scopedKey("continueHidden.v2", profile: id)) as? [String: Date]) ?? [:] {
                if hidden[k].map({ v > $0 }) ?? true { hidden[k] = v }
            }
        }
        if !hidden.isEmpty { d.set(hidden, forKey: hiddenKey) }

        let favKey = scopedKey("az.channels.favorites.v1", profile: target)
        var favs = Set(d.stringArray(forKey: favKey) ?? [])
        for id in others { favs.formUnion(d.stringArray(forKey: scopedKey("az.channels.favorites.v1", profile: id)) ?? []) }
        if !favs.isEmpty { d.set(Array(favs), forKey: favKey) }
    }
}
