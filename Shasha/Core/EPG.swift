import Foundation

/// Where a guide comes from (Phase 4): Xtream's short EPG, or the
/// XMLTV file a plain M3U playlist points to (`x-tvg-url`). The views
/// only ever see this enum, so Now/Next, the guide grid and the search
/// behave the same for both — only the data source and the catch-up
/// rule differ. A playlist with neither is not a source at all: the
/// guide UI stays hidden for it, exactly as before.
enum EPGSource {
    case xtream(XtreamAccount)
    case xmltv(playlistId: UUID, url: URL)

    /// Xtream's short EPG covers today only; an XMLTV file usually
    /// covers several days, so "tomorrow" is a real day there.
    var coversOnlyToday: Bool {
        if case .xtream = self { return true }
        return false
    }

    /// Programmes for one channel.
    func programs(channel: Channel) async -> [EPGProgram] {
        switch self {
        case .xtream(let account):
            return await EPGService.shared.programs(account: account, channel: channel)
        case .xmltv(_, let url):
            return await XMLTVService.shared.programs(url: url, channel: channel)
        }
    }

    /// The programme on now, plus the next one, for a channel.
    func nowNext(channel: Channel) async -> (now: EPGProgram?, next: EPGProgram?) {
        let list = await programs(channel: channel)
        let now = list.first { $0.isNow }
        let next = list.filter { $0.start >= Date() }.min(by: { $0.start < $1.start })
        return (now, next)
    }

    /// Search programme titles AND descriptions across channels.
    func search(channels: [Channel], query: String) async -> [(channel: Channel, program: EPGProgram)] {
        switch self {
        case .xtream(let account):
            return await EPGService.shared.search(account: account, channels: channels, query: query)
        case .xmltv(_, let url):
            return await XMLTVService.shared.search(url: url, channels: channels, query: query)
        }
    }

    /// "From the beginning" URL for a programme that has started, or
    /// nil when this provider gives no archive — the button simply
    /// does not appear then, and the guide footer says so plainly.
    /// - Xtream: timeshift with `utc=<start>` (works on panels that
    ///   keep an archive; panels without one play live instead).
    /// - XMLTV / M3U: only when the playlist entry carries a
    ///   `catchup-source` template; `{utc}` is the programme start
    ///   (unix), `{lutc}` is now, `{Y}{m}{d}{H}{M}{S}` are the start's
    ///   UTC date parts. No template = no archive info = no button.
    func catchupURL(channel: Channel, program: EPGProgram) -> URL? {
        guard program.start <= Date() else { return nil }
        switch self {
        case .xtream:
            return EPGService.catchupURL(channel: channel, program: program)
        case .xmltv:
            guard let template = channel.catchupSource, !template.isEmpty else { return nil }
            let start = Int(program.start.timeIntervalSince1970)
            var url = template
                .replacingOccurrences(of: "{utc}", with: String(start))
                .replacingOccurrences(of: "{lutc}", with: String(Int(Date().timeIntervalSince1970)))
            let parts = Calendar.current.dateComponents(in: TimeZone(secondsFromGMT: 0) ?? .current, from: program.start)
            let values: [String: String] = [
                "{Y}": String(format: "%04d", parts.year ?? 0),
                "{m}": String(format: "%02d", parts.month ?? 0),
                "{d}": String(format: "%02d", parts.day ?? 0),
                "{H}": String(format: "%02d", parts.hour ?? 0),
                "{M}": String(format: "%02d", parts.minute ?? 0),
                "{S}": String(format: "%02d", parts.second ?? 0),
            ]
            for (key, value) in values { url = url.replacingOccurrences(of: key, with: value) }
            return URL(string: url)
        }
    }

    /// The honest footer under the guide, per source.
    var guideNote: String {
        switch self {
        case .xtream:
            return "«من البداية» يعمل إن كان مزودك يدعم الأرشيف (Timeshift)؛ وإلا يبدأ البث المباشر من اللحظة الحالية."
        case .xmltv:
            return "الدليل من ملف XMLTV الذي تشير إليه قائمتك. «من البداية» يظهر فقط للقنوات التي تحمل قالب أرشيف (catchup-source) في القائمة؛ بقية القنوات بلا أرشيف معروف، فالدليل للعرض فقط."
        }
    }
}

/// One programme in the TV guide (Phase 3, from Strand's real EPG).
struct EPGProgram: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let description: String?
    let start: Date
    let end: Date

    var isNow: Bool { start <= Date() && Date() < end }
    var isPast: Bool { end <= Date() }
    /// 0…1 through the programme, for the progress bar.
    var progress: Double {
        guard end > start else { return 0 }
        return min(1, max(0, Date().timeIntervalSince(start) / end.timeIntervalSince(start)))
    }
    var timeRange: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ar")
        f.dateFormat = "h:mm a"
        return "\(f.string(from: start)) – \(f.string(from: end))"
    }
}

/// The TV guide, built only from what the provider already offers.
///
/// Data source: Xtream's `get_short_epg` (`player_api.php?action=
/// get_short_epg&stream_id=…`), which returns the current day's listings
/// for one channel — and, since Phase 4, the XMLTV file a plain M3U
/// list points to (`x-tvg-url`), fetched by `XMLTVService`. A list
/// with neither simply shows no guide UI instead of an error — see
/// `EPGGuideView` and `EPGSource`.
///
/// Rules that keep this cheap and polite:
/// - one channel at a time, on demand (never the whole playlist at once);
/// - 15-minute in-memory cache per channel, so scrolling back and forth
///   does not re-hit the panel;
/// - failures are silent (empty list): the UI falls back to "no guide",
///   never to a hard error screen.
@MainActor
final class EPGService {
    static let shared = EPGService()

