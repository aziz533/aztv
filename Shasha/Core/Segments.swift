import Foundation

/// Intro / recap / credits times for one film or episode.
struct MediaSegments: Sendable {
    enum Kind: String, Sendable { case intro, recap, credits, preview }
    struct Segment: Sendable { let kind: Kind; let start: Double; let end: Double? }   // end nil = to the end
    var segments: [Segment] = []

    func active(at time: Double, duration: Double) -> Segment? {
        segments.first { s in
            let end = s.end ?? (duration > 0 ? duration : .greatestFiniteMagnitude)
            return time >= s.start && time < end - 1
        }
    }
}

enum SegmentsService {
    /// Your server's own media segments first, then TheIntroDB (community timestamps by TMDb id).
    static func load(client: JellyfinClient, item: JellyfinItem) async -> MediaSegments? {
        if let server = await client.mediaSegments(itemId: item.id), !server.segments.isEmpty { return server }
        var tmdb = item.tmdbId
        if item.isEpisode, let seriesId = item.seriesId, let series = try? await client.item(seriesId) { tmdb = series.tmdbId }
        guard let tmdb else { return nil }
        var query = "tmdb_id=\(tmdb)"
        if item.isEpisode, let s = item.parentIndexNumber, let e = item.indexNumber { query += "&season=\(s)&episode=\(e)" }
        guard let url = URL(string: "https://api.theintrodb.org/v2/media?\(query)") else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.setValue("AZTV/1.0", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        var result = MediaSegments()
        for kind in [MediaSegments.Kind.recap, .intro, .credits, .preview] {
            for entry in (json[kind.rawValue] as? [[String: Any]]) ?? [] {
                let start = (entry["start_ms"] as? Double ?? (entry["start_ms"] as? Int).map(Double.init) ?? 0) / 1000
                let end = (entry["end_ms"] as? Double ?? (entry["end_ms"] as? Int).map(Double.init)).map { $0 / 1000 }
                result.segments.append(.init(kind: kind, start: start, end: end))
            }
        }
        return result.segments.isEmpty ? nil : result
    }
}

extension JellyfinClient {
    /// Jellyfin 10.10 media segments (Intro / Recap / Outro / Preview), if the server has them.
    func mediaSegments(itemId: String) async -> MediaSegments? {
        struct R: Decodable { struct I: Decodable { let `Type`: String; let StartTicks: Double; let EndTicks: Double? }; let Items: [I] }
        var req = URLRequest(url: url("MediaSegments/\(itemId)", ["api_key": session.token]), timeoutInterval: 6)
        req.setValue("AZTV/1.0", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await Self.api.data(for: req), let r = try? JSONDecoder().decode(R.self, from: data) else { return nil }
        var out = MediaSegments()
        for i in r.Items {
            let kind: MediaSegments.Kind?
            switch i.Type.lowercased() {
            case "intro": kind = .intro
            case "recap": kind = .recap
            case "outro": kind = .credits
            case "preview": kind = .preview
            default: kind = nil
            }
            if let kind { out.segments.append(.init(kind: kind, start: i.StartTicks / 10_000_000, end: i.EndTicks.map { $0 / 10_000_000 })) }
        }
        return out
    }
}


extension JellyfinClient {
    /// TMDb id Trakt should get: the film's own, or the series' for an episode.
    func traktTarget(for item: JellyfinItem) async -> (tmdb: Int?, imdb: String?) {
        if item.isEpisode, let seriesId = item.seriesId, let series = try? await self.item(seriesId) {
            return (series.tmdbId, series.imdbId)
        }
        return (item.tmdbId, item.imdbId)
    }
}
