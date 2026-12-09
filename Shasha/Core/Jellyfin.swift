import Foundation

// MARK: - Models

struct JellyfinUserData: Codable, Hashable {
    var playbackPositionTicks: Int64?
    var played: Bool?
    var unplayedItemCount: Int?

    enum CodingKeys: String, CodingKey {
        case playbackPositionTicks = "PlaybackPositionTicks"
        case played = "Played"
        case unplayedItemCount = "UnplayedItemCount"
    }
}

struct MediaStream: Codable, Hashable {
    let type: String?
    let codec: String?
    let width: Int?
    let height: Int?
    let videoRange: String?
    let videoRangeType: String?
    let channels: Int?
    let profile: String?
    let displayTitle: String?
    let frameRate: Double?
    let language: String?
    let index: Int?
    let isTextSubtitle: Bool?
    let deliveryUrl: String?

    enum CodingKeys: String, CodingKey {
        case type = "Type", codec = "Codec", width = "Width", height = "Height"
        case videoRange = "VideoRange", videoRangeType = "VideoRangeType"
        case channels = "Channels", profile = "Profile", displayTitle = "DisplayTitle"
        case frameRate = "RealFrameRate", language = "Language", index = "Index"
        case isTextSubtitle = "IsTextSubtitleStream", deliveryUrl = "DeliveryUrl"
    }

    var isArabicSubtitle: Bool {
        type == "Subtitle" && (SubtitleSettings.isArabic(language) || SubtitleSettings.isArabic(displayTitle))
    }
}

/// Human-readable quality badges ("4K", "Dolby Vision", "Dolby Atmos", "5.1"...).
enum QualityInfo {
    static func badges(for streams: [MediaStream]?) -> [String] {
        guard let streams else { return [] }
        var result: [String] = []
        if let video = streams.first(where: { $0.type == "Video" }) {
            let w = video.width ?? 0, h = video.height ?? 0
            if w >= 3800 || h >= 2100 { result.append("4K") }
            else if w >= 1900 || h >= 1060 { result.append("1080p") }
            else if h >= 700 { result.append("720p") }
            else if h > 0 { result.append("SD") }

            let range = (video.videoRangeType ?? video.videoRange ?? "").uppercased()
            if range.contains("DOVI") { result.append("Dolby Vision") }
            else if range.contains("HDR10PLUS") { result.append("HDR10+") }
            else if range.contains("HDR10") || range == "HDR" { result.append("HDR10") }
            else if range.contains("HLG") { result.append("HLG") }

            if let fps = video.frameRate, fps > 30.5 { result.append("\(Int(fps.rounded())) fps") }
            if let codec = video.codec?.uppercased(), ["HEVC", "AV1"].contains(codec) { result.append(codec) }
        }
        let audios = streams.filter { $0.type == "Audio" }
        let text = audios.map { "\($0.profile ?? "") \($0.displayTitle ?? "")" }.joined(separator: " ").lowercased()
        if text.contains("atmos") { result.append("Dolby Atmos") }
        else if text.contains("dts:x") || text.contains("dts-x") { result.append("DTS:X") }
        if let maxChannels = audios.compactMap(\.channels).max(), maxChannels > 2 {
            result.append(maxChannels >= 8 ? "7.1" : maxChannels >= 6 ? "5.1" : "\(maxChannels) ch")
        }
        return result
    }
}

struct MediaSource: Codable, Identifiable, Hashable {
    let id: String
    let name: String?
    let size: Int64?
    let path: String?
    let sourceProtocol: String?
    let container: String?
    let supportsDirectPlay: Bool?
    let supportsDirectStream: Bool?
    let transcodingUrl: String?
    let mediaStreams: [MediaStream]?

    enum CodingKeys: String, CodingKey {
        case id = "Id", container = "Container", supportsDirectPlay = "SupportsDirectPlay"
        case supportsDirectStream = "SupportsDirectStream", transcodingUrl = "TranscodingUrl"
        case mediaStreams = "MediaStreams", name = "Name", size = "Size", path = "Path", sourceProtocol = "Protocol"
    }
}

