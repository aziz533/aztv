import SwiftUI

/// Fix (2026-12-07): "مساحتي" no longer hides behind a Jellyfin session.
/// The tab always opens; only the server-libraries section needs a
/// session. Matches, tables, football games, fantasy and profiles are
/// server-independent and were wrongly gated by the session before.
///
/// 2026-12-08: "مساحتي" is sports only — matches, league tables and
/// football games. Trakt history/favourites/watchlist, watch history,
/// the account header, profiles and the server-libraries section all
/// moved to the TV Dashboard ("تلفزيوني"); the server libraries live
/// in the Library tab, and the Dashboard carries the add-subscription
/// card for a fresh install.
extension Notification.Name {
    /// Asks RootView to switch to the Settings tab.
    static let azOpenSettings = Notification.Name("AZTV.openSettings")
}

struct MySpaceTab: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        NavigationStack {
            let client = store.session.map { JellyfinClient(session: $0) }
            MySpaceView(client: client)
                .navigationDestination(for: Route.self) { RouteView(route: $0, client: client) }
        }
    }
}

private struct MySpaceView: View {
    /// nil when no Jellyfin server is linked — only the server-backed
    /// destinations reached from here need it (see `RouteView`).
    let client: JellyfinClient?
    @Environment(IPTVStore.self) private var iptv
    @Environment(AppStore.self) private var store

