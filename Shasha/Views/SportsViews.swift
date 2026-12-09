import SwiftUI

// MARK: - Header: name, Makkah clock, Hijri/Gregorian date, next prayer, weather for the chosen city

struct SpaceHeader: View {
    let fallbackName: String?
    @State private var name = SpaceProfile.name
    @State private var place = SpaceProfile.place
    @State private var weather: Weather?
    @State private var weatherFailed = false
    /// Prayer times from Aladhan (2026-12-09): today + tomorrow
    /// (tomorrow's Fajr is the wraparound when today's last prayer
    /// has passed). Empty + `prayersFailed` = no network: the card
    /// says so explicitly instead of showing a computed guess.
    @State private var prayers: [PrayerTimes.Prayer] = []
    @State private var tomorrowPrayers: [PrayerTimes.Prayer] = []
    @State private var prayersFailed = false
    @State private var editing = false

    private var shownName: String? { name.isEmpty ? fallbackName : name }
    private static let makkah = TimeZone(identifier: "Asia/Riyadh")!

    var body: some View {
        VStack(alignment: .leading, spacing: px(22)) {
            HStack(spacing: px(20)) {
                TimelineView(.periodic(from: .now, by: 60)) { ctx in
                    Text(greeting(ctx.date) + (shownName.map { " يا \($0)" } ?? ""))
                        .font(Theme.display(60)).foregroundStyle(Theme.cream)
                }
                Button { editing = true } label: { Label(name.isEmpty ? "اكتب اسمك ومدينتك" : "تعديل", systemImage: "pencil") }
                Spacer()
            }
            HStack(alignment: .top, spacing: px(24)) {
                clockCard
                prayerCard
                weatherCard
            }
        }
        .task(id: place) {
            await loadSpaceData()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(900))
                await loadSpaceData()
            }
        }
        // The name/city can also change from Settings (per profile);
        // re-read when the tab comes back into view.
        .onAppear {
            name = SpaceProfile.name
            place = SpaceProfile.place
        }
        .fullScreen(isPresented: $editing) {
            ProfileEditor(name: name, place: place) { n, p in
                name = n; place = p
                SpaceProfile.name = n; SpaceProfile.place = p
                editing = false
            }
        }
    }

    /// Weather + prayer times for the chosen city. Prayer times come
    /// from Aladhan (no key); a failed fetch sets `prayersFailed` and
    /// the card shows an explicit empty state.
    private func loadSpaceData() async {
        if let w = await PlaceSearch.weather(place) {
            weather = w; weatherFailed = false
        } else {
            weatherFailed = true
        }
        let today = await PrayerTimes.day(Date(), at: place)
        prayers = today
        prayersFailed = today.isEmpty
        tomorrowPrayers = await PrayerTimes.day(Date().addingTimeInterval(86_400), at: place)
    }

    private func greeting(_ d: Date) -> String {
        var cal = Calendar.current; cal.timeZone = place.timeZone
        let h = cal.component(.hour, from: d)
        return h < 12 ? "صباح الخير" : h < 18 ? "مساء النور" : "مساء الخير"
    }

    private func card<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        content()
            .padding(.horizontal, px(28)).padding(.vertical, px(20))
            .frame(maxWidth: .infinity, minHeight: px(190), alignment: .topLeading)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: px(26)))
    }

    private var clockCard: some View {
        card {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                VStack(alignment: .leading, spacing: px(6)) {
                    Text("بتوقيت مكة المكرمة").font(.system(size: px(19), weight: .semibold)).foregroundStyle(.secondary)
                    Text(Self.format(ctx.date, "h:mm:ss a", .gregorian, Self.makkah)).font(.system(size: px(54), weight: .bold)).monospacedDigit()
                    Text(Self.format(ctx.date, "EEEE d MMMM yyyy", .islamicUmmAlQura, Self.makkah) + " هـ")
                        .font(.system(size: px(21), weight: .semibold)).foregroundStyle(Theme.cream)
                    Text(Self.format(ctx.date, "d MMMM yyyy", .gregorian, Self.makkah) + " م").font(.system(size: px(19))).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var prayerCard: some View {
        card {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                // Today's next prayer; after Isha the wraparound is
                // tomorrow's Fajr (fetched, not computed).
                let todayNext = PrayerTimes.next(after: ctx.date, in: prayers)
                let next = todayNext ?? PrayerTimes.next(after: ctx.date, in: tomorrowPrayers)
                VStack(alignment: .leading, spacing: px(6)) {
                    Text("الصلاة القادمة · \(place.name)").font(.system(size: px(19), weight: .semibold)).foregroundStyle(.secondary).lineLimit(1)
                    if prayers.isEmpty {
                        if prayersFailed {
                            Text("تعذّر تحميل مواقيت الصلاة — تحقق من الاتصال")
                                .font(.system(size: px(22), weight: .semibold)).foregroundStyle(Theme.red)
                        } else {
                            Text("جارٍ تحميل مواقيت الصلاة…").foregroundStyle(.secondary)
                        }
                    } else if let next {
                        HStack(alignment: .firstTextBaseline, spacing: px(14)) {
                            Text(next.name).font(.system(size: px(40), weight: .heavy))
                            Text(Self.format(next.time, "h:mm a", .gregorian, place.timeZone)).font(.system(size: px(26))).foregroundStyle(.secondary)
                        }
                        Text("باقي " + Self.countdown(next.time.timeIntervalSince(ctx.date)))
                            .font(.system(size: px(32), weight: .bold)).monospacedDigit().foregroundStyle(QuizStyle.green)
                    }
                    HStack(spacing: px(14)) {
                        ForEach(prayers.filter { $0.name != "الشروق" }, id: \.name) { p in
                            VStack(spacing: 0) {
                                Text(p.name).font(.system(size: px(14)))
                                Text(Self.format(p.time, "h:mm", .gregorian, place.timeZone)).font(.system(size: px(16), weight: .bold)).monospacedDigit()
                            }
                            .foregroundStyle(p.name == todayNext?.name ? Theme.red : .secondary)
                        }
                    }
                }
            }
        }
    }

    private var weatherCard: some View {
        card {
            if let w = weather {
                HStack(spacing: px(20)) {
                    Image(systemName: w.symbol).symbolRenderingMode(.multicolor).font(.system(size: px(64)))
                    VStack(alignment: .leading, spacing: px(4)) {
                        Text(place.name).font(.system(size: px(20), weight: .semibold)).foregroundStyle(.secondary).lineLimit(1)
                        Text("\(Int(w.temp.rounded()))°").font(.system(size: px(56), weight: .bold)).monospacedDigit()
                        Text("\(w.label) · العظمى \(Int(w.high.rounded()))° · الصغرى \(Int(w.low.rounded()))°")
                            .font(.system(size: px(17))).foregroundStyle(.secondary)
                    }
                }
            } else if weatherFailed {
                Text("تعذّر تحميل الطقس — تحقق من الاتصال")
                    .font(.system(size: px(22), weight: .semibold)).foregroundStyle(Theme.red)
            } else {
                Text("الطقس في \(place.name)…").foregroundStyle(.secondary)
            }
        }
    }

    static func format(_ d: Date, _ pattern: String, _ cal: Calendar.Identifier, _ tz: TimeZone) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: cal)
        f.locale = Locale(identifier: "ar-SA")
        f.timeZone = tz
        f.dateFormat = pattern
        return f.string(from: d)
    }

    static func countdown(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        return String(format: "%02d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
    }
}

