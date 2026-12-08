import SwiftUI

/// "تلفزيوني" — My TV Dashboard (Phase 9).
///
/// One calm screen with everything about you at a glance, built only
/// from data the app already has — nothing is invented here, ever:
///
/// - Continue watching: the real per-profile positions from
///   `WatchProgress` (Phase 4), with a real progress bar; tapping one
///   resumes it from the same spot on your Jellyfin server.
/// - Now on: live channels with the current programme from the real
///   EPG (`EPGSource`: Xtream short EPG or the playlist's XMLTV file).
///   A channel with no guide data shows with no programme name — never
///   a made-up one, and never a fake "live" badge.
/// - Today's matches: from the same sports data as My Space (ESPN,
///   Premier League + Roshn), today only, with time and both teams.
/// - Coming soon: next episodes from Trakt `first_aired` (the same
///   calendar data as the home screen), grouped today / tomorrow /
///   this week by the existing `UpcomingCalendarView`.
/// - My favourites: your favourite channels (per profile) and your
///   Trakt favourite titles.
/// - No accounts yet: a clear "add your subscription" card that opens
///   Settings (the `azOpenSettings` notification `RootView` handles).
///
/// Placement: a new tab in the tab bar (tag 5, after the Library), not
/// a section inside Home — the Home rows stay as they are, and the
/// dashboard is one destination of its own. The launch tab is
/// unchanged (Library, tag 0).
///
/// Phase 8 identity throughout: one red accent, the shared motion
/// constants, `SectionTitle` headings, the simplified `AZLogo`.
struct DashboardTab: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        NavigationStack {
            let client = store.session.map { JellyfinClient(session: $0) }
            DashboardView(client: client)
                .navigationDestination(for: Route.self) { RouteView(route: $0, client: client) }
        }
    }
}

private struct DashboardView: View {
    /// nil when no Jellyfin server is linked — only resuming a title
    /// and the server-backed destinations need it (see `resume(_:)`).
    let client: JellyfinClient?
    @Environment(IPTVStore.self) private var iptv
    @Environment(AppStore.self) private var store

    @State private var recents: [WatchProgress.Recent] = []
    @State private var posters: [String: TMDBTitle] = [:]
    @State private var liveChannels: [Channel] = []
    @State private var liveSources: [String: EPGSource] = [:]
    @State private var liveEntries: [String: (now: EPGProgram?, next: EPGProgram?)] = [:]
    @State private var todayMatches: [Match] = []
    @State private var upcoming: [NotedTitle] = []
    @State private var traktFavs: [NotedTitle] = []
    @State private var loading = true
    @State private var toast: String?
    /// Phase 6 scroll fix: keyboard arrows / wheel position (Mac) and PageUp/Down.
    @State private var scrollPoint = CGPoint.zero

    private var trakt: TraktService { TraktService.shared }

    /// Any account at all: a Jellyfin server, an Xtream login, or an M3U list.
    private var hasAccounts: Bool { store.session != nil || !store.playlists.isEmpty }

    private var favouriteChannels: [Channel] {
        iptv.allChannels.filter { iptv.isFavorite($0) }
    }

