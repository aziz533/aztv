import Foundation

/// Decodes a value that Xtream panels send as a string, a number, or null.
struct FlexString: Decodable, Hashable {
    let value: String?

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { value = nil }
        else if let s = try? c.decode(String.self) { value = s }
        else if let i = try? c.decode(Int.self) { value = String(i) }
        else if let d = try? c.decode(Double.self) { value = String(Int(d)) }
        else if let b = try? c.decode(Bool.self) { value = b ? "1" : "0" }
        else { value = nil }
    }
}

struct XtreamAccount: Sendable {
    let server: URL
    let username: String
    let password: String
}

struct XtreamUserInfo {
    let expiresAt: Date?
    let maxConnections: Int?
    let status: String?
}

enum XtreamError: LocalizedError {
    case badServer
    case unauthorized
    case expired(Date?)
    case notXtream

    var errorDescription: String? {
        switch self {
        case .badServer: return "رابط السيرفر غير صحيح. مثال: http://example.com:8080"
        case .unauthorized: return "اسم المستخدم أو كلمة المرور غير صحيحة."
        case .expired(let date):
            if let date { return "انتهى الاشتراك بتاريخ \(date.formatted(date: .abbreviated, time: .omitted))." }
            return "الاشتراك غير فعّال."
        case .notXtream: return "السيرفر لم يرد بصيغة Xtream Codes. تأكد من الرابط والمنفذ."
        }
    }
}

enum XtreamClient {
    /// Accepts "host:port", "http://host:port/", or a pasted player_api.php / get.php link.
    static func normalize(_ raw: String) -> URL? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.lowercased().hasPrefix("http://") && !text.lowercased().hasPrefix("https://") {
            text = "http://" + text
        }
        guard var components = URLComponents(string: text), components.host != nil else { return nil }
        components.query = nil
        components.fragment = nil
        var path = components.path
        for suffix in ["/player_api.php", "/get.php", "/xmltv.php"] where path.lowercased().hasSuffix(suffix) {
            path = String(path.dropLast(suffix.count))
        }
        while path.hasSuffix("/") { path.removeLast() }
        components.path = path
        return components.url
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 180
        config.httpAdditionalHeaders = ["User-Agent": "AZTV/1.0 (tvOS)"]
        return URLSession(configuration: config)
    }()

    static func apiURLPublic(_ account: XtreamAccount, _ params: [String: String] = [:]) -> URL { apiURL(account, params) }
    static func fetchPublic(_ url: URL) async throws -> Data { try await fetch(url) }

    private static func apiURL(_ account: XtreamAccount, _ params: [String: String] = [:]) -> URL {
        var components = URLComponents(url: account.server.appending(path: "player_api.php"),
                                       resolvingAgainstBaseURL: false)!
        var items = [URLQueryItem(name: "username", value: account.username),
                     URLQueryItem(name: "password", value: account.password)]
        items += params.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        components.queryItems = items
        return components.url!
    }

    private static func fetch(_ url: URL) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        if let http = response as? HTTPURLResponse {
            if http.statusCode == 401 || http.statusCode == 403 { throw XtreamError.unauthorized }
            guard (200..<300).contains(http.statusCode) else { throw URLError(.badServerResponse) }
        }
        return data
    }

    /// Checks the credentials and returns subscription details.
    static func login(_ account: XtreamAccount) async throws -> XtreamUserInfo {
        struct Response: Decodable {
            struct User: Decodable {
                let auth: FlexString?
                let status: String?
                let exp_date: FlexString?
                let max_connections: FlexString?
            }
            let user_info: User?
        }
        let data = try await fetch(apiURL(account))
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else {
            // Some panels answer an empty array for wrong credentials.
            if let text = String(data: data, encoding: .utf8), text.trimmingCharacters(in: .whitespaces).hasPrefix("[") {
                throw XtreamError.unauthorized
            }
            throw XtreamError.notXtream
        }
        guard let user = response.user_info, user.auth?.value == "1" else { throw XtreamError.unauthorized }
        let expires = user.exp_date?.value.flatMap(TimeInterval.init).map { Date(timeIntervalSince1970: $0) }
        if let status = user.status, status.lowercased() != "active" { throw XtreamError.expired(expires) }
        if let expires, expires < Date() { throw XtreamError.expired(expires) }
        return XtreamUserInfo(expiresAt: expires,
                              maxConnections: user.max_connections?.value.flatMap(Int.init),
                              status: user.status)
    }

    /// Live channels with their categories, as playable HLS URLs.
    static func liveChannels(_ account: XtreamAccount, idPrefix: String) async throws -> [Channel] {
        struct Category: Decodable { let category_id: FlexString?; let category_name: String? }
        struct Stream: Decodable {
            let stream_id: FlexString?
            let name: String?
            let stream_icon: String?
            let category_id: FlexString?
            let num: FlexString?
        }

        async let categoriesData = fetch(apiURL(account, ["action": "get_live_categories"]))
        async let streamsData = fetch(apiURL(account, ["action": "get_live_streams"]))
        let (catData, strData) = try await (categoriesData, streamsData)

        return try await Task.detached(priority: .userInitiated) {
            let categories = (try? JSONDecoder().decode([Category].self, from: catData)) ?? []
            guard let streams = try? JSONDecoder().decode([Stream].self, from: strData) else {
                throw XtreamError.notXtream
            }
            var names: [String: String] = [:]
            var order: [String: Int] = [:]
            for (index, category) in categories.enumerated() {
                guard let id = category.category_id?.value else { continue }
                names[id] = category.category_name ?? M3UParser.ungrouped
                order[id] = index
            }

            let base = account.server
            let user = account.username.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? account.username
            let pass = account.password.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? account.password

            // Keep the panel's category order, then the channel number inside each category.
            let sorted = streams.enumerated().sorted { a, b in
                let ca = order[a.element.category_id?.value ?? ""] ?? Int.max
                let cb = order[b.element.category_id?.value ?? ""] ?? Int.max
                return ca != cb ? ca < cb : a.offset < b.offset
            }

            var channels: [Channel] = []
            channels.reserveCapacity(streams.count)
            for (_, stream) in sorted {
                guard let id = stream.stream_id?.value,
                      let url = URL(string: "\(base.absoluteString)/live/\(user)/\(pass)/\(id).ts") else { continue }
                let group = stream.category_id?.value.flatMap { names[$0] } ?? M3UParser.ungrouped
                let logo = stream.stream_icon.flatMap { $0.isEmpty ? nil : URL(string: $0) }
                channels.append(Channel(id: "\(idPrefix)\(id)", name: stream.name ?? "قناة \(id)",
                                        logo: logo, group: group, url: url))
            }
            return channels
        }.value
    }
}

