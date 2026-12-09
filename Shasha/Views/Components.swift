import SwiftUI

enum Route: Hashable {
    case item(JellyfinItem)
    case library(JellyfinItem)
    case tmdb(TMDBTitle)
    case curated(CuratedSource)
}

struct RouteView: View {
    let route: Route
    /// nil when no Jellyfin server is linked (e.g. My Space without a
    /// session): server-backed destinations show a message instead of
    /// crashing. `.tmdb` already accepts a nil client (TMDBResolveView).
    let client: JellyfinClient?

    var body: some View {
        switch route {
        case .item(let item):
            if let client { ItemDetailView(item: item, client: client) }
            else { noServer }
        case .library(let library):
            if let client { LibraryGridView(library: library, client: client) }
            else { noServer }
        case .tmdb(let title): TMDBResolveView(title: title, client: client)
        case .curated(let source): CuratedListView(source: source)
        }
    }

    private var noServer: some View {
        MessageView(icon: "server.rack", title: "يلزم سيرفر",
                    message: "أضف سيرفر Jellyfin من الإعدادات لعرض هذا المحتوى.")
    }
}

// MARK: - Appearance settings

enum PosterStyle: String, CaseIterable, Identifiable {
    case arabic, art, poster, wide, titles
    var id: String { rawValue }
    static let defaultStyle = PosterStyle.arabic
    var label: String {
        switch self {
        case .arabic: return "بوستر عربي + شعار الفيلم (افتراضي)"
        case .art: return "ملصق فني AZ"
        case .poster: return "البوستر الأصلي"
        case .wide: return "صورة عريضة"
        case .titles: return "بدون صور (عناوين فقط)"
        }
    }
}

enum PosterSize: String, CaseIterable, Identifiable {
    case small, medium, large
    var id: String { rawValue }
    var label: String {
        switch self {
        case .small: return "صغير"
        case .medium: return "متوسط"
        case .large: return "كبير"
        }
    }
    var factor: CGFloat {
        switch self {
        case .small: return 0.82
        case .medium: return 1
        case .large: return 1.22
        }
    }
}

enum SettingsKey {
    static let posterStyle = "posterStyle"
    static let posterSize = "posterSize"
    static let showTitles = "showTitles"
    static let showRatings = "showRatings"
    static let matchContent = "matchContent"
    static let maxBitrate = "maxBitrate"
    // Home Hero appearance (see HomeHeroSection).
    static let heroBackdropStyle = "heroBackdropStyle"
    static let heroDim = "heroDim"
    static let heroShowCast = "heroShowCast"
    // Which Hero pattern the home screen uses (Phase 2, from Strand + Harbor).
    static let heroStyle = "heroStyle"
    // Essential vs Advanced settings (Phase 2, from Nuvio). "" = not chosen
    // yet: the app then picks Advanced for users who already use Trakt/TMDb,
    // and Essential for a brand-new user.
    static let settingsMode = "settingsMode"
    // Phase 3: theme engine (Harbor's Theme Studio, simplified), Hero motion,
    // auto-skip, Ambient Mode and the active profile.
    static let appTheme = "appTheme"
    static let heroMotion = "heroMotion"
    static let autoSkipSegments = "autoSkipSegments"
    static let ambientEnabled = "ambientEnabled"
    static let ambientMinutes = "ambientMinutes"
    static let activeProfile = "az.profile.current"
    // Phase 5: picture quality, audio passthrough, quality badge.
    static let pictureQuality = "pictureQuality"
    static let audioPassthrough = "audioPassthrough"
    static let showQualityBadge = "showQualityBadge"
}

/// One of three whole-app looks (Phase 3, from Harbor's Theme Studio).
/// Editorial is the original AZ identity, byte for byte; Cinema is a
/// quieter neutral dark look; Midnight is cobalt-dominant. Only colours and
/// grain change — layout, type and the AZ wordmark stay the same, so no
/// screen has to be redesigned per theme.
enum AppTheme: String, CaseIterable, Identifiable {
    case editorial, cinema, midnight
    var id: String { rawValue }
    var label: String {
        switch self {
        case .editorial: return "AZ الأصلي"
        case .cinema: return "سينمائي"
        case .midnight: return "منتصف الليل"
        }
    }
    var detail: String {
        switch self {
        case .editorial: return "أحمر وكوبالت وأصفر وكريمي على أسود حبر، مع حبيبات الورق."
        case .cinema: return "أسود نقي ونص أبيض ولمسة حمراء واحدة، بلا حبيبات."
        case .midnight: return "كوبالت عميق وسماوي، للّيل الطويل."
        }
    }
    /// Small swatch colours for the picker preview.
    var swatches: [Color] {
        switch self {
        case .editorial: return [Theme.red, Theme.cream, Theme.paper]
        case .cinema: return [.black, .white, Theme.red]
        case .midnight: return [Color(red: 0.07, green: 0.10, blue: 0.22), Theme.cobalt, Color(red: 0.45, green: 0.75, blue: 1.0)]
        }
    }

