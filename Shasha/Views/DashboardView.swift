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
///   a made-up one, and never a fake "live" badge. Restored 2026-12-09
///   at the viewer's request (removed in the 2026-12-08 restructure).
/// - Watch history: the last IPTV channels you actually played
///   (`RecentChannels`, newest first) and your Trakt history
///   (films/series you watched). Both are real data only, with
///   explicit empty states — never a made-up entry.
/// - Trakt favourites: your favourite titles from Trakt, plus your
///   favourite channels (per profile).
/// - Coming soon: next episodes from Trakt `first_aired` (the same
///   calendar data as the home screen), grouped today / tomorrow /
///   this week by the existing `UpcomingCalendarView`.
/// - No accounts yet: a clear "add your subscription" card that opens
///   Settings (the `azOpenSettings` notification `RootView` handles).
///
/// 2026-12-08 restructure: the Dashboard is for films and series.
/// Sports moved out — today's matches now live only in My Space
/// ("مساحتي"). The "يُعرض الآن" live strip was removed in that
/// restructure and restored 2026-12-09 at the viewer's request;
/// live channels also still appear here as watch history and
/// favourites.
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
    @State private var traktHistory: [NotedTitle] = []
    @State private var upcoming: [NotedTitle] = []
    @State private var traktFavs: [NotedTitle] = []
    /// Live strip (restored 2026-12-09): favourites first, else the
    /// first channels; each entry's real EPG programme, if any.
    @State private var liveChannels: [Channel] = []
    @State private var liveSources: [String: EPGSource] = [:]
    @State private var liveEntries: [String: (now: EPGProgram?, next: EPGProgram?)] = [:]
    @State private var loading = true
    @State private var toast: String?
    /// Phase 6 scroll fix: keyboard arrows / wheel position (Mac) and PageUp/Down.
    @State private var scrollPoint = CGPoint.zero
    /// Refreshes when a channel play is recorded (`RecentChannels.didChange`).
    @State private var recentTick = 0

    private var trakt: TraktService { TraktService.shared }

    /// Any account at all: a Jellyfin server, an Xtream login, or an M3U list.
    private var hasAccounts: Bool { store.session != nil || !store.playlists.isEmpty }

    private var favouriteChannels: [Channel] {
        iptv.allChannels.filter { iptv.isFavorite($0) }
    }

    /// Last channels actually played, resolved against the loaded
    /// playlists (a channel that left the playlists is skipped).
    private var recentChannels: [Channel] {
        _ = recentTick
        return RecentChannels.orderedIDs.compactMap { id in iptv.allChannels.first { $0.id == id } }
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
                historySection
                upcomingSection
                favouritesSection
            }
            .padding(.vertical, px(24))
        }
        .verticalScrollInput(point: $scrollPoint)
        .overlay { if loading && recents.isEmpty && liveChannels.isEmpty { ProgressView() } }
        .overlay(alignment: .top) {
            if let toast {
                Text(toast).font(.system(size: px(24), weight: .semibold))
                    .padding(.horizontal, px(30)).padding(.vertical, px(16))
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.top, px(30))
            }
        }
        .task { await load() }
        .onReceive(NotificationCenter.default.publisher(for: RecentChannels.didChange)) { _ in
            recentTick += 1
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

    // MARK: - Now on (restored 2026-12-09 at the viewer's request)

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

    // MARK: - Watch history (2026-12-08: moved here from My Space)

    /// Channels you actually played (IPTV) and titles Trakt recorded
    /// you watching (films/series). Real data only — a channel that
    /// left your playlists disappears from the row, and a missing
    /// Trakt link shows an explicit "link your account" state instead
    /// of an empty shelf.
    private var historySection: some View {
        VStack(alignment: .leading, spacing: px(8)) {
            SectionTitle(text: "سجل المشاهدة", size: 36)
            if recentChannels.isEmpty {
                Text("لا توجد قنوات مشاهَدة بعد — شغّل أي قناة وستظهر هنا.")
                    .foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: px(40)) {
                        ForEach(recentChannels) { ChannelCard(channel: $0) }
                    }
                    .padding(.vertical, px(24))
                }
                .scrollClipDisabled()
            }
            if trakt.isLinked {
                if traktHistory.isEmpty {
                    Text("لا يوجد سجل مشاهدة في Trakt بعد — شاهد فيلماً أو حلقة وسيظهر هنا.")
                        .foregroundStyle(.secondary)
                } else {
                    Shelf("من Trakt") { ForEach(traktHistory) { TMDBCard(title: $0.title, note: $0.note) } }
                }
            } else {
                HStack(spacing: px(20)) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: px(44)))
                        .foregroundStyle(.secondary)
                    Text("اربط حساب Trakt من الإعدادات ليظهر سجل مشاهدة أفلامك ومسلسلاتك هنا.")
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
        .rowFocusSection()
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
        // Favourite channels and the recent-channels row need the
        // playlists loaded once; the Channels tab reuses this same
        // store, so this is not a second copy.
        for playlist in store.playlists { await iptv.load(playlist) }
        // Live channels for the "now on" row, in the background.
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
        if trakt.isLinked {
            async let soon = JellyfinHomeView.titles(for: (try? await trakt.upcoming(days: 7)) ?? [])
            async let fav = JellyfinHomeView.titles(for: (try? await trakt.favorites()) ?? [])
            async let hist = JellyfinHomeView.titles(for: (try? await trakt.history()) ?? [])
            (upcoming, traktFavs, traktHistory) = await (soon, fav, hist)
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
            Player.play(url: channel.url, title: channel.name, subtitle: channel.group, channel: channel)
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