// MARK: - Movies & series (VOD)

enum VODKind: String, Hashable, Sendable {
    case movie, series
    var label: String { self == .movie ? "أفلام" : "مسلسلات" }
}

struct VODCategory: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
}

/// A movie or a series as listed by the panel.
struct VODItem: Identifiable, Hashable, Sendable {
    let id: String
    let kind: VODKind
    let name: String
    let poster: URL?
    let rating: Double?
    let year: String?
    let container: String?      // movies only (mkv, mp4 …)
    let plot: String?
    var added: Date? = nil
    var categoryId: String? = nil
}

struct VODDetails: Sendable {
    let plot: String?
    let genre: String?
    let duration: String?
    let released: String?
    let backdrop: URL?
    let cast: String?
    let director: String?
}

struct VODEpisode: Identifiable, Hashable, Sendable {
    let id: String
    let season: Int
    let number: Int
    let title: String
    let container: String?
    let plot: String?
    let image: URL?
    let duration: String?
}

extension XtreamClient {
    private struct RawCategory: Decodable { let category_id: FlexString?; let category_name: String? }

    static func vodCategories(_ account: XtreamAccount, kind: VODKind) async throws -> [VODCategory] {
        let action = kind == .movie ? "get_vod_categories" : "get_series_categories"
        let data = try await fetchPublic(apiURLPublic(account, ["action": action]))
        let raw = (try? JSONDecoder().decode([RawCategory].self, from: data)) ?? []
        return raw.compactMap { c in
            c.category_id?.value.map { VODCategory(id: $0, name: c.category_name ?? "بدون تصنيف") }
        }
    }

