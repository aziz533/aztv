import Foundation

// MARK: - Model

/// 2026-12-09: دوري أبطال أوروبا دوري ثالث — ESPN يغطيه بنفس
/// واجهة الدوريين الآخرين بالمعرّف `uefa.champions` (نفس نمط
/// `site.api.espn.com/apis/site/v2/sports/soccer/{league}/scoreboard`
/// و `apis/v2/sports/soccer/{league}/standings`)، فلا مصدر جديد.
/// الناقل العربي هو beIN SPORTS كما في الإنجليزي. قنوات UK الأصلية
/// لا تُجلب له (صفحة live-footballontv تُجلب للبريميرليغ فقط)،
/// فيقع الاختيار على الناقل العربي. أسماء أنديته ليست في خريطة
/// `ArabicClubs` بعد، فتظهر بالإنجليزية كبديل (لا أسماء مخترعة).
enum League: String, CaseIterable, Identifiable, Sendable {
    case premier = "eng.1", saudi = "ksa.1", champions = "uefa.champions"
    var id: String { rawValue }
    var name: String {
        switch self {
        case .premier: return "الدوري الإنجليزي"
        case .saudi: return "دوري روشن السعودي"
        case .champions: return "دوري أبطال أوروبا"
        }
    }
    var shortName: String {
        switch self {
        case .premier: return "البريميرليغ"
        case .saudi: return "روشن"
        case .champions: return "الأبطال"
        }
    }
    /// 2026-12-09: the well-known European broadcasters of this
    /// competition, as search terms for the viewer's own channel list
    /// (any country's feed counts: «Sky Sport» also finds Sky Sport
    /// Italia / Deutschland). Only channels that really exist in the
    /// list are ever shown, so a broadcaster the provider does not
    /// carry simply finds nothing. The UK listing (live-footballontv,
    /// Premier League only) comes first when it names the match's
    /// channel.
    var europeanBroadcasters: [String] {
        switch self {
        case .premier: return ["Sky Sports", "TNT Sports", "Sky Sport", "Canal+ Sport", "Canal+ Foot", "DAZN", "Viaplay"]
        case .champions: return ["TNT Sports", "Canal+ Sport", "Canal+ Foot", "DAZN", "Sky Sport", "Liga de Campeones", "Ziggo Sport"]
        case .saudi: return ["TNT Sports", "DAZN"]
        }
    }

    /// Names the Arab broadcaster goes by in channel lists (Latin and Arabic).
    var arabSearchNames: [String] {
        switch self {
        case .saudi: return ["Thamanya", "Thmanyah", "ثمانية"]
        default: return [arabBroadcaster]
        }
    }

    /// Who shows it in the Arab world.
    var arabBroadcaster: String {
        switch self {
        case .premier: return "beIN SPORTS"
        case .saudi: return "Thamanya"
        case .champions: return "beIN SPORTS"
        }
    }
}

struct Club: Hashable, Sendable {
    let id: String
    let name: String          // English (ESPN)
    let short: String
    let logo: URL?
    var arabic: String { ArabicClubs.name(id: id, fallback: name) }
}

struct Match: Identifiable, Hashable, Sendable {
    enum State: Sendable { case scheduled, live, finished, postponed }
    let id: String
    let league: League
    let date: Date
    let state: State
    let clock: String?        // "56'"
    let home: Club
    let away: Club
    let homeScore: String?
    let awayScore: String?
    var ukChannels: [String] = []
    var arabChannel: String { league.arabBroadcaster }

    /// The channel to look for in your IPTV list: the UK original first, else the Arab broadcaster.
    var searchChannels: [String] { ukChannels + [arabChannel] }

    /// Foreign (European) channel names to look for: the UK listing's
    /// exact channels first, then the competition's broadcasters.
    var foreignChannels: [String] {
        var seen = Set<String>(), out: [String] = []
        for name in ukChannels + league.europeanBroadcasters where seen.insert(name.lowercased()).inserted { out.append(name) }
        return out
    }

    /// Short label for the match card: the UK channel(s) when known,
    /// else the first two European broadcasters.
    var foreignLabel: String {
        ukChannels.isEmpty ? league.europeanBroadcasters.prefix(2).joined(separator: " · ")
                           : ukChannels.prefix(2).joined(separator: " · ")
    }
}

struct TableRow: Identifiable, Hashable, Sendable {
    let club: Club
    let rank: Int
    let played: Int
    let points: Int
    let goalDiff: Int
    var id: String { club.id }
}

struct Weather: Sendable {
    let temp: Double
    let feels: Double
    let humidity: Int
    let code: Int
    let high: Double
    let low: Double

