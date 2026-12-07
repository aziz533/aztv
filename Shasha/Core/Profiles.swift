import Foundation
import CryptoKit
import Observation

/// One person on a shared TV (Phase 3, from Nuvio's free profiles).
///
/// A profile is an identity + an optional PIN + an optional lock on
/// Settings. It is NOT a separate account: Jellyfin, Trakt and the
/// watch history are still the household's shared server data in this
/// version (those stores are app-wide singletons), so a profile does not
/// hide what another profile watched. What it does give you, honestly:
/// a name and colour on "My Space", a PIN gate before Settings can be
/// changed, and a switcher on the shared TV. Full per-profile isolation
/// (separate Trakt/progress) needs those singletons to become
/// per-profile, which is a Phase 4 job — see SHASHA-CHANGES.md.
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
            profiles = [AZProfile(name: "الأساسي")]
        }
        if let raw = UserDefaults.standard.string(forKey: Self.currentKey),
           let id = UUID(uuidString: raw), profiles.contains(where: { $0.id == id }) {
            currentId = id
        } else {
            currentId = profiles.first?.id
        }
    }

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
        save()
        return true
    }
}
