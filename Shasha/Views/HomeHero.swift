import SwiftUI

/// One wide card on the home header rows (continue watching / up next / upcoming).
struct HeroCardItem: Identifiable, Hashable {
    let title: TMDBTitle
    let season: Int?
    let episode: Int?
    let episodeTitle: String?
    let progress: Double?          // 0…100
    let badge: String?             // e.g. air date for upcoming
    var id: String { "\(title.key)-\(season ?? 0)-\(episode ?? 0)" }

    /// Builds a card from a Trakt row's note ("S02E01 · title · 45٪" / "S02E01 · 12 ديسمبر").
    init(_ noted: NotedTitle, progress: Double? = nil, isUpcoming: Bool = false) {
        title = noted.title
        var season: Int?, episode: Int?, rest: [String] = []
        var percent = progress
        for part in (noted.note ?? "").components(separatedBy: " · ") {
            let p = part.trimmingCharacters(in: .whitespaces)
            if season == nil, let m = p.wholeMatch(of: /S(\d+)E(\d+)/) {
                season = Int(m.1); episode = Int(m.2)
            } else if p.hasSuffix("٪") {
                percent = percent ?? Double(p.dropLast())
            } else if !p.isEmpty {
                rest.append(p)
            }
        }
        self.progress = percent
        self.season = season
        self.episode = episode
        if isUpcoming {
            badge = rest.last
            episodeTitle = rest.count > 1 ? rest.first : nil
        } else {
            badge = nil
            episodeTitle = rest.first
        }
    }
}

/// Big header like the streaming apps: backdrop, title logo, ratings, episode info and cast for the
/// card the remote is on, with the continue-watching cards underneath.
///
/// Focus order: the Play / Resume button is the default focus ("play"), then
/// Details ("details"), then the cards below. `focused` is only ever set to
/// "play" when nothing is focused yet, so coming back from a detail screen
/// restores the exact element the user left — it is never reset.
struct HomeHeroSection: View {
    let rowTitle: String
    let items: [HeroCardItem]
    /// Plays the current title (resolved on the server by the caller).
    /// When nil, the Play button opens the title's detail screen instead.
    var onPlay: ((HeroCardItem) -> Void)? = nil
    var onRemove: ((HeroCardItem) -> Void)? = nil

