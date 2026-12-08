import Compression
import AVFoundation
import Foundation
import SwiftUI

// MARK: - Model

struct SubtitleCue: Sendable {
    let start: Double
    let end: Double
    let text: String
}

struct SubtitleTrack: Sendable {
    let cues: [SubtitleCue]
    /// Where it came from (to show the server's name for it in the picker).
    var url: URL? = nil

    /// When the last line leaves the screen.
    var lastEnd: Double { cues.map(\.end).max() ?? 0 }

    /// Binary search: the cue showing at `time`, if any.
    func text(at time: Double) -> String? {
        var lo = 0, hi = cues.count - 1
        while lo <= hi {
            let mid = (lo + hi) / 2
            let cue = cues[mid]
            if time < cue.start { hi = mid - 1 }
            else if time >= cue.end { lo = mid + 1 }
            else { return cue.text }
        }
        return nil
    }
}

// MARK: - Parsing (SRT, WebVTT, ASS/SSA)

enum SubtitleParser {
    private static let windowsArabic = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
        CFStringEncoding(CFStringEncodings.windowsArabic.rawValue)))

    /// UTF-8 first, then Windows-1256 (very common for Arabic .srt files), then lossy UTF-8.
    static func decode(_ data: Data) -> String {
        if let text = String(data: data, encoding: .utf8) { return text }
        if let text = String(data: data, encoding: .utf16) , text.contains("-->") { return text }
        if let text = String(data: data, encoding: windowsArabic) { return text }
        return String(decoding: data, as: UTF8.self)
    }

    static func parse(_ data: Data) -> SubtitleTrack? {
        var text = decode(data)
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }

        let cues = text.contains("[Events]") ? parseASS(text) : parseSRTorVTT(text)
        return cues.isEmpty ? nil : SubtitleTrack(cues: cues.sorted { $0.start < $1.start })
    }

    private static func parseSRTorVTT(_ text: String) -> [SubtitleCue] {
        var cues: [SubtitleCue] = []
        for block in text.components(separatedBy: "\n\n") {
            let lines = block.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
            guard let timeIndex = lines.firstIndex(where: { $0.contains("-->") }) else { continue }
            let parts = lines[timeIndex].components(separatedBy: "-->")
            guard parts.count == 2, let start = time(parts[0]), let end = time(parts[1]), end > start else { continue }
            let body = clean(lines[(timeIndex + 1)...].joined(separator: "\n"))
            if !body.isEmpty { cues.append(SubtitleCue(start: start, end: end, text: body)) }
        }
        return cues
    }

    private static func parseASS(_ text: String) -> [SubtitleCue] {
        var cues: [SubtitleCue] = []
        for line in text.split(separator: "\n") where line.hasPrefix("Dialogue:") {
            // Dialogue: Layer,Start,End,Style,Name,MarginL,MarginR,MarginV,Effect,Text
            let fields = line.dropFirst("Dialogue:".count).split(separator: ",", maxSplits: 9, omittingEmptySubsequences: false)
            guard fields.count == 10, let start = time(String(fields[1])), let end = time(String(fields[2])) else { continue }
            let body = clean(String(fields[9]).replacingOccurrences(of: "\\N", with: "\n").replacingOccurrences(of: "\\n", with: "\n"))
            if !body.isEmpty { cues.append(SubtitleCue(start: start, end: end, text: body)) }
        }
        return cues
    }

    /// "00:01:02,345", "01:02.345", "0:01:02.34" (ASS) — anything after the time is ignored.
    static func time(_ raw: String) -> Double? {
        let token = raw.trimmingCharacters(in: .whitespaces).split(separator: " ").first.map(String.init) ?? ""
        let parts = token.replacingOccurrences(of: ",", with: ".").split(separator: ":")
        guard (2...3).contains(parts.count) else { return nil }
        var seconds = 0.0
        for part in parts {
            guard let value = Double(part) else { return nil }
            seconds = seconds * 60 + value
        }
        return seconds
    }

    /// Removes formatting tags (<i>, <font>, {\an8} …) so text renders cleanly in the system font.
    private static func clean(_ text: String) -> String {
        text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\{[^}]*\\}", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - Finding Arabic subtitles

enum SubtitleSettings {
    static let folderKey = "subtitleFolder"
    static let sizeKey = "subtitleSize"

