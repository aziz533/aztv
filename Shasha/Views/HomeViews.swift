import SwiftUI

// MARK: - Configurable home rows

enum RowStyle: String, Codable, CaseIterable, Identifiable {
    case top10, posters, wide
    var id: String { rawValue }
    var label: String {
        switch self {
        case .top10: return "مرقّم (أفضل 10)"
        case .posters: return "بوسترات"
        case .wide: return "صور عريضة"
        }
    }
}

struct HomeRowConfig: Codable, Identifiable, Hashable {
    var id: String              // "continue", "platforms", "awards", "libraries", "trakt.watchlist", or a library id
    var title: String
    var visible: Bool
    var style: RowStyle
}

enum HomeLayout {
    static let storageKey = "home.layout"

    /// Arabic names for the lists your server provides.
    static func arabicName(_ name: String) -> String {
        let map: [(String, String)] = [
            ("Top 25 Movies", "الأعلى مشاهدة — أفلام"), ("Top 25 Series", "الأعلى مشاهدة — مسلسلات"),
            ("Trending Movies", "الرائج الآن — أفلام"), ("Trending Series", "الرائج الآن — مسلسلات"),
            ("Popular Movies", "الأكثر شعبية — أفلام"), ("Popular Series", "الأكثر شعبية — مسلسلات"),
            ("Top Rated", "الأعلى تقييمًا"), ("Coming Soon Movies", "قريبًا — أفلام"), ("Coming Soon Series", "قريبًا — مسلسلات"),
            ("Latest Movies", "أحدث الأفلام"), ("Latest Series", "أحدث المسلسلات"), ("Live Now", "مباشر الآن"),
            ("Today", "اليوم"), ("Football", "كرة القدم"), ("Live TV", "البث المباشر"),
            ("Disney (Arabic Dub)", "ديزني — مدبلج عربي"), ("Arabic Movies", "أفلام عربية"), ("Arabic Series", "مسلسلات عربية"),
        ]
        for (en, ar) in map where name.localizedCaseInsensitiveContains(en) { return ar }
        if name.localizedCaseInsensitiveContains("Arabic Movies") { return "أفلام عربية" }
        if name.localizedCaseInsensitiveContains("Arabic Series") { return "مسلسلات عربية" }
        return name
    }

    static func defaultStyle(for name: String) -> RowStyle {
        name.localizedCaseInsensitiveContains("top 25") || name.localizedCaseInsensitiveContains("top 10") ? .top10 : .posters
    }

    /// Order used before the user changes anything.
    private static func priority(_ name: String) -> Int {
        let order = ["Top 25 Movies", "Top 25 Series", "Trending Movies", "Trending Series", "Latest Movies", "Latest Series",
                     "Popular Movies", "Popular Series", "Top Rated", "Arabic Movies", "Arabic Series", "Disney",
                     "Coming Soon Movies", "Coming Soon Series", "Live Now", "Today", "Football"]
        return order.firstIndex { name.localizedCaseInsensitiveContains($0) } ?? 100
    }

    static func load() -> [HomeRowConfig] {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let rows = try? JSONDecoder().decode([HomeRowConfig].self, from: data) else { return [] }
        return rows
    }

    static func save(_ rows: [HomeRowConfig]) {
        if let data = try? JSONEncoder().encode(rows) { UserDefaults.standard.set(data, forKey: storageKey) }
    }

    /// Saved order merged with the server's current libraries (new ones appended, removed ones dropped).
    static func merged(libraries: [JellyfinItem]) -> [HomeRowConfig] {
        let saved = load()
        func special(_ id: String, _ title: String, _ style: RowStyle = .posters) -> HomeRowConfig {
            HomeRowConfig(id: id, title: title, visible: true, style: style)
        }
        let libRows = libraries
            .filter { $0.collectionType != "livetv" }
            .sorted { priority($0.name) < priority($1.name) }
            .map { HomeRowConfig(id: $0.id, title: arabicName($0.name),
                                 // Raw download folders (TorBox) have no artwork: hidden until you turn them on.
                                 visible: !$0.name.localizedCaseInsensitiveContains("torbox"),
                                 style: defaultStyle(for: $0.name)) }
        // Continue watching comes from Trakt only (not the server).
        var defaults: [HomeRowConfig] = [
            special("trakt.continue", "أكمل المشاهدة — Trakt"),
            special("trakt.upnext", "الحلقة التالية لك"),
            special("trakt.upcoming", "قادم قريبًا لمسلسلاتك"),
        ]
        defaults += libRows.prefix(4)
        defaults += [special("platforms", "حسب المنصة"), special("trakt.watchlist", "قائمة المشاهدة — Trakt")]
        // Phase 3 shelves: live channels and TMDb lists join the Jellyfin
        // libraries and Trakt lists, so any source can become a home row.
        defaults += [special("live.favorites", "قنواتي المفضلة"),
                     special("tmdb.trending-movies", "أفلام رائجة (TMDb)"),
                     special("tmdb.trending-series", "مسلسلات رائجة (TMDb)")]
        defaults += libRows.dropFirst(4)
        defaults += [special("tmdb.top-movies", "أعلى الأفلام تقييماً (TMDb)"),
                     special("tmdb.top-series", "أعلى المسلسلات تقييماً (TMDb)"),
                     special("live.all", "كل القنوات المباشرة")]
        defaults += [special("studios", "حسب الشركة المنتجة"), special("awards", "جوائز ومهرجانات"),
                     special("libraries", "كل المكتبات", .wide)]
        guard !saved.isEmpty else { return defaults }
        let known = Set(defaults.map(\.id))
        var result = saved.filter { known.contains($0.id) }
        for row in defaults where !result.contains(where: { $0.id == row.id }) { result.append(row) }
        return result
    }
}

// MARK: - Cache-first home (Phase 3, from Nuvio's ~1 s home)

