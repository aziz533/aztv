import Foundation
import Observation

/// Normalised title keys, so "AR | Spider-Man: No Way Home (2021) 4K" matches "Spider-Man: No Way Home" 2021.
enum TitleKey {
    private static let noise: Set<String> = [
        "4k", "uhd", "fhd", "hd", "sd", "hdr", "hdr10", "dv", "hevc", "x265", "x264", "h265", "h264",
        "1080p", "720p", "2160p", "480p", "multi", "vostfr", "sub", "subs", "dub", "dubbed", "arabic",
        "مدبلج", "مترجم", "مترجمه", "مترجمة", "الجزء", "the",
    ]

    static func year(in raw: String) -> String? {
        guard let r = raw.range(of: #"(19|20)\d{2}"#, options: .regularExpression) else { return nil }
        return String(raw[r])
    }

    /// Readable cleaned title for searching ("AR | Dune: Part Two (2024) 4K" → "Dune: Part Two").
    static func searchable(_ raw: String) -> String {
        var s = raw
        s = s.replacingOccurrences(of: #"^\s*(\|?\s*[A-Za-z0-9]{1,5}\s*[\|\-:]\s*)+"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"[\(\[\{][^\)\]\}]*[\)\]\}]"#, with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\b(19|20)\d{2}\b"#, with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\b(4K|UHD|FHD|HD|SD|HDR10?|HEVC|x26[45]|1080p|720p|2160p|MULTI)\b"#, with: " ",
                                   options: [.regularExpression, .caseInsensitive])
        return s.split(separator: " ").joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " -|:"))
    }

    static func make(_ raw: String) -> String {
        var s = raw
        // leading language/quality tags: "AR | ", "EN - ", "|4K| ", "NF: "
        s = s.replacingOccurrences(of: #"^\s*(\|?\s*[A-Za-z0-9]{1,5}\s*[\|\-:]\s*)+"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"[\(\[\{][^\)\]\}]*[\)\]\}]"#, with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(19|20)\d{2}"#, with: " ", options: .regularExpression)
        s = s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        // Arabic letter variants
        s = s.replacingOccurrences(of: "[أإآ]", with: "ا", options: .regularExpression)
            .replacingOccurrences(of: "ة", with: "ه").replacingOccurrences(of: "ى", with: "ي")
        s = s.replacingOccurrences(of: "&", with: " and ")
        s = s.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? String($0) : " " }.joined()
        let words = s.split(separator: " ").map(String.init).filter { !noise.contains($0) }
        return words.joined(separator: " ")
    }
}

/// Everything in one Xtream account's movie/series catalogue, indexed for matching and sorting.
@Observable
@MainActor
final class LibraryIndex {
    private(set) var movies: [VODItem] = []
    private(set) var series: [VODItem] = []
    private(set) var loaded = false
    private(set) var loading = false
    private(set) var error: String?

    @ObservationIgnored private var byKey: [String: [VODItem]] = [:]
    @ObservationIgnored let playlistId: UUID

    init(playlistId: UUID) { self.playlistId = playlistId }

    func load(_ account: XtreamAccount) async {
        guard !loaded, !loading else { return }
        loading = true
        defer { loading = false }
        do {
            async let m = XtreamClient.vodItems(account, kind: .movie, categoryId: nil)
            async let s = XtreamClient.vodItems(account, kind: .series, categoryId: nil)
            let (mv, sr) = try await (m, s)
            let index = await Task.detached(priority: .userInitiated) { () -> [String: [VODItem]] in
                var dict: [String: [VODItem]] = [:]
                for item in mv + sr {
                    let key = "\(item.kind.rawValue)|\(TitleKey.make(item.name))"
                    dict[key, default: []].append(item)
                }
                return dict
            }.value
            movies = mv; series = sr; byKey = index; loaded = true; error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    func items(_ kind: VODKind) -> [VODItem] { kind == .movie ? movies : series }

    /// Library copies of a TMDb/Trakt title (several = quality versions).
    func matches(titles: [String], year: String?, kind: VODKind) -> [VODItem] {
        for title in titles where !title.isEmpty {
            let key = "\(kind.rawValue)|\(TitleKey.make(title))"
            guard let hits = byKey[key], !hits.isEmpty else { continue }
            guard let year, let y = Int(year) else { return hits }
            let sameYear = hits.filter { item in
                let iy = Int(item.year ?? TitleKey.year(in: item.name) ?? "") ?? y
                return abs(iy - y) <= 1
            }
            if !sameYear.isEmpty { return sameYear }
        }
        return []
    }

    func match(_ t: TMDBTitle) -> [VODItem] {
        matches(titles: [t.englishTitle ?? "", t.originalTitle, t.title], year: t.year, kind: t.kind)
    }

    func match(_ e: TraktEntry) -> [VODItem] {
        matches(titles: [e.title], year: e.year, kind: e.kind)
    }

    /// Other copies of the same title (different categories/qualities).
    func versions(of item: VODItem) -> [VODItem] {
        let key = "\(item.kind.rawValue)|\(TitleKey.make(item.name))"
        let year = item.year ?? TitleKey.year(in: item.name)
        let all = byKey[key] ?? [item]
        guard let year, let y = Int(year) else { return all }
        let filtered = all.filter { abs((Int($0.year ?? TitleKey.year(in: $0.name) ?? "") ?? y) - y) <= 1 }
        return filtered.isEmpty ? [item] : filtered
    }
}

/// One LibraryIndex per Xtream account, shared app-wide.
@Observable
@MainActor
final class LibraryStore {
    private var indexes: [UUID: LibraryIndex] = [:]
    func index(for playlist: Playlist) -> LibraryIndex {
        if let i = indexes[playlist.id] { return i }
        let i = LibraryIndex(playlistId: playlist.id)
        indexes[playlist.id] = i
        return i
    }
}