    /// A folder on the user's own server holding subtitle files, e.g. http://my-server/subs
    static var folder: URL? {
        guard let raw = UserDefaults.standard.string(forKey: folderKey)?.trimmingCharacters(in: .whitespaces),
              !raw.isEmpty else { return nil }
        let text = raw.lowercased().hasPrefix("http") ? raw : "http://" + raw
        return URL(string: text.hasSuffix("/") ? String(text.dropLast()) : text)
    }

    static func isArabic(_ value: String?) -> Bool {
        guard let v = value?.lowercased() else { return false }
        return v == "ar" || v == "ara" || v.hasPrefix("ar-") || v.contains("arabic") || v.contains("عرب")
    }
}

/// Where to look for an Arabic subtitle for one video, in priority order.
struct SubtitleRequest {
    var urls: [URL] = []
    /// Also look on the internet (SubDL, OpenSubtitles, Wyzie) by IMDb id.
    var online: OnlineSubtitleQuery? = nil

    /// Standard lookup: files named after the title or ID in the subtitle folder,
    /// then a file beside the video on the same server (movie.mkv → movie.ar.srt / movie.srt).
    static func lookup(title: String?, id: String?, mediaURL: URL?, preferred: [URL] = []) -> SubtitleRequest {
        var urls = preferred
        let suffixes = [".ar.srt", ".ara.srt", ".arabic.srt", ".srt", ".ar.vtt", ".vtt", ".ar.ass", ".ass"]
        if let folder = SubtitleSettings.folder {
            for name in [title, id].compactMap({ $0?.trimmingCharacters(in: .whitespaces) }).filter({ !$0.isEmpty }) {
                for suffix in suffixes {
                    urls.append(folder.appendingPathComponent(name + suffix))
                }
            }
        }
        if let mediaURL, !["m3u8", ""].contains(mediaURL.pathExtension.lowercased()),
           var components = URLComponents(url: mediaURL, resolvingAgainstBaseURL: false) {
            let path = components.path
            let base = path.hasSuffix("." + mediaURL.pathExtension)
                ? String(path.dropLast(mediaURL.pathExtension.count + 1)) : path
            for suffix in [".ar.srt", ".srt", ".ar.vtt", ".vtt"] {
                components.path = base + suffix
                if let url = components.url { urls.append(url) }
            }
        }
        return SubtitleRequest(urls: urls)
    }
}

/// Short log of subtitle lookups (Caches/subs.log), keys removed, to see why a file didn't come.
enum SubtitleLog {
    static func clean(_ url: URL) -> String {
        url.absoluteString.replacingOccurrences(of: "api_key=[^&]+", with: "api_key=…", options: .regularExpression)
    }
    static func write(_ text: String) {
        let file = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("subs.log")
        let line = Data("\(Date().formatted(.dateTime.hour().minute().second())) \(text)\n".utf8)
        if let size = try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int, size > 200_000 {
            try? FileManager.default.removeItem(at: file)
        }
        if let h = try? FileHandle(forWritingTo: file) { h.seekToEndOfFile(); h.write(line); try? h.close() } else { try? line.write(to: file) }
    }
}

/// Names the server gives its subtitle files ("Arabic - OpenSubtitles - Movie.2160p.WEB-DL"), by link.
enum SubtitleLabels {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var names: [URL: String] = [:]
    static func set(_ name: String?, for url: URL) {
        guard let name, !name.isEmpty else { return }
        lock.lock(); names[url] = name; lock.unlock()
    }
    static func name(for url: URL?) -> String? {
        guard let url else { return nil }
        lock.lock(); defer { lock.unlock() }
        return names[url]
    }
}

/// Choosing among several Arabic files for the same title.
enum SubtitlePick {
    /// The file that fits this copy best: its last line ends closest to (not after) the end of the video.
    /// A subtitle made for another cut or frame rate (25 vs 23.976 fps) ends minutes off.
    static func best(_ tracks: [SubtitleTrack], duration: Double) -> Int {
        guard tracks.count > 1, duration > 120 else { return 0 }
        func score(_ t: SubtitleTrack) -> Double {
            let gap = duration - t.lastEnd
            return gap >= -20 ? abs(gap) : 100_000 - gap     // runs past the end: made for a different copy
        }
        return tracks.indices.min { score(tracks[$0]) < score(tracks[$1]) } ?? 0
    }