/// One title, flattened for the cache. `NotedTitle`/`TMDBTitle` are not
/// Codable, so the snapshot stores only the fields the shelf needs to
/// draw a poster and open the title again (tapping it resolves the live
/// item from the server, exactly like a fresh load).
struct CachedTitle: Codable {
    var tmdb: Int
    var kind: String
    var title: String
    var year: String?
    var poster: String?
    var backdrop: String?
    var rating: Double?
    var note: String?
    /// When the next episode first airs — the calendar groups by this
    /// date. 2026-12-09: without it, a cold launch showed the calendar
    /// from the cache with every episode under "قريباً" and no date
    /// written at all (the fresh network load fixed it only afterwards).
    /// Old snapshots decode with nil (defaulted property).
    var airDate: Date? = nil

    init(_ noted: NotedTitle) {
        let t = noted.title
        tmdb = t.id
        kind = t.kind.rawValue
        title = t.title
        year = t.year
        poster = t.posterPath
        backdrop = t.backdropPath
        rating = t.rating
        note = noted.note
        airDate = noted.airDate
    }

    var noted: NotedTitle {
        let t = TMDBTitle(id: tmdb, kind: VODKind(rawValue: kind) ?? .movie, title: title,
                          originalTitle: title, englishTitle: title, year: year,
                          posterPath: poster, backdropPath: backdrop, rating: rating, overview: nil)
        return NotedTitle(title: t, note: note, airDate: airDate)
    }
}

/// The last good home: Trakt shelves + TMDb list rows + Jellyfin
/// resume and library rows, saved after every successful refresh and
/// shown at once on the next cold launch while the network catches
/// up. Phase 4: `JellyfinItem` is `Codable` now, so the Jellyfin rows
/// are in here too (Phase 3 could not store them). Tapping a cached
/// title still resolves the live item from the server, exactly like a
/// fresh load. The snapshot is per profile (see `ProfileData`), so a
/// profile switch shows that profile's home, not the household's.
struct HomeSnapshot: Codable {
    var continueWatching: [CachedTitle] = []
    var upNext: [CachedTitle] = []
    var upcoming: [CachedTitle] = []
    var watchlist: [CachedTitle] = []
    var tmdbRows: [String: [CachedTitle]] = [:]
    /// Phase 4: the server's "resume" row and the visible library
    /// rows, as the server returned them.
    var jellyfinResume: [JellyfinItem] = []
    var jellyfinRows: [String: [JellyfinItem]] = [:]
    var savedAt = Date()

    init(continueWatching: [NotedTitle], upNext: [NotedTitle], upcoming: [NotedTitle],
         watchlist: [NotedTitle], tmdbRows: [String: [NotedTitle]],
         jellyfinResume: [JellyfinItem] = [], jellyfinRows: [String: [JellyfinItem]] = [:]) {
        self.continueWatching = continueWatching.map(CachedTitle.init)
        self.upNext = upNext.map(CachedTitle.init)
        self.upcoming = upcoming.map(CachedTitle.init)
        self.watchlist = watchlist.map(CachedTitle.init)
        self.tmdbRows = tmdbRows.mapValues { $0.map(CachedTitle.init) }
        self.jellyfinResume = jellyfinResume
        self.jellyfinRows = jellyfinRows
    }

    /// Phase 4: the snapshot key is per profile.
    private static var key: String { ProfileData.scopedKey("home.snapshot.v1") }

    var isEmpty: Bool {
        continueWatching.isEmpty && upNext.isEmpty && upcoming.isEmpty && watchlist.isEmpty
            && tmdbRows.values.allSatisfy(\.isEmpty)
            && jellyfinResume.isEmpty && jellyfinRows.values.allSatisfy(\.isEmpty)
    }

    static func load() -> HomeSnapshot? {
        guard let data = UserDefaults.standard.data(forKey: key),
              let snap = try? JSONDecoder().decode(HomeSnapshot.self, from: data) else { return nil }
        // Older than a week: the network refresh will replace it anyway,
        // but do not show a stale week-old home as if it were fresh.
        if Date().timeIntervalSince(snap.savedAt) > 7 * 24 * 3600 { return nil }
        return snap
    }

    func save() {
        guard !isEmpty else { return }
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}

// MARK: - Home

struct JellyfinHomeView: View {
    let client: JellyfinClient

    @Environment(AppStore.self) private var store
    @State private var libraries: [JellyfinItem] = []
    @State private var rows: [HomeRowConfig] = []
    @State private var rowItems: [String: [JellyfinItem]] = [:]
    @State private var resume: [JellyfinItem] = []
    @State private var traktWatchlist: [NotedTitle] = []
    @State private var traktContinue: [NotedTitle] = []
    @State private var traktUpNext: [NotedTitle] = []
    @State private var traktUpcoming: [NotedTitle] = []
    @State private var localRecent: [NotedTitle] = []
    @State private var platforms: [StreamingPlatform] = []
    // Phase 3 shelves: TMDb list rows (keyed by row id) and live channels
    // for the "live.favorites" / "live.all" rows.
    @State private var tmdbRows: [String: [NotedTitle]] = [:]
    @State private var liveChannels: [Channel] = []
    @Environment(IPTVStore.self) private var iptv
    @State private var error: String?
    @State private var loaded = false
    /// Hero Play pressed: resolving the title on the server.
    @State private var heroBusy = false
    /// Hero Play resolved to a film: pick a copy, then play it.
    @State private var heroPick: HeroPickRequest?
    /// Hero Play resolved to a series, or not found on the server: show details.
    @State private var heroDetail: HeroDetailRequest?
    @AppStorage(HomeLayout.storageKey) private var layoutData = Data()
    /// Phase 6 scroll fix: keyboard arrows / wheel position (Mac) and PageUp/Down.
    @State private var scrollPoint = CGPoint.zero

    /// Source-picker request for a Hero title (mirrors ItemDetailView's PickRequest).
    private struct HeroPickRequest: Identifiable {
        let id = UUID()
        let item: JellyfinItem
        let resume: Bool
    }

    /// Detail-screen request for a Hero title.
    private struct HeroDetailRequest: Identifiable {
        let id = UUID()
        let title: TMDBTitle
        /// The series on the server, when the title was found; nil opens the
        /// TMDb resolver, which shows the "not on your server" state.
        let item: JellyfinItem?
    }

