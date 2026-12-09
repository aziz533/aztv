import SwiftUI

/// "وضع الرياضة" (Sports Mode) — 2026-12-09.
///
/// واجهة رياضة مخصصة للمشجع وقت المباراة — ليست نسخة من «مساحتي»، بل
/// طبقة عرض وربط فوق البيانات الموجودة أصلاً:
///
/// - **مباريات الآن:** المباريات الجارية من `SportsService` نفسه الذي
///   يغذي «مساحتي» (ESPN: الدوري الإنجليزي + دوري روشن + دوري أبطال
///   أوروبا)، مع النتيجة الحية والدقيقة؛ الضغط على مباراة يفتح قناتها
///   الناقلة من اشتراكك (`ChannelFinder.find` نفسه المستخدم في «مساحتي»).
/// - **جدول المباريات:** مباريات اليوم وغداً والقادمة، مجمّعة باليوم،
///   من نفس مصدر ESPN — تواريخ وأوقات حقيقية فقط، بلا أي موعد مخترع.
/// - **قنوات الرياضة:** قنوات اشتراكك التي يطابق اسمها أو مجموعتها
///   كلمات رياضة (`SportsChannelFilter`)، مع برنامجها الحالي والتالي
///   من دليل EPG الخاص بك (`EPGSource` — نفس نمط «تلفزيوني»).
/// - **الجداول والترتيب:** `LeagueTableCard` نفسه من «مساحتي»، من
///   `SportsService.table` (ESPN).
/// - **الصوت المزدوج:** من أي مباراة، خيار «شاهد بتعليق قناة أخرى»
///   يفتح `ChannelPickerView` ثم `iptv.dual = DualRequest(...)` —
///   نفس مسار المرحلة 7 في `MySpaceView` تماماً، بلا تنفيذ جديد.
///
/// **حدود المصادر (صريحة):**
/// - النتائج والمواعيد والجداول تغطي ثلاثة دوريات: الإنجليزي وروشن
///   ودوري أبطال أوروبا — لأنها الدوريات التي يجلبها `SportsService`
///   من ESPN (دوري الأبطال بالمعرّف `uefa.champions`، أُضيف 2026-12-09).
///   لا توجد بيانات مباشرة لأي دوري آخر، فلا يُعرض له شيء أبداً (لا
///   نتائج وهمية ولا مواعيد مخترعة). أسماء أندية دوري الأبطال ليست في
///   خريطة `ArabicClubs` بعد، فتظهر بالإنجليزية كبديل، وقنوات UK
///   الأصلية لا تُجلب له فيقع الاختيار على الناقل العربي beIN SPORTS.
/// - القناة الناقلة لكل مباراة هي ما يجده `ChannelFinder` في قوائمك:
///   القناة الأصلية (UK) بأعلى جودة، أو الناقل العربي (beIN SPORTS /
///   Thamanya). مباراة بلا قناة مطابقة في اشتراكك تُظهر رسالة صريحة
///   بدل فتح مشغل مكسور.
/// - برنامج «الآن/التالي» يظهر فقط للقنوات التي لها دليل EPG (حساب
///   Xtream أو ملف XMLTV تشير إليه قائمتك)؛ قناة بلا دليل تظهر باسمها
///   وشعارها فقط، بلا اسم برنامج مخترع.
/// - الألعاب تبقى في «مساحتي» كما هي — لا نسخة مكررة هنا. الفانتازي
///   (موعد تعديل الفريق) نُقل إلى هنا من «مساحتي» 2026-12-09، لأنه
///   محتوى رياضي؛ بيانات اللاعبين نفسها ما زالت تُحمَّل في «مساحتي»
///   أيضاً لأن الألعاب تحتاجها.
///
/// **الدخول:** تبويب «الرياضة» في شريط التبويبات (tag 6، بعد
/// «مساحتي»)، وزر بارز أعلى «مساحتي» ينقل إليه عبر إشعار
/// `.azOpenSports` (نفس نمط `.azOpenSettings`).
///
/// **ملف جديد:** يحتاج إضافة يدوية في Xcode (File → Add Files) —
/// `project.pbxproj` لم يُمسّ عمداً.
///
/// هوية المرحلة 8: أحمر واحد، `SectionTitle`، إيقاع الحركة الموحد،
/// و`.verticalScrollInput` / `.rowFocusSection` للتنقل بالريموت.
extension Notification.Name {
    /// Asks RootView to switch to the Sports Mode tab.
    static let azOpenSports = Notification.Name("AZTV.openSports")
}