/// Name + city (inside Saudi Arabia or anywhere in the world).
struct ProfileEditor: View {
    @State var name: String
    @State var place: UserPlace
    let onSave: (String, UserPlace) -> Void
    @State private var query = ""
    @State private var results: [UserPlace] = []

    private let saudiCities: [UserPlace] = [
        .riyadh,
        UserPlace(name: "مكة المكرمة", country: "السعودية", countryCode: "SA", lat: 21.4225, lon: 39.8262, tz: "Asia/Riyadh"),
        UserPlace(name: "المدينة المنورة", country: "السعودية", countryCode: "SA", lat: 24.4672, lon: 39.6111, tz: "Asia/Riyadh"),
        UserPlace(name: "جدة", country: "السعودية", countryCode: "SA", lat: 21.5433, lon: 39.1728, tz: "Asia/Riyadh"),
        UserPlace(name: "الدمام", country: "السعودية", countryCode: "SA", lat: 26.4207, lon: 50.0888, tz: "Asia/Riyadh"),
        UserPlace(name: "الخبر", country: "السعودية", countryCode: "SA", lat: 26.2172, lon: 50.1971, tz: "Asia/Riyadh"),
        UserPlace(name: "أبها", country: "السعودية", countryCode: "SA", lat: 18.2164, lon: 42.5053, tz: "Asia/Riyadh"),
        UserPlace(name: "تبوك", country: "السعودية", countryCode: "SA", lat: 28.3838, lon: 36.5550, tz: "Asia/Riyadh"),
        UserPlace(name: "بريدة", country: "السعودية", countryCode: "SA", lat: 26.3592, lon: 43.9818, tz: "Asia/Riyadh"),
        UserPlace(name: "الطائف", country: "السعودية", countryCode: "SA", lat: 21.2703, lon: 40.4158, tz: "Asia/Riyadh"),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: px(24)) {
                Text("اسمك ومدينتك").font(Theme.display(52)).foregroundStyle(Theme.cream)
                TextField("اسمك", text: $name).font(.system(size: px(28))).frame(maxWidth: px(600))
                Text("المدينة الحالية: \(place.name)\(place.country.isEmpty ? "" : "، \(place.country)")").font(.system(size: px(22))).foregroundStyle(Theme.red)
                Text("مدن سعودية").font(.system(size: px(22), weight: .bold))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: px(240)), spacing: px(14))], alignment: .leading, spacing: px(14)) {
                    ForEach(saudiCities) { c in Button(c.name) { place = c }.tint(c == place ? Theme.red : nil) }
                }
                Text("أو ابحث عن أي مدينة في العالم").font(.system(size: px(22), weight: .bold))
                TextField("اكتب اسم المدينة (عربي أو إنجليزي)", text: $query).font(.system(size: px(26))).frame(maxWidth: px(700))
                    .onSubmit { Task { results = await PlaceSearch.search(query) } }
                    .task(id: query) {
                        try? await Task.sleep(for: .milliseconds(500))
                        guard !Task.isCancelled else { return }
                        results = await PlaceSearch.search(query)
                    }
                ForEach(results) { r in
                    Button("\(r.name) — \(r.country)") { place = r; query = ""; results = [] }
                }
                HStack(spacing: px(20)) {
                    Button("حفظ") { onSave(name.trimmingCharacters(in: .whitespaces), place) }.font(.system(size: px(26), weight: .heavy))
                }
            }
            .padding(px(60))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Matches