    @AppStorage(SettingsKey.heroBackdropStyle) private var backdropStyleRaw = HeroBackdropStyle.cinematic.rawValue
    @AppStorage(SettingsKey.heroMotion) private var heroMotionRaw = HeroMotion.kenBurns.rawValue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppStore.self) private var store
    /// Phase 4: a playable silent trailer for the current title, when
    /// the Jellyfin server has a local one (see `TrailerSource`).
    /// Nil = none found (yet), or motion is not "trailer" — the Ken
    /// Burns still below stays the backdrop in both cases.
    @State private var trailerURL: URL?
    @State private var trailerFetchedFor: String?
    /// Ken Burns drift phase: false = resting scale, true = slowly zoomed in.
    @State private var drifted = false

    /// Motion is on only when the user asked for it AND the system has
    /// not asked for reduced motion. "Trailer" plays the server's
    /// local trailer when `TrailerSource` finds one (Phase 4) and
    /// falls back to Ken Burns while it loads or when there is none —
    /// see TrailerSource.swift. YouTube links are never played.
    private var motionEnabled: Bool {
        HeroMotion(rawValue: heroMotionRaw) != .still && !reduceMotion
    }
    private var wantsTrailer: Bool {
        HeroMotion(rawValue: heroMotionRaw) == .trailer && !reduceMotion
    }
    @AppStorage(SettingsKey.heroDim) private var heroDim = HeroBackdropStyle.defaultDim
    @AppStorage(SettingsKey.heroShowCast) private var showCast = true
    @AppStorage(SettingsKey.heroStyle) private var heroStyleRaw = HeroStyle.focus.rawValue

    @State private var selected: HeroCardItem?
    @State private var info: HeroInfo?
    @State private var art: ResolvedArt?
    @FocusState private var focused: String? = "play"

    /// Carousel (Phase 2): which of the first 5 items the Hero is showing,
    /// and when the user last touched the remote. The timer pauses on any
    /// interaction and resumes after 20 seconds of idleness.
    @State private var carouselIndex = 0
    @State private var lastInteraction = Date.distantPast
    private static let carouselCount = 5
    private static let carouselInterval: TimeInterval = 8
    private static let carouselIdleResume: TimeInterval = 20

    private var heroStyle: HeroStyle { HeroStyle(rawValue: heroStyleRaw) ?? .focus }

    /// Which title the header shows. Focus: the card the remote is on.
    /// Fixed: always the first item, whatever the user focuses below.
    /// Carousel: the rotating item (first 5 only); focusing a card jumps the
    /// rotation to that card and pauses it until the user goes idle.
    private var current: HeroCardItem? {
        guard !items.isEmpty else { return nil }
        switch heroStyle {
        case .fixed:
            return items.first
        case .carousel:
            return items[min(carouselIndex, min(Self.carouselCount, items.count) - 1)]
        case .focus:
            return selected ?? items.first
        }
    }

    /// The current title is being resumed rather than started fresh.
    private var isResuming: Bool { (current?.progress ?? 0) > 0 }
    /// The current episode airs today (from TMDb's next-episode date). The Hero
    /// shows Trakt/VOD titles, which carry no live-broadcast data, so there is
    /// no real "live now" signal here — the airing-today badge is the honest
    /// equivalent, and a true live badge belongs on the IPTV rows.
    private var isAiringToday: Bool { info?.nextAirNote == "حلقة جديدة اليوم" }
    private var backdropStyle: HeroBackdropStyle { HeroBackdropStyle(rawValue: backdropStyleRaw) ?? .cinematic }

    var body: some View {
        VStack(alignment: .leading, spacing: px(36)) {
            header
                .frame(maxWidth: .infinity, minHeight: px(560), alignment: .bottomLeading)
            VStack(alignment: .leading, spacing: px(8)) {
                SectionTitle(text: rowTitle)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: px(40)) {
                        ForEach(items) { item in
                            WideEpisodeCard(item: item, onRemove: onRemove.map { remove in { remove(item) } })
                                .focused($focused, equals: item.id)
                        }
                    }
                    .padding(.vertical, px(30))
                }
                .scrollClipDisabled()
            }
        }
        .background(alignment: .top) { backdrop }
        .onAppear { if focused == nil { focused = "play" } }
        .onChange(of: items) { _, newItems in
            // The focused card vanished (list refreshed): fall back to Play
            // instead of leaving the remote with nowhere to go.
            if let id = focused, id != "play", id != "details",
               !newItems.contains(where: { $0.id == id }) {
                focused = "play"
            }
            // Keep the carousel index inside the (possibly shorter) list.
            if carouselIndex >= min(Self.carouselCount, newItems.count) {
                carouselIndex = 0
            }
        }
        .onChange(of: focused) { _, id in
            guard let id else { return }
            // Any move of the remote pauses the carousel until the user
            // goes idle; focusing a card also jumps the rotation to it.
            // (Play / Details count as interaction too: the header must not
            // change underneath the button the user is about to press.)
            lastInteraction = Date()
            if id != "play", id != "details",
               let index = items.firstIndex(where: { $0.id == id }),
               heroStyle == .carousel {
                carouselIndex = min(index, Self.carouselCount - 1)
            }
            guard let item = items.first(where: { $0.id == id }), item != selected else { return }
            selected = item
        }
        .task(id: heroStyle) {
            // Carousel timer: advances every 8 seconds, but only while the
            // user has been idle for 20 seconds. Restarted (and cancelled)
            // whenever the style changes, so no timer runs in other styles.
            guard heroStyle == .carousel else { return }
            var ticks = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                // Not idle yet (or just interacted): restart the 8-second
                // count, so rotation happens a full interval after idleness.
                guard Date().timeIntervalSince(lastInteraction) >= Self.carouselIdleResume else { ticks = 0; continue }
                ticks += 1
                guard ticks >= Int(Self.carouselInterval) else { continue }
                ticks = 0
                let count = min(Self.carouselCount, items.count)
                guard count > 1 else { continue }
                withAnimation(.easeInOut(duration: Theme.motionSlow)) {
                    carouselIndex = (carouselIndex + 1) % count
                }
            }
        }
        .task(id: current?.id) { await loadInfo() }
        .onChange(of: heroMotionRaw) { _, _ in
            // The motion setting changed (e.g. the user picked
            // "trailer" in Settings): re-resolve the trailer for the
            // current title instead of waiting for the next card.
            trailerFetchedFor = nil
            trailerURL = nil
            Task { await loadInfo() }
        }
    }

    // MARK: Header

    private var backdrop: some View {
        GeometryReader { geo in
            let width = geo.size.width + px(260)
            ZStack(alignment: .top) {
                if backdropStyle == .cinematic, let url = info?.backdrop {
                    // Phase 4: a real silent trailer when the server has
                    // a local one for this title; the still below stays
                    // underneath it, so a trailer that fails to load
                    // degrades to the Ken Burns drift, never to black.
                    if wantsTrailer, let trailerURL {
                        HeroTrailerView(url: trailerURL)
                            .id(trailerURL)
                            .frame(width: width, height: px(1000))
                            .transition(.opacity)
                    }
                    // No .id(url): the view (and its already-loaded picture) stays
                    // alive while the next backdrop loads, so the background
                    // crossfades instead of flashing to black on every card.
                    // Phase 3: slow Ken Burns drift (off when the motion
                    // setting is "still" or Reduce Motion is on).
                    RemoteImage(url: url, width: width, height: px(1000), placeholder: "")
                        .transition(.opacity)
                        .scaleEffect(motionEnabled && drifted ? 1.08 : 1.0)
                        .animation(.easeInOut(duration: 14), value: drifted)
                        .opacity(wantsTrailer && trailerURL != nil ? 0 : 1)
                        .onAppear {
                            Task { try? await Task.sleep(for: .milliseconds(500)); drifted = true }
                        }
                        .onChange(of: info?.backdrop) { _, _ in
                            drifted = false
                            Task { try? await Task.sleep(for: .milliseconds(500)); drifted = true }
                        }
                } else {
                    // Static mode: the app's own dark background (ink + red glow
                    // glow + grain), same identity, no picture at all. Built inline
                    // instead of AppBackground() so it stays inside this frame
                    // (AppBackground ignores the safe area).
                    ZStack {
                        Theme.ink
                        RadialGradient(colors: [Theme.red.opacity(0.16), .clear], center: .topTrailing,
                                       startRadius: 0, endRadius: 1100)
                        GrainOverlay(opacity: 0.08)
                    }
                    .frame(width: width, height: px(1000))
                }
                // Side scrim: strongest behind the Arabic text (the trailing side
                // in RTL), strength follows the user's dim setting.
                LinearGradient(colors: [.black.opacity(heroDim), .black.opacity(heroDim * 0.45), .clear],
                               startPoint: .trailing, endPoint: .leading)
                // Top scrim under the tab bar, so the tabs stay readable.
                LinearGradient(colors: [.black.opacity(0.35), .clear],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: px(240))
                // Bottom fade into the page, softened in four steps so the seam
                // never reads as a hard line.
                LinearGradient(colors: [.clear, Theme.ink.opacity(0.35), Theme.ink.opacity(0.8), Theme.ink],
                               startPoint: .top, endPoint: .bottom)
            }
            .frame(width: width, height: px(1000))
            .position(x: geo.size.width / 2, y: px(500) - px(140))
            .environment(\.layoutDirection, .leftToRight)
        }
        .frame(height: px(860))
        .allowsHitTesting(false)
        .animation(.easeInOut(duration: Theme.motionSlow), value: info?.backdrop)
    }

    @ViewBuilder
    private var header: some View {
        if let item = current {
            VStack(alignment: .leading, spacing: px(16)) {
                if isAiringToday {
                    // Red badge for the episode airing today (see isAiringToday).
                    HStack(spacing: px(10)) {
                        Circle().fill(.white).frame(width: px(14), height: px(14))
                        Text("حلقة جديدة اليوم")
                    }
                    .font(.system(size: px(20), weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, px(16)).padding(.vertical, px(7))
                    .background(Theme.red, in: Capsule())
                } else if let note = info?.nextAirNote {
                    Text(note)
                        .font(.system(size: px(20), weight: .semibold))
                        .padding(.horizontal, px(16)).padding(.vertical, px(7))
                        .background(.white.opacity(0.18), in: Capsule())
                }
                LogoImage(url: art?.logo, fallback: item.title.title, width: px(560), height: px(170), fallbackSize: 64)
                metaLine(item)
                if let line = info?.episodeLine ?? item.episodeLine {
                    Text(line).font(.system(size: px(26), weight: .bold)).foregroundStyle(Theme.cream)
                }
                if let overview = info?.overview ?? item.title.overview {
                    Text(overview)
                        .font(.system(size: px(23)))
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(3)
                        .frame(maxWidth: px(1050), alignment: .leading)
                }
                actionRow(for: item)
                if let p = item.progress, p > 0 { progressRow(p) }
                if heroStyle == .carousel, items.count > 1 { carouselDots }
                if showCast, let cast = info?.cast, !cast.isEmpty { castLine(cast) }
            }
            .animation(.easeOut(duration: Theme.motionStandard), value: info?.episodeLine)
        }
    }

    /// Play / Resume (white, default focus) + Details. The Play button is the
    /// first focusable element of the whole home screen.
    private func actionRow(for item: HeroCardItem) -> some View {
        HStack(spacing: px(18)) {
            playButton(for: item)
            NavigationLink(value: Route.tmdb(item.title)) {
                Label("التفاصيل", systemImage: "info.circle")
                    .font(.system(size: px(24), weight: .semibold))
                    .padding(.horizontal, px(28)).padding(.vertical, px(14))
                    .background(.white.opacity(0.18), in: RoundedRectangle(cornerRadius: px(12)))
                    .foregroundStyle(.white)
            }
            .focused($focused, equals: "details")
            .cardButtonStyle()
        }
        .padding(.top, px(8))
    }

    @ViewBuilder
    private func playButton(for item: HeroCardItem) -> some View {
        let label = Label(isResuming ? "استئناف" : "تشغيل", systemImage: "play.fill")
            .font(.system(size: px(24), weight: .bold))
            .padding(.horizontal, px(28)).padding(.vertical, px(14))
            .background(.white, in: RoundedRectangle(cornerRadius: px(12)))
            .foregroundStyle(.black)
        if let onPlay {
            Button { onPlay(item) } label: { label }
                .focused($focused, equals: "play")
                .cardButtonStyle()
        } else {
            // No play handler (e.g. preview): Play opens the detail screen,
            // whose own Play / Resume buttons start playback.
            NavigationLink(value: Route.tmdb(item.title)) { label }
                .focused($focused, equals: "play")
                .cardButtonStyle()
        }
    }

    /// Carousel position dots (first 5 items only). The filled dot is the
    /// title the header is showing; the others are the rotation queue.
    private var carouselDots: some View {
        HStack(spacing: px(10)) {
            ForEach(0..<min(Self.carouselCount, items.count), id: \.self) { index in
                Circle()
                    .fill(index == carouselIndex ? Color.white : Color.white.opacity(0.35))
                    .frame(width: px(index == carouselIndex ? 16 : 12),
                           height: px(index == carouselIndex ? 16 : 12))
            }
        }
        .padding(.top, px(6))
        .animation(.easeInOut(duration: Theme.motionStandard), value: carouselIndex)
    }

    /// Thin progress bar for the current title, with the watched percentage.
    private func progressRow(_ percent: Double) -> some View {
        VStack(alignment: .leading, spacing: px(8)) {
            ProgressBar(value: min(1, percent / 100))
                .frame(width: px(560))
            Text("شاهدت \(Int(percent))٪ — متابعة من حيث توقفت")
                .font(.system(size: px(19), weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
        }
    }

    private func metaLine(_ item: HeroCardItem) -> some View {
        HStack(spacing: px(14)) {
            if let year = info?.year ?? item.title.year { Text(year) }
            if let genres = info?.genres, !genres.isEmpty { Text("·"); Text(genres.joined(separator: " · ")) }
            if let cert = info?.certification, !cert.isEmpty {
                Text(cert)
                    .font(.system(size: px(17), weight: .bold))
                    .padding(.horizontal, px(8)).padding(.vertical, px(2))
                    .overlay(RoundedRectangle(cornerRadius: px(5)).stroke(.white.opacity(0.8), lineWidth: 1.5))
            }
            ForEach(info?.ratings ?? [], id: \.self) { RatingChip(rating: $0) }
            if (info?.ratings ?? []).isEmpty, let r = info?.tmdbRating ?? item.title.rating {
                RatingChip(rating: ExternalRating(source: "tmdb", value: String(format: "%.1f", r)))
            }
        }
        .font(.system(size: px(21), weight: .semibold))
        .foregroundStyle(.white.opacity(0.9))
    }

    private func castLine(_ cast: [HeroInfo.CastMember]) -> some View {
        HStack(spacing: px(12)) {
            HStack(spacing: -px(12)) {
                ForEach(cast, id: \.self) { member in
                    RemoteImage(url: member.photo, width: px(46), height: px(46), placeholder: "person.fill")
                        .clipShape(Circle())
                        .overlay(Circle().stroke(Theme.ink, lineWidth: 2))
                }
            }
            Text(cast.map(\.name).joined(separator: "، "))
                .font(.system(size: px(19)))
                .foregroundStyle(.white.opacity(0.75))
                .lineLimit(1)
        }
    }

    private func loadInfo() async {
        guard let item = current else { return }
        // A short pause so fast scrolling across cards doesn't load every one.
        try? await Task.sleep(for: .milliseconds(selected == nil ? 0 : 220))
        guard !Task.isCancelled else { return }
        async let artTask = ArtResolver.shared.art(for: item.title)
        let fresh = await TMDB.shared.heroInfo(id: item.title.id, kind: item.title.kind,
                                               season: item.season, episode: item.episode)
        let freshArt = await artTask
        guard !Task.isCancelled else { return }
        withAnimation(.easeInOut(duration: Theme.motionStandard)) {
            info = fresh
            art = freshArt
        }
        // Phase 4: when the motion setting is "trailer", ask the
        // server for a local trailer for this title (once per title —
        // TrailerSource also caches the answer). A nil answer leaves
        // the Ken Burns still as the backdrop; a URL swaps the
        // backdrop to the muted looping trailer above.
        if wantsTrailer, trailerFetchedFor != item.id {
            trailerFetchedFor = item.id
            trailerURL = nil
            let client = store.session.map(JellyfinClient.init(session:))
            trailerURL = await TrailerSource.shared.url(for: item.title, jellyfin: client)
        }
    }
}

private extension HeroCardItem {
    var episodeLine: String? {
        guard let season, let episode else { return nil }
        return String(format: "S%02dE%02d", season, episode) + (episodeTitle.map { " · \($0)" } ?? "")
    }
}

/// Small rating pill: the source's icon (Resources/Ratings) + score.
struct RatingChip: View {
    let rating: ExternalRating

    private var iconName: String {
        switch rating.source {
        case "tomatoes": return "rating-tomatometer"
        case "popcorn": return "rating-popcornmeter"
        default: return "rating-\(rating.source)"
        }
    }

    var body: some View {
        HStack(spacing: px(7)) {
            #if os(tvOS)
            if let image = UIImage(named: iconName) {
                Image(uiImage: image).resizable().aspectRatio(contentMode: .fit).frame(height: px(28))
            }
            #else
            if let image = NSImage(named: iconName) {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fit).frame(height: px(28))
            }
            #endif
            Text(rating.value).monospacedDigit()
        }
    }
}

/// 16:9 card with the episode's picture, SxxEyy and progress; series and episode name underneath.
struct WideEpisodeCard: View {
    let item: HeroCardItem
    var onRemove: (() -> Void)? = nil
    /// 2026-12-08: the upcoming calendar shows the air date in its
    /// date block, so its cards hide the red date badge instead of
    /// repeating it. Everywhere else the badge stays as it was.
    var hideBadge = false
    @State private var still: URL?
    @State private var art: ResolvedArt?

    private let size = CGSize(width: px(470), height: px(264))

    var body: some View {
        VStack(alignment: .leading, spacing: px(10)) {
            NavigationLink(value: Route.tmdb(item.title)) {
                ZStack(alignment: .bottomLeading) {
                    RemoteImage(url: still ?? TMDBSettings.imageURL(item.title.backdropPath, size: "w780"),
                                width: size.width, height: size.height,
                                placeholder: item.title.kind == .series ? "tv" : "film")
                    LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom)
                    HStack(alignment: .bottom) {
                        if let season = item.season, let episode = item.episode {
                            Text(String(format: "S%02dE%02d", season, episode))
                                .font(.system(size: px(19), weight: .heavy))
                                .padding(.horizontal, px(10)).padding(.vertical, px(4))
                                .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: px(6)))
                        } else if still == nil, let logo = art?.logo {
                            RemoteImage(url: logo, width: px(220), height: px(70), fit: true, placeholder: "")
                        }
                        Spacer()
                        if !hideBadge, let badge = item.badge {
                            Text(badge)
                                .font(.system(size: px(17), weight: .bold))
                                .padding(.horizontal, px(10)).padding(.vertical, px(4))
                                .background(Theme.red, in: Capsule())
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(px(14))
                    .padding(.bottom, item.progress != nil ? px(10) : 0)
                    if let p = item.progress, p > 0 {
                        ProgressBar(value: min(1, p / 100)).padding(.horizontal, px(14)).padding(.bottom, px(10))
                    }
                }
                .frame(width: size.width, height: size.height)
                .environment(\.layoutDirection, .leftToRight)
            }
            .cardButtonStyle()
            .titleMenu(item.title, season: item.season, episode: item.episode, onRemove: onRemove)
            VStack(alignment: .leading, spacing: px(3)) {
                Text(item.title.title).font(.system(size: px(22), weight: .bold)).lineLimit(1)
                if let name = item.episodeTitle {
                    Text(name).font(.system(size: px(18))).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .frame(width: size.width, alignment: .leading)
        }
        .task(id: item.id) {
            async let a = ArtResolver.shared.art(for: item.title)
            if item.season != nil {
                still = await TMDB.shared.heroInfo(id: item.title.id, kind: item.title.kind,
                                                   season: item.season, episode: item.episode).still
            }
            art = await a
        }
    }
}

/// Plain row of wide cards (used for "upcoming episodes").
struct WideCardShelf: View {
    let title: String
    let items: [HeroCardItem]

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: px(8)) {
                SectionTitle(text: title)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: px(40)) {
                        ForEach(items) { WideEpisodeCard(item: $0) }
                    }
                    .padding(.vertical, px(30))
                }
                .scrollClipDisabled()
            }
        }
    }
}