    var body: some View {
        Group {
            if let error, libraries.isEmpty {
                MessageView(icon: "wifi.exclamationmark", title: "تعذّر الاتصال بالسيرفر", message: error) {
                    Task { await load() }
                }
            } else if !loaded {
                ProgressView()
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: px(26)) {
                        if heroItems.isEmpty { AZLogo(height: px(64)).padding(.top, px(10)) }
                        if !heroItems.isEmpty {
                            HomeHeroSection(rowTitle: "متابعة المشاهدة", items: heroItems,
                                            onPlay: playHero) { dropFromContinue($0) }
                        }
                        if TMDBSettings.apiKey == nil {
                            Label("أضف مفتاح TMDb من الإعدادات لتظهر البوسترات العربية وقوائم المنصات والجوائز.",
                                  systemImage: "sparkles")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        ForEach(rows.filter(\.visible)) { row in
                            rowView(row)
                        }
                    }
                    .padding(.bottom, px(60))
                }
                .verticalScrollInput(point: $scrollPoint)
            }
        }
        .task { await load() }
        .onAppear {
            if loaded { Task { resume = (try? await client.resume()) ?? resume } }
        }
        .onChange(of: layoutData) { _, _ in rows = HomeLayout.merged(libraries: libraries) }
        .onReceive(NotificationCenter.default.publisher(for: WatchProgress.didChange)) { _ in
            Task { await refreshWatching() }
        }
        .onReceive(NotificationCenter.default.publisher(for: TraktService.listsChanged)) { _ in
            Task {
                let trakt = TraktService.shared
                traktWatchlist = await Self.titles(for: ((try? await trakt.watchlist(.movie)) ?? []) + ((try? await trakt.watchlist(.series)) ?? []))
            }
        }
        .fullScreen(item: $heroPick) { request in
            SourcePickerView(item: request.item, client: client) { source in
                // Let the sheet close before the player opens (same delay as ItemDetailView).
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                    client.play(request.item, source: source, resume: request.resume, onFinished: {
                        Task { await refreshWatching() }
                    })
                }
            }
        }
        .fullScreen(item: $heroDetail) { request in
            NavigationStack {
                if let item = request.item {
                    ItemDetailView(item: item, client: client)
                } else {
                    TMDBResolveView(title: request.title, client: client)
                }
            }
        }
        .overlay {
            if heroBusy {
                VStack(spacing: 20) {
                    ProgressView().controlSize(.large)
                    Text("جارٍ البحث في سيرفرك…").font(.headline)
                }
                .padding(40)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
            }
        }
    }

    /// Hero Play: find the title on the server (same search as TMDBResolveView),
    /// then play a film straight away via the copy picker, or open the detail
    /// screen for a series (episode choice lives there) and for titles the
    /// server does not have (the resolver shows its not-found state).
    private func playHero(_ hero: HeroCardItem) {
        heroBusy = true
        Task {
            defer { heroBusy = false }
            guard let match = await resolveHero(hero) else {
                heroDetail = HeroDetailRequest(title: hero.title, item: nil)
                return
            }
            if match.isSeries {
                heroDetail = HeroDetailRequest(title: hero.title, item: match)
            } else {
                heroPick = HeroPickRequest(item: match, resume: (hero.progress ?? 0) > 0)
            }
        }
    }

    private func resolveHero(_ hero: HeroCardItem) async -> JellyfinItem? {
        let title = hero.title
        for term in [title.englishTitle, title.originalTitle, title.title].compactMap({ $0 }).filter({ !$0.isEmpty }) {
            if let hits = try? await client.searchTitles(term, kind: title.kind) {
                let year = Int(title.year ?? "")
                if let hit = hits.first(where: { h in year == nil || h.year.map { abs($0 - year!) <= 1 } ?? true }) {
                    return hit
                }
            }
        }
        return nil
    }

    @ViewBuilder
    private func rowView(_ row: HomeRowConfig) -> some View {
        switch row.id {
        case "continue":
            if !resume.isEmpty {
                Shelf(row.title) { ForEach(resume) { ItemCard(item: $0, client: client) } }
            }
        case "libraries":
            Shelf(row.title) { ForEach(libraries) { LibraryTile(library: $0, client: client) } }
        case "platforms":
            if !platforms.isEmpty {
                Shelf(row.title) {
                    ForEach(platforms) { p in
                        NavigationLink(value: Route.curated(.platform(p, .movie))) { PlatformTile(platform: p) }
                            .cardButtonStyle()
                    }
                }
            }
        case "studios":
            if TMDBSettings.apiKey != nil {
                Shelf(row.title) {
                    ForEach(Studio.all) { studio in
                        NavigationLink(value: Route.curated(.studio(studio))) { StudioTile(studio: studio) }
                            .cardButtonStyle()
                    }
                }
            }
        case "awards":
            if TMDBSettings.apiKey != nil {
                Shelf(row.title) {
                    ForEach(AwardLists.all) { award in
                        NavigationLink(value: Route.curated(.award(award.id))) { AwardTile(award: award) }
                            .cardButtonStyle()
                    }
                }
            }
        case "live.favorites":
            // Only shows when you have favourited a channel (long-press a
            // channel → "أضف إلى المفضلة"). Empty until then, by design.
            let favs = liveChannels.filter { iptv.isFavorite($0) }
            if !favs.isEmpty {
                Shelf(row.title) { ForEach(favs) { ChannelCard(channel: $0) } }
            }
        case "live.all":
            if !liveChannels.isEmpty {
                Shelf(row.title) { ForEach(Array(liveChannels.prefix(12))) { ChannelCard(channel: $0) } }
            }
        case "tmdb.trending-movies", "tmdb.trending-series", "tmdb.top-movies", "tmdb.top-series":
            // Empty when there is no TMDb key — the row simply stays
            // hidden instead of showing an error.
            notedShelf(row.title, tmdbRows[row.id] ?? [])
        case "trakt.watchlist": notedShelf(row.title, traktWatchlist)
        case "trakt.continue": if heroItems.isEmpty { notedShelf(row.title, traktContinue) }
        case "trakt.upnext": if heroItems.isEmpty { notedShelf(row.title, traktUpNext) }
        case "trakt.upcoming": UpcomingCalendarView(title: row.title, items: traktUpcoming)
        default:
            if let items = rowItems[row.id], !items.isEmpty {
                if row.style == .top10 {
                    Top10Row(title: row.title, items: Array(items.prefix(10)), client: client)
                } else {
                    Shelf(row.title) { ForEach(items) { ItemCard(item: $0, client: client) } }
                }
            }
        }
    }

    /// Continue watching (Trakt) then the next episode of your shows, as wide cards under the header.
    private var heroItems: [HeroCardItem] {
        let rows = layoutRows
        guard rows.contains(where: { ($0.id == "trakt.continue" || $0.id == "trakt.upnext") && $0.visible }) else { return [] }
        // Same title here and on Trakt (watched on the Mac, the TV or Strand): keep whichever is newer.
        var newest: [String: NotedTitle] = [:]
        for n in localRecent + traktContinue where !WatchProgress.isHidden(n.title.key, watchedAt: n.updated) {
            if let old = newest[n.title.key], (old.updated ?? .distantPast) >= (n.updated ?? .distantPast) { continue }
            newest[n.title.key] = n
        }
        let watching = newest.values.sorted { ($0.updated ?? .distantPast) > ($1.updated ?? .distantPast) }
        var seen = Set(watching.map(\.title.key))
        let next = traktUpNext.filter { !WatchProgress.isHidden($0.title.key, watchedAt: nil) && seen.insert($0.title.key).inserted }
        return (watching + next).map { HeroCardItem($0) }
    }

    private var layoutRows: [HomeRowConfig] { rows }

    /// Long press → "remove from continue watching": gone here at once, then from Trakt (and so from Strand).
    private func dropFromContinue(_ item: HeroCardItem) {
        let t = item.title
        WatchProgress.hide(t.key)
        WatchProgress.forget(tmdb: t.id, isSeries: t.kind == .series)
        withAnimation(.easeInOut(duration: Theme.motionStandard)) {
            localRecent.removeAll { $0.title.key == t.key }
            traktContinue.removeAll { $0.title.key == t.key }
            traktUpNext.removeAll { $0.title.key == t.key }
        }
        Task { await TraktService.shared.dropFromContinue(t.kind, tmdb: t.id) }
    }

    @ViewBuilder
    private func notedShelf(_ title: String, _ items: [NotedTitle]) -> some View {
        if !items.isEmpty {
            Shelf(title) { ForEach(items) { TMDBCard(title: $0.title, note: $0.note) } }
        }
    }

    private func load() async {
        // Cache-first home (Phase 3, from Nuvio; Phase 4: the Jellyfin
        // resume and library rows are cached too, now that
        // JellyfinItem is Codable): show the last good home at once,
        // then refresh it from the network below.
        if let snap = HomeSnapshot.load() {
            traktContinue = snap.continueWatching.map(\.noted)
            traktUpNext = snap.upNext.map(\.noted)
            traktUpcoming = snap.upcoming.map(\.noted)
            traktWatchlist = snap.watchlist.map(\.noted)
            tmdbRows = snap.tmdbRows.mapValues { $0.map(\.noted) }
            resume = snap.jellyfinResume
            rowItems = snap.jellyfinRows
            loaded = true
        }
        do {
            let libs = try await client.libraries()
            libraries = libs
            rows = HomeLayout.merged(libraries: libs)
            loaded = true
            error = nil
            // Live channels for the live rows, in the background: each
            // playlist loads once, and the Channels tab reuses this
            // same store, so this is not a second copy.
            Task {
                for playlist in store.playlists { await iptv.load(playlist) }
                liveChannels = iptv.allChannels
            }
            async let resumeItems = client.resume()
            // Load visible library rows in parallel, keeping the server's own order (rankings).
            let wanted = rows.filter(\.visible).compactMap { r in libs.first { $0.id == r.id } }
            await withTaskGroup(of: (String, [JellyfinItem]).self) { group in
                for lib in wanted {
                    group.addTask { (lib.id, (try? await client.rowItems(lib, limit: 25)) ?? []) }
                }
                for await (id, items) in group { rowItems[id] = items }
            }
            resume = (try? await resumeItems) ?? []
            if TMDBSettings.apiKey != nil {
                platforms = (try? await TMDB.shared.platforms()) ?? []
                // TMDb list rows (trending / top rated), in parallel.
                let wantedTMDB = rows.filter(\.visible).map(\.id).filter { $0.hasPrefix("tmdb.") }
                await withTaskGroup(of: (String, [NotedTitle]).self) { group in
                    for id in wantedTMDB {
                        group.addTask { (id, (try? await Self.tmdbList(for: id)) ?? []) }
                    }
                    for await (id, items) in group { tmdbRows[id] = items }
                }
            }
            localRecent = await Self.localTitles()
            if TraktService.shared.isLinked {
                let trakt = TraktService.shared
                async let playback = Self.titles(for: (try? await trakt.playback()) ?? [])
                async let next = Self.titles(for: (try? await trakt.upNext()) ?? [])
                async let soon = Self.titles(for: (try? await trakt.upcoming()) ?? [])
                async let list = Self.titles(for: ((try? await trakt.watchlist(.movie)) ?? []) + ((try? await trakt.watchlist(.series)) ?? []))
                (traktContinue, traktUpNext, traktUpcoming, traktWatchlist) = await (playback, next, soon, list)
                await trakt.loadWatched()
                await trakt.loadWatchlistKeys()
            }
            // Keep this good home for the next cold launch (cache-first).
            HomeSnapshot(continueWatching: traktContinue, upNext: traktUpNext, upcoming: traktUpcoming,
                         watchlist: traktWatchlist, tmdbRows: tmdbRows,
                         jellyfinResume: resume, jellyfinRows: rowItems).save()
        } catch JellyfinError.unauthorized {
            store.setSession(nil)
        } catch {
            self.error = error.localizedDescription
            loaded = true
        }
    }

    /// What you're watching on this device first, then Trakt (reloaded whenever the player closes).
    private func refreshWatching() async {
        localRecent = await Self.localTitles()
        try? await Task.sleep(for: .seconds(2))          // let Trakt record the stop first
        guard TraktService.shared.isLinked else { return }
        let trakt = TraktService.shared
        async let playback = Self.titles(for: (try? await trakt.playback()) ?? [])
        async let next = Self.titles(for: (try? await trakt.upNext()) ?? [])
        (traktContinue, traktUpNext) = await (playback, next)
        localRecent = await Self.localTitles()
    }

    /// Titles in progress on this device, newest first, with "S04E06 · name · 30٪" notes.
    static func localTitles() async -> [NotedTitle] {
        let recents = Array(WatchProgress.recents.prefix(12))
        let resolved = await withTaskGroup(of: (Int, TMDBTitle?).self) { group in
            for (i, r) in recents.enumerated() {
                group.addTask { (i, try? await TMDB.shared.details(r.tmdb, kind: r.isSeries ? .series : .movie)) }
            }
            var out: [Int: TMDBTitle] = [:]
            for await (i, t) in group { if let t { out[i] = t } }
            return out
        }
        return recents.enumerated().compactMap { i, r in
            let title = resolved[i] ?? TMDBTitle(id: r.tmdb, kind: r.isSeries ? .series : .movie, title: r.title,
                                                originalTitle: r.title, englishTitle: r.title, year: nil, posterPath: nil,
                                                backdropPath: nil, rating: nil, overview: nil)
            var parts: [String] = []
            if let s = r.season, let e = r.episode { parts.append(String(format: "S%02dE%02d", s, e)) }
            if let name = r.episodeTitle { parts.append(name) }
            parts.append("\(max(1, Int(r.fraction * 100)))٪")
            return NotedTitle(title: title, note: parts.joined(separator: " · "), updated: r.fraction > 0 ? r.updated : nil)
        }
    }

    /// One TMDb list row: trending from TMDb's trending feed, top rated
    /// from a rating-sorted discover. Empty (not an error) without a key.
    static func tmdbList(for id: String) async throws -> [NotedTitle] {
        let titles: [TMDBTitle]
        switch id {
        case "tmdb.trending-movies": titles = try await TMDB.shared.trending(.movie)
        case "tmdb.trending-series": titles = try await TMDB.shared.trending(.series)
        case "tmdb.top-movies": titles = try await TMDB.shared.discover(.movie, filters: [:], sort: .rating, page: 1)
        case "tmdb.top-series": titles = try await TMDB.shared.discover(.series, filters: [:], sort: .rating, page: 1)
        default: return []
        }
        return titles.map { NotedTitle(title: $0, note: nil) }
    }

    /// Trakt entries → TMDb titles (Arabic posters) with their note (episode / date), keeping Trakt's order.
    static func titles(for entries: [TraktEntry]) async -> [NotedTitle] {
        let notes = entries.map { e -> String? in
            if let p = e.progress { return (e.episode.map { "\($0) · " } ?? "") + "\(Int(p))٪" }
            return e.episode
        }
        let resolved = await withTaskGroup(of: (Int, TMDBTitle?).self) { group in
            for (i, e) in entries.prefix(30).enumerated() {
                group.addTask {
                    if let id = e.ids.tmdb, let t = try? await TMDB.shared.details(id, kind: e.kind) { return (i, t) }
                    return (i, TMDBTitle(id: e.ids.tmdb ?? 0, kind: e.kind, title: e.title, originalTitle: e.title,
                                         englishTitle: e.title, year: e.year, posterPath: nil, backdropPath: nil,
                                         rating: nil, overview: nil))
                }
            }
            var out: [(Int, TMDBTitle)] = []
            for await (i, t) in group { if let t { out.append((i, t)) } }
            return out
        }
        var seen = Set<String>()
        return resolved.sorted { $0.0 < $1.0 }
            .filter { seen.insert($0.1.key).inserted }
            .map { NotedTitle(title: $0.1, note: notes[$0.0], updated: entries[$0.0].pausedAt,
                              airDate: entries[$0.0].firstAired) }
    }
}