    static var current: AppTheme {
        AppTheme(rawValue: UserDefaults.standard.string(forKey: SettingsKey.appTheme) ?? "") ?? .editorial
    }
}

/// How the Hero backdrop moves (Phase 3, from Harbor's silent trailer).
enum HeroMotion: String, CaseIterable, Identifiable {
    case kenBurns, still, trailer
    var id: String { rawValue }
    var label: String {
        switch self {
        case .kenBurns: return "حركة بطيئة (كين بيرنز)"
        case .still: return "ثابت — بلا حركة"
        case .trailer: return "تريلر صامت (عند توفره)"
        }
    }
    var detail: String {
        switch self {
        case .kenBurns: return "الخلفية تقترب ببطء — بديل الحركة الافتراضي."
        case .still: return "صورة ثابتة، بلا أي حركة."
        case .trailer: return "يشغّل تريلراً صامتاً إن وُجد تريلر محلي للعنوان على سيرفر Jellyfin؛ وإلا يعرض الحركة البطيئة. روابط YouTube من TMDb لا تُشغَّل داخل المشغل أبداً — انظر TrailerSource."
        }
    }
    static var current: HeroMotion {
        HeroMotion(rawValue: UserDefaults.standard.string(forKey: SettingsKey.heroMotion) ?? "") ?? .kenBurns
    }
}

/// How the home Hero picks the title it shows (Phase 2, from Strand's Hero
/// patterns and Harbor's rotating hero). The AZ colours stay the same in
/// every style; only which title is shown changes.
enum HeroStyle: String, CaseIterable, Identifiable {
    case focus, fixed, carousel
    var id: String { rawValue }
    var label: String {
        switch self {
        case .focus: return "يتبع التركيز (الحالي)"
        case .fixed: return "ثابت — عنوان واحد"
        case .carousel: return "دوّار — يتغير كل 8 ثوانٍ"
        }
    }
    var detail: String {
        switch self {
        case .focus: return "الخلفية والعنوان يتبعان البطاقة التي تركز عليها."
        case .fixed: return "يعرض أول عنوان دائماً، مهما ركزت على البطاقات."
        case .carousel: return "يدور تلقائياً بين أول 5 عناوين، ويتوقف عند تفاعلك."
        }
    }
}

/// Essential shows only the settings a new user needs; Advanced reveals the
/// rest (Trakt/TMDb links and advanced library options). Nothing is hidden
/// behind a payment — this is only about not overwhelming a new user.
enum SettingsMode: String, CaseIterable, Identifiable {
    case essential, advanced
    var id: String { rawValue }
    var label: String {
        switch self {
        case .essential: return "أساسي"
        case .advanced: return "متقدم"
        }
    }
}

/// What the home Hero shows behind its text: the current title's cinematic
/// backdrop, or the app's own dark background. The AZ editorial identity
/// (red / cobalt / yellow / cream on ink) is the same either way.
enum HeroBackdropStyle: String, CaseIterable, Identifiable {
    case cinematic, solid
    var id: String { rawValue }
    /// Default strength of the side scrim behind the Arabic text (0…1).
    static let defaultDim: Double = 0.85
    var label: String {
        switch self {
        case .cinematic: return "سينمائية — صورة العمل"
        case .solid: return "ثابتة — خلفية التطبيق"
        }
    }
}

// MARK: - Images

struct RemoteImage: View {
    let url: URL?
    let width: CGFloat
    let height: CGFloat
    var fit = false
    var placeholder = "film"

    @State private var image: CGImage?

    private var maxPixel: CGFloat { max(width, height) * 2 }

