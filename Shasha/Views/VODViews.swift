import SwiftUI

enum VODRoute: Hashable {
    case category(playlistId: UUID, kind: VODKind, category: VODCategory?)
    case movie(playlistId: UUID, item: VODItem)
    case series(playlistId: UUID, item: VODItem)
}

/// Remembers where each Xtream movie/episode was stopped (stored on the device).
enum VODProgress {
    static func key(_ id: String) -> String { "vod.progress.\(id)" }
    static func get(_ id: String) -> Double { UserDefaults.standard.double(forKey: key(id)) }
    static func set(_ id: String, seconds: Double) {
        UserDefaults.standard.set(seconds > 15 ? seconds : 0, forKey: key(id))
    }
}

// MARK: - Tab

struct VODTab: View {
    @Environment(AppStore.self) private var store
    @State private var selectedId: UUID?
    @State private var kind: VODKind = .movie

    private var accounts: [Playlist] { store.playlists.filter(\.isXtream) }
    private var account: Playlist? { accounts.first { $0.id == selectedId } ?? accounts.first }

    var body: some View {
        NavigationStack {
            Group {
                if let account {
                    VODHome(playlist: account, accounts: accounts, selectedId: $selectedId, kind: $kind)
                        .id(account.id)
                } else {
                    MessageView(icon: "film.stack",
                                title: "لا يوجد حساب Xtream",
                                message: "أضف حساب Xtream Codes من تبويب الإعدادات لتظهر الأفلام والمسلسلات هنا.")
                }
            }
            .navigationDestination(for: VODRoute.self) { route in
                switch route {
                case .category(let pid, let kind, let category):
                    if let p = store.playlists.first(where: { $0.id == pid }) {
                        VODGridView(playlist: p, kind: kind, category: category)
                    }
                case .movie(let pid, let item):
                    if let p = store.playlists.first(where: { $0.id == pid }) { VODMovieView(playlist: p, item: item) }
                case .series(let pid, let item):
                    if let p = store.playlists.first(where: { $0.id == pid }) { VODSeriesView(playlist: p, item: item) }
                }
            }
        }
    }
}

private struct VODHome: View {
    let playlist: Playlist
    let accounts: [Playlist]
    @Binding var selectedId: UUID?
    @Binding var kind: VODKind

    @State private var categories: [VODKind: [VODCategory]] = [:]
    /// Phase 6 scroll fix: keyboard arrows / wheel position (Mac) and PageUp/Down.
    @State private var scrollPoint = CGPoint.zero
    @State private var error: String?

    private let columns = [GridItem(.adaptive(minimum: px(380), maximum: px(380)), spacing: px(40))]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: px(30)) {
                HStack(spacing: px(24)) {
                    AZLogo(height: px(56))
                    Spacer()
                    ForEach([VODKind.movie, .series], id: \.self) { k in
                        Button { kind = k } label: {
                            Text(k.label)
                                .font(Theme.display(34))
                                .foregroundStyle(kind == k ? Theme.cream : Color.primary)
                                .padding(.horizontal, px(16))
                        }
                        .tint(kind == k ? Theme.red : nil)
                    }
                }
                if accounts.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: px(20)) {
                            ForEach(accounts) { a in
                                Button(a.name) { selectedId = a.id }
                                    .fontWeight(a.id == playlist.id ? .bold : .regular)
                            }
                        }
                        .padding(.vertical, px(16))
                    }
                    .scrollClipDisabled()
                }

                if let error, categories[kind] == nil {
                    MessageView(icon: "exclamationmark.triangle", title: "تعذّر التحميل", message: error) {
                        Task { await load() }
                    }
                } else if let list = categories[kind] {
                    SectionTitle(text: kind == .movie ? "تصنيفات الأفلام" : "تصنيفات المسلسلات", size: 44)
                    LazyVGrid(columns: columns, alignment: .leading, spacing: px(40)) {
                        NavigationLink(value: VODRoute.category(playlistId: playlist.id, kind: kind, category: nil)) {
                            PaletteTile(title: kind == .movie ? "كل الأفلام" : "كل المسلسلات", palette: .red)
                        }
                        .cardButtonStyle()
                        ForEach(list) { category in
                            NavigationLink(value: VODRoute.category(playlistId: playlist.id, kind: kind, category: category)) {
                                PaletteTile(title: category.name, palette: Palette.for(category.name))
                            }
                            .cardButtonStyle()
                        }
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: px(400))
                }
            }
            .padding(.bottom, px(60))
        }
        .verticalScrollInput(point: $scrollPoint)
        .task(id: kind) { await load() }
    }

    private func load() async {
        guard categories[kind] == nil, let account = playlist.xtreamAccount else { return }
        do {
            categories[kind] = try await XtreamClient.vodCategories(account, kind: kind)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct PaletteTile: View {
    let title: String
    let palette: Palette

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            palette.background
            Circle()
                .fill(palette.band.opacity(0.9))
                .frame(width: px(170), height: px(170))
                .offset(x: px(250), y: px(-40))
            GrainOverlay(opacity: 0.16)
            Text(title)
                .font(Theme.display(40))
                .foregroundStyle(palette.onBackground)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
                .padding(px(22))
        }
        .frame(width: px(380), height: px(170))
        .compositingGroup()
    }
}