struct MatchCard: View {
    let match: Match
    let onPlay: (Match) -> Void

    private var timeText: String {
        let cal = Calendar.current
        let time = match.date.formatted(.dateTime.hour().minute().locale(Locale(identifier: "ar")))
        if cal.isDateInToday(match.date) { return "اليوم \(time)" }
        if cal.isDateInTomorrow(match.date) { return "غدًا \(time)" }
        if cal.isDateInYesterday(match.date) { return "أمس" }
        return match.date.formatted(.dateTime.weekday(.wide).locale(Locale(identifier: "ar"))) + " \(time)"
    }

    var body: some View {
        Button { onPlay(match) } label: { MatchCardFace(match: match, timeText: timeText) }
            .cardButtonStyle()
    }
}

private struct MatchCardFace: View {
    let match: Match
    let timeText: String
    @Environment(\.isFocused) private var focused

    var body: some View {
        VStack(spacing: px(14)) {
            HStack {
                Text(match.league.shortName).font(.system(size: px(17), weight: .bold)).foregroundStyle(.secondary)
                Spacer()
                switch match.state {
                case .live:
                    HStack(spacing: px(6)) {
                        Circle().fill(Theme.red).frame(width: px(10), height: px(10))
                        Text("مباشر \(match.clock ?? "")").font(.system(size: px(18), weight: .heavy)).foregroundStyle(Theme.red)
                    }
                case .finished: Text("انتهت").font(.system(size: px(17), weight: .semibold)).foregroundStyle(.secondary)
                case .postponed: Text("مؤجلة").font(.system(size: px(17))).foregroundStyle(.secondary)
                case .scheduled: Text(timeText).font(.system(size: px(18), weight: .semibold)).foregroundStyle(Theme.cream)
                }
            }
            HStack(spacing: px(10)) {
                side(match.home)
                VStack(spacing: px(2)) {
                    if let h = match.homeScore, let a = match.awayScore {
                        // Same order as the clubs on screen (home on the right in Arabic).
                        HStack(spacing: px(10)) {
                            Text(h); Text("-").foregroundStyle(.secondary); Text(a)
                        }
                        .font(.system(size: px(46), weight: .black)).monospacedDigit()
                    } else {
                        Text("VS").font(.system(size: px(28), weight: .black)).foregroundStyle(.secondary)
                    }
                }
                .frame(width: px(130))
                side(match.away)
            }
            VStack(spacing: px(4)) {
                // 2026-12-09: the foreign broadcaster is always shown
                // (UK listing when known, else the European rights holders).
                if !match.foreignLabel.isEmpty {
                    Label(match.foreignLabel, systemImage: "globe.europe.africa").font(.system(size: px(17), weight: .semibold)).lineLimit(1)
                }
                Text("عربيًا: \(match.arabChannel)").font(.system(size: px(16))).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(px(22))
        .frame(width: px(560), height: px(300))
        .background(
            LinearGradient(colors: match.state == .live ? [Theme.red.opacity(0.35), Color.white.opacity(0.06)]
                                                        : [Color.white.opacity(0.10), Color.white.opacity(0.04)],
                           startPoint: .top, endPoint: .bottom)
        )
    }

    private func side(_ club: Club) -> some View {
        VStack(spacing: px(8)) {
            RemoteImage(url: club.logo, width: px(84), height: px(84), fit: true, placeholder: "shield")
            Text(club.arabic).font(.system(size: px(20), weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }
}

struct LeagueTableCard: View {
    let league: League
    let rows: [TableRow]

    var body: some View {
        VStack(alignment: .leading, spacing: px(10)) {
            Text(league.name).font(.system(size: px(26), weight: .bold))
            ForEach(rows.prefix(8)) { row in
                HStack(spacing: px(14)) {
                    Text("\(row.rank)").font(.system(size: px(20), weight: .bold)).monospacedDigit()
                        .frame(width: px(36))
                        .foregroundStyle(row.rank <= 4 ? Theme.red : .white)
                    RemoteImage(url: row.club.logo, width: px(34), height: px(34), fit: true, placeholder: "shield")
                    Text(row.club.arabic).font(.system(size: px(21))).lineLimit(1)
                    Spacer()
                    Text("\(row.played)").font(.system(size: px(19))).foregroundStyle(.secondary).monospacedDigit().frame(width: px(44))
                    Text(row.goalDiff > 0 ? "+\(row.goalDiff)" : "\(row.goalDiff)")
                        .font(.system(size: px(19))).foregroundStyle(.secondary).monospacedDigit().frame(width: px(56))
                        .environment(\.layoutDirection, .leftToRight)
                    Text("\(row.points)").font(.system(size: px(22), weight: .heavy)).monospacedDigit().frame(width: px(52))
                }
            }
        }
        .padding(px(26))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: px(24)))
        .focusable()
    }
}

// MARK: - Fantasy deadline (time left to change your team)

struct FantasyDeadline: View {
    let snapshot: FantasySnapshot
    var body: some View {
        if let d = snapshot.deadline {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                let left = d.timeIntervalSince(ctx.date)
                HStack(spacing: px(22)) {
                    Image(systemName: "hourglass").font(.system(size: px(44))).foregroundStyle(Theme.red)
                    VStack(alignment: .leading, spacing: px(4)) {
                        Text("فانتسي البريميرليغ — آخر موعد لتعديل فريقك في \(snapshot.gameweek)").font(.system(size: px(22), weight: .semibold))
                        Text(SpaceHeader.format(d, "EEEE d MMMM · h:mm a", .gregorian, TimeZone(identifier: "Asia/Riyadh")!) + " بتوقيت مكة")
                            .font(.system(size: px(18))).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(left > 0 ? Self.text(left) : "انتهى الموعد").font(.system(size: px(44), weight: .black)).monospacedDigit()
                        .foregroundStyle(left < 3 * 3600 ? QuizStyle.bad : QuizStyle.green)
                }
                .padding(px(26))
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: px(24)))
            }
            .focusable()
        }
    }
    static func text(_ t: TimeInterval) -> String {
        let s = Int(t), d = s / 86_400
        let hms = String(format: "%02d:%02d:%02d", (s % 86_400) / 3600, (s % 3600) / 60, s % 60)
        return d > 0 ? "\(d) يوم و \(hms)" : hms
    }
}

struct FPLCard: View {
    let player: FPLPlayer
    let badge: String?