    static func vodItems(_ account: XtreamAccount, kind: VODKind, categoryId: String?) async throws -> [VODItem] {
        struct Raw: Decodable {
            let stream_id: FlexString?; let series_id: FlexString?
            let name: String?; let stream_icon: String?; let cover: String?
            let rating: FlexString?; let rating_5based: FlexString?
            let year: FlexString?; let releaseDate: String?; let release_date: String?
            let container_extension: String?; let plot: String?
            let added: FlexString?; let last_modified: FlexString?; let category_id: FlexString?
        }
        var params = ["action": kind == .movie ? "get_vod_streams" : "get_series"]
        if let categoryId { params["category_id"] = categoryId }
        let data = try await fetchPublic(apiURLPublic(account, params))
        return try await Task.detached(priority: .userInitiated) {
            guard let raw = try? JSONDecoder().decode([Raw].self, from: data) else { throw XtreamError.notXtream }
            return raw.compactMap { r -> VODItem? in
                guard let id = (kind == .movie ? r.stream_id : r.series_id)?.value else { return nil }
                let image = (kind == .movie ? r.stream_icon : r.cover).flatMap { $0.isEmpty ? nil : URL(string: $0) }
                let rating = r.rating?.value.flatMap(Double.init).flatMap { $0 > 0 ? $0 : nil }
                let date = r.releaseDate ?? r.release_date
                let year = r.year?.value ?? date.map { String($0.prefix(4)) }
                let stamp = (r.added ?? r.last_modified)?.value.flatMap(TimeInterval.init)
                return VODItem(id: id, kind: kind, name: r.name ?? "بدون عنوان", poster: image, rating: rating,
                               year: (year?.isEmpty ?? true) ? nil : year, container: r.container_extension, plot: r.plot,
                               added: stamp.map { Date(timeIntervalSince1970: $0) }, categoryId: r.category_id?.value)
            }
        }.value
    }

    static func movieDetails(_ account: XtreamAccount, id: String) async -> VODDetails? {
        struct Raw: Decodable {
            struct Info: Decodable {
                let plot: String?; let description: String?; let genre: String?; let duration: String?
                let releasedate: String?; let backdrop_path: [String]?; let cast: String?; let actors: String?
                let director: String?
            }
            let info: Info?
        }
        guard let data = try? await fetchPublic(apiURLPublic(account, ["action": "get_vod_info", "vod_id": id])),
              let raw = try? JSONDecoder().decode(Raw.self, from: data), let i = raw.info else { return nil }
        return VODDetails(plot: i.plot ?? i.description, genre: i.genre, duration: i.duration, released: i.releasedate,
                          backdrop: i.backdrop_path?.first.flatMap(URL.init(string:)),
                          cast: i.cast ?? i.actors, director: i.director)
    }

    static func seriesDetails(_ account: XtreamAccount, id: String) async throws -> (VODDetails?, [VODEpisode]) {
        struct Raw: Decodable {
            struct Info: Decodable {
                let plot: String?; let genre: String?; let releaseDate: String?
                let backdrop_path: [String]?; let cast: String?; let director: String?
            }
            struct Episode: Decodable {
                struct EInfo: Decodable { let plot: String?; let movie_image: String?; let duration: String? }
                let id: FlexString?; let episode_num: FlexString?; let title: String?
                let container_extension: String?; let season: FlexString?; let info: EInfo?
            }
            let info: Info?
            let episodes: [String: [Episode]]?
        }
        let data = try await fetchPublic(apiURLPublic(account, ["action": "get_series_info", "series_id": id]))
        guard let raw = try? JSONDecoder().decode(Raw.self, from: data) else { throw XtreamError.notXtream }
        let details = raw.info.map {
            VODDetails(plot: $0.plot, genre: $0.genre, duration: nil, released: $0.releaseDate,
                       backdrop: $0.backdrop_path?.first.flatMap(URL.init(string:)), cast: $0.cast, director: $0.director)
        }
        var episodes: [VODEpisode] = []
        for (seasonKey, list) in raw.episodes ?? [:] {
            for e in list {
                guard let eid = e.id?.value else { continue }
                episodes.append(VODEpisode(
                    id: eid,
                    season: Int(e.season?.value ?? seasonKey) ?? Int(seasonKey) ?? 1,
                    number: Int(e.episode_num?.value ?? "") ?? 0,
                    title: e.title ?? "حلقة",
                    container: e.container_extension,
                    plot: e.info?.plot,
                    image: e.info?.movie_image.flatMap { $0.isEmpty ? nil : URL(string: $0) },
                    duration: e.info?.duration))
            }
        }
        episodes.sort { ($0.season, $0.number) < ($1.season, $1.number) }
        return (details, episodes)
    }

    static func movieURL(_ account: XtreamAccount, item: VODItem) -> URL? {
        streamURL(account, path: "movie", id: item.id, ext: item.container ?? "mp4")
    }

    static func episodeURL(_ account: XtreamAccount, episode: VODEpisode) -> URL? {
        streamURL(account, path: "series", id: episode.id, ext: episode.container ?? "mp4")
    }