// MARK: - Grid

private struct VODGridView: View {
    let playlist: Playlist
    let kind: VODKind
    let category: VODCategory?

    @State private var items: [VODItem] = []
    @State private var loaded = false
    @State private var error: String?
    @State private var query = ""
    /// Phase 6 scroll fix: keyboard arrows / wheel position (Mac) and PageUp/Down.
    @State private var scrollPoint = CGPoint.zero

    private var shown: [VODItem] {
        let term = query.trimmingCharacters(in: .whitespaces)
        return term.isEmpty ? items : items.filter { $0.name.localizedCaseInsensitiveContains(term) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: px(20)) {
                HStack(alignment: .firstTextBaseline) {
                    SectionTitle(text: category?.name ?? (kind == .movie ? "كل الأفلام" : "كل المسلسلات"), size: 52)
                    if loaded { Sticker(text: "\(items.count)", palette: .yellow) }
                }
                if let error {
                    MessageView(icon: "exclamationmark.triangle", title: "تعذّر التحميل", message: error) {
                        Task { await load() }
                    }
                } else if !loaded {
                    ProgressView().frame(maxWidth: .infinity, minHeight: px(400))
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: px(240), maximum: px(240)), spacing: px(48))],
                              alignment: .leading, spacing: px(50)) {
                        ForEach(shown) { item in
                            VODPosterCard(item: item, playlistId: playlist.id)
                        }
                    }
                }
            }
            .padding(.vertical, px(20))
        }
        .verticalScrollInput(point: $scrollPoint)
        .searchable(text: $query, prompt: "ابحث بالاسم")
        .task { if !loaded { await load() } }
    }

    private func load() async {
        guard let account = playlist.xtreamAccount else { return }
        do {
            items = try await XtreamClient.vodItems(account, kind: kind, categoryId: category?.id)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        loaded = true
    }
}

/// Poster for an Xtream movie/series, following the appearance settings.
struct VODPosterCard: View {
    let item: VODItem
    let playlistId: UUID

    @AppStorage(SettingsKey.posterStyle) private var styleRaw = PosterStyle.defaultStyle.rawValue
    @AppStorage(SettingsKey.posterSize) private var sizeRaw = PosterSize.medium.rawValue
    @AppStorage(SettingsKey.showTitles) private var showTitles = true
    @AppStorage(SettingsKey.showRatings) private var showRatings = true

    private var style: PosterStyle { PosterStyle(rawValue: styleRaw) ?? .defaultStyle }
    private var factor: CGFloat { (PosterSize(rawValue: sizeRaw) ?? .medium).factor * px(1) }
    private var size: CGSize { CGSize(width: 240 * factor, height: 360 * factor) }
    private var route: VODRoute {
        item.kind == .movie ? .movie(playlistId: playlistId, item: item) : .series(playlistId: playlistId, item: item)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: px(12)) {
            NavigationLink(value: route) { artwork }
                .cardButtonStyle()
            if showTitles && style != .art && style != .titles {
                Text(item.name).font(.caption).lineLimit(1).frame(width: size.width, alignment: .leading)
            }
        }
    }

    @ViewBuilder
    private var artwork: some View {
        let palette = Palette.for(item.id + item.name)
        ZStack(alignment: .bottomLeading) {
            switch style {
            case .art:
                palette.background
                RemoteImage(url: item.poster, width: size.width, height: size.height,
                            placeholder: item.kind == .series ? "tv" : "film")
                    .grayscale(1).contrast(1.35).blendMode(.multiply)
                GrainOverlay(opacity: 0.22)
                titleBand(palette: palette)
            case .titles:
                palette.background
                GrainOverlay(opacity: 0.2)
                Text(item.name.uppercased())
                    .font(Theme.display(38 * factor / px(1)))
                    .foregroundStyle(palette.onBackground)
                    .lineLimit(4).minimumScaleFactor(0.5)
                    .padding(px(16))
            case .arabic, .poster, .wide:
                RemoteImage(url: item.poster, width: size.width, height: size.height,
                            placeholder: item.kind == .series ? "tv" : "film")
            }
            let progress = item.kind == .movie ? VODProgress.get(item.id) : 0
            if progress > 0 {
                Image(systemName: "play.circle.fill")
                    .font(.system(size: px(34)))
                    .foregroundStyle(Theme.cream, Theme.red)
                    .padding(px(10))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            }
        }
        .frame(width: size.width, height: size.height)
        .compositingGroup()
        .overlay(alignment: .topLeading) {
            if showRatings, let rating = item.rating {
                Sticker(text: "★ " + String(format: "%.1f", rating),
                        palette: palette == .yellow ? .red : .yellow, angle: -7)
                    .padding(px(12))
            }
        }
    }

    private func titleBand(palette: Palette) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let year = item.year {
                Text(year).font(Theme.display(18 * factor / px(1))).foregroundStyle(palette.ink.opacity(0.75))
            }
            Text(item.name.uppercased())
                .font(Theme.display(34 * factor / px(1)))
                .foregroundStyle(palette.ink)
                .lineLimit(3).minimumScaleFactor(0.5)
        }
        .padding(.horizontal, px(14)).padding(.vertical, px(10))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.band)
    }
}

