import Foundation

/// One side of a saved Dual Audio combo (Phase 7): enough to find the
/// channel again after a relaunch — its stable id first, its stream
/// URL as a fallback if the playlist changed.
struct DualAudioChannelRef: Codable, Hashable {
    let id: String
    let name: String
    let group: String
    let url: String
    let logo: String?

    init(channel: Channel) {
        id = channel.id
        name = channel.name
        group = channel.group
        url = channel.url.absoluteString
        logo = channel.logo?.absoluteString
    }

    /// The live channel when it is still in a loaded playlist, else a
    /// channel rebuilt from the saved reference (same id, name, URL).
    /// Nil when the saved URL no longer parses — a corrupt combo
    /// never opens a broken player.
    func resolve(in channels: [Channel]) -> Channel? {
        if let live = channels.first(where: { $0.id == id }) { return live }
        guard let url = URL(string: url) else { return nil }
        return Channel(id: id, name: name, logo: logo.flatMap(URL.init(string:)),
                       group: group, url: url)
    }
}

/// A saved picture+sound pairing (Phase 7): "beIN 1 picture +
/// beIN 2 commentator, sound 1.2 s late, picture muted".
struct DualAudioCombo: Codable, Identifiable, Hashable {
    let id: UUID
    var name: String
    let video: DualAudioChannelRef
    let audio: DualAudioChannelRef
    /// Seconds the sound lags the picture (-5…+5, 0.1 s steps).
    let offset: Double
    /// 0…1 each. Video 0 = the picture channel stays muted.
    let videoVolume: Float
    let audioVolume: Float
    let createdAt: Date

    var detail: String {
        let off: String
        if abs(offset) < 0.05 { off = "متزامنتان" }
        else if offset > 0 { off = "الصوت متأخر \(String(format: "%.1f", offset)) ث" }
        else { off = "الصورة متأخرة \(String(format: "%.1f", -offset)) ث" }
        let vv = videoVolume <= 0 ? "الصورة مكتومة" : "صوت الصورة \(Int((videoVolume * 100).rounded()))٪"
        return "صوت المعلق \(Int((audioVolume * 100).rounded()))٪ · \(vv) · \(off)"
    }
}

/// Saved Dual Audio combos, one list per profile (Phase 4 pattern:
/// `ProfileData.scopedKey`, reloaded when the profile changes).
@Observable
@MainActor
final class DualAudioComboStore {
    static let shared = DualAudioComboStore()

    private(set) var combos: [DualAudioCombo] = []

    private static var key: String { ProfileData.scopedKey("az.dualAudio.combos.v1") }

    private init() {
        load()
        NotificationCenter.default.addObserver(forName: ProfileData.didChange, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.load() }
        }
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: Self.key),
              let saved = try? JSONDecoder().decode([DualAudioCombo].self, from: data) else {
            combos = []
            return
        }
        combos = saved.sorted { $0.createdAt > $1.createdAt }
    }

    private func persist() {
        UserDefaults.standard.set(try? JSONEncoder().encode(combos), forKey: Self.key)
    }

    @discardableResult
    func save(name: String, video: Channel, audio: Channel,
              offset: Double, videoVolume: Float, audioVolume: Float) -> DualAudioCombo {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let combo = DualAudioCombo(
            id: UUID(),
            name: clean.isEmpty ? "\(video.name) + \(audio.name)" : clean,
            video: DualAudioChannelRef(channel: video),
            audio: DualAudioChannelRef(channel: audio),
            offset: offset, videoVolume: videoVolume, audioVolume: audioVolume,
            createdAt: Date())
        combos.insert(combo, at: 0)
        persist()
        return combo
    }

    func delete(_ combo: DualAudioCombo) {
        combos.removeAll { $0.id == combo.id }
        persist()
    }

    /// Both channels of a combo, looked up in the loaded playlists
    /// (or rebuilt from the saved references). Nil when a saved URL
    /// no longer parses — a corrupt combo never opens a broken player.
    func resolve(_ combo: DualAudioCombo, in channels: [Channel]) -> (video: Channel, audio: Channel)? {
        guard let video = combo.video.resolve(in: channels),
              let audio = combo.audio.resolve(in: channels) else { return nil }
        return (video, audio)
    }
}