struct SportsModeTab: View {
    var body: some View {
        SportsModeView()
    }
}

private struct SportsModeView: View {
    @Environment(IPTVStore.self) private var iptv
    @Environment(AppStore.self) private var store

    @State private var matches: [Match] = []
    @State private var leagueFilter: League?
    @State private var tables: [League: [TableRow]] = [:]
    @State private var fantasy: FantasySnapshot?
    @State private var sportsChannels: [Channel] = []
    @State private var channelSources: [String: EPGSource] = [:]
    @State private var channelEntries: [String: (now: EPGProgram?, next: EPGProgram?)] = [:]
    @State private var loading = true
    /// Phase 6 scroll fix: keyboard arrows / wheel position (Mac) and PageUp/Down.
    @State private var scrollPoint = CGPoint.zero
    @State private var toast: String?
    /// 2026-12-09: the match's channels (foreign + Arabic, 4K first),
    /// each with watch / Arabic commentary / favourite / multiview.
    @State private var channelsFor: MatchChannels?
    /// Picture channel waiting for its sound channel (Arabic commentary).
    @State private var soundFor: MatchPick?

    /// Any account at all: a Jellyfin server, an Xtream login, or an M3U list.
    private var hasAccounts: Bool { store.session != nil || !store.playlists.isEmpty }

    private var filteredMatches: [Match] {
        leagueFilter.map { l in matches.filter { $0.league == l } } ?? matches
    }

    private var liveMatches: [Match] { filteredMatches.filter { $0.state == .live } }

    /// Today (incl. finished) + tomorrow + upcoming, grouped by day.
    /// Live matches live in the hero section above, not here.
    private var scheduleDays: [(day: Date, matches: [Match])] {
        let cal = Calendar.current
        let list = filteredMatches.filter {
            $0.state == .scheduled || ($0.state == .finished && cal.isDateInToday($0.date))
        }
        let grouped = Dictionary(grouping: list) { cal.startOfDay(for: $0.date) }
        return grouped.keys.sorted().map { ($0, grouped[$0]!.sorted { $0.date < $1.date }) }
    }

