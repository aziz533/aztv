import Foundation

/// Fantasy Premier League (official public data, no account needed).
struct FPLTeam: Hashable, Sendable {
    let id: Int
    let name: String
    let short: String
    let code: Int
    var arabic: String { ArabicClubs.fpl[short] ?? name }
    var badge: URL? { URL(string: "https://resources.premierleague.com/premierleague/badges/70/t\(code).png") }
}

struct FPLPlayer: Identifiable, Hashable, Sendable {
    enum Position: Int, Sendable, CaseIterable { case gk = 1, def, mid, fwd
        var arabic: String { ["حارس", "مدافع", "وسط", "مهاجم"][rawValue - 1] }
        var plural: String { ["حراس", "مدافعين", "وسط", "مهاجمين"][rawValue - 1] }
    }
    let id: Int
    let webName: String
    let fullName: String
    let team: FPLTeam
    let position: Position
    let price: Double
    let expected: Double      // expected points next gameweek
    let form: Double
    let selectedBy: Double
    let goals: Int
    let assists: Int
    let points: Int
    let minutes: Int
    let photoCode: Int
    let available: Bool

    var photo: URL? { URL(string: "https://resources.premierleague.com/premierleague/photos/players/110x140/p\(photoCode).png") }
    var priceText: String { String(format: "£%.1fm", price) }
}

struct FantasySnapshot: Sendable {
    let gameweek: String
    let deadline: Date?
    let players: [FPLPlayer]
    let teams: [FPLTeam]

    var captains: [FPLPlayer] {
        Array(players.filter { $0.available && $0.position != .gk }.sorted { $0.expected > $1.expected }.prefix(5))
    }
    func best(_ position: FPLPlayer.Position, _ count: Int) -> [FPLPlayer] {
        Array(players.filter { $0.available && $0.position == position }.sorted { $0.expected > $1.expected }.prefix(count))
    }
    /// Players who have actually played this season (for the games).
    var regulars: [FPLPlayer] { players.filter { $0.minutes >= 270 } }
}

actor FantasyService {
    static let shared = FantasyService()
    private var cache: (Date, FantasySnapshot)?

    func snapshot() async -> FantasySnapshot? {
        if let (t, s) = cache, Date().timeIntervalSince(t) < 1800 { return s }
        guard let url = URL(string: "https://fantasy.premierleague.com/api/bootstrap-static/") else { return nil }
        var r = URLRequest(url: url, timeoutInterval: 20)
        r.setValue("AZTV/1.0", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: r),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let teams: [FPLTeam] = ((root["teams"] as? [[String: Any]]) ?? []).compactMap {
            guard let id = $0["id"] as? Int else { return nil }
            return FPLTeam(id: id, name: $0["name"] as? String ?? "", short: $0["short_name"] as? String ?? "", code: $0["code"] as? Int ?? 0)
        }
        let byId = Dictionary(uniqueKeysWithValues: teams.map { ($0.id, $0) })
        func num(_ v: Any?) -> Double { (v as? Double) ?? (v as? Int).map(Double.init) ?? Double(v as? String ?? "") ?? 0 }
        let players: [FPLPlayer] = ((root["elements"] as? [[String: Any]]) ?? []).compactMap { e in
            guard let id = e["id"] as? Int, let team = byId[e["team"] as? Int ?? -1],
                  let pos = FPLPlayer.Position(rawValue: e["element_type"] as? Int ?? 0) else { return nil }
            let first = e["first_name"] as? String ?? "", second = e["second_name"] as? String ?? ""
            // Phase 6 data audit: a player with no photo code (p0.png would
            // 404) or no name at all never enters the games — otherwise the
            // answer shows but the photo and name are blank.
            guard (e["code"] as? Int ?? 0) != 0, !second.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
            return FPLPlayer(id: id, webName: e["web_name"] as? String ?? second, fullName: "\(first) \(second)",
                             team: team, position: pos, price: num(e["now_cost"]) / 10, expected: num(e["ep_next"]),
                             form: num(e["form"]), selectedBy: num(e["selected_by_percent"]),
                             goals: e["goals_scored"] as? Int ?? 0, assists: e["assists"] as? Int ?? 0,
                             points: e["total_points"] as? Int ?? 0, minutes: e["minutes"] as? Int ?? 0,
                             photoCode: e["code"] as? Int ?? 0, available: (e["status"] as? String ?? "a") == "a")
        }
        let next = ((root["events"] as? [[String: Any]]) ?? []).first { ($0["is_next"] as? Bool) == true }
        let deadline = (next?["deadline_time"] as? String).flatMap { ISO8601DateFormatter().date(from: $0) }
        let gw = (next?["id"] as? Int).map { "الجولة \($0)" } ?? "الجولة القادمة"
        let snap = FantasySnapshot(gameweek: gw, deadline: deadline, players: players, teams: teams)
        cache = (Date(), snap)
        return snap
    }
}

/// Matches a typed player name against the FPL list (accents, case and partial names forgiven).
enum PlayerSearch {
    static func normalize(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .init(identifier: "en"))
            .replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "'", with: "")
            .trimmingCharacters(in: .whitespaces)
    }

    static func suggestions(_ query: String, in players: [FPLPlayer], limit: Int = 6) -> [FPLPlayer] {
        let q = normalize(query)
        guard q.count >= 2 else { return [] }
        return players.filter {
            let web = normalize($0.webName), full = normalize($0.fullName)
            return web.hasPrefix(q) || full.hasPrefix(q) || full.contains(" " + q) || web.contains(q)
        }
        .sorted { $0.points > $1.points }
        .prefix(limit).map { $0 }
    }
}