struct NotedTitle: Identifiable {
    let title: TMDBTitle
    let note: String?
    /// When it was last watched (this device or Trakt), to keep the newest of the two.
    var updated: Date? = nil
    /// When the next episode first airs (Phase 2: the calendar groups by
    /// this date). Only set for Trakt upcoming entries; nil elsewhere.
    var airDate: Date? = nil
    var id: String { title.key }
}

// MARK: - Upcoming calendar (Phase 2, from Stremio's Calendar;
// 2026-12-08: reshaped into the small tidy calendar Abdulaziz asked
// for, after Strand's "Upcoming" row / Library calendar: exact days
// with their dates, the episodes airing in each day, nothing else.
// Same data (Trakt `first_aired`, real only — no invented entries)
// and the same wide episode cards with the same tap behaviour; only
// the grouping changed (exact days instead of today/tomorrow/week
// buckets) and the date moved out of the card's red badge into a
// quiet date block, so the section reads as one calm calendar
// instead of four stacked shelves. "Beautiful, luxurious, smooth
// and calm" over density: one paper panel, hairline day separators,
// no extra chrome.

/// "Coming soon for your shows" as a small calendar: one day per
/// section, each with its real date (weekday, day number, month) and
/// the episodes airing that day. Episodes that already aired fold
/// into today (still the nearest day), and the rare entry with no air
/// date goes last under "قريباً".
struct UpcomingCalendarView: View {
    let title: String
    let items: [NotedTitle]