    private var todayText: String {
        Date().formatted(.dateTime.weekday(.wide).day().month(.abbreviated).locale(Locale(identifier: "ar")))
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: px(30)) {
                HStack(alignment: .firstTextBaseline, spacing: px(20)) {
                    SectionTitle(text: "وضع الرياضة", size: 56)
                    Spacer()
                    if !liveMatches.isEmpty {
                        HStack(spacing: px(8)) {
                            Circle().fill(Theme.red).frame(width: px(12), height: px(12))
                            Text("\(liveMatches.count) مباشرة الآن")
                                .font(.system(size: px(22), weight: .bold)).foregroundStyle(Theme.red)
                        }
                    }
                    Text(todayText).font(.system(size: px(22))).foregroundStyle(.secondary)
                }
                if !hasAccounts { addSubscriptionCard }
                leagueFilterRow
                liveSection.rowFocusSection()
                scheduleSection.rowFocusSection()
                sportsChannelsSection.rowFocusSection()
                tablesSection.rowFocusSection()
                fantasySection
                sourceNote
            }
            .padding(.vertical, px(24))
        }
        .verticalScrollInput(point: $scrollPoint)
        .overlay { if loading && matches.isEmpty { ProgressView() } }
        .overlay(alignment: .top) {
            if let toast {
                Text(toast).font(.system(size: px(24), weight: .semibold))
                    .padding(.horizontal, px(30)).padding(.vertical, px(16))
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.top, px(30))
            }
        }
        .fullScreen(item: $channelsFor) { list in
            MatchChannelsView(list: list,
                onWatch: { ch in
                    channelsFor = nil
                    Player.play(url: ch.url, title: list.title, subtitle: ch.name, channel: ch)
                },
                onSound: { ch in
                    channelsFor = nil
                    let p = MatchPick(match: list.match, channel: ch)
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(450))
                        soundFor = p
                    }
                },
                onMulti: { ch in
                    channelsFor = nil
                    // The picked channel plus the best Arabic channel of the
                    // match (when it has one); more screens are added from
                    // the multiview's own panel as before.
                    var chans = [ch]
                    if let ar = list.arabic.first(where: { $0.id != ch.id }) { chans.append(ar) }
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(450))
                        iptv.multi = MultiRequest(channels: chans)
                    }
                },
                onClose: { channelsFor = nil })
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
        .task { await load() }
        .task {
            // Live scores: refresh every minute while this page is open.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                await refreshMatches()
            }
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
                Text("أضف اشتراك IPTV من الإعدادات، وستظهر قنوات الرياضة والمباريات هنا.")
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

    // MARK: - League filter

    private var leagueFilterRow: some View {
        HStack(spacing: px(16)) {
            Text("الدوري:").font(.system(size: px(22), weight: .semibold)).foregroundStyle(.secondary)
            ForEach([nil] + League.allCases.map { Optional($0) }, id: \.self) { l in
                Button { leagueFilter = l } label: {
                    Text(l?.shortName ?? "الكل").fontWeight(leagueFilter == l ? .heavy : .regular)
                }
                .tint(leagueFilter == l ? Theme.red : nil)
            }
            Spacer()
            Text("النتائج والمواعيد من ESPN — الإنجليزي وروشن ودوري الأبطال")
                .font(.system(size: px(18))).foregroundStyle(.secondary)
        }
    }

    // MARK: - Live now

    @ViewBuilder
    private var liveSection: some View {
        VStack(alignment: .leading, spacing: px(8)) {
            SectionTitle(text: "مباريات الآن 🔴", size: 36)
            if loading && matches.isEmpty {
                Text("جارٍ تحميل المباريات…").foregroundStyle(.secondary)
            } else if matches.isEmpty {
                Text("تعذّر تحميل المباريات — تحقق من الاتصال ثم أعد فتح الوضع.")
                    .foregroundStyle(.secondary)
            } else if liveMatches.isEmpty {
                Text("لا توجد مباريات مباشرة الآن — تصفح جدول المباريات أدناه.")
                    .foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: px(34)) {
                        ForEach(liveMatches) { m in MatchCard(match: m) { play($0) } }
                    }
                    .padding(.vertical, px(30))
                }
                .scrollClipDisabled()
                Text("اضغط على المباراة لفتح قناتها الناقلة من قنواتك، أو شاهدها بتعليق قناة أخرى (الصوت المزدوج).")
                    .font(.system(size: px(17))).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Schedule

    @ViewBuilder
    private var scheduleSection: some View {
        VStack(alignment: .leading, spacing: px(14)) {
            SectionTitle(text: "جدول المباريات", size: 36)
            if loading && matches.isEmpty {
                Text("جارٍ تحميل الجدول…").foregroundStyle(.secondary)
            } else if scheduleDays.isEmpty {
                Text("لا توجد مباريات مجدولة هذا الأسبوع في الدوريات المتاحة.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(scheduleDays, id: \.day) { day in
                    VStack(alignment: .leading, spacing: px(8)) {
                        Text(dayLabel(day.day))
                            .font(.system(size: px(24), weight: .bold)).foregroundStyle(Theme.cream)
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: px(34)) {
                                ForEach(day.matches) { m in MatchCard(match: m) { play($0) } }
                            }
                            .padding(.vertical, px(24))
                        }
                        .scrollClipDisabled()
                    }
                }
            }
        }
    }

    private func dayLabel(_ day: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(day) { return "اليوم" }
        if cal.isDateInTomorrow(day) { return "غدًا" }
        return day.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).locale(Locale(identifier: "ar")))
    }

    // MARK: - Sports channels (from your subscription + EPG)

    @ViewBuilder
    private var sportsChannelsSection: some View {
        VStack(alignment: .leading, spacing: px(8)) {
            SectionTitle(text: "قنوات الرياضة", size: 36)
            if loading && sportsChannels.isEmpty && hasAccounts {
                Text("جارٍ تحميل قنواتك…").foregroundStyle(.secondary)
            } else if sportsChannels.isEmpty {
                Text(hasAccounts
                     ? "لا توجد قنوات رياضة في اشتراكك — تحقق من أسماء القنوات أو مجموعاتها في قائمتك."
                     : "أضف اشتراك IPTV من الإعدادات لترى قنوات الرياضة هنا.")
                    .foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: px(24)) {
                        ForEach(sportsChannels) { channel in
                            if let source = channelSources[channel.id] {
                                NowNextCard(channel: channel, entry: channelEntries[channel.id], source: source)
                            } else {
                                // No guide for this channel: it still
                                // shows, with no programme name — never
                                // a made-up one.
                                ChannelCard(channel: channel)
                            }
                        }
                    }
                    .padding(.vertical, px(24))
                }
                .scrollClipDisabled()
                Text("البرنامج الحالي والتالي من دليل EPG الخاص باشتراكك؛ قناة بلا دليل تظهر باسمها فقط.")
                    .font(.system(size: px(17))).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Tables

    @ViewBuilder
    private var tablesSection: some View {
        VStack(alignment: .leading, spacing: px(14)) {
            SectionTitle(text: "ترتيب الدوري", size: 36)
            if tables.isEmpty {
                Text(loading ? "جارٍ تحميل الجداول…" : "لا توجد بيانات ترتيب حالياً — تحقق من الاتصال ثم أعد فتح الوضع.")
                    .foregroundStyle(.secondary)
            } else {
                HStack(alignment: .top, spacing: px(30)) {
                    ForEach(League.allCases) { l in
                        if let rows = tables[l], !rows.isEmpty {
                            LeagueTableCard(league: l, rows: rows)
                        } else {
                            VStack(alignment: .leading, spacing: px(8)) {
                                Text(l.name).font(.system(size: px(26), weight: .bold))
                                Text("لا توجد بيانات مباشرة لهذا الدوري حالياً.")
                                    .font(.system(size: px(19))).foregroundStyle(.secondary)
                            }
                            .padding(px(26))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: px(24)))
                        }
                    }
                }
            }
        }
    }

    // MARK: - Fantasy (moved here from My Space, 2026-12-09)

    /// The FPL deadline: when your team must be set. The games
    /// themselves stay in My Space; this is the sports-side deadline.
    @ViewBuilder
    private var fantasySection: some View {
        if let fantasy {
            VStack(alignment: .leading, spacing: px(14)) {
                SectionTitle(text: "الفانتازي", size: 36)
                FantasyDeadline(snapshot: fantasy)
            }
        }
    }

    // MARK: - Source note

    private var sourceNote: some View {
        Text("المصادر: نتائج ومواعيد وجداول الدوري الإنجليزي ودوري روشن ودوري أبطال أوروبا من ESPN؛ القنوات والبرامج من اشتراك IPTV الخاص بك ودليل EPG الخاص به. لا توجد بيانات مباشرة لأي دوري آخر، فلا يُعرض له شيء.")
            .font(.system(size: px(17))).foregroundStyle(.secondary)
            .padding(.top, px(10))
    }

    // MARK: - Loading

    private func load() async {
        async let pl = SportsService.shared.matches(.premier)
        async let spl = SportsService.shared.matches(.saudi)
        async let ucl = SportsService.shared.matches(.champions)
        async let tPL = SportsService.shared.table(.premier)
        async let tSPL = SportsService.shared.table(.saudi)
        async let tUCL = SportsService.shared.table(.champions)
        async let f = FantasyService.shared.snapshot()
        matches = (await pl + spl + ucl).sorted { $0.date < $1.date }
        tables = [.premier: await tPL, .saudi: await tSPL, .champions: await tUCL]
        fantasy = await f
        // Sports channels need the playlists loaded once; the Channels
        // tab reuses this same store, so this is not a second copy.
        for playlist in store.playlists { await iptv.load(playlist) }
        let picked = Array(SportsChannelFilter.sports(in: iptv.allChannels).prefix(12))
        sportsChannels = picked
        channelSources = Dictionary(uniqueKeysWithValues: picked.compactMap { ch in
            epgSource(for: ch).map { (ch.id, $0) }
        })
        channelEntries = await withTaskGroup(of: (String, (EPGProgram?, EPGProgram?)).self) { group in
            for channel in picked {
                guard let source = channelSources[channel.id] else { continue }
                group.addTask { (channel.id, await source.nowNext(channel: channel)) }
            }
            var out: [String: (EPGProgram?, EPGProgram?)] = [:]
            for await (id, pair) in group { out[id] = pair }
            return out
        }
        loading = false
    }

    private func refreshMatches() async {
        async let pl = SportsService.shared.matches(.premier)
        async let spl = SportsService.shared.matches(.saudi)
        async let ucl = SportsService.shared.matches(.champions)
        let fresh = (await pl + spl + ucl).sorted { $0.date < $1.date }
        if !fresh.isEmpty { matches = fresh }
    }

    /// The guide source for a channel: Xtream's short EPG, or the XMLTV
    /// file its plain-M3U playlist points to. Nil = no guide known.
    /// (Same rule as `DashboardView.epgSource`.)
    private func epgSource(for channel: Channel) -> EPGSource? {
        guard let pid = UUID(uuidString: String(channel.id.prefix(36))) else { return nil }
        let playlist = store.playlists.first { $0.id == pid }
        if let account = playlist?.xtreamAccount { return .xtream(account) }
        if let url = iptv.xmltvURLs[pid] { return .xmltv(playlistId: pid, url: url) }
        return nil
    }

    /// Opens the match's channel from your IPTV playlists (loads them first if needed).
    private func play(_ match: Match) {
        Task { @MainActor in
            if iptv.allChannels.isEmpty {
                flash("جارٍ تحميل قنواتك…")
                for playlist in store.playlists { await iptv.load(playlist) }
            }
            let found = ChannelFinder.options(for: match, in: iptv.allChannels)
            if found.foreign.isEmpty && found.arabic.isEmpty {
                flash("لم أجد \(match.foreignChannels.first ?? match.arabChannel) ولا \(match.arabChannel) في قنواتك")
            } else {
                channelsFor = MatchChannels(match: match, foreign: found.foreign, arabic: found.arabic)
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

// MARK: - Which of your channels are sports channels?

/// A channel counts as a sports channel when its (folded) name or
/// group contains a sports word — the same Arabic folding
/// `ChannelFinder.fold` uses, so «الرياضة» and «beIN SPORTS» both
/// match. Nothing here invents a channel: only channels already in
/// your loaded playlists can appear.
enum SportsChannelFilter {
    /// Folded once (see `ChannelFinder.fold`): Arabic letters folded,
    /// Latin lower-cased.
    static let keywords = [
        "sport",      // beIN SPORTS, Sky Sports, AD Sports, ON Sport…
        "رياض",       // الرياضة، رياضة، قناة الرياضة…
        "bein",
        "ssc",        // القنوات الرياضية السعودية
        "ثماني",      // ثمانية (الناقل العربي لروشن)
        "الكاس",      // الكأس — قنوات الكاس
        "alkass",
        "on time",    // ON Time Sports
    ]

    static func sports(in channels: [Channel]) -> [Channel] {
        channels.filter { isSports($0) }
    }

    static func isSports(_ channel: Channel) -> Bool {
        let haystack = ChannelFinder.fold(channel.name + " " + channel.group)
        return keywords.contains { haystack.contains($0) }
    }
}
