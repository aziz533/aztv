import SwiftUI

/// "مساحتي" — 2026-12-09 restructure (reverses the 2026-12-08
/// sports-only shape, per the 2026-12-09 decision).
///
/// General content + football games ONLY. Every sports section moved
/// to Sports Mode — matches, league tables, the fantasy deadline and
/// the sports banner are gone from here, with no duplicates left:
///
/// - Header (`SpaceHeader`): greeting + name (current profile), Makkah
///   clock, Hijri / Gregorian date, next prayer with its countdown,
///   weather for the profile's city. Prayer times come from Aladhan
///   and the weather from Open-Meteo — both keyless and real-only;
///   with no network the cards say so explicitly.
/// - Ramadan countdown, from the system Umm al-Qura calendar — never
///   a hardcoded date.
/// - Adhkar from the Sunnah only, each with its source line, rotating
///   calmly; and tasbih / tahmid / istighfar counters (per profile).
/// - Football games — the only sports content left here.
/// - A clear "add your subscription / server" card when nothing is
///   linked yet.
/// - The name and city are edited per profile from Settings
///   ("مساحتي — الاسم والمدينة") or from the header's edit button.
///
/// The page itself is the calm screen: left idle for 90 s on this tab
/// it hands over to Ambient Mode in space mode (see `RootView`).
/// The league tables are still fetched, but only to build the club
/// crests the badge game needs — they are NOT displayed here.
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
    /// nil when no Jellyfin server is linked — kept for the tab's
    /// server-backed destinations (see `RouteView`); this page itself
    /// needs no session any more.
    let client: JellyfinClient?
    @Environment(IPTVStore.self) private var iptv
    @Environment(AppStore.self) private var store
    @Environment(ProfileStore.self) private var profiles

    /// Fantasy snapshot (player data for the games) and the league
    /// tables (club crests for the badge game) — data for the games
    /// only, never displayed here.
    @State private var fantasy: FantasySnapshot?
    @State private var tables: [League: [TableRow]] = [:]
    @State private var game: FootballGame?
    /// Phase 6 scroll fix: keyboard arrows / wheel position (Mac) and PageUp/Down.
    @State private var scrollPoint = CGPoint.zero
    /// Calm dhikr rotation: one dhikr every 20 seconds.
    @State private var dhikrIndex = 0
    @State private var tasbihCounts = TasbihStore.counts()
    @State private var dhikrTimer = Timer.publish(every: 20, on: .main, in: .common).autoconnect()

    /// Any account at all: a Jellyfin server, an Xtream login, or an M3U list.
    private var hasAccounts: Bool { store.session != nil || !store.playlists.isEmpty }

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            LazyVStack(alignment: .leading, spacing: px(30)) {
                // Recreated on profile switch so the header re-reads
                // the new profile's name and city.
                SpaceHeader(fallbackName: profiles.current?.name)
                    .id(profiles.currentId)
                if !hasAccounts { addSubscriptionCard }
                ramadanSection
                dhikrSection.rowFocusSection()
                tasbihSection.rowFocusSection()
                gamesSection.rowFocusSection().id("games")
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
        .onReceive(dhikrTimer) { _ in
            withAnimation(.easeInOut(duration: Theme.motionStandard)) {
                dhikrIndex = (dhikrIndex + 1) % Dhikr.all.count
            }
        }
        .fullScreen(item: $game) { g in
            FootballGameScreen(game: g, snapshot: fantasy, crests: allClubs)
        }
        .task { await loadGamesData() }
    }

    // MARK: - Add subscription / server

    private var addSubscriptionCard: some View {
        HStack(spacing: px(20)) {
            Image(systemName: "tv.badge.plus")
                .font(.system(size: px(54)))
                .foregroundStyle(Theme.red)
            VStack(alignment: .leading, spacing: px(8)) {
                Text("أضف اشتراكك أو سيرفرك لتبدأ المشاهدة")
                    .font(.system(size: px(26), weight: .bold))
                Text("أضف اشتراك IPTV أو سيرفر Jellyfin من الإعدادات، وستظهر قنواتك ومكتبتك في التطبيق.")
                    .font(.system(size: px(20))).foregroundStyle(.secondary)
            }
            Spacer()
            Button("فتح الإعدادات") {
                NotificationCenter.default.post(name: .azOpenSettings, object: nil)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(px(24))
        .background(Theme.red.opacity(0.12), in: RoundedRectangle(cornerRadius: px(18)))
    }

    // MARK: - Ramadan countdown

    /// From the system Islamic (Umm al-Qura) calendar — never a
    /// hardcoded date. Outside Ramadan it counts down to 1 Ramadan;
    /// inside Ramadan it counts down to Eid al-Fitr.
    private var ramadanSection: some View {
        TimelineView(.periodic(from: .now, by: 60)) { _ in
            HStack(spacing: px(22)) {
                Image(systemName: "moon.stars.fill")
                    .font(.system(size: px(44)))
                    .foregroundStyle(Theme.cream)
                VStack(alignment: .leading, spacing: px(4)) {
                    if RamadanCountdown.isRamadan() {
                        Text("رمضان كريم").font(.system(size: px(26), weight: .bold))
                        if let left = RamadanCountdown.daysLeft() {
                            Text(left == 0 ? "اليوم آخر أيام رمضان — تقبّل الله"
                                 : left == 1 ? "باقي يوم واحد على عيد الفطر"
                                 : left == 2 ? "باقي يومان على عيد الفطر"
                                 : "باقي \(left) يوم على عيد الفطر")
                                .font(.system(size: px(20))).foregroundStyle(.secondary)
                        }
                    } else if let days = RamadanCountdown.daysUntil() {
                        Text("العدّ التنازلي لرمضان").font(.system(size: px(26), weight: .bold))
                        Text(days == 0 ? "رمضان يبدأ اليوم"
                             : days == 1 ? "باقي يوم واحد على رمضان"
                             : days == 2 ? "باقي يومان على رمضان"
                             : "باقي \(days) يوم على رمضان")
                            .font(.system(size: px(20))).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if !RamadanCountdown.isRamadan(), let days = RamadanCountdown.daysUntil(), days > 0 {
                    VStack(spacing: 0) {
                        Text("\(days)").font(Theme.display(56)).foregroundStyle(Theme.cream).monospacedDigit()
                        Text("يوم").font(.system(size: px(20))).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(px(26))
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: px(24)))
        }
    }

    // MARK: - Adhkar (from the Sunnah only, each with its source)

    private var dhikrSection: some View {
        VStack(alignment: .leading, spacing: px(14)) {
            SectionTitle(text: "أذكار من السنة")
            let entry = Dhikr.all[dhikrIndex % Dhikr.all.count]
            VStack(alignment: .leading, spacing: px(10)) {
                Text(entry.text)
                    .font(.system(size: px(34), weight: .bold))
                    .foregroundStyle(Theme.cream)
                    .lineLimit(3)
                Text(entry.virtue)
                    .font(.system(size: px(20))).foregroundStyle(.secondary)
                Text("المصدر: \(entry.source)")
                    .font(.system(size: px(18), weight: .semibold)).foregroundStyle(Theme.red)
                HStack(spacing: px(8)) {
                    ForEach(Dhikr.all.indices, id: \.self) { i in
                        Circle()
                            .fill(i == dhikrIndex % Dhikr.all.count ? Theme.red : Color.white.opacity(0.25))
                            .frame(width: px(10), height: px(10))
                    }
                    Spacer()
                    Text("يتبدّل كل ٢٠ ثانية").font(.system(size: px(16))).foregroundStyle(.secondary)
                }
            }
            .padding(px(26))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.paper, in: RoundedRectangle(cornerRadius: px(24)))
            .animation(.easeInOut(duration: Theme.motionStandard), value: dhikrIndex)
        }
    }

    // MARK: - Tasbih / tahmid / istighfar

    private var tasbihSection: some View {
        VStack(alignment: .leading, spacing: px(14)) {
            HStack(alignment: .firstTextBaseline) {
                SectionTitle(text: "التسبيح")
                Spacer()
                Button("تصفير الكل") {
                    tasbihCounts = [:]
                    TasbihStore.set(tasbihCounts)
                }
                .font(.system(size: px(20)))
            }
            HStack(spacing: px(24)) {
                ForEach(TasbihStore.kinds, id: \.self) { kind in
                    tasbihTile(kind)
                }
            }
            Text("اضغط على أي بطاقة لزيادة العدّ — العدّاد محفوظ لكل ملف شخصي.")
                .font(.system(size: px(17))).foregroundStyle(.secondary)
        }
    }

    private func tasbihTile(_ kind: String) -> some View {
        let count = tasbihCounts[kind] ?? 0
        return Button {
            tasbihCounts[kind, default: 0] += 1
            TasbihStore.set(tasbihCounts)
        } label: {
            VStack(spacing: px(8)) {
                Text(kind).font(.system(size: px(26), weight: .bold))
                Text("\(count)").font(Theme.display(52)).monospacedDigit()
                Text(count >= 33 ? "✓ أكملت 33" : "الهدف 33")
                    .font(.system(size: px(17))).foregroundStyle(count >= 33 ? QuizStyle.green : .secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, px(24))
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: px(24)))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Football games (the only sports content left here)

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

    /// Games data only: the fantasy snapshot (player data) and the
    /// league tables (club crests for the badge game). Neither is
    /// displayed on this page any more — matches, tables and the
    /// fantasy deadline all live in Sports Mode now.
    private func loadGamesData() async {
        async let f = FantasyService.shared.snapshot()
        async let tPL = SportsService.shared.table(.premier)
        async let tSPL = SportsService.shared.table(.saudi)
        fantasy = await f
        tables = [.premier: await tPL, .saudi: await tSPL]
    }
}

/// A match and the channel found for it (the UK original in the best quality, e.g. Sky Sports 4K).
/// Defined here, used by Sports Mode (`SportsModeView`) — the match
/// flow (watch / Arabic commentary / Dual Audio) lives there now.
struct MatchPick: Identifiable {
    let match: Match
    let channel: Channel
    var id: String { channel.id + match.home.arabic }
    var title: String { "\(match.home.arabic) × \(match.away.arabic)" }
}