    init(url: URL?, width: CGFloat, height: CGFloat, fit: Bool = false, placeholder: String = "film") {
        self.url = url
        self.width = width
        self.height = height
        self.fit = fit
        self.placeholder = placeholder
        // Already decoded images appear immediately, without a flash.
        _image = State(initialValue: ImagePipeline.shared.cached(url, maxPixel: max(width, height) * 2))
    }

    var body: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: fit ? .fit : .fill)
                    .padding(fit ? min(16, min(width, height) * 0.08) : 0)
                    .transition(.opacity)
            } else {
                LinearGradient(colors: [.white.opacity(0.10), .white.opacity(0.04)],
                               startPoint: .top, endPoint: .bottom)
                if !placeholder.isEmpty {
                    Image(systemName: placeholder)
                        .font(.system(size: min(width, height) * 0.22))
                        .foregroundStyle(.white.opacity(0.25))
                }
            }
        }
        .frame(width: width, height: height)
        .clipped()
        .task(id: url) {
            guard let url else { return }
            if let cached = ImagePipeline.shared.cached(url, maxPixel: maxPixel) {
                image = cached
                return
            }
            let loaded = await ImagePipeline.shared.load(url, maxPixel: maxPixel)
            // A newer link (e.g. the Arabic poster) replaced this one while it loaded: keep the newer image.
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: Theme.motionStandard)) { image = loaded }
        }
    }
}

struct ProgressBar: View {
    let value: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.black.opacity(0.55))
                Capsule().fill(.white).frame(width: geo.size.width * value)
            }
        }
        .frame(height: 6)
        .environment(\.layoutDirection, .leftToRight)
    }
}

struct Badge: View {
    let text: String
    var prominent = false

    var body: some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(prominent ? AnyShapeStyle(.white) : AnyShapeStyle(.black.opacity(0.6)),
                        in: RoundedRectangle(cornerRadius: 8))
            .foregroundStyle(prominent ? .black : .white)
    }
}

/// A horizontally scrolling row with a title.
struct Shelf<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle(text: title)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 44) { content }
                    .padding(.vertical, 34)
            }
            .scrollClipDisabled()
        }
        .rowFocusSection()
    }
}

// MARK: - Item card

/// Movie/series/episode card. Its look follows the appearance settings.
struct ItemCard: View {
    let item: JellyfinItem
    let client: JellyfinClient
    /// Phase 9 search: show the «Jellyfin» source pill plus real
    /// quality badges under the card. Off everywhere else.
    var showSearchBadges = false

    @AppStorage(SettingsKey.posterStyle) private var styleRaw = PosterStyle.defaultStyle.rawValue
    @AppStorage(SettingsKey.posterSize) private var sizeRaw = PosterSize.medium.rawValue
    @AppStorage(SettingsKey.showTitles) private var showTitles = true
    @AppStorage(SettingsKey.showRatings) private var showRatings = true

    private var style: PosterStyle {
        // Episodes always use their wide thumbnail unless images are turned off.
        let chosen = PosterStyle(rawValue: styleRaw) ?? .defaultStyle
        return item.isEpisode && (chosen == .poster || chosen == .art || chosen == .arabic) ? .wide : chosen
    }
    private var factor: CGFloat { (PosterSize(rawValue: sizeRaw) ?? .medium).factor * px(1) }

    private var size: CGSize {
        switch style {
        case .arabic, .art, .poster: return CGSize(width: 240 * factor, height: 360 * factor)
        case .wide: return CGSize(width: 400 * factor, height: 225 * factor)
        case .titles: return CGSize(width: 380 * factor, height: 150 * factor)
        }
    }

    private var imageURL: URL? {
        switch style {
        case .arabic, .art, .poster: return client.imageURL(item.id, maxHeight: Int(size.height * 2))
        case .wide: return client.wideImageURL(for: item, maxWidth: Int(size.width * 2))
        case .titles: return nil
        }
    }

