import Foundation
import Observation

struct Channel: Identifiable, Hashable, Sendable {
    let id: String          // unique across playlists
    let name: String
    let logo: URL?
    let group: String
    let url: URL
    /// XMLTV channel id from the playlist's `tvg-id` (nil for Xtream
    /// channels, which use the short EPG instead). Phase 4.
    var tvgId: String? = nil
    /// Catch-up template from the playlist's `catchup-source`
    /// (e.g. "...?utc={utc}&lutc={lutc}"); nil = no archive info.
    /// Phase 4: only channels that carry this get a "from the
    /// beginning" button — the rest honestly get none.
    var catchupSource: String? = nil
}

enum M3UParser {
    static let ungrouped = "بدون تصنيف"

    /// The XMLTV guide a playlist points to: the `#EXTM3U` header's
    /// `x-tvg-url` (or plain `tvg-url`) attribute. Nil = the playlist
    /// carries no guide, so the guide UI stays hidden (Phase 4).
    static func guideURL(in text: String) -> URL? {
        // The header is always the first line; do not split a
        // multi-megabyte playlist just to find it.
        let firstLine = text.prefix(while: { $0 != "\n" && $0 != "\r" })
        let line = String(firstLine).trimmingCharacters(in: .whitespacesAndNewlines)
        guard line.hasPrefix("#EXTM3U") else { return nil }
        let raw = attribute("x-tvg-url", in: line) ?? attribute("tvg-url", in: line)
        guard let raw, let url = URL(string: raw), url.scheme != nil else { return nil }
        return url
    }

    static func parse(_ data: Data, idPrefix: String = "") -> [Channel] {
        let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        return parse(text, idPrefix: idPrefix)
    }

    static func parse(_ text: String, idPrefix: String = "") -> [Channel] {
        var channels: [Channel] = []
        var name: String?
        var logo: URL?
        var group: String?
        var tvgId: String?
        var catchupSource: String?

        text.enumerateLines { rawLine, _ in
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { return }
            if line.hasPrefix("#EXTINF") {
                name = displayName(in: line)
                logo = attribute("tvg-logo", in: line).flatMap { URL(string: $0) }
                group = attribute("group-title", in: line)
                tvgId = attribute("tvg-id", in: line)
                catchupSource = attribute("catchup-source", in: line)
                if name?.isEmpty ?? true { name = attribute("tvg-name", in: line) }
            } else if line.hasPrefix("#EXTGRP:") {
                group = String(line.dropFirst("#EXTGRP:".count)).trimmingCharacters(in: .whitespaces)
            } else if !line.hasPrefix("#"), let url = URL(string: line), url.scheme != nil {
                let finalGroup = (group?.isEmpty ?? true) ? ungrouped : group!
                channels.append(Channel(id: "\(idPrefix)\(channels.count)", name: name ?? url.lastPathComponent,
                                        logo: logo, group: finalGroup, url: url,
                                        tvgId: tvgId, catchupSource: catchupSource))
                name = nil; logo = nil; group = nil; tvgId = nil; catchupSource = nil
            }
        }
        return channels
    }