    private var todayText: String {
        Date().formatted(.dateTime.weekday(.wide).day().month(.abbreviated).locale(Locale(identifier: "ar")))
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: px(30)) {
                HStack(alignment: .firstTextBaseline, spacing: px(20)) {
                    SectionTitle(text: "تلفزيوني", size: 56)
                    Spacer()
                    Text(todayText).font(.system(size: px(22))).foregroundStyle(.secondary)
                }
                if !hasAccounts { addSubscriptionCard }
                continueSection
                liveSection
                matchesSection
                upcomingSection
                favouritesSection
            }
            .padding(.vertical, px(24))
        }
        .verticalScrollInput(point: $scrollPoint)
        .overlay { if loading && recents.isEmpty && liveChannels.isEmpty && todayMatches.isEmpty { ProgressView() } }
        .overlay(alignment: .top) {
            if let toast {
                Text(toast).font(.system(size: px(24), weight: .semibold))
                    .padding(.horizontal, px(30)).padding(.vertical, px(16))
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.top, px(30))
            }
        }
        .task { await load() }
        .task {
            // Live scores: refresh every minute while this page is open.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                await refreshMatches()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: ProfileData.didChange)) { _ in
            Task { await load() }
        }
        .onReceive(NotificationCenter.default.publisher(for: WatchProgress.didChange)) { _ in
            refreshRecents()
        }
    }

    // MARK: - Add subscription

    private var addSubscriptionCard: some View {
        HStack(spacing: px(20)) {
            Image(systemName: "tv.badge.plus")
                .font(.system(size: px(54)))
                .foregroundStyle(Theme.red)
            VStack(alignment: .leading, spacing: px(8)) {
                Text("أضف اشتراكك لتبدأ المشاهدة")
                    .font(.system(size: px(26), weight: .bold))
                Text("أضف اشتراك IPTV أو سيرفر Jellyfin من الإعدادات، وستظهر قنواتك ومكتبتك هنا.")
                    .font(.system(size: px(20))).foregroundStyle(.secondary)
            }
            Spacer()
            Button("أضف اشتراكك") {
                NotificationCenter.default.post(name: .azOpenSettings, object: nil)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(px(24))
        .background(Theme.red.opacity(0.12), in: RoundedRectangle(cornerRadius: px(18)))
    }

    // MARK: - Continue watching

    private var continueSection: some View {
        VStack(alignment: .leading, spacing: px(8)) {
            SectionTitle(text: "متابعة المشاهدة", size: 36)
            if recents.isEmpty {
                Text("لا يوجد ما تتابع مشاهدته بعد — ابدأ فيلماً أو حلقة وسيظهر هنا مع موضع الاستئناف.")
                    .foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: px(34)) {
                        ForEach(recents, id: \.itemId) { recent in
                            ContinueCard(recent: recent, poster: posters[recent.itemId]) { resume(recent) }
                        }
                    }
                    .padding(.vertical, px(24))
                }
                .scrollClipDisabled()
            }
        }
        .rowFocusSection()
    }

    /// Local titles in progress, newest first, minus the ones you hid.
    private func refreshRecents() {
        recents = Array(WatchProgress.recents.filter {
            !WatchProgress.isHidden($0.isSeries ? "series-\($0.tmdb)" : "movie-\($0.tmdb)", watchedAt: $0.updated)
        }.prefix(8))
    }

    /// Resumes from the same spot on your server (the server's own
    /// position wins when it has one — see `JellyfinItem.resumeSeconds`).
    private func resume(_ recent: WatchProgress.Recent) {
        guard let client else {
            flash("أضف سيرفر Jellyfin من الإعدادات لاستئناف المشاهدة.")
            return
        }
        Task { @MainActor in
            do {
                let item = try await client.item(recent.itemId)
                client.play(item, resume: true)
            } catch {
                flash("تعذّر فتح «\(recent.title)» من السيرفر.")
            }
        }
    }

    // MARK: - Now on

    private var liveSection: some View {
        VStack(alignment: .leading, spacing: px(8)) {
            SectionTitle(text: "يُعرض الآن", size: 36)
            if liveChannels.isEmpty {
                Text(hasAccounts
                     ? "لا توجد قنوات محملة بعد."
                     : "أضف اشتراك IPTV من الإعدادات لترى ما يُعرض الآن.")
                    .foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: px(24)) {
                        ForEach(liveChannels) { channel in
                            if let source = liveSources[channel.id] {
                                NowNextCard(channel: channel, entry: liveEntries[channel.id], source: source)
                            } else {
                                // No guide for this channel: the channel
                                // still shows, with no programme name.
                                DashboardChannelCard(channel: channel)
                            }
                        }
                    }
                    .padding(.vertical, px(24))
                }
                .scrollClipDisabled()
            }
        }
        .rowFocusSection()
    }

    /// The guide source for a channel: Xtream's short EPG, or the XMLTV
    /// file its plain-M3U playlist points to. Nil = no guide known.
    private func epgSource(for channel: Channel) -> EPGSource? {
        guard let pid = UUID(uuidString: String(channel.id.prefix(36))) else { return nil }
        let playlist = store.playlists.first { $0.id == pid }
        if let account = playlist?.xtreamAccount { return .xtream(account) }
        if let url = iptv.xmltvURLs[pid] { return .xmltv(playlistId: pid, url: url) }
        return nil
    }

    // MARK: - Today's matches

    private var matchesSection: some View {
        VStack(alignment: .leading, spacing: px(8)) {
            SectionTitle(text: "مباريات اليوم", size: 36)
            if todayMatches.isEmpty {
                Text("لا توجد مباريات اليوم (البريميرليغ ودوري روشن).")
                    .foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: px(34)) {
                        ForEach(todayMatches) { m in MatchCard(match: m) { play($0) } }
                    }
                    .padding(.vertical, px(30))
                }
                .scrollClipDisabled()
            }
        }
        .rowFocusSection()
    }

    private func refreshMatches() async {
        async let pl = SportsService.shared.matches(.premier)
        async let spl = SportsService.shared.matches(.saudi)
        let fresh = (await pl + spl).filter { Calendar.current.isDateInToday($0.date) }
            .sorted { $0.date < $1.date }
        if !fresh.isEmpty { todayMatches = fresh }
    }

    /// Opens the match's channel from your IPTV playlists (loads them first if needed).
    private func play(_ match: Match) {
        Task { @MainActor in
            if iptv.allChannels.isEmpty {
                flash("جارٍ تحميل قنواتك…")
                for playlist in store.playlists { await iptv.load(playlist) }
            }
            if let channel = ChannelFinder.find(match.searchChannels, in: iptv.allChannels) {
                Player.play(url: channel.url, title: "\(match.home.arabic) × \(match.away.arabic)",
                            subtitle: channel.name)
            } else {
                flash("لم أجد \(match.searchChannels.first ?? "القناة") في قنواتك")
            }
        }
    }

    // MARK: - Coming soon

    @ViewBuilder
    private var upcomingSection: some View {
        if trakt.isLinked {
            if !upcoming.isEmpty {
                UpcomingCalendarView(title: "قادم قريباً", items: upcoming)
                    .rowFocusSection()
            } else {
                VStack(alignment: .leading, spacing: px(8)) {
                    SectionTitle(text: "قادم قريباً", size: 36)
                    Text("لا حلقات قادمة هذا الأسبوع لمسلسلاتك.")
                        .foregroundStyle(.secondary)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: px(8)) {
                SectionTitle(text: "قادم قريباً", size: 36)
                HStack(spacing: px(20)) {
                    Image(systemName: "calendar.badge.clock")
                        .font(.system(size: px(44)))
                        .foregroundStyle(.secondary)
                    Text("اربط حساب Trakt من الإعدادات لترى الحلقات القادمة لمسلسلاتك هنا.")
                        .font(.system(size: px(22)))
                    Spacer()
                    Button("فتح الإعدادات") {
                        NotificationCenter.default.post(name: .azOpenSettings, object: nil)
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(px(24))
                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: px(18)))
            }
        }
    }

    // MARK: - Favourites

    private var favouritesSection: some View {
        VStack(alignment: .leading, spacing: px(8)) {
            SectionTitle(text: "مفضلتي", size: 36)
            if favouriteChannels.isEmpty && traktFavs.isEmpty {
                Text("لا مفضلات بعد — أضف قنوات وعناوين إلى مفضلتك وستظهر هنا.")
                    .foregroundStyle(.secondary)
            } else {
                if !favouriteChannels.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: px(24)) {
                            ForEach(favouriteChannels) { channel in
                                DashboardChannelCard(channel: channel)
                            }
                        }
                        .padding(.vertical, px(24))
                    }
                    .scrollClipDisabled()
                }
                if !traktFavs.isEmpty {
                    Shelf("عناوين مفضلة") { ForEach(traktFavs) { TMDBCard(title: $0.title, note: $0.note) } }
                }
            }
        }
        .rowFocusSection()
    }

    // MARK: - Loading

    private func load() async {
        // Continue watching is local: show it at once, no network.
        refreshRecents()
        posters = await withTaskGroup(of: (String, TMDBTitle?).self) { group in
            for recent in recents {
                group.addTask { (recent.itemId, try? await TMDB.shared.details(recent.tmdb, kind: recent.isSeries ? .series : .movie)) }
            }
            var out: [String: TMDBTitle] = [:]
            for await (id, title) in group { if let title { out[id] = title } }
            return out
        }
        // Live channels for the "now on" and favourites rows, in the
        // background: each playlist loads once, and the Channels tab
        // reuses this same store, so this is not a second copy.
        for playlist in store.playlists { await iptv.load(playlist) }
        // Favourite channels first; otherwise the first channels you have.
        let picked = Array((favouriteChannels.isEmpty ? iptv.allChannels : favouriteChannels).prefix(8))
        liveChannels = picked
        liveSources = Dictionary(uniqueKeysWithValues: picked.compactMap { ch in
            epgSource(for: ch).map { (ch.id, $0) }
        })
        liveEntries = await withTaskGroup(of: (String, (EPGProgram?, EPGProgram?)).self) { group in
            for channel in picked {
                guard let source = liveSources[channel.id] else { continue }
                group.addTask { (channel.id, await source.nowNext(channel: channel)) }
            }
            var out: [String: (EPGProgram?, EPGProgram?)] = [:]
            for await (id, pair) in group { out[id] = pair }
            return out
        }
        await refreshMatches()
        if trakt.isLinked {
            async let soon = JellyfinHomeView.titles(for: (try? await trakt.upcoming(days: 7)) ?? [])
            async let fav = JellyfinHomeView.titles(for: (try? await trakt.favorites()) ?? [])
            (upcoming, traktFavs) = await (soon, fav)
        }
        loading = false
    }

    private func flash(_ text: String) {
        toast = text
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            if toast == text { toast = nil }
        }
    }
}