    /// Picker rows for the server files, the best one marked.
    static func choices(_ tracks: [SubtitleTrack], best: Int?) -> [SubtitleChoice] {
        tracks.indices.map { i in
            let t = tracks[i]
            let name = SubtitleLabels.name(for: t.url)
            var detail = ["ملف ترجمة", "ينتهي \(clock(t.lastEnd))"]
            if i == best && tracks.count > 1 { detail.insert("الأنسب لهذه النسخة", at: 0) }
            return SubtitleChoice(id: "server-\(i)",
                                  title: (name.map { "عربي — \($0)" } ?? "عربي — من السيرفر") + (tracks.count > 1 ? " (\(i + 1))" : ""),
                                  detail: detail.joined(separator: " · "))
        }
    }

    static func clock(_ seconds: Double) -> String {
        let s = Int(max(0, seconds))
        return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
    }
}

enum SubtitleLoader {
    // The server may download an Arabic file from the internet the first time it is asked for: give it time.
    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 25
        config.timeoutIntervalForResource = 40
        return URLSession(configuration: config)
    }()

    static func fetch(_ url: URL) async -> SubtitleTrack? {
        for attempt in 0..<2 {
            do {
                let (data, response) = try await session.data(from: url)
                let code = (response as? HTTPURLResponse)?.statusCode ?? 200
                guard (200..<300).contains(code) else {
                    SubtitleLog.write("HTTP \(code) \(SubtitleLog.clean(url))")
                    if code >= 500, attempt == 0 { continue }
                    return nil
                }
                guard data.count > 16, data.count < 20_000_000 else {
                    SubtitleLog.write("empty (\(data.count) bytes) \(SubtitleLog.clean(url))"); return nil
                }
                var track = await Task.detached { SubtitleParser.parse(data) }.value
                track?.url = url
                SubtitleLog.write(track == nil ? "unreadable \(data.count) bytes \(SubtitleLog.clean(url))"
                                               : "ok \(track!.cues.count) lines \(SubtitleLog.clean(url))")
                return track
            } catch {
                SubtitleLog.write("failed \(error.localizedDescription) \(SubtitleLog.clean(url))")
                if attempt == 0, (error as? URLError)?.code == .timedOut { continue }
                return nil
            }
        }
        return nil
    }

    /// Every subtitle file that loads, in order (duplicates of the same text skipped).
    static func allAvailable(_ urls: [URL]) async -> [SubtitleTrack] {
        var seen = Set<URL>()
        let unique = urls.filter { seen.insert($0).inserted }.prefix(12)
        let loaded = await withTaskGroup(of: (Int, SubtitleTrack?).self) { group in
            for (i, url) in unique.enumerated() { group.addTask { (i, await fetch(url)) } }
            var out: [(Int, SubtitleTrack)] = []
            for await (i, t) in group { if let t { out.append((i, t)) } }
            return out.sorted { $0.0 < $1.0 }.map(\.1)
        }
        return loaded
    }

    static func firstAvailable(_ urls: [URL]) async -> SubtitleTrack? {
        for url in urls {
            if Task.isCancelled { return nil }
            if let track = await fetch(url) { return track }
        }
        return nil
    }
}

// MARK: - Rendering

@Observable
@MainActor
final class SubtitleRenderer {
    var track: SubtitleTrack?
    private(set) var current: String?
    private(set) var notice: String?
    private var noticeTask: Task<Void, Never>?

    func update(time: Double) {
        guard let track else { if current != nil { current = nil }; return }
        let text = track.text(at: time)
        if text != current { current = text }
    }

    func setCurrent(_ text: String?) { if text != current { current = text } }

    func flash(_ text: String, seconds: Double = 4) {
        notice = text
        noticeTask?.cancel()
        noticeTask = Task {
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { notice = nil }
        }
    }
}

enum SubtitleSize: String, CaseIterable, Identifiable {
    case small, medium, large, huge
    var id: String { rawValue }
    var label: String {
        switch self {
        case .small: return "صغير"
        case .medium: return "متوسط"
        case .large: return "كبير"
        case .huge: return "كبير جدًا"
        }
    }
    var points: CGFloat {
        switch self {
        case .small: return 36
        case .medium: return 44      // default: medium leaning small
        case .large: return 56
        case .huge: return 70
        }
    }
}

/// Subtitles drawn in the system font: yellow text with a black shadow outline.
struct SubtitleOverlayView: View {
    static let yellow = Color(red: 1.0, green: 0.86, blue: 0.0)