    private struct Cached { let programs: [EPGProgram]; let fetched: Date }
    private var cache: [String: Cached] = [:]
    private static let cacheLifetime: TimeInterval = 15 * 60

    /// Xtream numeric stream id for a channel. Channel ids are
    /// "<playlist UUID>-<stream id>", so the part after the last dash is
    /// the stream id. M3U channels have a numeric index instead, which is
    /// not a stream id — callers must only call this for Xtream accounts.
    static func streamId(of channel: Channel) -> String? {
        guard let last = channel.id.split(separator: "-").last,
              last.allSatisfy(\.isNumber) else { return nil }
        return String(last)
    }

    /// Programmes for one channel (today's listings from the panel).
    func programs(account: XtreamAccount, channel: Channel) async -> [EPGProgram] {
        guard let streamId = Self.streamId(of: channel) else { return [] }
        if let hit = cache[channel.id], Date().timeIntervalSince(hit.fetched) < Self.cacheLifetime {
            return hit.programs
        }
        let list = await fetchShortEPG(account: account, streamId: streamId)
        cache[channel.id] = Cached(programs: list, fetched: Date())
        return list
    }

    /// Search programme titles AND descriptions across channels (Strand's
    /// guide search). Fetches the guide for up to `limit` channels in
    /// parallel; channels without a guide are skipped silently.
    func search(account: XtreamAccount, channels: [Channel], query: String) async -> [(channel: Channel, program: EPGProgram)] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard term.count >= 2 else { return [] }
        var hits: [(channel: Channel, program: EPGProgram)] = []
        await withTaskGroup(of: [(Channel, EPGProgram)].self) { group in
            for channel in channels.prefix(40) {
                group.addTask {
                    let list = await self.programs(account: account, channel: channel)
                    return list.filter {
                        $0.title.localizedCaseInsensitiveContains(term)
                            || ($0.description?.localizedCaseInsensitiveContains(term) ?? false)
                    }.map { (channel, $0) }
                }
            }
            for await found in group { hits += found.map { (channel: $0.0, program: $0.1) } }
        }
        return hits.sorted { $0.program.start < $1.program.start }
    }

    /// Catch-up / Start Over URL for a programme that has already started.
    /// Many Xtream panels support timeshift by adding `utc=<start>` to the
    /// live URL; panels without an archive simply play the live stream
    /// instead, so callers must say so in the UI ("إن دعم مزودك الأرشيف").
    /// Returns nil when the programme has not started yet.
    nonisolated static func catchupURL(channel: Channel, program: EPGProgram) -> URL? {
        guard program.start <= Date() else { return nil }
        guard var parts = URLComponents(url: channel.url, resolvingAgainstBaseURL: false) else { return nil }
        var items = parts.queryItems ?? []
        items.removeAll { $0.name == "utc" || $0.name == "lutc" }
        items.append(URLQueryItem(name: "utc", value: String(Int(program.start.timeIntervalSince1970))))
        items.append(URLQueryItem(name: "lutc", value: String(Int(Date().timeIntervalSince1970))))
        parts.queryItems = items
        return parts.url
    }

    // MARK: - Xtream short EPG

    private func fetchShortEPG(account: XtreamAccount, streamId: String) async -> [EPGProgram] {
        struct Listing: Decodable {
            let title: String?
            let description: String?
            let start_timestamp: FlexString?
            let stop_timestamp: FlexString?
            let start: String?
            let end: String?
        }
        struct Response: Decodable { let epg_listings: [Listing]? }
        guard let data = try? await XtreamClient.fetchPublic(
            XtreamClient.apiURLPublic(account, ["action": "get_short_epg", "stream_id": streamId])),
              let response = try? JSONDecoder().decode(Response.self, from: data) else { return [] }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return (response.epg_listings ?? []).compactMap { item -> EPGProgram? in
            let start: Date?
            let end: Date?
            if let s = item.start_timestamp?.value.flatMap({ TimeInterval($0) }),
               let e = item.stop_timestamp?.value.flatMap({ TimeInterval($0) }) {
                start = Date(timeIntervalSince1970: s)
                end = Date(timeIntervalSince1970: e)
            } else {
                start = item.start.flatMap { formatter.date(from: $0) }
                end = item.end.flatMap { formatter.date(from: $0) }
            }
            guard let start, let end, end > start else { return nil }
            // Xtream base64-encodes EPG titles and descriptions. Decode
            // only when the text round-trips through base64 — a plain
            // title that merely looks like base64 must stay untouched.
            let title = Self.decodeEPGText(item.title) ?? ""
            guard !title.isEmpty else { return nil }
            return EPGProgram(id: "\(streamId)-\(Int(start.timeIntervalSince1970))",
                              title: title,
                              description: Self.decodeEPGText(item.description),
                              start: start, end: end)
        }
        .sorted { $0.start < $1.start }
    }

    /// Base64 → text, only when the round-trip proves it really was
    /// base64 (otherwise the raw text is returned unchanged).
    private static func decodeEPGText(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        guard let data = Data(base64Encoded: cleaned),
              let decoded = String(data: data, encoding: .utf8),
              !decoded.isEmpty, decoded != cleaned,
              Data(decoded.utf8).base64EncodedString()
                .replacingOccurrences(of: "=", with: "") ==
                cleaned.replacingOccurrences(of: "=", with: "") else {
            return cleaned
        }
        return decoded
    }
}