    private var title: String { item.isEpisode ? (item.seriesName ?? item.name) : item.name }
    private var subtitle: String? {
        item.isEpisode
            ? [item.episodeCode, item.name].compactMap { $0 }.joined(separator: " · ")
            : item.subtitleLine
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            NavigationLink(value: Route.item(item)) {
                if style == .art { artPoster }
                else if style == .arabic { ArabicItemPoster(item: item, client: client, size: size).overlay(alignment: .topTrailing) { cornerBadges } }
                else { artwork }
            }
            .cardButtonStyle()
            .titleMenu(kind: item.listKind, tmdb: item.tmdbId)

            if showTitles && (style == .poster || style == .arabic) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.caption).lineLimit(1)
                    if let subtitle {
                        Text(subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .frame(width: size.width, alignment: .leading)
            }

            if showSearchBadges {
                searchBadges
                    .frame(width: size.width, alignment: .leading)
                    .clipped()
            }
        }
    }

    /// Phase 9: source pill («Jellyfin», the single red accent) plus
    /// the real quality badges the server reported for this title
    /// (`QualityInfo.badges` from the item's own media streams). A
    /// title with no stream data — series rows, for instance — shows
    /// the source pill only, never an invented quality badge.
    private var searchBadges: some View {
        HStack(spacing: 6) {
            Text("Jellyfin")
                .font(.caption2.weight(.bold))
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(Theme.red, in: RoundedRectangle(cornerRadius: 8))
                .foregroundStyle(.white)
            ForEach(Array(QualityInfo.badges(for: item.mediaStreams).prefix(2)), id: \.self) { badge in
                Badge(text: badge)
            }
        }
    }

    /// Editorial poster: duotone photo printed onto a palette colour, grain, condensed title band.
    private var artPoster: some View {
        let palette = Palette.for(item.id)
        return ZStack(alignment: .bottomLeading) {
            palette.background
            RemoteImage(url: imageURL, width: size.width, height: size.height,
                        placeholder: item.isSeries ? "tv" : "film")
                .grayscale(1)
                .contrast(1.35)
                .blendMode(.multiply)
            GrainOverlay(opacity: 0.22)

            VStack(alignment: .leading, spacing: 2) {
                if let year = item.year {
                    Text(String(year))
                        .font(Theme.display(18 * factor))
                        .foregroundStyle(palette.ink.opacity(0.75))
                }
                Text(item.name.uppercased())
                    .font(Theme.display(36 * factor))
                    .foregroundStyle(palette.ink)
                    .lineLimit(3)
                    .minimumScaleFactor(0.55)
                    .multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .padding(.bottom, item.progress != nil ? 12 : 0)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.band)

            if let progress = item.progress {
                ProgressBar(value: progress).padding(8)
            }
        }
        .frame(width: size.width, height: size.height)
        .compositingGroup()
        .overlay(alignment: .topLeading) {
            if showRatings, let rating = item.rating {
                Sticker(text: "★ " + String(format: "%.1f", rating),
                        palette: .red, angle: 0)
                    .padding(12)
            }
        }
        .overlay(alignment: .topTrailing) {
            if item.userData?.played == true {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(Theme.ink, Theme.cream)
                    .padding(10)
            } else if let unplayed = item.userData?.unplayedItemCount, unplayed > 0, item.isSeries {
                Sticker(text: "\(unplayed)", palette: .red, angle: 0).padding(10)
            }
        }
    }

    @ViewBuilder
    private var artwork: some View {
        ZStack(alignment: .bottomLeading) {
            if style == .titles {
                ZStack {
                    Palette.for(item.id).background
                    GrainOverlay(opacity: 0.2)
                }
                .frame(width: size.width, height: size.height)
            } else {
                RemoteImage(url: imageURL, width: size.width, height: size.height,
                            placeholder: item.isSeries ? "tv" : "film")
            }

            // Wide and title-only cards carry their text on the artwork.
            if style != .poster || !showTitles {
                if style != .titles {
                    LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .center, endPoint: .bottom)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(style == .titles ? title.uppercased() : title)
                        .font(style == .titles ? Theme.display(38 * factor) : .caption.bold())
                        .lineLimit(2)
                        .minimumScaleFactor(0.6)
                    if let subtitle {
                        Text(subtitle).font(.caption2).opacity(0.75).lineLimit(1)
                    }
                }
                .foregroundStyle(style == .titles ? Palette.for(item.id).onBackground : .white)
                .padding(16)
                .padding(.bottom, item.progress != nil ? 14 : 0)
            }

            if let progress = item.progress {
                ProgressBar(value: progress).padding(12)
            }
        }
        .frame(width: size.width, height: size.height)
        .overlay(alignment: .topTrailing) { cornerBadges }
    }

    @ViewBuilder
    private var cornerBadges: some View {
        HStack(spacing: 6) {
            WatchedMark(watched: !item.isSeries && TraktService.shared.isWatched(movie: item),
                        following: item.isSeries && TraktService.shared.isFollowing(show: item))
            if showRatings, let rating = item.rating {
                Badge(text: "★ " + String(format: "%.1f", rating))
            }
            if item.userData?.played == true {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.white, .green)
            } else if let unplayed = item.userData?.unplayedItemCount, unplayed > 0, item.isSeries {
                Badge(text: "\(unplayed)", prominent: true)
            }
        }
        .padding(10)
    }
}