    let renderer: SubtitleRenderer
    @AppStorage(SubtitleSettings.sizeKey) private var sizeRaw = SubtitleSize.medium.rawValue
    @AppStorage(SubtitleSettings.scaleKey) private var scale = 0.8
    @AppStorage(SubtitleFont.key) private var fontRaw = SubtitleFont.system.rawValue
    @AppStorage(SubtitleWeight.key) private var weightRaw = SubtitleWeight.regular.rawValue
    @AppStorage(SubtitleColor.key) private var colorRaw = SubtitleColor.yellow.rawValue
    @AppStorage(SubtitleEdge.key) private var edgeRaw = SubtitleEdge.bordered.rawValue

    var body: some View {
        let size = px((SubtitleSize(rawValue: sizeRaw) ?? .medium).points) * (scale == 0 ? 1 : scale)
        GeometryReader { geo in
        ZStack {
            // Fixed lower position: 7% of the picture height above the bottom edge,
            // whether or not the player controls are showing.
            VStack {
                Spacer()
                if let text = renderer.current {
                    Text(text)
                        .font((SubtitleFont(rawValue: fontRaw) ?? .system)
                            .font(size: size, weight: SubtitleWeight(rawValue: weightRaw) ?? .regular))
                        .foregroundStyle((SubtitleColor(rawValue: colorRaw) ?? .yellow).color)
                        .multilineTextAlignment(.center)
                        .lineSpacing(size * 0.12)
                        .subtitleEdge(SubtitleEdge(rawValue: edgeRaw) ?? .bordered, size: size)
                        .padding(.horizontal, px(80))
                        .transition(.opacity)
                }
            }
            .padding(.bottom, geo.size.height * 0.07)

            if let notice = renderer.notice {
                VStack {
                    HStack {
                        Text(notice)
                            .font(.system(size: px(26), weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, px(18)).padding(.vertical, px(10))
                            .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
                        Spacer()
                    }
                    Spacer()
                }
                .padding(px(50))
                .transition(.opacity)
            }
        }
        .frame(width: geo.size.width, height: geo.size.height)
        }
        .ignoresSafeArea()
        .animation(.easeOut(duration: Theme.motionFast), value: renderer.current)
        .animation(.easeOut(duration: Theme.motionStandard), value: renderer.notice)
        .environment(\.layoutDirection, .rightToLeft)
        .allowsHitTesting(false)
    }
}

// MARK: - Apple player integration

enum ArabicSubtitles {
    /// Makes Arabic subtitles always on for an AVPlayer item:
    /// 1) an Arabic file from the server / subtitle folder (drawn by us, system font)
    /// 2) otherwise the Arabic track inside the video (drawn by the system)
    /// 3) otherwise a short notice that none exists.
    @MainActor
    static func attach(to player: AVPlayer, item: AVPlayerItem, request: SubtitleRequest,
                       renderer: SubtitleRenderer) -> Any {
        let observer = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 10), queue: .main) { time in
            MainActor.assumeIsolated { renderer.update(time: time.seconds) }
        }
        Task { @MainActor in
            let group = try? await item.asset.loadMediaSelectionGroup(for: .legible)
            if let track = await SubtitleLoader.firstAvailable(request.urls) {
                renderer.track = track
                if let group { item.select(nil, in: group) }   // avoid double subtitles
                renderer.flash("الترجمة العربية: ملف من السيرفر")
                return
            }
            if let group, let arabic = group.options.first(where: {
                SubtitleSettings.isArabic($0.extendedLanguageTag) || SubtitleSettings.isArabic($0.locale?.language.languageCode?.identifier)
                    || SubtitleSettings.isArabic($0.displayName)
            }) {
                item.select(arabic, in: group)
                renderer.flash("الترجمة العربية: مدمجة في الملف")
                return
            }
            renderer.flash("لا توجد ترجمة عربية لهذا الملف", seconds: 6)
        }
        return observer
    }
}

// MARK: - Arabic subtitles from the internet (when your server has none, or to offer more choices)

enum OnlineSubtitleKeys {
    static let subdl = "subs.subdl.key"
    static let openSubtitles = "subs.opensubtitles.key"
    static let wyzie = "subs.wyzie.key"
    static func value(_ key: String) -> String? {
        let v = Keychain.get(key)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (v?.isEmpty ?? true) ? nil : v
    }
}