    @State private var matches: [Match] = []
    @State private var leagueFilter: League?
    @State private var tables: [League: [TableRow]] = [:]
    @State private var fantasy: FantasySnapshot?
    @State private var game: FootballGame?
    /// Phase 6 scroll fix: keyboard arrows / wheel position (Mac) and PageUp/Down.
    @State private var scrollPoint = CGPoint.zero
    @State private var toast: String?
    /// Match whose channel was found: asks "watch" or "add Arabic commentary".
    @State private var pending: MatchPick?
    /// Picture channel waiting for its sound channel (Arabic commentary).
    @State private var soundFor: MatchPick?
    @State private var loading = true

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            LazyVStack(alignment: .leading, spacing: px(30)) {
                matchesSection.rowFocusSection()
                gamesSection.rowFocusSection().id("games")
                if let fantasy { FantasyDeadline(snapshot: fantasy).id("fantasy") }
                tablesSection.rowFocusSection()
            }
            .padding(.vertical, px(24))
        }
        .verticalScrollInput(point: $scrollPoint)
        #if DEBUG
        .task(id: fantasy == nil) {
            guard let target = UserDefaults.standard.string(forKey: "debugSpaceSection"), fantasy != nil else { return }
            try? await Task.sleep(for: .seconds(1))
            proxy.scrollTo(target, anchor: .top)
            if let g = UserDefaults.standard.string(forKey: "debugGame") { game = FootballGame(rawValue: g) }
        }
        #endif
        }
        .overlay { if loading && matches.isEmpty { ProgressView() } }
        .overlay(alignment: .top) {
            if let toast {
                Text(toast).font(.system(size: px(24), weight: .semibold))
                    .padding(.horizontal, px(30)).padding(.vertical, px(16))
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.top, px(30))
            }
        }
        .confirmationDialog(pending?.title ?? "", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                            titleVisibility: .visible, presenting: pending) { pick in
            Button("▶ مشاهدة — \(pick.channel.name)") {
                Player.play(url: pick.channel.url, title: pick.title, subtitle: pick.channel.name, channel: pick.channel)
            }
            Button("🔊 الصورة من \(pick.channel.name) مع معلق عربي") {
                let p = pick
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(350))
                    soundFor = p
                }
            }
            Button("إلغاء", role: .cancel) {}
        } message: { pick in
            Text("📺 \(pick.channel.name)")
        }
        .fullScreen(item: $soundFor) { pick in
            ChannelPickerView(title: "المعلق العربي من أي قناة؟", exclude: pick.channel,
                              suggested: ChannelFinder.arabic(for: pick.match, in: iptv.allChannels, excluding: pick.channel),
                              note: "الصورة: \(pick.channel.name) — بعد الاختيار اضغط «مزامنة تلقائية» لمطابقة القناتين") { audio in
                soundFor = nil
                // Let the picker finish closing before the two-channel screen opens.
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(450))
                    iptv.dual = DualRequest(video: pick.channel, audio: audio)
                }
            }
        }
        .fullScreen(item: $game) { g in
            FootballGameScreen(game: g, snapshot: fantasy, crests: allClubs)
        }
        .task { await loadSports() }
        .task {
            // Live scores: refresh every minute while this page is open.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                await refreshMatches()
            }
        }
    }

    // MARK: Football

    private var shownMatches: [Match] {
        let list = leagueFilter.map { l in matches.filter { $0.league == l } } ?? matches
        // Live first, then upcoming, then the latest results.
        let live = list.filter { $0.state == .live }
        let next = list.filter { $0.state == .scheduled }
        let done = list.filter { $0.state == .finished }.reversed()
        return live + next + done
    }

    @ViewBuilder
    private var matchesSection: some View {
        VStack(alignment: .leading, spacing: px(8)) {
            HStack(spacing: px(16)) {
                SectionTitle(text: matches.contains { $0.state == .live } ? "مباريات مباشرة وقادمة 🔴" : "المباريات")
                Spacer()
                ForEach([nil] + League.allCases.map { Optional($0) }, id: \.self) { l in
                    Button { leagueFilter = l } label: {
                        Text(l?.shortName ?? "الكل").fontWeight(leagueFilter == l ? .heavy : .regular)
                    }
                    .tint(leagueFilter == l ? Theme.red : nil)
                }
            }
            if shownMatches.isEmpty {
                Text("لا توجد مباريات هذا الأسبوع").foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: px(34)) {
                        ForEach(shownMatches) { m in MatchCard(match: m) { play($0) } }
                    }
                    .padding(.vertical, px(30))
                }
                .scrollClipDisabled()
                Text("اضغط على المباراة لفتح قناتها من قنواتك (القناة الأصلية بأعلى جودة، أو الناقل العربي).")
                    .font(.system(size: px(17))).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var tablesSection: some View {
        if !tables.isEmpty {
            VStack(alignment: .leading, spacing: px(14)) {
                SectionTitle(text: "ترتيب الدوري")
                HStack(alignment: .top, spacing: px(30)) {
                    ForEach(League.allCases) { l in
                        if let rows = tables[l], !rows.isEmpty { LeagueTableCard(league: l, rows: rows) }
                    }
                }
            }
        }
    }

    private var gamesSection: some View {
        VStack(alignment: .leading, spacing: px(8)) {
            HStack(alignment: .firstTextBaseline) {
                SectionTitle(text: "ألعاب كورة")
                Text("لغز رقم \(Daily.number) · دوري الأبطال، روشن، والبريميرليغ").font(.system(size: px(19))).foregroundStyle(.secondary)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: px(540), maximum: px(540)), spacing: px(34))], alignment: .leading, spacing: px(34)) {
                ForEach(FootballGame.allCases) { g in
                    GameTile(game: g) { if !g.needsFantasy || fantasy != nil { game = g } }
                }
            }
            .padding(.vertical, px(24))
        }
    }

    private var allClubs: [Club] {
        var seen = Set<String>()
        return tables.values.flatMap { $0.map(\.club) }.filter { seen.insert($0.id).inserted }
    }

    private func loadSports() async {
        async let pl = SportsService.shared.matches(.premier)
        async let spl = SportsService.shared.matches(.saudi)
        async let tPL = SportsService.shared.table(.premier)
        async let tSPL = SportsService.shared.table(.saudi)
        async let f = FantasyService.shared.snapshot()
        matches = (await pl + spl).sorted { $0.date < $1.date }
        tables = [.premier: await tPL, .saudi: await tSPL]
        fantasy = await f
        loading = false
    }

    private func refreshMatches() async {
        async let pl = SportsService.shared.matches(.premier)
        async let spl = SportsService.shared.matches(.saudi)
        let fresh = (await pl + spl).sorted { $0.date < $1.date }
        if !fresh.isEmpty { matches = fresh }
    }

    /// Opens the match's channel from your IPTV playlists (loads them first if needed).
    private func play(_ match: Match) {
        Task { @MainActor in
            if iptv.allChannels.isEmpty {
                flash("جارٍ تحميل قنواتك…")
                for playlist in store.playlists { await iptv.load(playlist) }
            }
            if let channel = ChannelFinder.find(match.searchChannels, in: iptv.allChannels) {
                pending = MatchPick(match: match, channel: channel)
            } else {
                flash("لم أجد \(match.searchChannels.first ?? "القناة") في قنواتك")
            }
        }
    }

    private func flash(_ text: String) {
        toast = text
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            if toast == text { toast = nil }
        }
    }
}

/// A match and the channel found for it (the UK original in the best quality, e.g. Sky Sports 4K).
struct MatchPick: Identifiable {
    let match: Match
    let channel: Channel
    var id: String { channel.id + match.home.arabic }
    var title: String { "\(match.home.arabic) × \(match.away.arabic)" }
}
