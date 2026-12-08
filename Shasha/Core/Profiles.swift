import Foundation
import CryptoKit
import Observation

/// One person on a shared TV (Phase 3, from Nuvio's free profiles).
///
/// A profile is an identity + an optional PIN + an optional lock on
/// Settings — and, since Phase 4, the owner of its own viewing data:
/// its Trakt account, its Jellyfin user, its watch history, its
/// continue-watching list and its channel favourites (see
/// `ProfileData`). What is still shared is the household's IPTV
/// playlist list and the home-row layout, not the viewing data.
struct AZProfile: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    /// Palette key for the avatar dot: "red", "cobalt", "yellow", "cream".
    var color: String = "red"
    /// SHA-256 of "<pin>:<profile id>", or nil = no PIN.
    var pinHash: String? = nil
    /// When true and a PIN is set, Settings asks for the PIN first.
    var lockSettings = false

    var hasPIN: Bool { pinHash != nil }

    var palette: Palette {
        switch color {
        case "cobalt": return .cobalt
        case "yellow": return .yellow
        case "cream": return .cream
        default: return .red
        }
    }

    static func hash(pin: String, id: UUID) -> String {
        let data = Data("\(pin):\(id.uuidString)".utf8)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    func verifies(pin: String) -> Bool {
        guard let pinHash else { return true }
        return Self.hash(pin: pin, id: id) == pinHash
    }
}

/// The household's profiles, kept in UserDefaults (names and colours only —
/// the PIN is stored as a hash, never in plain text).
@Observable
@MainActor
final class ProfileStore {
    private(set) var profiles: [AZProfile] = []
    private(set) var currentId: UUID?
    /// Unlocked for this launch only: opening Settings again after a
    /// relaunch asks for the PIN again.
    var settingsUnlocked = false

    private static let profilesKey = "az.profiles.v1"
    private static let currentKey = SettingsKey.activeProfile

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.profilesKey),
           let saved = try? JSONDecoder().decode([AZProfile].self, from: data), !saved.isEmpty {
            profiles = saved
        } else {
            // Fix (دمج إصلاح كلود): the default profile used to be created
            // here with a new random id on EVERY launch and never saved, so
            // the per-profile data (Jellyfin login, Trakt link, continue
            // watching) was written under an id that the next launch no
            // longer knew — it looked as if everything was wiped. Now the
            // default profile is saved right away, and on the first launch
            // after this fix it takes over the id of the newest orphaned
            // profile so the last login is kept; the orphans' watch history
            // is merged into it (see ProfileData.mergeOrphanedData).
            createdDefault = true
            profiles = [AZProfile(id: ProfileData.bestOrphanedProfile() ?? UUID(), name: "الأساسي")]
        }
        if let raw = UserDefaults.standard.string(forKey: Self.currentKey),
           let id = UUID(uuidString: raw), profiles.contains(where: { $0.id == id }) {
            currentId = id
        } else {
            currentId = profiles.first?.id
        }
        // Phase 4: the scoped stores read this id from here on. This
        // runs before AppStore/IPTVStore are created (see ShashaApp),
        // so their first read already uses the right namespace, and
        // the one-time legacy migration happens exactly once here.
        ProfileData.activate(currentId, migrateLegacy: true)
        if createdDefault, let currentId {
            ProfileData.mergeOrphanedData(into: currentId)
            save()
        }
    }

    @ObservationIgnored private var createdDefault = false

    var current: AZProfile? { profiles.first { $0.id == currentId } ?? profiles.first }

    /// Settings is gated only when the current profile has a PIN, asked
    /// for the lock, and has not been unlocked yet this launch.
    var settingsLocked: Bool {
        guard let current, current.hasPIN, current.lockSettings else { return false }
        return !settingsUnlocked
    }

    func save() {
        if let data = try? JSONEncoder().encode(profiles) {
            UserDefaults.standard.set(data, forKey: Self.profilesKey)
        }
        if let currentId {
            UserDefaults.standard.set(currentId.uuidString, forKey: Self.currentKey)
        }
    }

    func add(name: String, color: String, pin: String?) {
        var profile = AZProfile(name: name.trimmingCharacters(in: .whitespacesAndNewlines), color: color)
        if let pin, pin.count >= 4 { profile.pinHash = AZProfile.hash(pin: pin, id: profile.id) }
        guard !profile.name.isEmpty else { return }
        profiles.append(profile)
        currentId = profile.id
        applyCurrent()
        save()
    }

    func update(_ profile: AZProfile) {
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        profiles[index] = profile
        save()
    }

    func remove(_ profile: AZProfile) {
        guard profiles.count > 1 else { return }
        profiles.removeAll { $0.id == profile.id }
        if currentId == profile.id { currentId = profiles.first?.id }
        applyCurrent()
        save()
    }

    func setPIN(_ pin: String?, for profile: AZProfile) {
        var updated = profile
        updated.pinHash = ((pin?.count ?? 0) >= 4) ? AZProfile.hash(pin: pin!, id: profile.id) : nil
        if updated.pinHash == nil { updated.lockSettings = false }
        update(updated)
    }

    func switchTo(_ profile: AZProfile, pin: String? = nil) -> Bool {
        guard profile.verifies(pin: pin ?? "") || !profile.hasPIN else { return false }
        currentId = profile.id
        settingsUnlocked = false
        applyCurrent()
        save()
        return true
    }

    /// Points the scoped stores at the current profile and tells them
    /// to reload. `WatchProgress`/`HomeSnapshot` read the id directly,
    /// so this is what wakes the observing stores (Trakt, Jellyfin
    /// session, channel favourites) after a switch.
    private func applyCurrent() {
        ProfileData.activate(currentId)
        NotificationCenter.default.post(name: ProfileData.didChange, object: nil)
    }
}