/// What the server decided for this playback.
struct PlaybackPlan {
    enum Method: String { case directPlay = "DirectPlay", directStream = "DirectStream", transcode = "Transcode" }
    let url: URL
    let method: Method
    let mediaSourceId: String
    let playSessionId: String
    let badges: [String]
    var arabicSubtitleURLs: [URL] = []

    var methodLabel: String {
        switch method {
        case .directPlay: return "تشغيل مباشر للملف الأصلي"
        case .directStream: return "تشغيل مباشر (إعادة تغليف بدون فقدان جودة)"
        case .transcode: return "تحويل من السيرفر"
        }
    }
}

/// Phase 4: `Codable`, not just `Decodable` — the cache-first home
/// can now store the Jellyfin resume rows and library rows too
/// (Phase 3 could not, and said so). Encoding uses the same
/// `CodingKeys`, so the JSON the server sends round-trips unchanged.
struct JellyfinItem: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let type: String?
    let year: Int?
    let overview: String?
    let indexNumber: Int?
    let parentIndexNumber: Int?
    let seriesName: String?
    let seriesId: String?
    let rating: Double?
    let runTimeTicks: Int64?
    let collectionType: String?
    let imageTags: [String: String]?
    let backdropTags: [String]?
    let parentBackdropItemId: String?
    let userData: JellyfinUserData?
    let mediaStreams: [MediaStream]?
    let providerIds: [String: String]?
    let premiereDate: String?

    var imdbId: String? { providerIds?["Imdb"] ?? providerIds?["imdb"] }
    var tmdbId: Int? { (providerIds?["Tmdb"] ?? providerIds?["tmdb"]).flatMap(Int.init) }

    enum CodingKeys: String, CodingKey {
        case id = "Id", name = "Name", type = "Type", year = "ProductionYear"
        case overview = "Overview", indexNumber = "IndexNumber"
        case parentIndexNumber = "ParentIndexNumber", seriesName = "SeriesName"
        case seriesId = "SeriesId", rating = "CommunityRating", runTimeTicks = "RunTimeTicks"
        case collectionType = "CollectionType", imageTags = "ImageTags"
        case backdropTags = "BackdropImageTags", parentBackdropItemId = "ParentBackdropItemId"
        case userData = "UserData", mediaStreams = "MediaStreams"
        case providerIds = "ProviderIds", premiereDate = "PremiereDate"
    }

    var isSeries: Bool { type == "Series" }
    var isEpisode: Bool { type == "Episode" }
    var isPlayable: Bool { ["Movie", "Episode", "Video", "MusicVideo"].contains(type ?? "") }

    /// Where to resume: the server's position, else the one saved on this device.
    var resumeSeconds: Double {
        let server = Double(userData?.playbackPositionTicks ?? 0) / 10_000_000
        return server > 0 ? server : (WatchProgress.position(id: id) ?? 0)
    }

    /// 0...1 watched fraction, nil when nothing has been watched.
    var progress: Double? {
        if let pos = userData?.playbackPositionTicks, pos > 0, let total = runTimeTicks, total > 0 {
            return min(1, Double(pos) / Double(total))
        }
        return WatchProgress.fraction(id: id, runtime: Double(runTimeTicks ?? 0) / 10_000_000)
    }

    var episodeCode: String? {
        guard isEpisode else { return nil }
        let s = parentIndexNumber.map { "م\($0)" } ?? ""
        let e = indexNumber.map { "ح\($0)" } ?? ""
        let code = [s, e].filter { !$0.isEmpty }.joined(separator: " ")
        return code.isEmpty ? nil : code
    }

    var subtitleLine: String? {
        if isEpisode {
            return [seriesName, episodeCode].compactMap { $0 }.joined(separator: " · ")
        }
        return year.map(String.init)
    }

    var runtimeText: String? {
        guard let ticks = runTimeTicks, ticks > 0 else { return nil }
        let minutes = Int(ticks / 600_000_000)
        return minutes >= 60 ? "\(minutes / 60) س \(minutes % 60) د" : "\(minutes) د"
    }
}

private struct ItemsResponse: Decodable {
    let items: [JellyfinItem]
    let totalRecordCount: Int?
    enum CodingKeys: String, CodingKey { case items = "Items", totalRecordCount = "TotalRecordCount" }
}

enum JellyfinError: LocalizedError {
    case badServerAddress
    case unauthorized
    case http(Int)