// MARK: - Detail pages

private struct VODBackdrop: View {
    let url: URL?
    var body: some View {
        GeometryReader { geo in
            Group {
                if let url {
                    RemoteImage(url: url, width: geo.size.width, height: geo.size.height, placeholder: "sparkles.tv")
                } else {
                    Color.clear
                }
            }
                .overlay {
                    LinearGradient(colors: [.black.opacity(0.25), .black.opacity(0.8), .black.opacity(0.97)],
                                   startPoint: .top, endPoint: .bottom)
                }
                .overlay { GrainOverlay(opacity: 0.12) }
        }
        .ignoresSafeArea()
    }
}

private struct VODHeader: View {
    let title: String
    let badges: [String]
    let plot: String?
    let extra: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: px(16)) {
            Text(title.uppercased())
                .font(Theme.display(100))
                .foregroundStyle(Theme.cream)
                .lineLimit(2).minimumScaleFactor(0.5)
                .shadow(color: .black.opacity(0.5), radius: 20)
            if !badges.isEmpty {
                HStack(spacing: px(10)) { ForEach(badges, id: \.self) { Badge(text: $0) } }
            }
            ForEach(extra, id: \.self) { Text($0).font(.callout).foregroundStyle(.secondary).lineLimit(1) }
            if let plot, !plot.isEmpty {
                Text(plot).font(.callout).lineLimit(5).frame(maxWidth: px(1200), alignment: .leading)
            }
        }
    }
}