    private struct DayGroup: Identifiable {
        let id: String
        /// nil = no air date ("قريباً").
        let day: Date?
        let items: [NotedTitle]
    }

    private static let arabic = Locale(identifier: "ar")

    private var groups: [DayGroup] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        var buckets: [Date: [NotedTitle]] = [:]
        var soon: [NotedTitle] = []
        for item in items {
            guard let air = item.airDate else { soon.append(item); continue }
            // Aired already (earlier today / a late-night airing): still
            // the nearest day, shown under today.
            let day = max(calendar.startOfDay(for: air), today)
            buckets[day, default: []].append(item)
        }
        var out = buckets.keys.sorted().map { day in
            DayGroup(id: day.formatted(.iso8601.year().month().day()),
                     day: day,
                     items: buckets[day]!.sorted { ($0.airDate ?? .distantFuture) < ($1.airDate ?? .distantFuture) })
        }
        if !soon.isEmpty { out.append(DayGroup(id: "soon", day: nil, items: soon)) }
        return out
    }

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: px(20)) {
                SectionTitle(text: title)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(groups) { group in
                        HStack(alignment: .top, spacing: px(28)) {
                            dateBlock(for: group)
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(alignment: .top, spacing: px(40)) {
                                    ForEach(group.items.map { HeroCardItem($0, isUpcoming: true) }) { item in
                                        // The date lives in the date block
                                        // now, so the card drops its red
                                        // date badge instead of repeating it.
                                        WideEpisodeCard(item: item, hideBadge: true)
                                    }
                                }
                                .padding(.vertical, px(20))
                            }
                            .scrollClipDisabled()
                        }
                        .padding(.vertical, px(16))
                        if group.id != groups.last?.id {
                            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
                        }
                    }
                }
                .padding(.horizontal, px(28))
                .background(Theme.paper, in: RoundedRectangle(cornerRadius: px(18)))
            }
        }
    }

    /// The calendar's date: weekday, big day number, the full date
    /// written out (day + month + year), a quiet "اليوم" / "غداً" pill
    /// when it applies, and how many episodes air that day. Undated
    /// items get "قريباً" with no date at all.
    private func dateBlock(for group: DayGroup) -> some View {
        VStack(alignment: .leading, spacing: px(4)) {
            if let day = group.day {
                Text(day.formatted(.dateTime.weekday(.wide).locale(Self.arabic)))
                    .font(.system(size: px(24), weight: .bold))
                    .foregroundStyle(Theme.cream)
                Text(day.formatted(.dateTime.day().locale(Self.arabic)))
                    .font(Theme.display(64))
                    .foregroundStyle(Theme.cream)
                // 2026-12-09: the full date written out in one line
                // (day + month + year) — the month name alone read as
                // "no date written", so the date is now explicit.
                Text(day.formatted(.dateTime.day().month(.wide).year().locale(Self.arabic)))
                    .font(.system(size: px(20), weight: .semibold))
                    .foregroundStyle(Theme.cream)
                if Calendar.current.isDateInToday(day) {
                    Text("اليوم")
                        .font(.system(size: px(18), weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, px(12)).padding(.vertical, px(4))
                        .background(Theme.red, in: Capsule())
                } else if Calendar.current.isDateInTomorrow(day) {
                    Text("غداً")
                        .font(.system(size: px(18), weight: .bold))
                        .foregroundStyle(Theme.cream)
                        .padding(.horizontal, px(12)).padding(.vertical, px(4))
                        .background(Color.white.opacity(0.10), in: Capsule())
                }
            } else {
                Text("قريباً")
                    .font(Theme.display(40))
                    .foregroundStyle(Theme.cream)
                Text("بلا تاريخ عرض")
                    .font(.system(size: px(20)))
                    .foregroundStyle(.secondary)
            }
            Text(countText(group.items.count))
                .font(.system(size: px(18)))
                .foregroundStyle(.secondary)
        }
        .frame(width: px(200), alignment: .leading)
        .padding(.top, px(20))
    }

    private func countText(_ n: Int) -> String {
        switch n {
        case 1: return "حلقة واحدة"
        case 2: return "حلقتان"
        default: return "\(n) حلقات"
        }
    }
}