    var body: some View {
        Button {} label: {
            VStack(spacing: px(8)) {
                ZStack(alignment: .topTrailing) {
                    ZStack(alignment: .bottom) {
                        LinearGradient(colors: [Color(red: 0.22, green: 0.0, blue: 0.24), Color(red: 0.0, green: 0.55, blue: 0.45)],
                                       startPoint: .top, endPoint: .bottom)
                        RemoteImage(url: player.photo, width: px(150), height: px(190), fit: true, placeholder: "person.fill")
                    }
                    .frame(width: px(250), height: px(200))
                    if let badge {
                        Text(badge).font(.system(size: px(20), weight: .black)).foregroundStyle(Theme.cream)
                            .frame(width: px(46), height: px(46)).background(Theme.red, in: Circle()).padding(px(10))
                    }
                    RemoteImage(url: player.team.badge, width: px(40), height: px(40), fit: true, placeholder: "")
                        .padding(px(10))
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                VStack(spacing: px(4)) {
                    Text(player.webName).font(.system(size: px(22), weight: .bold)).lineLimit(1)
                    Text("\(player.team.arabic) · \(player.position.arabic)").font(.system(size: px(16))).foregroundStyle(.secondary).lineLimit(1)
                    HStack(spacing: px(12)) {
                        stat(String(format: "%.1f", player.expected), "متوقع")
                        stat(player.priceText, "السعر")
                        stat(String(format: "%.0f%%", player.selectedBy), "ملكية")
                    }
                }
                .padding(.bottom, px(12))
            }
            .frame(width: px(250))
            .background(Color.white.opacity(0.07))
        }
        .cardButtonStyle()
    }

    private func stat(_ v: String, _ label: String) -> some View {
        VStack(spacing: 0) {
            Text(v).font(.system(size: px(18), weight: .heavy)).monospacedDigit()
                .environment(\.layoutDirection, .leftToRight)
            Text(label).font(.system(size: px(13))).foregroundStyle(.secondary)
        }
    }
}

// MARK: - IPTV lookup for a match

enum ChannelFinder {
    /// Best IPTV channel for a match: the UK original (4K/HDR first), else the Arab broadcaster.
    static func find(_ names: [String], in channels: [Channel]) -> Channel? {
        func norm(_ s: String) -> String { fold(s) }   // keeps Arabic names too (ثمانية)
        for name in names {
            let target = norm(name.replacingOccurrences(of: "beIN SPORTS", with: "bein sports"))
            guard !target.isEmpty else { continue }
            let hits = channels.filter { norm($0.name).contains(target) }
            if hits.isEmpty { continue }
            func rank(_ c: Channel) -> Int {
                let n = c.name.uppercased()
                if n.contains("4K") || n.contains("UHD") || n.contains("HDR") { return 0 }
                if n.contains("FHD") || n.contains("1080") { return 1 }
                if n.contains("HD") { return 2 }
                return 3
            }
            return hits.sorted { rank($0) < rank($1) }.first
        }
        return nil
    }