/// What to look for: IMDb id of the film (or of the series, with season/episode).
struct OnlineSubtitleQuery: Sendable {
    var imdb: String
    var season: Int? = nil
    var episode: Int? = nil
    var isEpisode: Bool { season != nil && episode != nil }
    var imdbNumber: String { String(imdb.drop(while: { !$0.isNumber })) }
}

enum OnlineSubtitles {
    private static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 15
        c.timeoutIntervalForResource = 30
        return URLSession(configuration: c)
    }()
    private static let agent = "AZTV v1.0"

    /// A file found online, before it is downloaded.
    struct Hit: Sendable {
        let provider: String
        let release: String
        let fetch: @Sendable () async -> Data?
    }

    /// Every Arabic subtitle the online sources have, downloaded and read (at most `limit`).
    /// OpenSubtitles.com counts downloads per day, so it is used only when the others find nothing.
    static func find(_ q: OnlineSubtitleQuery, limit: Int = 8) async -> [SubtitleTrack] {
        async let a = subdl(q)
        async let b = wyzie(q)
        async let c = stremio(q)
        async let d = ourSubtitles(q)
        let lists = await [a, b, d, c]
        SubtitleLog.write("online: SubDL \(lists[0].count), Wyzie \(lists[1].count), OurSubtitles \(lists[2].count), free mirror \(lists[3].count) Arabic files")
        // Take turns between the sites, so one site with many files doesn't crowd the others out.
        var hits: [Hit] = []
        for i in 0..<(lists.map(\.count).max() ?? 0) {
            for list in lists where i < list.count { hits.append(list[i]) }
        }
        if hits.isEmpty {
            hits = await openSubtitles(q)
            SubtitleLog.write("online: OpenSubtitles.com found \(hits.count)")
        }
        // The same release from two sources only once.
        var seen = Set<String>()
        hits = hits.filter { seen.insert($0.release.lowercased()).inserted }
        let picked = Array(hits.prefix(limit))
        return await withTaskGroup(of: (Int, SubtitleTrack?).self) { group in
            for (i, hit) in picked.enumerated() {
                group.addTask {
                    guard let data = await hit.fetch(), var track = SubtitleParser.parse(data) else {
                        SubtitleLog.write("online: \(hit.provider) \(hit.release) could not be read"); return (i, nil)
                    }
                    let url = URL(string: "online://\(hit.provider)/\(i)/\(UUID().uuidString)")!
                    track.url = url
                    SubtitleLabels.set("\(hit.provider) · \(hit.release)", for: url)
                    return (i, track)
                }
            }
            var out: [(Int, SubtitleTrack)] = []
            for await (i, t) in group { if let t { out.append((i, t)) } }
            return out.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    private static func get(_ url: URL, headers: [String: String] = [:]) async -> Data? {
        var req = URLRequest(url: url)
        req.setValue(agent, forHTTPHeaderField: "User-Agent")
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        guard let (data, response) = try? await session.data(for: req) else { return nil }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 200
        if !(200..<300).contains(code) {
            SubtitleLog.write("online: HTTP \(code) from \(url.host ?? "")")
            return nil
        }
        return data
    }

    // SubDL (subscene's library; strongest for Arabic). Files come zipped.
    static func subdl(_ q: OnlineSubtitleQuery) async -> [Hit] {
        guard let key = OnlineSubtitleKeys.value(OnlineSubtitleKeys.subdl) else { return [] }
        var c = URLComponents(string: "https://api.subdl.com/api/v1/subtitles")!
        var items = [URLQueryItem(name: "api_key", value: key), URLQueryItem(name: "imdb_id", value: q.imdb),
                     URLQueryItem(name: "languages", value: "AR"), URLQueryItem(name: "subs_per_page", value: "30"),
                     URLQueryItem(name: "type", value: q.isEpisode ? "tv" : "movie")]
        if let s = q.season, let e = q.episode {
            items += [URLQueryItem(name: "season_number", value: String(s)), URLQueryItem(name: "episode_number", value: String(e))]
        }
        c.queryItems = items
        struct R: Decodable { struct S: Decodable { let release_name: String?; let name: String?; let url: String? }; let subtitles: [S]? }
        guard let data = await get(c.url!), let r = try? JSONDecoder().decode(R.self, from: data) else { return [] }
        return (r.subtitles ?? []).compactMap { s in
            guard let path = s.url, let url = URL(string: "https://dl.subdl.com" + path) else { return nil }
            let episode = q.episode, season = q.season
            return Hit(provider: "SubDL", release: s.release_name ?? s.name ?? "SubDL") {
                guard let zip = await get(url) else { return nil }
                return Unzip.subtitle(zip, season: season, episode: episode) ?? (zip.starts(with: [0x50, 0x4B]) ? nil : zip)
            }
        }
    }

    // Wyzie Subs (gathers several sites); direct links.
    static func wyzie(_ q: OnlineSubtitleQuery) async -> [Hit] {
        guard let key = OnlineSubtitleKeys.value(OnlineSubtitleKeys.wyzie) else { return [] }
        var c = URLComponents(string: "https://sub.wyzie.io/search")!
        var items = [URLQueryItem(name: "id", value: q.imdb), URLQueryItem(name: "language", value: "ar"),
                     URLQueryItem(name: "key", value: key)]
        if let s = q.season, let e = q.episode {
            items += [URLQueryItem(name: "season", value: String(s)), URLQueryItem(name: "episode", value: String(e))]
        }
        c.queryItems = items
        struct S: Decodable { let url: String?; let display: String?; let release: String?; let fileName: String?; let format: String? }
        guard let data = await get(c.url!), let list = try? JSONDecoder().decode([S].self, from: data) else { return [] }
        return list.compactMap { s in
            guard let link = s.url, let url = URL(string: link) else { return nil }
            if let f = s.format?.lowercased(), !["srt", "vtt", "ass", "ssa", "sub"].contains(f) { return nil }
            return Hit(provider: "Wyzie", release: s.release ?? s.fileName ?? s.display ?? "Wyzie") { await get(url) }
        }
    }

    // OpenSubtitles through the free (no key) mirror used by media apps.
    static func stremio(_ q: OnlineSubtitleQuery) async -> [Hit] {
        await stremioAddon(q, base: "https://opensubtitles-v3.strem.io", provider: "OpenSubtitles")
    }

    // OurSubtitles: free Stremio add-on with Arabic only (often has files the mirror above lacks).
    static func ourSubtitles(_ q: OnlineSubtitleQuery) async -> [Hit] {
        await stremioAddon(q, base: "https://oursubtitles.vercel.app/free/ara", provider: "OurSubtitles")
    }

    /// Any Stremio subtitle add-on: <base>/subtitles/movie/tt….json or series/tt…:season:episode.json.
    private static func stremioAddon(_ q: OnlineSubtitleQuery, base: String, provider: String) async -> [Hit] {
        let id = q.isEpisode ? "series/\(q.imdb):\(q.season!):\(q.episode!)" : "movie/\(q.imdb)"
        guard let url = URL(string: "\(base)/subtitles/\(id).json") else { return [] }
        struct R: Decodable { struct S: Decodable { let id: String?; let url: String?; let lang: String? }; let subtitles: [S]? }
        guard let data = await get(url), let r = try? JSONDecoder().decode(R.self, from: data) else { return [] }
        return (r.subtitles ?? []).filter { $0.lang == "ara" || $0.lang == "ar" }.compactMap { s in
            guard let link = s.url, let file = URL(string: link) else { return nil }
            let number = (s.id ?? "").components(separatedBy: "-").last ?? ""
            return Hit(provider: provider, release: "#\(number)") { await get(file) }
        }
    }

    // OpenSubtitles.com with your key: search, then ask for a download link (counted per day).
    static func openSubtitles(_ q: OnlineSubtitleQuery) async -> [Hit] {
        guard let key = OnlineSubtitleKeys.value(OnlineSubtitleKeys.openSubtitles) else { return [] }
        var c = URLComponents(string: "https://api.opensubtitles.com/api/v1/subtitles")!
        var items = [URLQueryItem(name: "languages", value: "ar"), URLQueryItem(name: "order_by", value: "download_count")]
        if let s = q.season, let e = q.episode {
            items += [URLQueryItem(name: "parent_imdb_id", value: q.imdbNumber),
                      URLQueryItem(name: "season_number", value: String(s)), URLQueryItem(name: "episode_number", value: String(e))]
        } else {
            items.append(URLQueryItem(name: "imdb_id", value: q.imdbNumber))
        }
        c.queryItems = items
        struct R: Decodable {
            struct D: Decodable {
                struct A: Decodable { struct F: Decodable { let file_id: Int }; let release: String?; let files: [F]? }
                let attributes: A
            }
            let data: [D]?
        }
        guard let data = await get(c.url!, headers: ["Api-Key": key]), let r = try? JSONDecoder().decode(R.self, from: data) else { return [] }
        // Only the 3 most downloaded: each download counts against the daily allowance.
        return (r.data ?? []).prefix(3).compactMap { d in
            guard let fileId = d.attributes.files?.first?.file_id else { return nil }
            return Hit(provider: "OpenSubtitles.com", release: d.attributes.release ?? "OpenSubtitles") {
                var req = URLRequest(url: URL(string: "https://api.opensubtitles.com/api/v1/download")!)
                req.httpMethod = "POST"
                req.setValue(agent, forHTTPHeaderField: "User-Agent")
                req.setValue(key, forHTTPHeaderField: "Api-Key")
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                req.setValue("application/json", forHTTPHeaderField: "Accept")
                req.httpBody = try? JSONSerialization.data(withJSONObject: ["file_id": fileId])
                struct L: Decodable { let link: String? }
                guard let (body, _) = try? await session.data(for: req),
                      let link = (try? JSONDecoder().decode(L.self, from: body))?.link, let url = URL(string: link) else {
                    SubtitleLog.write("online: OpenSubtitles.com gave no download link (daily limit?)"); return nil
                }
                return await get(url)
            }
        }
    }
}

/// Just enough ZIP reading for subtitle downloads (stored or deflated entries).
enum Unzip {
    static func subtitle(_ zip: Data, season: Int?, episode: Int?) -> Data? {
        let entries = list(zip).filter {
            let n = $0.name.lowercased()
            return [".srt", ".ass", ".ssa", ".vtt"].contains { n.hasSuffix($0) } && !n.hasPrefix("__macosx")
        }
        guard !entries.isEmpty else { return nil }
        var pick = entries.first!
        if let season, let episode {
            let tags = [String(format: "s%02de%02d", season, episode), String(format: "%dx%02d", season, episode),
                        String(format: "e%02d", episode)]
            if let hit = entries.first(where: { e in tags.contains { e.name.lowercased().contains($0) } }) { pick = hit }
        } else {
            pick = entries.max { $0.size < $1.size } ?? pick
        }
        return extract(zip, pick)
    }

    struct Entry { let name: String; let method: Int; let compressed: Int; let size: Int; let offset: Int }

    private static func u16(_ d: [UInt8], _ i: Int) -> Int { i + 1 < d.count ? Int(d[i]) | Int(d[i + 1]) << 8 : 0 }
    private static func u32(_ d: [UInt8], _ i: Int) -> Int { u16(d, i) | u16(d, i + 2) << 16 }

    static func list(_ zip: Data) -> [Entry] {
        let d = [UInt8](zip)
        guard d.count > 22 else { return [] }
        var eocd = -1
        var i = d.count - 22
        while i >= max(0, d.count - 66_000) {
            if u32(d, i) == 0x06054b50 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { return [] }
        let count = u16(d, eocd + 10)
        var p = u32(d, eocd + 16)
        var out: [Entry] = []
        for _ in 0..<count {
            guard p + 46 <= d.count, u32(d, p) == 0x02014b50 else { break }
            let nameLen = u16(d, p + 28), extra = u16(d, p + 30), comment = u16(d, p + 32)
            let nameBytes = Array(d[min(d.count, p + 46)..<min(d.count, p + 46 + nameLen)])
            let name = String(decoding: nameBytes, as: UTF8.self)
            out.append(Entry(name: name, method: u16(d, p + 10), compressed: u32(d, p + 20), size: u32(d, p + 24), offset: u32(d, p + 42)))
            p += 46 + nameLen + extra + comment
        }
        return out
    }

    static func extract(_ zip: Data, _ e: Entry) -> Data? {
        let d = [UInt8](zip)
        guard e.offset + 30 <= d.count, u32(d, e.offset) == 0x04034b50 else { return nil }
        let start = e.offset + 30 + u16(d, e.offset + 26) + u16(d, e.offset + 28)
        guard start + e.compressed <= d.count else { return nil }
        let body = Array(d[start..<start + e.compressed])
        if e.method == 0 { return Data(body) }
        guard e.method == 8, e.size > 0, e.size < 30_000_000 else { return nil }
        var out = [UInt8](repeating: 0, count: e.size)
        let n = compression_decode_buffer(&out, e.size, body, body.count, nil, COMPRESSION_ZLIB)
        return n > 0 ? Data(out.prefix(n)) : nil
    }
}