/// ✓ for a watched film, 👁 for a series you follow (from Trakt).
struct WatchedMark: View {
    let watched: Bool
    let following: Bool
    var body: some View {
        if watched || following {
            Image(systemName: watched ? "checkmark.circle.fill" : "eye.circle.fill")
                .font(.system(size: px(30)))
                .foregroundStyle(Theme.ink, watched ? Theme.red : Theme.cream)
                .shadow(color: .black.opacity(0.5), radius: 4)
                .padding(px(8))
        }
    }
}

// MARK: - Top 10 (big numbers)

struct Top10Row: View {
    let title: String
    let items: [JellyfinItem]
    let client: JellyfinClient

    var body: some View {
        VStack(alignment: .leading, spacing: px(6)) {
            SectionTitle(text: title)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: px(36)) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        Top10Card(rank: index + 1, item: item, client: client)
                    }
                }
                .padding(.vertical, px(34))
            }
            .scrollClipDisabled()
        }
        .rowFocusSection()
    }
}

struct RankNumber: View {
    let rank: Int
    var body: some View {
        ZStack {
            // Cream outline made from offset copies, ink fill on top.
            ForEach(Array([(-3, -3), (3, -3), (-3, 3), (3, 3), (0, 4), (0, -4), (4, 0), (-4, 0)].enumerated()), id: \.offset) { _, o in
                Text("\(rank)").foregroundStyle(Theme.cream).offset(x: px(CGFloat(o.0)), y: px(CGFloat(o.1)))
            }
            Text("\(rank)").foregroundStyle(
                LinearGradient(colors: [Theme.ink, Theme.paper], startPoint: .top, endPoint: .bottom))
        }
        .font(.system(size: px(rank >= 10 ? 220 : 280), weight: .black).width(.compressed))
        .environment(\.layoutDirection, .leftToRight)
    }
}

private struct Top10Card: View {
    let rank: Int
    let item: JellyfinItem
    let client: JellyfinClient
    @State private var art: ResolvedArt?

    var body: some View {
        VStack(alignment: .center, spacing: px(12)) {
            HStack(alignment: .bottom, spacing: px(-46)) {
                RankNumber(rank: rank)
                    .offset(y: px(30))
                    .zIndex(0)
                NavigationLink(value: Route.item(item)) {
                    // The poster view loads its own artwork, so it refreshes when the Arabic poster arrives.
                    ArabicItemPoster(item: item, client: client, size: CGSize(width: px(230), height: px(345)),
                                     overlayLogo: false)
                        .overlay(alignment: .topTrailing) {
                            WatchedMark(watched: TraktService.shared.isWatched(movie: item),
                                        following: item.isSeries && TraktService.shared.isFollowing(show: item))
                        }
                }
                .cardButtonStyle()
                .titleMenu(kind: item.listKind, tmdb: item.tmdbId)
                .zIndex(1)
            }
            .environment(\.layoutDirection, .leftToRight)
            LogoOrTitle(logo: art?.logo ?? client.logoURL(for: item), title: item.name,
                        width: px(240), height: px(70))
        }
        .task(id: item.id) { art = await ArtResolver.shared.art(for: item, client: client) }
    }
}