    /// Picture-quality rank used everywhere a match lists channels:
    /// 4K / UHD / HDR (HDR10, 2160p) always first, then FHD, HD, the rest.
    static func qualityRank(_ c: Channel) -> Int {
        let n = c.name.uppercased()
        if n.contains("4K") || n.contains("UHD") || n.contains("HDR") || n.contains("2160") { return 0 }
        if n.contains("FHD") || n.contains("1080") { return 1 }
        if n.contains("HD") { return 2 }
        return 3
    }

    static func isUHD(_ c: Channel) -> Bool { qualityRank(c) == 0 }

    /// 2026-12-09: every channel in the viewer's list that carries the
    /// match — the foreign (European) broadcasters, in any country's
    /// feed, and the Arab broadcaster — each list 4K/UHD/HDR first.
    /// News channels (e.g. Sky Sports News) never show the match and
    /// are left out.
    static func options(for match: Match, in channels: [Channel]) -> (foreign: [Channel], arabic: [Channel]) {
        let folded = channels.map { ($0, fold($0.name)) }
        var foreign: [(Channel, Int)] = [], seen = Set<String>()
        for (i, name) in match.foreignChannels.enumerated() {
            let target = fold(name)
            guard !target.isEmpty else { continue }
            for (c, n) in folded where n.contains(target) && !n.contains("news") && seen.insert(c.id).inserted {
                foreign.append((c, i))
            }
        }
        let foreignSorted = foreign.sorted {
            let q0 = qualityRank($0.0), q1 = qualityRank($1.0)
            return q0 != q1 ? q0 < q1 : $0.1 < $1.1
        }.map(\.0)
        var arabic: [Channel] = []
        for name in match.league.arabSearchNames {
            let target = fold(name)
            guard !target.isEmpty else { continue }
            for (c, n) in folded where n.contains(target) && !n.contains("news") && seen.insert(c.id).inserted { arabic.append(c) }
        }
        arabic.sort { qualityRank($0) < qualityRank($1) }
        return (Array(foreignSorted.prefix(40)), Array(arabic.prefix(30)))
    }