    var errorDescription: String? {
        switch self {
        case .badServerAddress: return "عنوان السيرفر غير صحيح."
        case .unauthorized: return "اسم المستخدم أو كلمة المرور غير صحيحة، أو انتهت الجلسة."
        case .http(let code): return "السيرفر رد بخطأ (\(code))."
        }
    }
}

enum PlaybackEvent {
    case start, progress, stopped
    var path: String {
        switch self {
        case .start: return "Sessions/Playing"
        case .progress: return "Sessions/Playing/Progress"
        case .stopped: return "Sessions/Playing/Stopped"
        }
    }
}

// MARK: - Client

struct JellyfinClient: Hashable {
    let session: JellyfinSession

    static let deviceId: String = {
        let key = "device.id"
        if let id = UserDefaults.standard.string(forKey: key) { return id }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: key)
        return id
    }()

    static func authHeader(token: String?) -> String {
        var value = "MediaBrowser Client=\"Shasha\", Device=\"Apple TV\", DeviceId=\"\(deviceId)\", Version=\"1.0\""
        if let token { value += ", Token=\"\(token)\"" }
        return value
    }

    /// Accepts "192.168.1.10:8096", "http://host:8096/", "https://media.example.com/jellyfin".
    static func normalize(_ raw: String) -> URL? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.lowercased().hasPrefix("http://") && !text.lowercased().hasPrefix("https://") {
            text = "http://" + text
        }
        while text.hasSuffix("/") { text.removeLast() }
        guard let url = URL(string: text), url.host != nil else { return nil }
        return url
    }

    static func login(server: URL, username: String, password: String) async throws -> JellyfinSession {
        var request = URLRequest(url: server.appending(path: "Users/AuthenticateByName"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(authHeader(token: nil), forHTTPHeaderField: "Authorization")
        request.setValue(authHeader(token: nil), forHTTPHeaderField: "X-Emby-Authorization")
        request.httpBody = try JSONEncoder().encode(["Username": username, "Pw": password])
        let (data, response) = try await URLSession.shared.data(for: request)
        try check(response)

        struct AuthResponse: Decodable {
            struct User: Decodable { let Id: String; let Name: String }
            let AccessToken: String
            let User: User
        }
        let auth = try JSONDecoder().decode(AuthResponse.self, from: data)
        return JellyfinSession(server: server, userId: auth.User.Id, userName: auth.User.Name, token: auth.AccessToken)
    }

    private static func check(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { return }
        if http.statusCode == 401 { throw JellyfinError.unauthorized }
        guard (200..<300).contains(http.statusCode) else { throw JellyfinError.http(http.statusCode) }
    }

    /// Links to a copy's Arabic text subtitles. Uses the server's own delivery link (its stream
    /// numbers can differ from the list position), else the standard subtitle path.
    func arabicSubtitleURLs(item: JellyfinItem, source: MediaSource) -> [URL] {
        (source.mediaStreams ?? [])
            .filter { $0.isArabicSubtitle && $0.isTextSubtitle == true }
            .compactMap { s -> URL? in
                let link = subtitleLink(s, item: item, source: source)
                if let link { SubtitleLabels.set(s.displayTitle, for: link) }
                return link
            }
    }

    private func subtitleLink(_ s: MediaStream, item: JellyfinItem, source: MediaSource) -> URL? {
                if let delivery = s.deliveryUrl, !delivery.isEmpty {
                    if delivery.lowercased().hasPrefix("http") { return URL(string: delivery) }
                    var path = delivery
                    var query: [String: String] = [:]
                    if let q = delivery.firstIndex(of: "?") {
                        path = String(delivery[..<q])
                        for pair in delivery[delivery.index(after: q)...].split(separator: "&") {
                            let kv = pair.split(separator: "=", maxSplits: 1).map(String.init)
                            if kv.count == 2 { query[kv[0]] = kv[1].removingPercentEncoding ?? kv[1] }
                        }
                    }
                    query["api_key"] = session.token
                    return url(path.hasPrefix("/") ? String(path.dropFirst()) : path, query)
                }
                return s.index.map { url("Videos/\(item.id)/\(source.id)/Subtitles/\($0)/0/Stream.vtt", ["api_key": session.token]) }
    }

    func url(_ path: String, _ query: [String: String] = [:]) -> URL {
        var components = URLComponents(url: session.server.appending(path: path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty {
            components.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        return components.url!
    }

    private func request(_ url: URL, method: String = "GET") -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue(Self.authHeader(token: session.token), forHTTPHeaderField: "Authorization")
        request.setValue(Self.authHeader(token: session.token), forHTTPHeaderField: "X-Emby-Authorization")
        return request
    }

    /// Server API requests get their own, wider connection pool so opening a title never waits
    /// behind slow home-page rows (the shared pool allows only a few connections per server).
    static let api: URLSession = {
        let config = URLSessionConfiguration.default
        config.httpMaximumConnectionsPerHost = 24
        config.timeoutIntervalForRequest = 45
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }()

    private func get<T: Decodable>(_ path: String, _ query: [String: String] = [:]) async throws -> T {
        let (data, response) = try await Self.api.data(for: request(url(path, query)))
        try Self.check(response)
        return try JSONDecoder().decode(T.self, from: data)
    }

    private static let fields = "Overview,ProductionYear,CommunityRating,ProviderIds,PremiereDate"

    // MARK: Browsing

    func libraries() async throws -> [JellyfinItem] {
        let r: ItemsResponse = try await get("Users/\(session.userId)/Views")
        return r.items.filter { ["movies", "tvshows", "homevideos", "mixed", nil].contains($0.collectionType) }
    }

    func resume() async throws -> [JellyfinItem] {
        let r: ItemsResponse = try await get("Users/\(session.userId)/Items/Resume",
                                             ["MediaTypes": "Video", "Limit": "20", "Fields": Self.fields])
        return r.items
    }

    func latest(in library: JellyfinItem) async throws -> [JellyfinItem] {
        try await get("Users/\(session.userId)/Items/Latest",
                      ["ParentId": library.id, "Limit": "20", "Fields": Self.fields])
    }

    func items(in library: JellyfinItem, start: Int, limit: Int = 60) async throws -> (items: [JellyfinItem], total: Int) {
        let types: String
        switch library.collectionType {
        case "movies": types = "Movie"
        case "tvshows": types = "Series"
        default: types = "Movie,Series,Video"
        }
        let r: ItemsResponse = try await get("Users/\(session.userId)/Items", [
            "ParentId": library.id, "Recursive": "true", "IncludeItemTypes": types,
            "SortBy": "SortName", "SortOrder": "Ascending",
            "StartIndex": String(start), "Limit": String(limit), "Fields": Self.fields,
        ])
        return (r.items, r.totalRecordCount ?? r.items.count)
    }

    /// Items of a library with a chosen order (used by the library grid and home rows).
    func items(in library: JellyfinItem, start: Int, limit: Int = 60, sortBy: String, ascending: Bool)
        async throws -> (items: [JellyfinItem], total: Int) {
        var query = [
            "ParentId": library.id, "Recursive": "true",
            "SortBy": sortBy, "SortOrder": ascending ? "Ascending" : "Descending",
            "StartIndex": String(start), "Limit": String(limit), "Fields": Self.fields,
        ]
        switch library.collectionType {
        case "movies": query["IncludeItemTypes"] = "Movie"
        case "tvshows": query["IncludeItemTypes"] = "Series"
        default: query["IncludeItemTypes"] = "Movie,Series,Video,Episode"
        }
        let r: ItemsResponse = try await get("Users/\(session.userId)/Items", query)
        return (r.items, r.totalRecordCount ?? r.items.count)
    }

    /// First items of a library in the server's own order (rankings like "Top 25" keep their order).
    func rowItems(_ library: JellyfinItem, limit: Int = 25) async throws -> [JellyfinItem] {
        let r: ItemsResponse = try await get("Users/\(session.userId)/Items", [
            "ParentId": library.id, "Limit": String(limit), "Fields": Self.fields,
        ])
        if !r.items.isEmpty { return r.items }
        return try await items(in: library, start: 0, limit: limit, sortBy: "SortName", ascending: true).items
    }

    /// Local trailer files stored next to the title on the server
    /// (files named `trailer.*` in the title's folder). Phase 4: the
    /// first real, playable trailer source — see `TrailerSource`.
    /// Returns [] when the server has no local trailer, or when an
    /// older server does not offer this endpoint at all. The endpoint
    /// answers with a bare array; a wrapped `{Items: [...]}` answer is
    /// accepted too, so a server variation does not break it.
    func localTrailers(for item: JellyfinItem) async -> [JellyfinItem] {
        if let items: [JellyfinItem] = try? await get("Users/\(session.userId)/Items/\(item.id)/LocalTrailers") {
            return items
        }
        struct Wrapped: Decodable { let Items: [JellyfinItem]? }
        if let wrapped: Wrapped = try? await get("Users/\(session.userId)/Items/\(item.id)/LocalTrailers") {
            return wrapped.Items ?? []
        }
        return []
    }

    /// Every copy of a title the server can play (quality versions).
    func sources(for item: JellyfinItem) async throws -> [MediaSource] {
        struct Full: Decodable { let MediaSources: [MediaSource]? }
        let full: Full = try await get("Users/\(session.userId)/Items/\(item.id)")
        return full.MediaSources ?? []
    }

    /// Direct link for one copy: the server's own http link when it gives one, else its static stream.
    func directURL(for source: MediaSource, itemId: String) -> URL {
        if var path = source.path {
            // Some sources store their link percent-encoded ("https%3A%2F%2F…").
            if path.lowercased().hasPrefix("http%3a") || path.lowercased().hasPrefix("https%3a") {
                path = path.removingPercentEncoding ?? path
            }
            if path.lowercased().hasPrefix("http"), let url = URL(string: path) { return url }
        }
        let ext = (source.container ?? "mkv").split(separator: ",").first.map(String.init) ?? "mkv"
        return url("Videos/\(itemId)/stream.\(ext)", [
            "static": "true", "MediaSourceId": source.id, "api_key": session.token, "DeviceId": Self.deviceId,
        ])
    }

    /// Quick health check of one copy: fetches its first 4 KB and checks it is the real file
    /// (not a short error video) by comparing the served size with the listed size.
    func probe(_ source: MediaSource, itemId: String) async -> Bool {
        var req = URLRequest(url: directURL(for: source, itemId: itemId), timeoutInterval: 10)
        req.setValue("bytes=0-4095", forHTTPHeaderField: "Range")
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode), data.count >= 8 else { return false }
        let bytes = [UInt8](data.prefix(12))
        let isMKV = bytes.starts(with: [0x1A, 0x45, 0xDF, 0xA3])
        let isMP4 = bytes.count >= 8 && bytes[4...7].elementsEqual(Array("ftyp".utf8))
        let isTS = bytes.first == 0x47
        guard isMKV || isMP4 || isTS else { return false }
        let range = http.value(forHTTPHeaderField: "Content-Range") ?? ""
        let total = Int64(range.split(separator: "/").last ?? "") ?? http.expectedContentLength
        if let listed = source.size, listed > 1_000_000_000 {
            return total > listed / 4          // error clips are tiny compared to the real film
        }
        return total > 50_000_000
    }

    func serverName() async -> String? {
        struct Info: Decodable { let ServerName: String? }
        let info: Info? = try? await get("System/Info/Public")
        return info?.ServerName
    }

    func searchTitles(_ term: String, kind: VODKind) async throws -> [JellyfinItem] {
        let r: ItemsResponse = try await get("Users/\(session.userId)/Items", [
            "searchTerm": term, "Recursive": "true", "IncludeItemTypes": kind == .movie ? "Movie" : "Series",
            "Limit": "20", "Fields": Self.fields,
        ])
        return r.items
    }

    /// Original language of the film/series (for episodes: of their series).
    func originalLanguage(of item: JellyfinItem) async -> String? {
        var target = item
        if item.isEpisode, let seriesId = item.seriesId, let series = try? await self.item(seriesId) { target = series }
        return await TMDB.shared.originalLanguage(tmdb: target.tmdbId, imdb: target.imdbId,
                                                 series: target.isSeries || item.isEpisode)
    }

    func item(_ id: String) async throws -> JellyfinItem {
        try await get("Users/\(session.userId)/Items/\(id)")
    }

    func seasons(of series: JellyfinItem) async throws -> [JellyfinItem] {
        let r: ItemsResponse = try await get("Shows/\(series.id)/Seasons", ["userId": session.userId])
        return r.items
    }

    func episodes(of series: JellyfinItem, season: JellyfinItem) async throws -> [JellyfinItem] {
        let r: ItemsResponse = try await get("Shows/\(series.id)/Episodes",
                                             ["userId": session.userId, "seasonId": season.id,
                                              "Fields": Self.fields + ",MediaStreams"])
        return r.items
    }

    func search(_ term: String) async throws -> [JellyfinItem] {
        let r: ItemsResponse = try await get("Users/\(session.userId)/Items", [
            "searchTerm": term, "Recursive": "true", "IncludeItemTypes": "Movie,Series,Episode",
            // Phase 9: search asks for MediaStreams too, so results
            // carry the real stream data behind the quality badges
            // (`QualityInfo.badges`); without it every result's
            // `mediaStreams` is nil and no badge could ever be shown.
            // Same pattern as `episodes(of:)`.
            "Limit": "40", "Fields": Self.fields + ",MediaStreams",
        ])
        return r.items
    }

    // MARK: Images & playback

    func imageURL(_ itemId: String, type: String = "Primary", maxHeight: Int = 540) -> URL {
        url("Items/\(itemId)/Images/\(type)", ["maxHeight": String(maxHeight), "quality": "90"])
    }

    /// Official title logo (the film's own lettering), when the server has one.
    func logoURL(for item: JellyfinItem, maxWidth: Int = 600) -> URL? {
        guard item.imageTags?["Logo"] != nil else { return nil }
        return url("Items/\(item.id)/Images/Logo", ["maxWidth": String(maxWidth), "quality": "90"])
    }

    func backdropURL(for item: JellyfinItem) -> URL? {
        if let tags = item.backdropTags, !tags.isEmpty {
            return url("Items/\(item.id)/Images/Backdrop", ["maxWidth": "1920", "quality": "80"])
        }
        if let parent = item.parentBackdropItemId {
            return url("Items/\(parent)/Images/Backdrop", ["maxWidth": "1920", "quality": "80"])
        }
        return nil
    }

    /// Landscape artwork for wide cards: Thumb, then Backdrop, then the primary image.
    func wideImageURL(for item: JellyfinItem, maxWidth: Int) -> URL {
        if item.isEpisode { return url("Items/\(item.id)/Images/Primary", ["maxWidth": String(maxWidth), "quality": "90"]) }
        if item.imageTags?["Thumb"] != nil {
            return url("Items/\(item.id)/Images/Thumb", ["maxWidth": String(maxWidth), "quality": "90"])
        }
        if let tags = item.backdropTags, !tags.isEmpty {
            return url("Items/\(item.id)/Images/Backdrop", ["maxWidth": String(maxWidth), "quality": "85"])
        }
        return imageURL(item.id, maxHeight: maxWidth * 9 / 16)
    }

    /// What Apple TV 4K plays natively. Jellyfin uses this to choose, in order:
    /// direct play of the original file → remux without re-encoding → transcode (last resort).
    /// Phase 5 (Atmos): the mp4 profile is the Apple-native one (E-AC-3
    /// with Atmos/JOC bitstreams through to the receiver). The mkv profile
    /// exists so a TrueHD/DTS Atmos track is *direct-played* instead of
    /// transcoded away: the app routes MKV to KSPlayer/VLC (FFmpeg), which
    /// decodes the bed to multichannel PCM. Transcoding the same file on
    /// the server would re-encode the audio to plain E-AC-3 and lose the
    /// Atmos objects — that is exactly what this profile prevents.
    /// AV1 is deliberately *not* in either direct-play list: no Apple TV
    /// has hardware AV1, and software decode of 4K AV1 is not reliable.
    static func deviceProfile(maxBitrate: Int) -> [String: Any] {
        let videoRanges = "SDR|HDR10|HDR10Plus|HLG|DOVI|DOVIWithHDR10|DOVIWithHLG|DOVIWithSDR"
        return [
            "Name": "Shasha Apple TV 4K",
            "MaxStreamingBitrate": maxBitrate,
            "MaxStaticBitrate": maxBitrate,
            "MusicStreamingTranscodingBitrate": 384_000,
            "DirectPlayProfiles": [
                ["Type": "Video", "Container": "mp4,m4v,mov",
                 "VideoCodec": "hevc,h264", "AudioCodec": "aac,ac3,eac3,alac,flac,mp3"],
                ["Type": "Video", "Container": "mkv",
                 "VideoCodec": "hevc,h264", "AudioCodec": "truehd,dts,eac3,ac3,aac,flac,opus"],
            ],
            "TranscodingProfiles": [
                // fMP4 HLS keeps HEVC, HDR10 and Dolby Vision intact when the server only remuxes.
                ["Type": "Video", "Container": "mp4", "Protocol": "hls", "Context": "Streaming",
                 "VideoCodec": "hevc,h264", "AudioCodec": "eac3,ac3,aac,alac,flac",
                 "MaxAudioChannels": "8", "MinSegments": 1, "BreakOnNonKeyFrames": true],
            ],
            "ContainerProfiles": [],
            "CodecProfiles": [
                ["Type": "Video", "Codec": "hevc", "Conditions": [
                    ["Condition": "EqualsAny", "Property": "VideoRangeType", "Value": videoRanges, "IsRequired": false],
                ]],
                ["Type": "Video", "Codec": "h264", "Conditions": [
                    ["Condition": "EqualsAny", "Property": "VideoRangeType", "Value": "SDR", "IsRequired": false],
                ]],
            ],
            "SubtitleProfiles": [
                ["Format": "vtt", "Method": "External"],
                ["Format": "srt", "Method": "External"],
                ["Format": "ass", "Method": "External"],
                ["Format": "ssa", "Method": "External"],
                // Image subtitles can't be drawn as text: the server burns them in when requested.
                ["Format": "pgssub", "Method": "Encode"],
                ["Format": "dvdsub", "Method": "Encode"],
                ["Format": "dvbsub", "Method": "Encode"],
            ],
        ]
    }

    /// Arabic subtitle files the server attaches to this title (they may be listed on any one copy).
    func itemArabicSubtitles(_ item: JellyfinItem) async -> [URL] {
        struct Info: Decodable { let MediaSources: [MediaSource] }
        var req = request(url("Items/\(item.id)/PlaybackInfo", ["UserId": session.userId]))
        req.timeoutInterval = 15
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let info = try? JSONDecoder().decode(Info.self, from: data) else {
            SubtitleLog.write("PlaybackInfo for the title's other copies failed"); return []
        }
        let subs = info.MediaSources.flatMap { ($0.mediaStreams ?? []).filter { $0.type == "Subtitle" } }
        SubtitleLog.write("all copies: \(info.MediaSources.count), subtitle tracks [\(subs.map { "\($0.language ?? "?")/\($0.displayTitle ?? "?")" }.joined(separator: ", "))]")
        var seen = Set<URL>()
        return info.MediaSources.flatMap { arabicSubtitleURLs(item: item, source: $0) }.filter { seen.insert($0).inserted }
    }

    /// Asks the server how to play this item at the best quality the Apple TV supports.
    func playbackPlan(for item: JellyfinItem, maxBitrate: Int) async -> PlaybackPlan {
        let fallbackSession = UUID().uuidString
        do {
            var req = request(url("Items/\(item.id)/PlaybackInfo", ["UserId": session.userId]), method: "POST")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            // Forced Arabic: if the only Arabic subtitle is an image track, ask the server to burn it in.
            let streams = item.mediaStreams ?? []
            let hasTextArabic = streams.contains { $0.isArabicSubtitle && $0.isTextSubtitle == true }
            let imageArabic = hasTextArabic ? nil : streams.first { $0.isArabicSubtitle && $0.isTextSubtitle == false }
            var body: [String: Any] = [
                "UserId": session.userId,
                "DeviceProfile": Self.deviceProfile(maxBitrate: maxBitrate),
                "MaxStreamingBitrate": maxBitrate,
                "EnableDirectPlay": true, "EnableDirectStream": true, "EnableTranscoding": true,
                "AllowVideoStreamCopy": true, "AllowAudioStreamCopy": true,
                "AutoOpenLiveStream": true,
            ]
            if let index = imageArabic?.index { body["SubtitleStreamIndex"] = index }
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            let (data, response) = try await URLSession.shared.data(for: req)
            try Self.check(response)

            struct Info: Decodable {
                let MediaSources: [MediaSource]
                let PlaySessionId: String?
            }
            let info = try JSONDecoder().decode(Info.self, from: data)
            guard let source = info.MediaSources.first else { throw JellyfinError.http(404) }
            let psid = info.PlaySessionId ?? fallbackSession
            let badges = QualityInfo.badges(for: source.mediaStreams ?? item.mediaStreams)
            // Every text subtitle (inside the file or beside it) is served by Jellyfin as WebVTT.
            let arabicURLs = arabicSubtitleURLs(item: item, source: source)

            if source.supportsDirectPlay == true {
                let ext = (source.container ?? "mp4").split(separator: ",").first.map(String.init) ?? "mp4"
                let direct = url("Videos/\(item.id)/stream.\(ext)", [
                    "static": "true", "MediaSourceId": source.id, "api_key": session.token,
                    "PlaySessionId": psid, "DeviceId": Self.deviceId,
                ])
                return PlaybackPlan(url: direct, method: .directPlay, mediaSourceId: source.id,
                                    playSessionId: psid, badges: badges, arabicSubtitleURLs: arabicURLs)
            }
            if let path = source.transcodingUrl, let full = URL(string: session.server.absoluteString + path) {
                // Reasons such as ContainerNotSupported / AudioCodecNotSupported keep the original
                // video stream; any "Video…" reason means the picture is re-encoded.
                let reasons = URLComponents(string: path)?.queryItems?
                    .first { $0.name.lowercased() == "transcodereasons" }?.value?.lowercased() ?? ""
                let copiesVideo = !reasons.contains("video")
                return PlaybackPlan(url: full, method: copiesVideo ? .directStream : .transcode,
                                    mediaSourceId: source.id, playSessionId: psid, badges: badges,
                                    arabicSubtitleURLs: arabicURLs)
            }
        } catch {
            // Older servers: fall back to a plain HLS request below.
        }
        return PlaybackPlan(url: streamURL(itemId: item.id, playSessionId: fallbackSession,
                                           maxBitrate: maxBitrate),
                            method: .transcode, mediaSourceId: item.id, playSessionId: fallbackSession,
                            badges: QualityInfo.badges(for: item.mediaStreams))
    }

    /// Fallback HLS stream when PlaybackInfo is unavailable.
    /// Phase 5: the transcode bitrate follows the picture-quality setting
    /// instead of a fixed 40 Mbps — a "saver" user does not get a 40 Mbps
    /// transcode the server was told not to exceed elsewhere.
    func streamURL(itemId: String, playSessionId: String, maxBitrate: Int = 40_000_000) -> URL {
        let cap = maxBitrate > 0 ? maxBitrate : 40_000_000
        return url("Videos/\(itemId)/master.m3u8", [
            "MediaSourceId": itemId, "DeviceId": Self.deviceId, "api_key": session.token,
            "PlaySessionId": playSessionId,
            "VideoCodec": "hevc,h264", "AudioCodec": "aac,ac3,eac3",
            "TranscodingMaxAudioChannels": "6", "SegmentContainer": "mp4",
            "MinSegments": "1", "BreakOnNonKeyFrames": "true",
            "VideoBitrate": "\(cap)", "AudioBitrate": "384000", "MaxStreamingBitrate": "\(cap)",
        ])
    }

    /// Reports playback so "continue watching" and watched state stay in sync with the server.
    func report(_ event: PlaybackEvent, itemId: String, plan: PlaybackPlan, seconds: Double, paused: Bool) async {
        var request = request(url(event.path), method: "POST")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "ItemId": itemId, "MediaSourceId": plan.mediaSourceId, "PlaySessionId": plan.playSessionId,
            "PositionTicks": Int64(max(0, seconds) * 10_000_000), "IsPaused": paused,
            "PlayMethod": plan.method.rawValue, "CanSeek": true,
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        _ = try? await URLSession.shared.data(for: request)
    }

    func logout() async {
        _ = try? await URLSession.shared.data(for: request(url("Sessions/Logout"), method: "POST"))
    }
}
