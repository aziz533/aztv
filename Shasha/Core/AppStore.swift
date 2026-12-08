import Foundation
import Observation
import Security

struct JellyfinSession: Codable, Hashable {
    var server: URL
    var userId: String
    var userName: String
    var token: String
}

/// An IPTV source: either an M3U link, or an Xtream Codes account (`url` = server address).
struct Playlist: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var url: URL
    var xtreamUser: String?
    var expiresAt: Date?

    var isXtream: Bool { xtreamUser != nil }

    /// Xtream password lives in the Keychain, never in plain settings.
    var xtreamAccount: XtreamAccount? {
        guard let user = xtreamUser, let password = Keychain.get(Self.passwordKey(id)) else { return nil }
        return XtreamAccount(server: url, username: user, password: password)
    }

    static func passwordKey(_ id: UUID) -> String { "xtream.password.\(id.uuidString)" }
}

/// Persistent app settings: the Jellyfin login (kept in the Keychain) and IPTV playlists.
///
/// Phase 4: the Jellyfin session is per profile (Keychain key
/// `jellyfin.session.<profile>`), so each profile signs in as its own
/// Jellyfin user and the server-side watched state / resume rows follow
/// that user. Two profiles signed in as the *same* Jellyfin user still
/// share the server-side state — that sharing lives on the server, not
/// in this app, and only a different Jellyfin user separates it. The
/// legacy shared session is migrated into the current profile once, on
/// update. The IPTV playlist list stays household-shared on purpose.
@Observable
@MainActor
final class AppStore {
    private(set) var session: JellyfinSession?
    private(set) var playlists: [Playlist] = []

    private static let sessionKey = "jellyfin.session"
    private static let playlistsKey = "iptv.playlists"

    /// The Keychain key for the current profile's Jellyfin session
    /// (migrating the legacy shared session into it once, if needed).
    private static func scopedSessionKey(for profile: UUID? = ProfileData.currentId) -> String {
        ProfileData.scopedSecretKey(sessionKey, profile: profile)
    }

    init() {
        if let json = Keychain.get(Self.scopedSessionKey()), let data = json.data(using: .utf8) {
            session = try? JSONDecoder().decode(JellyfinSession.self, from: data)
        }
        if let data = UserDefaults.standard.data(forKey: Self.playlistsKey) {
            playlists = (try? JSONDecoder().decode([Playlist].self, from: data)) ?? []
        }
        // Phase 4: switching profile swaps the Jellyfin login — the
        // views that build their client from `store.session` rebuild
        // against the new profile's session (or show the login when
        // that profile has not signed in yet).
        NotificationCenter.default.addObserver(forName: ProfileData.didChange, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let json = Keychain.get(Self.scopedSessionKey()), let data = json.data(using: .utf8) {
                    session = try? JSONDecoder().decode(JellyfinSession.self, from: data)
                } else {
                    session = nil
                }
            }
        }
    }

    func setSession(_ newValue: JellyfinSession?) {
        session = newValue
        let json = newValue
            .flatMap { try? JSONEncoder().encode($0) }
            .flatMap { String(data: $0, encoding: .utf8) }
        Keychain.set(json, for: Self.scopedSessionKey())
    }

    func addPlaylist(name: String, url: URL) {
        playlists.append(Playlist(name: name, url: url))
        savePlaylists()
    }

    func addXtream(name: String, account: XtreamAccount, expiresAt: Date?) {
        let playlist = Playlist(name: name, url: account.server, xtreamUser: account.username, expiresAt: expiresAt)
        Keychain.set(account.password, for: Playlist.passwordKey(playlist.id))
        playlists.append(playlist)
        savePlaylists()
    }

    /// Adds a shared Xtream playlist that has no password yet (imported
    /// from a share code). Kept separate from `addXtream` on purpose:
    /// that one always sets a password in the Keychain.
    func importSharedPlaylist(_ playlist: Playlist) {
        playlists.append(playlist)
        savePlaylists()
    }

    func removePlaylist(_ playlist: Playlist) {
        if playlist.isXtream { Keychain.set(nil, for: Playlist.passwordKey(playlist.id)) }
        playlists.removeAll { $0.id == playlist.id }
        savePlaylists()
    }

    private func savePlaylists() {
        if let data = try? JSONEncoder().encode(playlists) {
            UserDefaults.standard.set(data, forKey: Self.playlistsKey)
        }
    }
}

#if os(macOS)
/// On Mac, a locally built (unsigned) app gets a Keychain password prompt after every rebuild,
/// which blocks launch. Secrets are kept instead in a file only this user account can read (0600).
enum Keychain {
    private static let fileURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AZ TV", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        return dir.appendingPathComponent("secrets.json")
    }()

    private static func load() -> [String: String] {
        guard let data = try? Data(contentsOf: fileURL) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    }

    static func set(_ value: String?, for key: String) {
        var all = load()
        all[key] = value
        guard let data = try? JSONEncoder().encode(all) else { return }
        try? data.write(to: fileURL, options: [.atomic, .completeFileProtection])
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }

    static func get(_ key: String) -> String? { load()[key] }

    /// Every stored key (used once to rescue orphaned profile logins).
    static func allKeys() -> [String] { Array(load().keys) }
}
#else
enum Keychain {
    private static func baseQuery(_ key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "shasha",
            kSecAttrAccount as String: key,
        ]
    }

    static func set(_ value: String?, for key: String) {
        SecItemDelete(baseQuery(key) as CFDictionary)
        guard let value, let data = value.data(using: .utf8) else { return }
        var query = baseQuery(key)
        query[kSecValueData as String] = data
        SecItemAdd(query as CFDictionary, nil)
    }

    static func get(_ key: String) -> String? {
        var query = baseQuery(key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Every stored key (used once to rescue orphaned profile logins).
    static func allKeys() -> [String] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "shasha",
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll,
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let items = result as? [[String: Any]] else { return [] }
        return items.compactMap { $0[kSecAttrAccount as String] as? String }
    }
}
#endif
