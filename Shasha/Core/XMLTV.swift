import Foundation
#if canImport(Compression)
import Compression
#endif

/// The XMLTV guide for plain M3U playlists (Phase 4, from Strand's
/// real EPG — the same Now/Next, guide grid and description search
/// Xtream lists already had, now fed by the `x-tvg-url` file the
/// playlist points to).
///
/// How it works: the playlist's `#EXTM3U x-tvg-url` names one XMLTV
/// file (plain `.xml`, or `.xml.gz` — gunzipped here with the
/// Compression framework, no new dependency). The file is fetched
/// once and cached in memory for 6 hours, parsed with Foundation's
/// streaming `XMLParser` (the whole file is never held as a DOM), and
/// only programmes from yesterday through 4 days ahead are kept —
/// that is the window the guide UI can show (today / tomorrow / the
/// day after), so a multi-megabyte guide does not sit in memory whole.
///
/// Matching a channel: the playlist's `tvg-id` first; if a channel
/// has none, its display name is matched against the guide's
/// `<display-name>` (case-insensitive). A channel that matches
/// neither simply has no guide — the UI hides the guide for it, it
/// never errors.
///
/// Limits, honestly: this is a *guide* only. Whether the provider
/// also keeps an archive is a separate fact the XMLTV file does not
/// carry — "from the beginning" appears only for channels whose
/// playlist entry carries a `catchup-source` template (see
/// `EPGSource.catchupURL`). And a playlist with no `x-tvg-url` still
/// has no guide at all; the guide UI stays hidden for it, exactly
/// as before.
actor XMLTVService {
    static let shared = XMLTVService()

    private struct CachedGuide {
        let byId: [String: [EPGProgram]]
        let byName: [String: [EPGProgram]]
        let fetched: Date
    }
    private var cache: [URL: CachedGuide] = [:]
    private static let cacheLifetime: TimeInterval = 6 * 3600

    /// Programmes for one channel from the playlist's guide file.
    func programs(url: URL, channel: Channel) async -> [EPGProgram] {
        guard let guide = await load(url) else { return [] }
        if let tvgId = channel.tvgId, let list = guide.byId[tvgId] { return list }
        return guide.byName[channel.name.lowercased()] ?? []
    }

    /// Search programme titles AND descriptions across channels, in
    /// the already-loaded guide (no network per channel — the file
    /// already holds every channel, unlike Xtream's one-channel API).
    func search(url: URL, channels: [Channel], query: String) async -> [(channel: Channel, program: EPGProgram)] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard term.count >= 2, let guide = await load(url) else { return [] }
        var hits: [(channel: Channel, program: EPGProgram)] = []
        for channel in channels {
            let list: [EPGProgram]
            if let tvgId = channel.tvgId, let found = guide.byId[tvgId] { list = found }
            else { list = guide.byName[channel.name.lowercased()] ?? [] }
            hits += list.filter {
                $0.title.localizedCaseInsensitiveContains(term)
                    || ($0.description?.localizedCaseInsensitiveContains(term) ?? false)
            }.map { (channel: channel, program: $0) }
        }
        return hits.sorted { $0.program.start < $1.program.start }
    }

    // MARK: - Loading

    private func load(_ url: URL) async -> CachedGuide? {
        if let hit = cache[url], Date().timeIntervalSince(hit.fetched) < Self.cacheLifetime { return hit }
        var request = URLRequest(url: url, timeoutInterval: 120)
        request.setValue("AZTV/1.0 (tvOS)", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              !data.isEmpty else { return nil }
        let xml = Self.gunzipped(data) ?? data
        let parsed = await Task.detached(priority: .userInitiated) {
            Self.parse(xml)
        }.value
        guard let guide = parsed else { return nil }
        cache[url] = guide
        return guide
    }

    /// `.xml.gz` files arrive as gzip bytes (they are *not* HTTP
    /// content-encoding, so URLSession does not unwrap them). Strip
    /// the 10-byte header and 8-byte footer and zlib-inflate the
    /// middle; plain XML passes through untouched (nil return).
    private static func gunzipped(_ data: Data) -> Data? {
        guard data.count > 18, data[0] == 0x1F, data[1] == 0x8B else { return nil }
        #if canImport(Compression)
        let body = data.subdata(in: 10..<(data.count - 8))
        var capacity = max(body.count * 4, 1 << 20)
        while capacity <= (256 << 20) {
            var out = Data(count: capacity)
            let decoded = out.withUnsafeMutableBytes { dst in
                body.withUnsafeBytes { src in
                    compression_decode_buffer(dst.baseAddress!.assumingMemoryBound(to: UInt8.self), capacity,
                                              src.baseAddress!.assumingMemoryBound(to: UInt8.self), body.count,
                                              nil, COMPRESSION_ZLIB)
                }
            }
            if decoded > 0 { return out.prefix(decoded) }
            capacity *= 2
        }
        #endif
        return nil
    }

    // MARK: - Parsing

    private static func parse(_ xml: Data) -> CachedGuide? {
        let delegate = ParserDelegate()
        let parser = XMLParser(data: xml)
        parser.delegate = delegate
        guard parser.parse() else { return nil }
        var byId: [String: [EPGProgram]] = [:]
        var byName: [String: [EPGProgram]] = [:]
        for (id, name, program) in delegate.programs {
            byId[id, default: []].append(program)
            if let name { byName[name.lowercased(), default: []].append(program) }
        }
        for id in byId.keys { byId[id]?.sort { $0.start < $1.start } }
        for name in byName.keys { byName[name]?.sort { $0.start < $1.start } }
        return CachedGuide(byId: byId, byName: byName, fetched: Date())
    }

    /// Streaming parser: `<programme start stop channel>` with
    /// `<title>` / `<desc>` children, and `<channel id>` with its
    /// `<display-name>`. Programmes outside yesterday…+4 days are
    /// dropped while parsing, so the guide never holds a whole month.
    private final class ParserDelegate: NSObject, XMLParserDelegate {
        var programs: [(id: String, name: String?, program: EPGProgram)] = []
        private var channelNames: [String: String] = [:]
        private var currentChannelId: String?
        private var currentStart: Date?
        private var currentEnd: Date?
        private var currentTitle = ""
        private var currentDesc = ""
        private var currentText = ""
        // Text is accumulated for whatever element is open and read
        // when that element ends; nested markup inside a title or
        // description is rare and simply concatenates.

        private static let lowerBound = Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date()
        private static let upperBound = Calendar.current.date(byAdding: .day, value: 4, to: Date()) ?? Date()

        private static let withZone: DateFormatter = {
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyyMMddHHmmss Z"; return f
        }()
        private static let withoutZone: DateFormatter = {
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyyMMddHHmmss"; f.timeZone = TimeZone(secondsFromGMT: 0); return f
        }()

        static func parseDate(_ raw: String) -> Date? {
            withZone.date(from: raw) ?? withoutZone.date(from: raw)
        }

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                    qualifiedName: String?, attributes: [String: String] = [:]) {
            currentText = ""
            switch name {
            case "channel":
                currentChannelId = attributes["id"]
            case "programme":
                currentChannelId = attributes["channel"]
                currentStart = attributes["start"].flatMap(Self.parseDate)
                currentEnd = attributes["stop"].flatMap(Self.parseDate)
                currentTitle = ""; currentDesc = ""
            default:
                break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            currentText += string
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?,
                    qualifiedName: String?) {
            switch name {
            case "display-name":
                if let id = currentChannelId, !currentText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    channelNames[id] = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            case "title":
                currentTitle = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
            case "desc":
                currentDesc = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
            case "programme":
                if let id = currentChannelId, let start = currentStart, let end = currentEnd,
                   end > start, !currentTitle.isEmpty,
                   start < Self.upperBound, end > Self.lowerBound {
                    let program = EPGProgram(id: "xmltv-\(id)-\(Int(start.timeIntervalSince1970))",
                                             title: currentTitle,
                                             description: currentDesc.isEmpty ? nil : currentDesc,
                                             start: start, end: end)
                    programs.append((id: id, name: channelNames[id], program: program))
                }
                currentChannelId = nil; currentStart = nil; currentEnd = nil
            default:
                break
            }
            currentText = ""
        }
    }
}