/// A logo image that reports failure (no "Aa" placeholder): shows `fallback` text instead.
struct LogoImage: View {
    let url: URL?
    let fallback: String?
    let width: CGFloat
    let height: CGFloat
    var fallbackSize: CGFloat = 60
    @State private var image: CGImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fit)
                    .frame(width: width, height: height, alignment: .leading)
            } else if failed || url == nil, let fallback {
                Text(fallback)
                    .font(Theme.display(fallbackSize))
                    .foregroundStyle(Theme.cream)
                    .lineLimit(2).minimumScaleFactor(0.5)
                    .frame(maxWidth: width, alignment: .leading)
            } else {
                Color.clear.frame(width: width, height: height)
            }
        }
        .task(id: url) {
            guard let url else { failed = true; return }
            let loaded = await ImagePipeline.shared.load(url, maxPixel: max(width, height) * 2)
            guard !Task.isCancelled else { return }
            image = loaded
            failed = loaded == nil
        }
    }
}

/// The film's own title logo; falls back to the name in the display face.
struct LogoOrTitle: View {
    let logo: URL?
    let title: String
    let width: CGFloat
    let height: CGFloat
    @State private var failed = false

    var body: some View {
        Group {
            if let logo, !failed {
                RemoteImage(url: logo, width: width, height: height, fit: true, placeholder: "textformat")
                    .background(Color.clear)
            } else {
                Text(title.uppercased())
                    .font(Theme.display(30))
                    .foregroundStyle(Theme.cream)
                    .lineLimit(2).minimumScaleFactor(0.5)
                    .multilineTextAlignment(.center)
                    .frame(width: width, height: height)
            }
        }
    }
}

// MARK: - Poster with Arabic artwork

/// Arabic poster (TMDb) or server poster, with the title logo laid over the bottom.
struct ArabicItemPoster: View {
    let item: JellyfinItem
    let client: JellyfinClient
    let size: CGSize
    var overlayLogo = true
    @State private var art: ResolvedArt?

    var body: some View {
        ZStack(alignment: .bottom) {
            RemoteImage(url: art?.poster ?? client.imageURL(item.id, maxHeight: Int(size.height * 2)),
                        width: size.width, height: size.height, placeholder: item.isSeries ? "tv" : "film")
            if overlayLogo, let art, !art.posterIsArabic, let logo = art.logo ?? client.logoURL(for: item) {
                LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)
                RemoteImage(url: logo, width: size.width * 0.84, height: size.height * 0.22, fit: true, placeholder: "textformat")
                    .padding(.bottom, size.height * 0.04)
            }
        }
        .frame(width: size.width, height: size.height)
        .task(id: item.id) { art = await ArtResolver.shared.art(for: item, client: client) }
    }
}

// MARK: - TMDb-sourced cards (platforms, awards, Trakt)

struct TMDBCard: View {
    let title: TMDBTitle
    var rank: Int? = nil
    var note: String? = nil
    @State private var art: ResolvedArt?

    var body: some View {
        VStack(spacing: px(10)) {
            NavigationLink(value: Route.tmdb(title)) {
                ZStack(alignment: .bottom) {
                    RemoteImage(url: art?.poster ?? TMDBSettings.imageURL(title.posterPath),
                                width: px(240), height: px(360), placeholder: title.kind == .series ? "tv" : "film")
                    if let logo = art?.logo, art?.posterIsArabic == false {
                        LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)
                        RemoteImage(url: logo, width: px(200), height: px(80), fit: true, placeholder: "textformat")
                            .padding(.bottom, px(12))
                    }
                }
                .frame(width: px(240), height: px(360))
                .overlay(alignment: .topTrailing) {
                    WatchedMark(watched: title.kind == .movie && TraktService.shared.isWatched(title),
                                following: title.kind == .series && TraktService.shared.isWatched(title))
                }
            }
            .cardButtonStyle()
            .titleMenu(title)
            Text(title.title).font(.caption).lineLimit(1).frame(width: px(240))
            if let note { Text(note).font(.caption2).foregroundStyle(.secondary).lineLimit(1).frame(width: px(240)) }
        }
        .task(id: title.key) { art = await ArtResolver.shared.art(for: title) }
    }
}

struct PlatformTile: View {
    let platform: StreamingPlatform
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: [Color(white: 0.16), Color(white: 0.08)], startPoint: .top, endPoint: .bottom)
            HStack(spacing: px(18)) {
                RemoteImage(url: TMDBSettings.imageURL(platform.logoPath, size: "w154"), width: px(96), height: px(96), placeholder: "play.tv")
                    .clipShape(RoundedRectangle(cornerRadius: px(20)))
                VStack(alignment: .leading, spacing: px(4)) {
                    Text(platform.name).font(Theme.display(34)).foregroundStyle(Theme.cream).lineLimit(1).minimumScaleFactor(0.6)
                    Text("أفلام ومسلسلات").font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(px(22))
        }
        .frame(width: px(400), height: px(160))
    }
}

struct StudioTile: View {
    let studio: Studio
    @State private var logo: String?

    var body: some View {
        ZStack {
            Theme.cream
            if let logo {
                RemoteImage(url: TMDBSettings.imageURL(logo, size: "w300"), width: px(300), height: px(110), fit: true, placeholder: "")
            } else {
                Text(studio.name).font(Theme.display(36)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.5)
                    .padding(px(20))
            }
        }
        .frame(width: px(400), height: px(160))
        .task { logo = await TMDB.shared.companyLogo(studio.id) }
    }
}

struct AwardTile: View {
    let award: AwardLists.Award
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: [Color(red: 0.55, green: 0.42, blue: 0.12), Color(red: 0.18, green: 0.13, blue: 0.04)],
                           startPoint: .topTrailing, endPoint: .bottomLeading)
            Image(systemName: award.id == "oscar" ? "trophy.fill" : "leaf.fill")
                .font(.system(size: px(120)))
                .foregroundStyle(.white.opacity(0.12))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(px(16))
            VStack(alignment: .leading, spacing: px(4)) {
                Text(award.title).font(Theme.display(36)).foregroundStyle(Theme.cream)
                Text(award.subtitle).font(.caption).foregroundStyle(Theme.cream)
            }
            .padding(px(22))
        }
        .frame(width: px(400), height: px(160))
    }
}

