import SwiftUI

struct ItemDetailView: View {
    let item: JellyfinItem
    let client: JellyfinClient

    @State private var current: JellyfinItem?
    @State private var seasons: [JellyfinItem] = []
    @State private var selectedSeason: JellyfinItem?
    @State private var episodes: [JellyfinItem] = []
    @State private var loadingEpisodes = false
    @State private var art: ResolvedArt?
    @State private var pick: PickRequest?
    /// The episode to continue with (after the last one you watched).
    @State private var nextEpisodeId: String?
    @State private var resumeAsk: JellyfinItem?
    @State private var startingNext = false
    @FocusState private var focusedEpisode: String?
    /// Phase 6 scroll fix: keyboard arrows / wheel position (Mac) and PageUp/Down.
    @State private var scrollPoint = CGPoint.zero

    private struct PickRequest: Identifiable {
        let id = UUID()
        let item: JellyfinItem
        let resume: Bool
    }

    private var shown: JellyfinItem { current ?? item }

    var body: some View {
        ZStack(alignment: .topLeading) {
            backdrop
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    header
                    if shown.isPlayable { playButtons }
                    if shown.isSeries { seriesSection }
                }
                .padding(.top, 300)
                .padding(.bottom, 80)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .verticalScrollInput(point: $scrollPoint)
            .onChange(of: nextEpisodeId) { _, id in
                guard let id else { return }
                // Bring the next episode into view and put the remote on it.
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(250))
                    withAnimation(.easeOut(duration: Theme.motionSlow)) { proxy.scrollTo(id, anchor: .center) }
                    try? await Task.sleep(for: .milliseconds(350))
                    focusedEpisode = id
                }
            }
            }
        }
        .overlay {
            if startingNext {
                VStack(spacing: 20) {
                    ProgressView().controlSize(.large)
                    Text("جارٍ تشغيل الحلقة التالية بنفس النسخة…").font(.headline)
                }
                .padding(40)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
            }
        }
        .confirmationDialog(resumeAsk.map { "\($0.episodeCode.map { "\($0) · " } ?? "")\($0.name)" } ?? "",
                            isPresented: Binding(get: { resumeAsk != nil }, set: { if !$0 { resumeAsk = nil } }),
                            titleVisibility: .visible, presenting: resumeAsk) { item in
            Button("متابعة من \(timeText(item.resumeSeconds))") { play(item, resume: true) }
            Button("من البداية") { play(item, resume: false) }
            Button("إلغاء", role: .cancel) {}
        }
        .task { await refresh() }
        .onReceive(NotificationCenter.default.publisher(for: TraktService.listsChanged)) { _ in
            if shown.isSeries { Task { await TraktService.shared.loadEpisodes(show: shown) } }
        }
        .task(id: item.id) { art = await ArtResolver.shared.art(for: item, client: client) }
        .fullScreen(item: $pick) { request in
            SourcePickerView(item: request.item, client: client) { source in
                // Let the sheet close before the player opens.
                let next = nextEpisode(after: request.item)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                    client.play(request.item, source: source, resume: request.resume, onFinished: {
                        Task { await refresh() }
                    }, onNext: next.map { episode in { playNext(episode, like: source) } })
                }
            }
        }
    }

    private var backdrop: some View {
        GeometryReader { geo in
            RemoteImage(url: client.backdropURL(for: shown), width: geo.size.width, height: geo.size.height,
                        placeholder: "")
            .overlay {
                LinearGradient(colors: [.black.opacity(0.2), .black.opacity(0.75), .black.opacity(0.95)],
                               startPoint: .top, endPoint: .bottom)
            }
            .overlay { GrainOverlay(opacity: 0.12) }
        }
        .ignoresSafeArea()
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let series = shown.seriesName {
                Text(series).font(.title3).foregroundStyle(.secondary)
            }
            if !shown.isEpisode, let art, art.logoIsArabic, let logo = art.logo {
                // Arabic title logo in the film's own lettering.
                LogoImage(url: logo, fallback: art.arabicTitle ?? shown.name, width: px(760), height: px(230), fallbackSize: 100)
                    .shadow(color: .black.opacity(0.6), radius: 18)
            } else if !shown.isEpisode, let arabic = art?.arabicTitle {
                // Arabic title in large type, with the original logo small underneath.
                Text(arabic)
                    .font(Theme.display(100))
                    .foregroundStyle(Theme.cream)
                    .lineLimit(2).minimumScaleFactor(0.5)
                    .shadow(color: .black.opacity(0.5), radius: 20)
                LogoImage(url: art?.logo ?? client.logoURL(for: shown), fallback: nil, width: px(360), height: px(90))
                    .opacity(0.9)
            } else if !shown.isEpisode, let logo = art?.logo ?? client.logoURL(for: shown) {
                LogoImage(url: logo, fallback: shown.name, width: px(760), height: px(230), fallbackSize: 100)
                    .shadow(color: .black.opacity(0.6), radius: 18)
            } else {
                Text(shown.name.uppercased())
                    .font(Theme.display(110))
                    .foregroundStyle(Theme.cream)
                    .lineLimit(2)
                    .minimumScaleFactor(0.5)
                    .shadow(color: .black.opacity(0.5), radius: 20)
            }
            HStack(spacing: 24) {
                if let code = shown.episodeCode { Text(code) }
                if let year = shown.year { Text(String(year)) }
                if let runtime = shown.runtimeText { Text(runtime) }
                if let rating = shown.rating {
                    Label(String(format: "%.1f", rating), systemImage: "star.fill")
                }
                if shown.userData?.played == true || (!shown.isSeries && TraktService.shared.isWatched(movie: shown)) {
                    Label("تمت المشاهدة", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.red)
                } else if shown.isSeries && TraktService.shared.isFollowing(show: shown) {
                    Label("تتابعه على Trakt", systemImage: "eye.fill").foregroundStyle(Theme.red)
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            let badges = QualityInfo.badges(for: shown.mediaStreams)
            if !badges.isEmpty {
                HStack(spacing: 10) {
                    ForEach(badges, id: \.self) { Badge(text: $0, prominent: $0 == "4K" || $0 == "Dolby Vision") }
                }
                .transition(.opacity)
            }
            if let overview = (art?.tmdb?.overview).flatMap({ $0.isEmpty ? nil : $0 }) ?? shown.overview, !overview.isEmpty {
                Text(overview)
                    .font(.callout)
                    .lineLimit(5)
                    .frame(maxWidth: 1200, alignment: .leading)
            }
        }
    }

    private var playButtons: some View {
        HStack(spacing: 30) {
            if shown.progress != nil {
                Button { play(shown, resume: true) } label: {
                    Label("استئناف من \(timeText(shown.resumeSeconds))", systemImage: "play.fill")
                }
                .titleMenu(kind: shown.listKind, tmdb: shown.tmdbId)
                Button { play(shown, resume: false) } label: {
                    Label("من البداية", systemImage: "arrow.counterclockwise")
                }
                .titleMenu(kind: shown.listKind, tmdb: shown.tmdbId)
            } else {
                Button { play(shown, resume: false) } label: {
                    Label("تشغيل", systemImage: "play.fill")
                }
                .titleMenu(kind: shown.listKind, tmdb: shown.tmdbId)
            }
        }
    }

    private var seriesSection: some View {
        VStack(alignment: .leading, spacing: 20) {
            if seasons.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 20) {
                        ForEach(seasons) { season in
                            Button {
                                selectedSeason = season
                                Task { await loadEpisodes() }
                            } label: {
                                Text(arabicSeasonName(season.name))
                                    .fontWeight(season.id == selectedSeason?.id ? .bold : .regular)
                            }
                            .tint(season.id == selectedSeason?.id ? .white : nil)
                        }
                    }
                    .padding(.vertical, 20)
                }
                .scrollClipDisabled()
            } else if let season = selectedSeason {
                Text(arabicSeasonName(season.name)).font(.title3.bold())
            }

            if loadingEpisodes && episodes.isEmpty {
                ProgressView()
            }
            LazyVStack(alignment: .leading, spacing: 30) {
                ForEach(episodes) { episode in
                    EpisodeRow(episode: episode, client: client,
                               traktWatched: TraktService.shared.isWatched(show: shown,
                                                                            season: episode.parentIndexNumber,
                                                                            episode: episode.indexNumber),
                               isNext: episode.id == nextEpisodeId, showTMDB: shown.tmdbId) {
                        if episode.resumeSeconds > 30 { resumeAsk = episode } else { play(episode, resume: false) }
                    }
                    .focused($focusedEpisode, equals: episode.id)
                    .id(episode.id)
                }
            }
        }
    }

    /// Next episode on the same copy you were watching (same provider, quality, HDR, sound),
    /// straight into the player; falls back to the copy picker if no matching copy works.
    private func playNext(_ episode: JellyfinItem, like previous: MediaSource) {
        startingNext = true
        Task { @MainActor in
            defer { startingNext = false }
            let sources = (try? await client.sources(for: episode)) ?? []
            for candidate in SourceMatcher.ranked(sources, like: previous).prefix(3) {
                if await client.probe(candidate, itemId: episode.id) {
                    let following = nextEpisode(after: episode)
                    client.play(episode, source: candidate, resume: false, onFinished: {
                        Task { await refresh() }
                    }, onNext: following.map { n in { playNext(n, like: candidate) } })
                    return
                }
            }
            play(episode, resume: false)
        }
    }

    /// The episode after this one in the season shown (for "الحلقة التالية" at the credits).
    private func nextEpisode(after item: JellyfinItem) -> JellyfinItem? {
        guard item.isEpisode, let i = episodes.firstIndex(where: { $0.id == item.id }), i + 1 < episodes.count else { return nil }
        return episodes[i + 1]
    }

    /// Opens the copy picker (quality, HDR, sound, size from your server).
    private func play(_ target: JellyfinItem, resume: Bool) {
        pick = PickRequest(item: target, resume: resume)
    }

    private func refresh() async {
        if let fresh = try? await client.item(item.id) {
            await client.pullResume([fresh])          // stopped later on another device / in Strand
            withAnimation(.easeOut(duration: Theme.motionStandard)) { current = fresh }
        }
        if shown.isSeries { await TraktService.shared.loadEpisodes(show: shown) }
        guard shown.isSeries else { return }
        if seasons.isEmpty {
            seasons = (try? await client.seasons(of: shown)) ?? []
            await openWhereYouLeftOff()
            return
        }
        await loadEpisodes()
    }

    /// Opens the season of the episode after the last one you watched (Trakt, else the server),
    /// and puts the remote on that episode.
    private func openWhereYouLeftOff() async {
        let regular = seasons.filter { ($0.indexNumber ?? 0) > 0 }
        if let last = TraktService.shared.lastWatched(show: shown),
           let season = regular.first(where: { $0.indexNumber == last.season }) {
            selectedSeason = season
            await loadEpisodes()
            if let next = episodes.first(where: { ($0.indexNumber ?? 0) > last.episode }) {
                nextEpisodeId = next.id
                return
            }
            // Finished that season: continue with the next one.
            if let following = regular.first(where: { ($0.indexNumber ?? 0) > last.season }) {
                selectedSeason = following
                await loadEpisodes()
                nextEpisodeId = episodes.first?.id
                return
            }
            nextEpisodeId = episodes.last?.id
            return
        }
        // No Trakt history: the server's own progress (first season with unwatched episodes).
        selectedSeason = regular.first(where: { $0.userData?.played != true }) ?? regular.first ?? seasons.first
        await loadEpisodes()
        let started = episodes.contains { $0.userData?.played == true || $0.progress != nil }
        if started {
            nextEpisodeId = (episodes.first { $0.progress != nil } ?? episodes.first { $0.userData?.played != true })?.id
        }
    }

    private func loadEpisodes() async {
        guard let season = selectedSeason else { return }
        loadingEpisodes = true
        defer { loadingEpisodes = false }
        let result = (try? await client.episodes(of: shown, season: season)) ?? []
        await client.pullResume(result, show: shown)
        if selectedSeason?.id == season.id { episodes = result }
    }

    /// "Season 2" → "الموسم 2", "Specials" → "حلقات خاصة".
    private func arabicSeasonName(_ name: String) -> String {
        if name.lowercased().hasPrefix("season "), let n = Int(name.dropFirst(7)) { return "الموسم \(n)" }
        if name.lowercased() == "specials" { return "حلقات خاصة" }
        return name
    }

    private func timeText(_ seconds: Double) -> String {
        let s = Int(seconds)
        return s >= 3600
            ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
            : String(format: "%d:%02d", s / 60, s % 60)
    }
}