    var symbol: String {
        switch code {
        case 0: return "sun.max.fill"
        case 1, 2: return "cloud.sun.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51...67, 80...82: return "cloud.rain.fill"
        case 95...99: return "cloud.bolt.rain.fill"
        default: return "sun.haze.fill"
        }
    }
    var label: String {
        switch code {
        case 0: return "صافٍ"
        case 1, 2: return "غائم جزئيًا"
        case 3: return "غائم"
        case 45, 48: return "ضباب"
        case 51...67, 80...82: return "أمطار"
        case 95...99: return "عواصف رعدية"
        default: return "غبار خفيف"
        }
    }
}

// MARK: - Service

actor SportsService {
    static let shared = SportsService()

    private var ukListing: (fetched: Date, rows: [(date: String, home: String, away: String, channels: [String])])?
    private var tableCache: [League: (Date, [TableRow])] = [:]

    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 15
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()

    private func json(_ url: URL, ua: String = "AZTV/1.0") async -> [String: Any]? {
        var r = URLRequest(url: url)
        r.setValue(ua, forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await session.data(for: r) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    /// Matches from yesterday to a week ahead, with live scores and the UK channels.
    func matches(_ league: League) async -> [Match] {
        // ESPN takes whole months (date ranges are refused): this month, plus next month near the end.
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMM"
        f.timeZone = TimeZone(identifier: "Asia/Riyadh")
        let start = Date().addingTimeInterval(-86_400), end = Date().addingTimeInterval(8 * 86_400)
        var events: [[String: Any]] = []
        for month in Array(Set([f.string(from: start), f.string(from: end)])).sorted() {
            if let url = URL(string: "https://site.api.espn.com/apis/site/v2/sports/soccer/\(league.rawValue)/scoreboard?dates=\(month)"),
               let root = await json(url) {
                events += (root["events"] as? [[String: Any]]) ?? []
            }
        }
        let root: [String: Any] = ["events": events]
        SportsLog.write("\(league.rawValue) events=\(events.count)")
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        let isoShort = ISO8601DateFormatter()
        isoShort.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime, .withTimeZone]
        var out: [Match] = []
        for e in (root["events"] as? [[String: Any]]) ?? [] {
            guard let id = e["id"] as? String, let dateText = e["date"] as? String,
                  let date = iso.date(from: dateText) ?? isoShort.date(from: dateText) ?? Self.minuteISO(dateText),
                  let comp = (e["competitions"] as? [[String: Any]])?.first,
                  let competitors = comp["competitors"] as? [[String: Any]], competitors.count == 2 else { continue }
            func club(_ c: [String: Any]) -> (Club, String?) {
                let t = c["team"] as? [String: Any] ?? [:]
                let club = Club(id: t["id"] as? String ?? "", name: t["displayName"] as? String ?? "",
                                short: t["abbreviation"] as? String ?? "", logo: (t["logo"] as? String).flatMap(URL.init))
                return (club, c["score"] as? String)
            }
            let homeC = competitors.first { ($0["homeAway"] as? String) == "home" } ?? competitors[0]
            let awayC = competitors.first { ($0["homeAway"] as? String) == "away" } ?? competitors[1]
            let (home, hs) = club(homeC), (away, aws) = club(awayC)
            let status = (e["status"] as? [String: Any]) ?? [:]
            let type = (status["type"] as? [String: Any]) ?? [:]
            let stateText = type["state"] as? String ?? "pre"
            let name = type["name"] as? String ?? ""
            let state: Match.State = name.contains("POSTPONED") ? .postponed
                : stateText == "in" ? .live : stateText == "post" ? .finished : .scheduled
            out.append(Match(id: id, league: league, date: date, state: state,
                             clock: state == .live ? (status["displayClock"] as? String) : nil,
                             home: home, away: away,
                             homeScore: state == .scheduled ? nil : hs, awayScore: state == .scheduled ? nil : aws))
        }
        SportsLog.write("\(league.rawValue) parsed=\(out.count) first=\(out.first.map { "\($0.date)" } ?? "-") start=\(start) end=\(end)")
        out = out.filter { $0.date >= start && $0.date <= end || $0.state == .live }
        SportsLog.write("\(league.rawValue) kept=\(out.count)")
        if league == .premier { out = await attachUKChannels(out) }
        return out.sorted { $0.date < $1.date }
    }

    private static func minuteISO(_ s: String) -> Date? {
        // ESPN sometimes sends "2026-11-23T20:00Z" (no seconds).
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm'Z'"
        return f.date(from: s)
    }

    func table(_ league: League) async -> [TableRow] {
        if let (t, rows) = tableCache[league], Date().timeIntervalSince(t) < 1800 { return rows }
        guard let url = URL(string: "https://site.api.espn.com/apis/v2/sports/soccer/\(league.rawValue)/standings"),
              let root = await json(url) else { return [] }
        let children = (root["children"] as? [[String: Any]]) ?? [root]
        var rows: [TableRow] = []
        for child in children {
            let entries = ((child["standings"] as? [String: Any])?["entries"] as? [[String: Any]]) ?? []
            for e in entries {
                let t = e["team"] as? [String: Any] ?? [:]
                let logos = (t["logos"] as? [[String: Any]]) ?? []
                let club = Club(id: t["id"] as? String ?? "", name: t["displayName"] as? String ?? "",
                                short: t["abbreviation"] as? String ?? "",
                                logo: (logos.first?["href"] as? String).flatMap(URL.init))
                var stats: [String: Double] = [:]
                for s in (e["stats"] as? [[String: Any]]) ?? [] {
                    if let n = s["name"] as? String, let v = s["value"] as? Double { stats[n] = v }
                }
                rows.append(TableRow(club: club, rank: Int(stats["rank"] ?? 0), played: Int(stats["gamesPlayed"] ?? 0),
                                     points: Int(stats["points"] ?? 0), goalDiff: Int(stats["pointDifferential"] ?? 0)))
            }
        }
        rows.sort { $0.rank != $1.rank ? $0.rank < $1.rank : $0.points > $1.points }
        tableCache[league] = (Date(), rows)
        return rows
    }

    // MARK: UK TV channels (live-footballontv.com)

    private func attachUKChannels(_ matches: [Match]) async -> [Match] {
        let listing = await ukRows()
        guard !listing.isEmpty else { return matches }
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.dateFormat = "yyyyMMdd"
        day.timeZone = TimeZone(identifier: "Europe/London")
        return matches.map { m in
            var m = m
            let key = day.string(from: m.date)
            let h = ClubKey.of(m.home.name), a = ClubKey.of(m.away.name)
            if let row = listing.first(where: { $0.date == key && ClubKey.of($0.home) == h && ClubKey.of($0.away) == a }) {
                m.ukChannels = row.channels
            }
            return m
        }
    }

    private func ukRows() async -> [(date: String, home: String, away: String, channels: [String])] {
        if let l = ukListing, Date().timeIntervalSince(l.fetched) < 3600 { return l.rows }
        guard let url = URL(string: "https://www.live-footballontv.com/live-premier-league-football-on-tv.html") else { return [] }
        var r = URLRequest(url: url)
        r.setValue("Mozilla/5.0 (AppleTV; tvOS) AZTV", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await session.data(for: r), let html = String(data: data, encoding: .utf8) else { return [] }
        var rows: [(String, String, String, [String])] = []
        // Each day: <a id="2026Nov27"> … then fixtures until the next anchor.
        let parts = html.components(separatedBy: "<div class=\"anchor\"><a id=\"")
        let inF = DateFormatter()
        inF.locale = Locale(identifier: "en_US_POSIX")
        inF.dateFormat = "yyyyMMMdd"
        let outF = DateFormatter()
        outF.locale = Locale(identifier: "en_US_POSIX")
        outF.dateFormat = "yyyyMMdd"
        for part in parts.dropFirst() {
            guard let q = part.firstIndex(of: "\"") else { continue }
            let anchor = String(part[..<q])
            guard let date = inF.date(from: anchor) else { continue }
            let key = outF.string(from: date)
            for fixture in part.components(separatedBy: "<div class=\"fixture\">").dropFirst() {
                guard let teams = Self.between(fixture, "fixture__teams\">", "</div>") else { continue }
                let sides = teams.components(separatedBy: " v ")
                guard sides.count == 2 else { continue }
                let channels = fixture.components(separatedBy: "class=\"channel-pill\"").dropFirst()
                    .compactMap { Self.between($0, ">", "</span>") }
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                rows.append((key, sides[0].trimmingCharacters(in: .whitespaces), sides[1].trimmingCharacters(in: .whitespaces), channels))
            }
        }
        ukListing = (Date(), rows.map { (date: $0.0, home: $0.1, away: $0.2, channels: $0.3) })
        return ukListing?.rows ?? []
    }

    private static func between(_ s: String, _ a: String, _ b: String) -> String? {
        guard let r1 = s.range(of: a), let r2 = s.range(of: b, range: r1.upperBound..<s.endIndex) else { return nil }
        return String(s[r1.upperBound..<r2.lowerBound])
    }

    // MARK: Weather (Open-Meteo, no key)

    func riyadhWeather() async -> Weather? {
        guard let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=24.71&longitude=46.68&current=temperature_2m,weather_code,apparent_temperature,relative_humidity_2m&daily=temperature_2m_max,temperature_2m_min&timezone=Asia%2FRiyadh&forecast_days=1"),
              let root = await json(url),
              let c = root["current"] as? [String: Any], let d = root["daily"] as? [String: Any] else { return nil }
        return Weather(temp: c["temperature_2m"] as? Double ?? 0, feels: c["apparent_temperature"] as? Double ?? 0,
                       humidity: c["relative_humidity_2m"] as? Int ?? 0, code: c["weather_code"] as? Int ?? 0,
                       high: (d["temperature_2m_max"] as? [Double])?.first ?? 0, low: (d["temperature_2m_min"] as? [Double])?.first ?? 0)
    }
}

/// Matches club names written differently ("Man City" / "Manchester City", "Spurs" / "Tottenham Hotspur").
enum ClubKey {
    static func of(_ name: String) -> String {
        var n = name.lowercased()
            .folding(options: .diacriticInsensitive, locale: nil)
            .replacingOccurrences(of: "&", with: "and")
        for junk in [" fc", "afc ", " afc", ".", "'"] { n = n.replacingOccurrences(of: junk, with: "") }
        let aliases: [String: String] = [
            "man city": "manchester city", "man utd": "manchester united", "man united": "manchester united",
            "spurs": "tottenham hotspur", "tottenham": "tottenham hotspur", "wolves": "wolverhampton wanderers",
            "nottm forest": "nottingham forest", "notts forest": "nottingham forest", "forest": "nottingham forest",
            "brighton": "brighton and hove albion", "brighton and hove": "brighton and hove albion",
            "newcastle": "newcastle united", "west ham": "west ham united", "leeds": "leeds united",
            "bournemouth": "bournemouth", "ipswich": "ipswich town", "hull": "hull city", "coventry": "coventry city",
            "leicester": "leicester city", "sheffield utd": "sheffield united",
        ]
        n = n.trimmingCharacters(in: .whitespaces)
        return aliases[n] ?? n
    }
}

/// Arabic club names (ESPN ids).
enum ArabicClubs {
    static let names: [String: String] = [
        // Premier League
        "349": "بورنموث", "359": "أرسنال", "362": "أستون فيلا", "337": "برينتفورد", "331": "برايتون",
        "363": "تشيلسي", "388": "كوفنتري", "384": "كريستال بالاس", "368": "إيفرتون", "370": "فولهام",
        "306": "هال سيتي", "373": "إبسويتش", "357": "ليدز يونايتد", "364": "ليفربول", "382": "مانشستر سيتي",
        "360": "مانشستر يونايتد", "361": "نيوكاسل", "393": "نوتنغهام فورست", "366": "سندرلاند", "367": "توتنهام",
        "380": "وولفرهامبتون", "371": "وست هام", "375": "ليستر سيتي", "376": "ساوثهامبتون", "379": "بيرنلي",
        // Saudi Pro League
        "21833": "أبها", "8346": "الأهلي", "131746": "الدرعية", "8363": "الاتفاق", "21446": "الفيصلي",
        "13033": "الفتح", "21827": "الفيحاء", "21964": "الحزم", "929": "الهلال", "2276": "الاتحاد",
        "21829": "الخليج", "22028": "الخلود", "817": "النصر", "22022": "القادسية", "21965": "الرياض",
        "793": "الشباب", "18459": "التعاون", "130899": "نيوم",
    ]
    static func name(id: String, fallback: String) -> String { names[id] ?? fallback }

    /// FPL short names → Arabic.
    static let fpl: [String: String] = [
        "ARS": "أرسنال", "AVL": "أستون فيلا", "BOU": "بورنموث", "BRE": "برينتفورد", "BHA": "برايتون", "CHE": "تشيلسي",
        "COV": "كوفنتري", "CRY": "كريستال بالاس", "EVE": "إيفرتون", "FUL": "فولهام", "HUL": "هال سيتي", "IPS": "إبسويتش",
        "LEE": "ليدز", "LIV": "ليفربول", "MCI": "مانشستر سيتي", "MUN": "مانشستر يونايتد", "NEW": "نيوكاسل",
        "NFO": "نوتنغهام فورست", "TOT": "توتنهام", "SUN": "سندرلاند", "WOL": "وولفرهامبتون", "WHU": "وست هام",
        "LEI": "ليستر", "SOU": "ساوثهامبتون", "BUR": "بيرنلي",
    ]
}


enum SportsLog {
    static func write(_ text: String) {
        #if DEBUG
        let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("sports.log")
        let line = Data((text + "\n").utf8)
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(line); try? h.close() } else { try? line.write(to: url) }
        #endif
    }
}
