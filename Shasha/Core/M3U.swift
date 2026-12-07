import Foundation
import Observation

struct Channel: Identifiable, Hashable, Sendable {
    let id: String          // unique across playlists
    let name: String
    let logo: URL?
    let group: String
    let url: URL
}

enum M3UParser {
    static let ungrouped = "بدون تصنيف"

    static func parse(_ data: Data, idPrefix: String = "") -> [Channel] {
        let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        return parse(text, idPrefix: idPrefix)
    }

    static func parse(_ text: String, idPrefix: String = "") -> [Channel] {
        var channels: [Channel] = []
        var name: String?
        var logo: URL?
        var group: String?

        text.enumerateLines { rawLine, _ in
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { return }
            if line.hasPrefix("#EXTINF") {
                name = displayName(in: line)
                logo = attribute("tvg-logo", in: line).flatMap { URL(string: $0) }
                group = attribute("group-title", in: line)
                if name?.isEmpty ?? true { name = attribute("tvg-name", in: line) }
            } else if line.hasPrefix("#EXTGRP:") {
                group = String(line.dropFirst("#EXTGRP:".count)).trimmingCharacters(in: .whitespaces)
            } else if !line.hasPrefix("#"), let url = URL(string: line), url.scheme != nil {
                let finalGroup = (group?.isEmpty ?? true) ? ungrouped : group!
                channels.append(Channel(id: "\(idPrefix)\(channels.count)", name: name ?? url.lastPathComponent,
                                        logo: logo, group: finalGroup, url: url))
                name = nil; logo = nil; group = nil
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

    /// Favourite channel ids (Phase 3, feeds the "قنواتي المفضلة" home
    /// row). A channel id is "<playlist UUID>-<stream id>", stable
    /// across launches for the same playlist.
    var favoriteChannelIds: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "az.channels.favorites.v1") ?? [])

    func isFavorite(_ channel: Channel) -> Bool { favoriteChannelIds.contains(channel.id) }

    func toggleFavorite(_ channel: Channel) {
        if favoriteChannelIds.contains(channel.id) {
            favoriteChannelIds.remove(channel.id)
        } else {
            favoriteChannelIds.insert(channel.id)
        }
        UserDefaults.standard.set(Array(favoriteChannelIds), forKey: "az.channels.favorites.v1")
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
    }
}