struct MessageView: View {
    let icon: String
    let title: String
    let message: String
    var retry: (() -> Void)?

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: icon).font(.system(size: 80)).foregroundStyle(.secondary)
            Text(title).font(.title2.bold())
            Text(message).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if let retry {
                Button("إعادة المحاولة", action: retry)
            }
        }
        .frame(maxWidth: 1000)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}


// MARK: - Card menu (long press on the remote / right-click on the Mac)

/// Long press / right-click on any film, series or episode: mark watched (Trakt history, and off
/// continue watching), Trakt watchlist, and "remove from continue watching" in that row.
struct TitleMenu: ViewModifier {
    let kind: VODKind?
    let tmdb: Int?
    var season: Int? = nil
    var episode: Int? = nil
    var onRemove: (() -> Void)? = nil
    var allowWatchlist = true
    /// Already known by the caller (episode rows), when the lookup by TMDb id can't tell.
    var knownWatched: Bool? = nil

    private var canTrakt: Bool { kind != nil && tmdb != nil && TraktService.shared.isLinked }

    func body(content: Content) -> some View {
        if onRemove == nil && !canTrakt {
            content
        } else {
            content.contextMenu {
                if canTrakt, let kind, let tmdb {
                    let trakt = TraktService.shared
                    let watched = knownWatched ?? trakt.isWatched(kind, tmdb: tmdb, season: season, episode: episode)
                    let what = kind == .movie ? "الفيلم" : episode != nil ? "الحلقة" : "المسلسل كاملاً"
                    Button {
                        Task {
                            if await trakt.setWatched(kind, tmdb: tmdb, season: season, episode: episode, watched: !watched),
                               !watched {
                                // Off continue watching on this device too.
                                if kind == .movie || episode == nil { WatchProgress.forget(tmdb: tmdb, isSeries: kind == .series) }
                                NotificationCenter.default.post(name: WatchProgress.didChange, object: nil)
                            }
                        }
                    } label: {
                        Label(watched ? "إلغاء «تمت مشاهدة \(what)»" : "تمت مشاهدة \(what)",
                              systemImage: watched ? "eye.slash" : "checkmark.circle")
                    }
                }
                if let onRemove {
                    Button(role: .destructive, action: onRemove) {
                        Label("إزالة من متابعة المشاهدة", systemImage: "xmark.circle")
                    }
                }
                if canTrakt, allowWatchlist, let kind, let tmdb {
                    let on = TraktService.shared.onWatchlist(kind, tmdb: tmdb)
                    Button {
                        Task { await TraktService.shared.setWatchlist(kind, tmdb: tmdb, on: !on) }
                    } label: {
                        Label(on ? "إزالة من قائمة المشاهدة في Trakt" : "إضافة إلى قائمة المشاهدة في Trakt",
                              systemImage: on ? "bookmark.slash" : "bookmark")
                    }
                }
            }
        }
    }
}

extension View {
    func titleMenu(kind: VODKind?, tmdb: Int?, season: Int? = nil, episode: Int? = nil,
                   onRemove: (() -> Void)? = nil, allowWatchlist: Bool = true, knownWatched: Bool? = nil) -> some View {
        modifier(TitleMenu(kind: kind, tmdb: tmdb, season: season, episode: episode,
                           onRemove: onRemove, allowWatchlist: allowWatchlist, knownWatched: knownWatched))
    }
    func titleMenu(_ title: TMDBTitle, season: Int? = nil, episode: Int? = nil, onRemove: (() -> Void)? = nil) -> some View {
        titleMenu(kind: title.kind, tmdb: title.id, season: season, episode: episode, onRemove: onRemove)
    }
}

extension JellyfinItem {
    /// Film or series (episodes have no TMDb id of their own show here).
    var listKind: VODKind? { type == "Movie" ? .movie : isSeries ? .series : nil }
}