    private static func streamURL(_ account: XtreamAccount, path: String, id: String, ext: String) -> URL? {
        let user = account.username.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? account.username
        let pass = account.password.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? account.password
        return URL(string: "\(account.server.absoluteString)/\(path)/\(user)/\(pass)/\(id).\(ext)")
    }
}

// MARK: - Technical details of one file (for the quality picker)

struct VersionInfo: Sendable {
    var width = 0, height = 0
    var videoCodec: String?
    var hdr: String?              // HDR10 / HLG / Dolby Vision
    var bitDepth: Int?
    var fps: Double?
    var audioCodec: String?
    var channels: Int?
    var audioLanguage: String?
    var bitrateKbps: Int?
    var durationSecs: Int?
    var tmdbId: Int?
    var sizeBytes: Int64?

    var resolutionBadge: String? {
        guard width > 0 || height > 0 else { return nil }
        if width >= 3800 || height >= 2100 { return "4K" }
        if width >= 1900 || height >= 1060 { return "1080p" }
        if height >= 700 || width >= 1260 { return "720p" }
        return "SD"
    }

    var sizeText: String? {
        let bytes = sizeBytes ?? {
            guard let kbps = bitrateKbps, let secs = durationSecs, kbps > 0, secs > 0 else { return nil }
            return Int64(kbps) * 1000 / 8 * Int64(secs)
        }()
        guard let bytes, bytes > 0 else { return nil }
        let gb = Double(bytes) / 1_073_741_824
        return gb >= 1 ? String(format: "%.1f GB", gb) : String(format: "%.0f MB", Double(bytes) / 1_048_576)
    }
}

extension XtreamClient {
    /// Reads the server's probe of a movie file (codec, resolution, HDR, sound, bitrate) + exact file size.
    static func versionInfo(_ account: XtreamAccount, item: VODItem) async -> VersionInfo {
        var v = VersionInfo()
        if let data = try? await fetchPublic(apiURLPublic(account, ["action": "get_vod_info", "vod_id": item.id])),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let info = root["info"] as? [String: Any] {
            func int(_ any: Any?) -> Int? { (any as? Int) ?? (any as? String).flatMap { Int($0) } ?? (any as? Double).map { Int($0) } }
            v.tmdbId = int(info["tmdb_id"]).flatMap { $0 > 0 ? $0 : nil }
            v.bitrateKbps = int(info["bitrate"]).flatMap { $0 > 0 ? $0 : nil }
            v.durationSecs = int(info["duration_secs"])
            if let video = info["video"] as? [String: Any] {
                v.width = int(video["width"]) ?? int(video["coded_width"]) ?? 0
                v.height = int(video["height"]) ?? int(video["coded_height"]) ?? 0
                v.videoCodec = video["codec_name"] as? String
                let transfer = (video["color_transfer"] as? String ?? "").lowercased()
                if transfer.contains("2084") { v.hdr = "HDR10" } else if transfer.contains("b67") { v.hdr = "HLG" }
                if let side = video["side_data_list"] as? [[String: Any]],
                   side.contains(where: { ($0["side_data_type"] as? String ?? "").lowercased().contains("dovi") }) {
                    v.hdr = "Dolby Vision"
                }
                let pix = (video["pix_fmt"] as? String ?? "").lowercased()
                v.bitDepth = pix.contains("10") ? 10 : (pix.contains("12") ? 12 : (pix.isEmpty ? nil : 8))
                if let rate = video["avg_frame_rate"] as? String {
                    let parts = rate.split(separator: "/").compactMap { Double($0) }
                    if parts.count == 2, parts[1] > 0 { v.fps = parts[0] / parts[1] }
                }
            }
            if let audio = info["audio"] as? [String: Any] {
                v.audioCodec = audio["codec_name"] as? String
                v.channels = int(audio["channels"])
                v.audioLanguage = (audio["tags"] as? [String: Any])?["language"] as? String
                if (audio["profile"] as? String ?? "").lowercased().contains("atmos") { v.audioCodec = "atmos" }
            }
        }
        // Exact size from the file itself (HEAD request), when the server reports it.
        if let url = movieURL(account, item: item) {
            var req = URLRequest(url: url, timeoutInterval: 6)
            req.httpMethod = "HEAD"
            if let (_, response) = try? await URLSession.shared.data(for: req),
               let http = response as? HTTPURLResponse, (200..<400).contains(http.statusCode),
               http.expectedContentLength > 1_000_000 {
                v.sizeBytes = http.expectedContentLength
            }
        }
        return v
    }
}