// MARK: - Curated list screen

enum CuratedSource: Hashable {
    case platform(StreamingPlatform, VODKind)
    case studio(Studio)
    case award(String)
}

struct CuratedListView: View {
    let source: CuratedSource
    @State private var titles: [TMDBTitle] = []
    @State private var loading = true
    @State private var error: String?
    @State private var kind: VODKind = .movie
    @AppStorage("curated.sort") private var sortRaw = TMDB.DiscoverSort.popular.rawValue
    @State private var page = 1
    @State private var exhausted = false

    private var sort: TMDB.DiscoverSort { TMDB.DiscoverSort(rawValue: sortRaw) ?? .popular }
    private var isAward: Bool { if case .award = source { return true }; return false }

    private var heading: String {
        switch source {
        case .platform(let p, _): return p.name
        case .studio(let s): return s.name
        case .award(let id): return AwardLists.all.first { $0.id == id }?.title ?? ""
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: px(24)) {
                SectionTitle(text: heading, size: 56)
                controls
                if let error, titles.isEmpty {
                    Text(error).foregroundStyle(.red)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: px(240), maximum: px(240)), spacing: px(48))],
                              alignment: .leading, spacing: px(50)) {
                        ForEach(titles) { t in
                            TMDBCard(title: t, note: t.year).onAppear {
                                if t.id == titles.last?.id { Task { await loadMore() } }
                            }
                        }
                    }
                    if loading { ProgressView().frame(maxWidth: .infinity, minHeight: px(200)) }
                }
            }
            .padding(.vertical, px(30))
        }
        .task(id: "\(kind.rawValue)|\(sortRaw)") { await reload() }
        .onAppear { if case .platform(_, let k) = source { kind = k } }
    }

    private var controls: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: px(14)) {
                if case .platform = source {
                    ForEach([VODKind.movie, .series], id: \.self) { k in
                        Button { kind = k } label: {
                            Text(k.label).fontWeight(kind == k ? .bold : .regular)
                                .foregroundStyle(kind == k ? Theme.cream : Color.primary)
                        }
                        .tint(kind == k ? Theme.red : nil)
                    }
                }
                ForEach(TMDB.DiscoverSort.allCases) { option in
                    Button { sortRaw = option.rawValue } label: {
                        Label(option.label, systemImage: icon(option))
                            .foregroundStyle(sort == option ? Theme.cream : Color.primary)
                    }
                    .tint(sort == option ? Theme.red : nil)
                }
            }
            .padding(.vertical, px(10))
        }
        .scrollClipDisabled()
    }

    private func icon(_ s: TMDB.DiscoverSort) -> String {
        switch s {
        case .popular: return "flame"
        case .newest: return "calendar"
        case .rating: return "star"
        case .alphabetical: return "textformat.abc"
        }
    }

    private func reload() async {
        titles = []; page = 1; exhausted = false
        await loadMore()
    }

    private func loadMore() async {
        guard !exhausted else { return }
        loading = true
        defer { loading = false }
        do {
            var batch: [TMDBTitle]
            switch source {
            case .platform(let p, _):
                batch = try await TMDB.shared.discover(kind, filters: ["with_watch_providers": String(p.id), "watch_region": "SA"],
                                                       sort: sort, page: page)
            case .studio(let studio):
                batch = try await TMDB.shared.discover(.movie, filters: ["with_companies": String(studio.id)], sort: sort, page: page)
            case .award(let id):
                exhausted = true
                guard let award = AwardLists.all.first(where: { $0.id == id }) else { return }
                batch = await AwardLists.resolve(award)
                switch sort {
                case .popular: break
                case .newest: batch.sort { ($0.year ?? "") > ($1.year ?? "") }
                case .rating: batch.sort { ($0.rating ?? 0) > ($1.rating ?? 0) }
                case .alphabetical: batch.sort { ($0.englishTitle ?? $0.title) < ($1.englishTitle ?? $1.title) }
                }
            }
            if batch.isEmpty || page >= 15 { exhausted = true }
            let known = Set(titles.map(\.key))
            titles += batch.filter { !known.contains($0.key) }
            page += 1
            error = nil
        } catch {
            self.error = error.localizedDescription
            exhausted = true
        }
    }
}

/// Opens a TMDb title on your server (search by name/year); otherwise shows its details.
struct TMDBResolveView: View {
    let title: TMDBTitle
    let client: JellyfinClient?
    @State private var match: JellyfinItem?
    @State private var searched = false

    var body: some View {
        Group {
            if let match, let client {
                ItemDetailView(item: match, client: client)
            } else if !searched {
                ProgressView("جارٍ البحث في سيرفرك…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                notFound
            }
        }
        .task {
            guard let client else { searched = true; return }
            for term in [title.englishTitle, title.originalTitle, title.title].compactMap({ $0 }).filter({ !$0.isEmpty }) {
                if let hits = try? await client.searchTitles(term, kind: title.kind) {
                    let year = Int(title.year ?? "")
                    if let hit = hits.first(where: { h in year == nil || h.year.map { abs($0 - year!) <= 1 } ?? true }) {
                        match = hit; break
                    }
                }
            }
            searched = true
        }
    }

    private var notFound: some View {
        HStack(alignment: .top, spacing: px(40)) {
            RemoteImage(url: TMDBSettings.imageURL(title.posterPath), width: px(300), height: px(450))
                .clipShape(RoundedRectangle(cornerRadius: px(16)))
            VStack(alignment: .leading, spacing: px(16)) {
                Text(title.title).font(Theme.display(70)).foregroundStyle(Theme.cream)
                if let y = title.year { Text(y).foregroundStyle(.secondary) }
                Sticker(text: "غير متاح على سيرفرك حاليًا", palette: .red, angle: 0)
                if let o = title.overview, !o.isEmpty { Text(o).font(.callout).frame(maxWidth: px(900), alignment: .leading) }
            }
        }
        .padding(px(60))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