    /// Arabic letters folded (أ/إ/آ → ا, ة → ه, ى → ي, no diacritics) and Latin lower-cased; other marks become spaces.
    static func fold(_ s: String) -> String {
        var t = s.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        for (a, b) in [("أ", "ا"), ("إ", "ا"), ("آ", "ا"), ("ٱ", "ا"), ("ة", "ه"), ("ى", "ي")] { t = t.replacingOccurrences(of: a, with: b) }
        t = t.replacingOccurrences(of: "[\\u064B-\\u0652\\u0654\\u0655]", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "[^a-z0-9\\u0600-\\u06FF ]", with: " ", options: .regularExpression)
        return t.split(separator: " ").joined(separator: " ")
    }

    /// Channels with the match's Arabic commentary (its Arab broadcaster, e.g. beIN SPORTS / Thamanya), best quality first.
    static func arabic(for match: Match, in channels: [Channel], excluding picture: Channel) -> [Channel] {
        let target = fold(match.arabChannel)
        guard !target.isEmpty else { return [] }
        let hits = channels.filter { $0.id != picture.id && $0.url != picture.url && fold($0.name).contains(target) }
        func rank(_ c: Channel) -> Int {
            let n = c.name.uppercased()
            if n.contains("4K") || n.contains("UHD") { return 0 }
            if n.contains("FHD") || n.contains("1080") { return 1 }
            if n.contains("HD") { return 2 }
            return 3
        }
        return Array(hits.sorted { rank($0) < rank($1) }.prefix(40))
    }
}

// MARK: - A match's channels (2026-12-09)

/// Every channel in the viewer's list that carries a match: the foreign
/// (European) broadcasters and the Arab broadcaster, 4K/UHD/HDR first.
struct MatchChannels: Identifiable {
    let match: Match
    let foreign: [Channel]
    let arabic: [Channel]
    var id: String { match.id }
    var title: String { "\(match.home.arabic) × \(match.away.arabic)" }
}

/// The match's channels, one row each: watch, picture + Arabic
/// commentary (two-channel screen), add to favourites, multiview.
struct MatchChannelsView: View {
    let list: MatchChannels
    let onWatch: (Channel) -> Void
    let onSound: (Channel) -> Void
    let onMulti: (Channel) -> Void
    let onClose: () -> Void
    @Environment(IPTVStore.self) private var iptv

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: px(26)) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: px(6)) {
                        Text(list.title).font(.system(size: px(44), weight: .heavy))
                        Text("\(list.match.league.name) · القنوات اللي تنقل المباراة في اشتراكك — الأعلى جودة أولاً")
                            .font(.system(size: px(20))).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("إغلاق", action: onClose)
                }
                if !list.foreign.isEmpty {
                    section("القنوات الأجنبية", icon: "globe.europe.africa", list.foreign)
                }
                if !list.arabic.isEmpty {
                    section("القنوات العربية — \(list.match.arabChannel)", icon: "character.book.closed", list.arabic)
                }
                if list.foreign.isEmpty {
                    Text("ما لقيت قناة أجنبية للمباراة في اشتراكك (\(list.match.foreignChannels.prefix(4).joined(separator: "، ")))")
                        .font(.system(size: px(19))).foregroundStyle(.secondary)
                }
            }
            .padding(px(40))
        }
        #if os(macOS)
        .onExitCommand(perform: onClose)
        #endif
    }

    private func section(_ title: String, icon: String, _ channels: [Channel]) -> some View {
        VStack(alignment: .leading, spacing: px(14)) {
            Label(title, systemImage: icon).font(.system(size: px(26), weight: .bold))
            ForEach(channels) { ch in row(ch) }
        }
        .focusSection()
    }

    private func row(_ ch: Channel) -> some View {
        HStack(spacing: px(16)) {
            if ChannelFinder.isUHD(ch) {
                Text("4K HDR").font(.system(size: px(15), weight: .black))
                    .padding(.horizontal, px(10)).padding(.vertical, px(4))
                    .background(Theme.red, in: Capsule())
            }
            VStack(alignment: .leading, spacing: px(2)) {
                Text(ch.name).font(.system(size: px(22), weight: .semibold)).lineLimit(1)
                if !ch.group.isEmpty {
                    Text(ch.group).font(.system(size: px(15))).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: px(20))
            Button { onWatch(ch) } label: { Label("مشاهدة", systemImage: "play.fill") }
            Button { onSound(ch) } label: { Label("مع معلق عربي", systemImage: "speaker.wave.2.bubble") }
            Button { onMulti(ch) } label: { Label("شاشة متعددة", systemImage: "rectangle.split.2x2") }
            Button { iptv.toggleFavorite(ch) } label: {
                Label(iptv.isFavorite(ch) ? "في المفضلة" : "أضف للمفضلة", systemImage: iptv.isFavorite(ch) ? "star.fill" : "star")
            }
        }
        .padding(.horizontal, px(18)).padding(.vertical, px(10))
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: px(14)))
    }
}