/// Small hint telling the user exactly how to name a subtitle file on their server.
private struct SubtitleHint: View {
    let names: [String]
    var body: some View {
        if SubtitleSettings.folder != nil, let first = names.first {
            // \u{2068}…\u{2069} isolate each file name so Arabic + Latin text keeps its order.
            let file = { (name: String) in "«\u{2068}\(name).ar.srt\u{2069}»" }
            Label("الترجمة من سيرفرك: ضع ملفًا باسم \(file(first))\(names.count > 1 ? " أو \(file(names[1]))" : "") في مجلد الترجمات",
                  systemImage: "captions.bubble")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct VODMovieView: View {
    let playlist: Playlist
    let item: VODItem
    @State private var details: VODDetails?
    @State private var resume: Double = 0

    var body: some View {
        ZStack(alignment: .topLeading) {
            VODBackdrop(url: details?.backdrop ?? item.poster)
            ScrollView {
                VStack(alignment: .leading, spacing: px(28)) {
                    VODHeader(title: item.name,
                              badges: [item.year, item.rating.map { "★ " + String(format: "%.1f", $0) },
                                       details?.duration, item.container?.uppercased()].compactMap { $0 },
                              plot: details?.plot ?? item.plot,
                              extra: [details?.genre, details?.director.map { "إخراج: \($0)" },
                                      details?.cast.map { "بطولة: \($0)" }].compactMap { $0 }.filter { !$0.isEmpty })
                    HStack(spacing: px(30)) {
                        if resume > 0 {
                            Button { play(from: resume) } label: {
                                Label("استئناف من \(clock(resume))", systemImage: "play.fill")
                            }
                            Button { play(from: 0) } label: { Label("من البداية", systemImage: "arrow.counterclockwise") }
                        } else {
                            Button { play(from: 0) } label: { Label("تشغيل", systemImage: "play.fill") }
                        }
                    }
                    SubtitleHint(names: [item.name, item.id])
                }
                .padding(.top, px(300))
                .padding(.bottom, px(80))
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .task {
            resume = VODProgress.get(item.id)
            if details == nil, let account = playlist.xtreamAccount {
                let d = await XtreamClient.movieDetails(account, id: item.id)
                withAnimation(.easeOut(duration: 0.3)) { details = d }
            }
        }
    }

    private func play(from start: Double) {
        guard let account = playlist.xtreamAccount, let url = XtreamClient.movieURL(account, item: item) else { return }
        let id = item.id
        Player.play(url: url, title: item.name, subtitle: item.year, startAt: start, container: item.container,
                    subtitles: .lookup(title: item.name, id: id, mediaURL: url),
                    onTick: { seconds, _ in VODProgress.set(id, seconds: seconds) },
                    onClose: { seconds in
                        VODProgress.set(id, seconds: seconds)
                        Task { @MainActor in resume = VODProgress.get(id) }
                    })
    }
}

private struct VODSeriesView: View {
    let playlist: Playlist
    let item: VODItem
    @State private var details: VODDetails?
    @State private var episodes: [VODEpisode] = []
    @State private var season: Int?
    @State private var error: String?
    @State private var refresh = 0

    private var seasons: [Int] { Array(Set(episodes.map(\.season))).sorted() }

    var body: some View {
        ZStack(alignment: .topLeading) {
            VODBackdrop(url: details?.backdrop ?? item.poster)
            ScrollView {
                VStack(alignment: .leading, spacing: px(28)) {
                    VODHeader(title: item.name,
                              badges: [item.year, item.rating.map { "★ " + String(format: "%.1f", $0) }].compactMap { $0 },
                              plot: details?.plot ?? item.plot,
                              extra: [details?.genre, details?.cast.map { "بطولة: \($0)" }].compactMap { $0 }.filter { !$0.isEmpty })
                    if let error { Text(error).foregroundStyle(.red) }
                    if seasons.count > 1 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: px(20)) {
                                ForEach(seasons, id: \.self) { s in
                                    Button { season = s } label: {
                                        Text("الموسم \(s)")
                                            .fontWeight(s == season ? .bold : .regular)
                                            .foregroundStyle(s == season ? Theme.cream : Color.primary)
                                    }
                                    .tint(s == season ? Theme.red : nil)
                                }
                            }
                            .padding(.vertical, px(20))
                        }
                        .scrollClipDisabled()
                    }
                    if let first = episodes.first {
                        SubtitleHint(names: [code(item.name, first), first.id])
                    }
                    LazyVStack(alignment: .leading, spacing: px(26)) {
                        ForEach(episodes.filter { $0.season == (season ?? seasons.first) }) { episode in
                            episodeRow(episode)
                        }
                    }
                    .id(refresh)
                }
                .padding(.top, px(300))
                .padding(.bottom, px(80))
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .task {
            guard episodes.isEmpty, let account = playlist.xtreamAccount else { return }
            do {
                let (d, eps) = try await XtreamClient.seriesDetails(account, id: item.id)
                withAnimation(.easeOut(duration: 0.3)) { details = d; episodes = eps }
                season = eps.first(where: { VODProgress.get($0.id) == 0 })?.season ?? eps.first?.season
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func code(_ name: String, _ e: VODEpisode) -> String {
        String(format: "%@ S%02dE%02d", name, e.season, e.number)
    }

    private func episodeRow(_ episode: VODEpisode) -> some View {
        let progress = VODProgress.get(episode.id)
        return Button { play(episode, from: progress) } label: {
            HStack(alignment: .top, spacing: px(30)) {
                RemoteImage(url: episode.image ?? item.poster, width: px(320), height: px(180))
                    .clipShape(RoundedRectangle(cornerRadius: px(12)))
                    .overlay(alignment: .bottomLeading) {
                        if progress > 0 {
                            Image(systemName: "play.circle.fill").font(.system(size: px(30)))
                                .foregroundStyle(Theme.cream, Theme.red).padding(px(8))
                        }
                    }
                VStack(alignment: .leading, spacing: px(8)) {
                    Text("\(episode.number). \(episode.title)").font(.headline).lineLimit(1)
                    if let duration = episode.duration, !duration.isEmpty {
                        Text(duration).font(.caption).foregroundStyle(.secondary)
                    }
                    if let plot = episode.plot, !plot.isEmpty {
                        Text(plot).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(px(20))
            .frame(maxWidth: px(1500), alignment: .leading)
        }
        .cardButtonStyle()
    }

    private func play(_ episode: VODEpisode, from start: Double) {
        guard let account = playlist.xtreamAccount, let url = XtreamClient.episodeURL(account, episode: episode) else { return }
        let id = episode.id
        Player.play(url: url, title: "\(item.name) — \(episode.title)",
                    subtitle: String(format: "م%d ح%d", episode.season, episode.number),
                    startAt: start, container: episode.container,
                    subtitles: .lookup(title: code(item.name, episode), id: id, mediaURL: url),
                    onTick: { seconds, _ in VODProgress.set(id, seconds: seconds) },
                    onClose: { seconds in
                        VODProgress.set(id, seconds: seconds)
                        Task { @MainActor in refresh += 1 }
                    })
    }
}

private func clock(_ seconds: Double) -> String {
    let s = Int(seconds)
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
                     : String(format: "%d:%02d", s / 60, s % 60)
}