private struct EpisodeRow: View {
    let episode: JellyfinItem
    let client: JellyfinClient
    var traktWatched = false
    var isNext = false
    var showTMDB: Int? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 30) {
                RemoteImage(url: client.imageURL(episode.id, maxHeight: 300), width: 360, height: 202)
                    .overlay(alignment: .bottom) {
                        if let p = episode.progress { ProgressBar(value: p).padding(10) }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("\(episode.indexNumber.map { "\($0). " } ?? "")\(episode.name)")
                            .font(.headline)
                            .lineLimit(1)
                        if episode.userData?.played == true || traktWatched {
                            Label("شاهدتها", systemImage: traktWatched ? "eye.fill" : "checkmark.circle.fill")
                                .font(.caption.bold())
                                .foregroundStyle(Theme.red)
                        }
                        if isNext {
                            Sticker(text: "▶︎ التالية لك", palette: .red, angle: 0)
                        }
                    }
                    if let runtime = episode.runtimeText {
                        Text(runtime).font(.caption).foregroundStyle(.secondary)
                    }
                    if let overview = episode.overview {
                        Text(overview).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(20)
            .frame(maxWidth: 1500, alignment: .leading)
        }
        .cardButtonStyle()
        .titleMenu(kind: .series, tmdb: showTMDB, season: episode.parentIndexNumber, episode: episode.indexNumber,
                   allowWatchlist: false, knownWatched: traktWatched)
    }
}