/// A title in progress: poster, "S04E06 · name · 30٪" note and a real
/// progress bar. Tapping resumes it from the same spot.
private struct ContinueCard: View {
    let recent: WatchProgress.Recent
    let poster: TMDBTitle?
    let onTap: () -> Void

    private var note: String {
        var parts: [String] = []
        if let s = recent.season, let e = recent.episode { parts.append(String(format: "S%02dE%02d", s, e)) }
        if let name = recent.episodeTitle { parts.append(name) }
        parts.append("\(max(1, Int(recent.fraction * 100)))٪")
        return parts.joined(separator: " · ")
    }

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: px(10)) {
                RemoteImage(url: TMDBSettings.imageURL(poster?.posterPath),
                            width: px(240), height: px(360),
                            placeholder: recent.isSeries ? "tv" : "film")
                Text(recent.title).font(.headline).lineLimit(1)
                Text(note).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                ProgressBar(value: recent.fraction)
            }
            .frame(width: px(240), alignment: .leading)
        }
        .cardButtonStyle()
    }
}

/// A live channel with no guide data: logo + name, tap to play — no
/// programme name, no fake "live" badge. Same size as `NowNextCard`
/// so the "now on" row stays uniform.
private struct DashboardChannelCard: View {
    let channel: Channel

    var body: some View {
        Button {
            Player.play(url: channel.url, title: channel.name, subtitle: channel.group)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    RemoteImage(url: channel.logo, width: px(80), height: px(45), fit: true, placeholder: "tv")
                    Text(channel.name).font(.headline).lineLimit(1)
                }
                Text("بلا دليل برامج").font(.caption).foregroundStyle(.secondary)
            }
            .frame(width: px(340), alignment: .leading)
            .padding(16)
            .background(Theme.paper, in: RoundedRectangle(cornerRadius: 12))
        }
        .cardButtonStyle()
    }
}