    /// The title is whatever follows the first comma that is not inside a quoted attribute.
    private static func displayName(in line: String) -> String? {
        var inQuotes = false
        for index in line.indices {
            let ch = line[index]
            if ch == "\"" { inQuotes.toggle() }
            else if ch == ",", !inQuotes {
                return String(line[line.index(after: index)...]).trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }

    private static func attribute(_ key: String, in line: String) -> String? {
        guard let start = line.range(of: "\(key)=\"") else { return nil }
        let rest = line[start.upperBound...]
        guard let end = rest.firstIndex(of: "\"") else { return nil }
        let value = rest[..<end].trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : value
    }
}

/// A request to show picture from one channel and sound from another.
struct DualRequest: Identifiable {
    let id = UUID()
    let video: Channel
    let audio: Channel
    /// Phase 7: a saved combo replays its sync offset and volumes.
    /// Seconds the sound lags the picture (-5…+5).
    let offset: Double
    /// 0…1. Video 0 = the picture channel stays muted (the default).
    let videoVolume: Float
    let audioVolume: Float

    init(video: Channel, audio: Channel, offset: Double = 0,
         videoVolume: Float = 0, audioVolume: Float = 1) {
        self.video = video
        self.audio = audio
        self.offset = offset
        self.videoVolume = videoVolume
        self.audioVolume = audioVolume
    }
}

/// A request to show up to 4 channels at once (Phase 3 Multiview, from
/// Strand / Harbor / Nuvio). Presented by ShashaApp like `dual`.
struct MultiRequest: Identifiable {
    let id = UUID()
    var channels: [Channel]
}

/// Downloads and caches parsed playlists, and holds the "mix channels" flow state.
@Observable
@MainActor
final class IPTVStore {
    private(set) var channels: [UUID: [Channel]] = [:]
    private(set) var groups: [UUID: [String]] = [:]
    private(set) var byGroup: [UUID: [String: [Channel]]] = [:]
    private(set) var loading: Set<UUID> = []
    private(set) var errors: [UUID: String] = [:]

    /// Video channel waiting for the user to pick an audio channel.
    var audioPickerFor: Channel?
    /// Active mixed playback.
    var dual: DualRequest?
    /// Active multiview (up to 4 channels). Nil = not open.
    var multi: MultiRequest?

    /// The XMLTV guide URL each plain-M3U playlist points to (its
    /// `#EXTM3U x-tvg-url`), if any. Xtream playlists are not here —
    /// they use the short EPG. Phase 4.
    private(set) var xmltvURLs: [UUID: URL] = [:]

    /// Favourite channel ids (Phase 3, feeds the "قنواتي المفضلة" home
    /// row). A channel id is "<playlist UUID>-<stream id>", stable
    /// across launches for the same playlist.
    /// Phase 4: per profile — each profile keeps its own favourites.
    var favoriteChannelIds: Set<String> = []

    private static var favoritesKey: String { ProfileData.scopedKey("az.channels.favorites.v1") }

    private func loadFavorites() {
        favoriteChannelIds = Set(UserDefaults.standard.stringArray(forKey: Self.favoritesKey) ?? [])
    }

    init() {
        loadFavorites()
        // Phase 4: switching profile swaps the favourites set.
        NotificationCenter.default.addObserver(forName: ProfileData.didChange, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.loadFavorites() }
        }
    }

    func isFavorite(_ channel: Channel) -> Bool { favoriteChannelIds.contains(channel.id) }

    func toggleFavorite(_ channel: Channel) {
        if favoriteChannelIds.contains(channel.id) {
            favoriteChannelIds.remove(channel.id)
        } else {
            favoriteChannelIds.insert(channel.id)
        }
        UserDefaults.standard.set(Array(favoriteChannelIds), forKey: Self.favoritesKey)
    }

    var allChannels: [Channel] { channels.values.flatMap { $0 } }

    func load(_ playlist: Playlist, force: Bool = false) async {
        if !force && channels[playlist.id] != nil { return }
        if loading.contains(playlist.id) { return }
        loading.insert(playlist.id)
        defer { loading.remove(playlist.id) }
        do {
            let prefix = playlist.id.uuidString + "-"
            let source: [Channel]?
            let data: Data?
            if playlist.isXtream {
                guard let account = playlist.xtreamAccount else { throw XtreamError.unauthorized }
                source = try await XtreamClient.liveChannels(account, idPrefix: prefix)
                data = nil
            } else {
                let (body, response) = try await URLSession.shared.data(from: playlist.url)
                if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                    throw URLError(.badServerResponse)
                }
                // Phase 4: a plain M3U list may point at its XMLTV
                // guide in the header — remember it for the guide UI.
                let text = String(data: body, encoding: .utf8) ?? String(decoding: body, as: UTF8.self)
                xmltvURLs[playlist.id] = M3UParser.guideURL(in: text)
                source = nil
                data = body
            }
            // Parsing and grouping happen off the main thread so the UI never stutters.
            let (parsed, order, grouped) = await Task.detached(priority: .userInitiated) {
                let parsed = source ?? M3UParser.parse(data ?? Data(), idPrefix: prefix)
                var order: [String] = []
                var grouped: [String: [Channel]] = [:]
                for channel in parsed {
                    if grouped[channel.group] == nil { order.append(channel.group) }
                    grouped[channel.group, default: []].append(channel)
                }
                return (parsed, order, grouped)
            }.value
            if parsed.isEmpty {
                errors[playlist.id] = playlist.isXtream
                    ? "لا توجد قنوات مباشرة في هذا الحساب."
                    : "القائمة فارغة أو ليست بصيغة M3U."
                return
            }
            groups[playlist.id] = order
            byGroup[playlist.id] = grouped
            channels[playlist.id] = parsed
            errors[playlist.id] = nil
        } catch let error as XtreamError {
            errors[playlist.id] = error.localizedDescription
        } catch {
            errors[playlist.id] = "تعذّر تحميل القنوات: \(error.localizedDescription)"
        }
    }

    func forget(_ playlist: Playlist) {
        channels[playlist.id] = nil
        groups[playlist.id] = nil
        byGroup[playlist.id] = nil
        errors[playlist.id] = nil
        xmltvURLs[playlist.id] = nil
    }
}
