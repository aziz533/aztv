import Foundation

// MARK: - Data (Resources/quiz.json: players with careers, famous line-ups, lists and the question bank)

struct QClub: Codable, Hashable { let en: String; let ar: String; let lg: String; let logo: String?
    var logoURL: URL? { logo.flatMap(URL.init) }
}

struct QPlayer: Codable, Identifiable, Hashable {
    let id: String
    let en: String
    let ar: [String]
    let nat: String
    let pos: String
    let clubs: [String]
    let tier: Int
    let tags: [String]
    let img: String?

    var name: String { ar.first ?? en }
    var photo: URL? { img.flatMap(URL.init) }
    var flag: URL? { Nations.flag(nat) }
    var nation: String { Nations.arabic(nat) }
    /// Clubs in order with repeated spells kept (Real → Heerenveen → Real), but no immediate repeats.
    var career: [String] { clubs.reduce(into: []) { if $0.last != $1 { $0.append($1) } } }
    var hasFullCareer: Bool { tags.contains("cp") }
    var positionArabic: String { ["GK": "حارس", "DF": "مدافع", "MF": "وسط", "FW": "مهاجم"][pos] ?? pos }
}

struct QXI: Codable, Hashable { let team: String; let match: String; let comp: String; let year: Int; let formation: String; let ids: String
    var playerIDs: [String] { ids.split(separator: " ").map(String.init) }
}
struct QTop10: Codable, Hashable { struct Item: Codable, Hashable { let id: String; let v: String }
    let title: String; let note: String; let kind: String; let items: [Item] }
struct QRank: Codable, Hashable { struct Item: Codable, Hashable { let id: String; let v: Int }
    let title: String; let note: String; let kind: String; let unit: String; let asc: Bool?; let items: [Item] }
struct QRegular: Codable, Hashable { let player: String; let club: String; let mates: String
    var mateIDs: [String] { mates.split(separator: " ").map(String.init) }
}
struct QCat: Codable, Hashable, Identifiable { let id: String; let ar: String }
struct QTrivia: Codable, Hashable { let cat: String; let level: Int; let q: String; let a: String; let wrong: [String]; let hint: String; let img: String }

final class QuizDB: @unchecked Sendable {
    static let shared = QuizDB()

    let clubs: [String: QClub]
    let players: [QPlayer]
    let byID: [String: QPlayer]
    let xis: [QXI]
    let top10: [QTop10]
    let ranks: [QRank]
    let regulars: [QRegular]
    let cats: [QCat]
    let trivia: [QTrivia]

    private struct File: Codable {
        let clubs: [String: QClub]; let players: [QPlayer]; let xis: [QXI]; let top10: [QTop10]
        let ranks: [QRank]; let regulars: [QRegular]; let cats: [QCat]; let trivia: [QTrivia]
    }

    private init() {
        var f: File?
        if let url = Bundle.main.url(forResource: "quiz", withExtension: "json"), let data = try? Data(contentsOf: url) {
            do { f = try JSONDecoder().decode(File.self, from: data) } catch { print("quiz.json:", error) }
        }
        clubs = f?.clubs ?? [:]
        // Phase 6 data audit: a player with no Arabic name, no photo, no
        // clubs, an unknown position or an unknown nationality never enters
        // a question. The shipped bank is complete (335 players, all with
        // photo/name/clubs); this guards future edits so a half-filled
        // entry can never show as a blank answer.
        let knownNations = Set(Nations.names.keys)
        let rawPlayers = f?.players ?? []
        players = rawPlayers.filter { p in
            !p.ar.isEmpty && p.ar.allSatisfy { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            && !(p.img ?? "").isEmpty
            && !p.clubs.isEmpty
            && ["GK", "DF", "MF", "FW"].contains(p.pos)
            && knownNations.contains(p.nat)
        }
        if players.count != rawPlayers.count {
            print("quiz.json: dropped \(rawPlayers.count - players.count) incomplete players")
        }
        byID = Dictionary(players.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        // Drop any list/line-up that references a dropped (or mistyped)
        // player or club, so no game can ever show a missing answer.
        let ids = Set(players.map(\.id)), clubKeys = Set(clubs.keys)
        xis = (f?.xis ?? []).filter { clubKeys.contains($0.team) && $0.playerIDs.count == 11 && $0.playerIDs.allSatisfy { ids.contains($0) } }
        top10 = (f?.top10 ?? []).filter { t in
            !t.items.isEmpty && t.items.allSatisfy { t.kind == "player" ? ids.contains($0.id) : clubKeys.contains($0.id) }
        }
        ranks = (f?.ranks ?? []).filter { r in
            r.items.count >= 6 && r.items.allSatisfy { r.kind == "player" ? ids.contains($0.id) : clubKeys.contains($0.id) }
        }
        regulars = (f?.regulars ?? []).filter { g in
            ids.contains(g.player) && clubKeys.contains(g.club) && g.mateIDs.count >= 10 && g.mateIDs.allSatisfy { ids.contains($0) }
        }
        cats = f?.cats ?? []
        trivia = (f?.trivia ?? []).filter { !$0.q.isEmpty && !$0.a.isEmpty && $0.wrong.count == 3 }
    }

    func club(_ key: String) -> QClub? { clubs[key] }
    func clubName(_ key: String) -> String { clubs[key]?.ar ?? key }

    /// Image for a trivia question ("p:id" player photo, "c:key" club crest).
    func image(_ ref: String) -> URL? {
        if ref.hasPrefix("p:") { return byID[String(ref.dropFirst(2))]?.photo }
        if ref.hasPrefix("c:") { return clubs[String(ref.dropFirst(2))]?.logoURL }
        return nil
    }
}

// MARK: - Nations

enum Nations {
    static let names: [String: String] = [
        "pt": "البرتغال", "ar": "الأرجنتين", "br": "البرازيل", "fr": "فرنسا", "hr": "كرواتيا", "de": "ألمانيا", "es": "إسبانيا",
        "wal": "ويلز", "eng": "إنجلترا", "sco": "اسكتلندا", "be": "بلجيكا", "uy": "الأوروغواي", "cr": "كوستاريكا", "at": "النمسا",
        "nl": "هولندا", "pl": "بولندا", "cm": "الكاميرون", "ci": "ساحل العاج", "eg": "مصر", "no": "النرويج", "kr": "كوريا الجنوبية",
        "se": "السويد", "dz": "الجزائر", "ch": "سويسرا", "it": "إيطاليا", "cz": "التشيك", "ng": "نيجيريا", "sn": "السنغال",
        "ma": "المغرب", "ec": "الإكوادور", "ua": "أوكرانيا", "ie": "أيرلندا", "fi": "فنلندا", "ml": "مالي", "au": "أستراليا",
        "co": "كولومبيا", "hu": "المجر", "rs": "صربيا", "dk": "الدنمارك", "tt": "ترينيداد وتوباغو", "gh": "غانا", "ga": "الغابون",
        "nz": "نيوزيلندا", "jp": "اليابان", "ba": "البوسنة", "ge": "جورجيا", "ca": "كندا", "sa": "السعودية", "tr": "تركيا", "sy": "سوريا",
    ]
    static func arabic(_ code: String) -> String { names[code] ?? code.uppercased() }
    static func flag(_ code: String) -> URL? {
        let c = ["eng": "gb-eng", "sco": "gb-sct", "wal": "gb-wls"][code] ?? code
        return URL(string: "https://flagcdn.com/w160/\(c).png")
    }
}

// MARK: - Criteria (club / nationality / achievement / position)

struct Criterion: Hashable, Identifiable {
    enum Kind: Hashable { case club, nation, tag, position }
    let kind: Kind
    let key: String
    var id: String { "\(kind)-\(key)" }

    var label: String {
        switch kind {
        case .club: return "لعب لـ" + QuizDB.shared.clubName(key)
        case .nation: return Nations.arabic(key)
        case .tag: return ["ucl": "فاز بدوري الأبطال", "bdo": "فاز بالكرة الذهبية"][key] ?? key
        case .position: return ["GK": "حارس مرمى", "DF": "مدافع", "MF": "لاعب وسط", "FW": "مهاجم"][key] ?? key
        }
    }
    var shortLabel: String {
        switch kind {
        case .club: return QuizDB.shared.clubName(key)
        default: return label
        }
    }
    var image: URL? {
        switch kind {
        case .club: return QuizDB.shared.club(key)?.logoURL
        case .nation: return Nations.flag(key)
        default: return nil
        }
    }
    var symbol: String { kind == .tag ? (key == "ucl" ? "trophy.fill" : "medal.fill") : "figure.soccer" }

    func test(_ p: QPlayer) -> Bool {
        switch kind {
        case .club: return p.clubs.contains(key)
        case .nation: return p.nat == key
        case .tag: return p.tags.contains(key)
        case .position: return p.pos == key
        }
    }
    func answers(_ more: Criterion...) -> [QPlayer] {
        QuizDB.shared.players.filter { p in test(p) && more.allSatisfy { $0.test(p) } }
    }

    static func clubs(minPlayers: Int, leagues: Set<String>? = nil) -> [Criterion] {
        let db = QuizDB.shared
        var count: [String: Int] = [:]
        for p in db.players { for c in Set(p.clubs) { count[c, default: 0] += 1 } }
        return count.filter { $0.value >= minPlayers && (leagues == nil || leagues!.contains(db.clubs[$0.key]?.lg ?? "")) }
            .keys.sorted().map { Criterion(kind: .club, key: $0) }
    }
    static func nations(minPlayers: Int) -> [Criterion] {
        var count: [String: Int] = [:]
        for p in QuizDB.shared.players { count[p.nat, default: 0] += 1 }
        return count.filter { $0.value >= minPlayers }.keys.sorted().map { Criterion(kind: .nation, key: $0) }
    }
    static let tags = [Criterion(kind: .tag, key: "ucl"), Criterion(kind: .tag, key: "bdo")]
    static let positions = ["GK", "DF", "MF", "FW"].map { Criterion(kind: .position, key: $0) }
}

// MARK: - Seeded randomness (one puzzle per day, "new puzzle" moves the seed)

struct SeededRNG: RandomNumberGenerator {
    var state: UInt64
    init(_ seed: UInt64) { state = seed &+ 0x9E3779B97F4A7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

enum Daily {
    /// Puzzle number: days since 1 Jan 2026 (Makkah time).
    static var number: Int {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Riyadh")!
        let start = cal.date(from: DateComponents(year: 2026, month: 1, day: 1))!
        return (cal.dateComponents([.day], from: start, to: Date()).day ?? 0) + 1
    }
    static func rng(_ game: String, offset: Int = 0) -> SeededRNG {
        let h = game.unicodeScalars.reduce(UInt64(1469598103934665603)) { ($0 ^ UInt64($1.value)) &* 1099511628211 }
        return SeededRNG(h &+ UInt64(number &* 1000 &+ offset))
    }
}

// MARK: - Name matching: Arabic or English, forgiving spelling ("قريليش" → Grealish)

enum NameMatcher {
    static func fold(_ s: String) -> String { ChannelFinder.fold(s) }

    /// Arabic letters → rough Latin sounds, so Arabic and English spellings meet in the same key.
    private static let arabicToLatin: [Character: String] = [
        "ا": "a", "أ": "a", "إ": "i", "آ": "a", "ٱ": "a", "ب": "b", "ت": "t", "ث": "th", "ج": "j", "ح": "h", "خ": "kh", "د": "d",
        "ذ": "dh", "ر": "r", "ز": "z", "س": "s", "ش": "sh", "ص": "s", "ض": "d", "ط": "t", "ظ": "z", "ع": "a", "غ": "g", "ف": "f",
        "ق": "q", "ك": "k", "ل": "l", "م": "m", "ن": "n", "ه": "h", "ة": "a", "و": "w", "ي": "y", "ى": "a", "ئ": "y", "ؤ": "w",
        "ء": "", "پ": "p", "ڤ": "v", "چ": "ch", "گ": "g",
    ]

    /// Consonant skeleton: "Grealish" and "قريليش" both become "krls".
    static func key(_ text: String) -> String {
        var s = ""
        for ch in fold(text) {
            if let l = arabicToLatin[ch] { s += l } else if ch.isLetter || ch == " " { s.append(ch) }
        }
        s = s.lowercased()
        // "c" before e/i/y sounds like s (Vinícius, Cancelo).
        s = s.replacingOccurrences(of: "c(?=[eiy])", with: "s", options: .regularExpression)
        for (a, b) in [("tsh", "s"), ("tch", "s"), ("sch", "s"), ("ch", "s"), ("sh", "s"), ("th", "t"), ("dh", "d"), ("kh", "k"),
                       ("ph", "f"), ("ck", "k"), ("x", "ks"), ("ll", "l")] { s = s.replacingOccurrences(of: a, with: b) }
        var out = ""
        for ch in s {
            var c = ch
            switch ch {
            case "c", "q", "g", "j": c = "k"
            case "z": c = "s"
            case "v": c = "f"
            case "p": c = "b"
            case "d": c = "t"
            default: break
            }
            if "aeiouyhw ".contains(c) { continue }
            if out.last == c { continue }
            out.append(c)
        }
        return out
    }

    private static var keyCache: [String: [String]] = [:]
    private static let lock = NSLock()

    /// Keys of each way to write the player (full English, last name, every Arabic form).
    static func keys(for p: QPlayer) -> [String] {
        lock.lock(); defer { lock.unlock() }
        if let k = keyCache[p.id] { return k }
        var forms = [p.en] + p.ar
        let parts = p.en.split(separator: " ")
        if parts.count > 1 { forms.append(String(parts.last!)); forms.append(parts.dropFirst().joined(separator: " ")) }
        for a in p.ar { if let last = a.split(separator: " ").last, a.contains(" ") { forms.append(String(last)) } }
        let k = Array(Set(forms.map(key).filter { $0.count >= 2 }))
        keyCache[p.id] = k
        return k
    }

    static func score(_ query: String, _ p: QPlayer) -> Int {
        let q = fold(query)
        guard q.count >= 2 else { return 0 }
        var best = 0
        for form in p.ar.map(fold) + [fold(p.en)] {
            if form == q { return 100 }
            if form.hasPrefix(q) || form.split(separator: " ").contains(where: { $0.hasPrefix(q) }) { best = max(best, q.count >= 3 ? 88 : 70) }
        }
        let qk = key(query)
        guard qk.count >= 2 else { return best }
        for k in keys(for: p) {
            if k == qk { best = max(best, 82) }
            else if qk.count >= 3 && k.hasPrefix(qk) { best = max(best, 66) }
            else if qk.count >= 4 && k.count >= 4 && distance(k, qk) <= 1 { best = max(best, 62) }
            else if qk.count >= 6 && distance(k, qk) <= 2 { best = max(best, 55) }
        }
        return best
    }

    /// Best matches for the typed or spoken text.
    static func suggestions(_ query: String, in pool: [QPlayer], limit: Int = 6) -> [QPlayer] {
        var scored: [(p: QPlayer, s: Int)] = []
        for p in pool {
            let s = score(query, p)
            if s >= 55 { scored.append((p, s)) }
        }
        scored.sort { (a: (p: QPlayer, s: Int), b: (p: QPlayer, s: Int)) -> Bool in
            if a.s != b.s { return a.s > b.s }
            return a.p.tier < b.p.tier
        }
        return scored.prefix(limit).map { $0.p }
    }

    /// One clear answer for Enter / voice (nil when two players fit equally well).
    static func confident(_ query: String, in pool: [QPlayer]) -> QPlayer? {
        var scored: [(p: QPlayer, s: Int)] = []
        for p in pool {
            let s = score(query, p)
            if s >= 80 { scored.append((p, s)) }
        }
        scored.sort { $0.s > $1.s }
        guard let top = scored.first else { return nil }
        if scored.count > 1 && scored[1].s == top.s { return nil }
        return top.p
    }

    /// Club typed in Arabic or English.
    static func clubs(_ query: String, limit: Int = 6) -> [String] {
        let q = fold(query), qk = key(query)
        guard q.count >= 2 else { return [] }
        var found: [(k: String, s: Int)] = []
        for (k, c) in QuizDB.shared.clubs {
            let ar = fold(c.ar), en = fold(c.en)
            var s = 0
            if ar == q || en == q { s = 100 }
            else if ar.hasPrefix(q) || en.hasPrefix(q) { s = 85 }
            else if ar.contains(" " + q) || en.contains(" " + q) { s = 85 }
            else if qk.count >= 3 {
                let ka = key(c.ar), ke = key(c.en)
                if ka.hasPrefix(qk) || ke.hasPrefix(qk) { s = 60 }
            }
            if s > 0 { found.append((k, s)) }
        }
        found.sort { $0.s > $1.s }
        return found.prefix(limit).map { $0.k }
    }

    static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        if a.isEmpty { return b.count }; if b.isEmpty { return a.count }
        var prev = Array(0...b.count), cur = [Int](repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            cur[0] = i
            for j in 1...b.count { cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1)) }
            swap(&prev, &cur)
        }
        return prev[b.count]
    }

    /// "ك... ر..." first letter of each word of the Arabic name (hints).
    static func initials(_ p: QPlayer) -> String {
        p.name.split(separator: " ").map { "\($0.first.map(String.init) ?? "")…" }.joined(separator: " ")
    }
}

// MARK: - Puzzle generators

enum QuizLevel: Int, CaseIterable, Identifiable {
    case easy, medium, hard
    var id: Int { rawValue }
    var arabic: String { ["سهل", "متوسط", "صعب"][rawValue] }
    var multiplier: Double { [0.75, 1, 1.5][rawValue] }
}

enum PuzzleMaker {
    static let bigClubs = ["rma", "bar", "mun", "mci", "liv", "che", "ars", "tot", "bay", "juv", "psg", "int", "mil", "atm",
                           "hil", "nas", "itt", "ahl", "bvb"]

    /// 3 rows x 3 columns; every cell has at least `minAnswers` players.
    static func grid(level: QuizLevel, rng: inout SeededRNG) -> (rows: [Criterion], cols: [Criterion]) {
        let big = bigClubs.map { Criterion(kind: .club, key: $0) }
        let rowPool: [Criterion], colPool: [Criterion], need: Int
        switch level {
        case .easy:
            rowPool = big; colPool = big; need = 3
        case .medium:
            rowPool = big + Criterion.clubs(minPlayers: 6)
            colPool = big + Criterion.nations(minPlayers: 6); need = 2
        case .hard:
            rowPool = Criterion.clubs(minPlayers: 4)
            colPool = Criterion.clubs(minPlayers: 4) + Criterion.nations(minPlayers: 4) + Criterion.tags + Criterion.positions; need = 1
        }
        let rowList = Array(Set(rowPool)).sorted { $0.id < $1.id }
        let colList = Array(Set(colPool)).sorted { $0.id < $1.id }
        // Pick 3 rows, then only columns that work with all three; relax the minimum if nothing fits.
        for want in stride(from: need, through: 1, by: -1) {
            for _ in 0..<600 {
                let rows = Array(rowList.shuffled(using: &rng).prefix(3))
                guard rows.count == 3 else { continue }
                let fitting = colList.filter { c in !rows.contains(c) && rows.allSatisfy { $0.answers(c).count >= want } }
                guard fitting.count >= 3 else { continue }
                return (rows, Array(fitting.shuffled(using: &rng).prefix(3)))
            }
        }
        return (Array(big.prefix(3)), Array(big.dropFirst(3).prefix(3)))
    }

    /// Three conditions that at least one player meets.
    static func fits(rng: inout SeededRNG) -> [Criterion] {
        let clubs = Criterion.clubs(minPlayers: 5), nations = Criterion.nations(minPlayers: 5)
        for _ in 0..<5000 {
            var c: [Criterion]
            switch Int.random(in: 0..<4, using: &rng) {
            case 0: c = Array(clubs.shuffled(using: &rng).prefix(2)) + [nations.randomElement(using: &rng)!]
            case 1: c = Array(clubs.shuffled(using: &rng).prefix(2)) + [Criterion.tags[0]]
            case 2: c = [clubs.randomElement(using: &rng)!, nations.randomElement(using: &rng)!, Criterion.positions.randomElement(using: &rng)!]
            default: c = Array(clubs.shuffled(using: &rng).prefix(3))
            }
            if Set(c).count == 3, c[0].answers(c[1], c[2]).count >= 1 { return c }
        }
        return [Criterion(kind: .club, key: "rma"), Criterion(kind: .club, key: "mun"), Criterion(kind: .nation, key: "pt")]
    }

    /// 4 groups of 4 players; each player fits only his own group.
    static func draw(rng: inout SeededRNG) -> [(Criterion, [QPlayer])] {
        let pool = Criterion.clubs(minPlayers: 8) + Criterion.nations(minPlayers: 8)
        for _ in 0..<3000 {
            let picks = Array(pool.shuffled(using: &rng).prefix(4))
            var used = Set<String>(), groups: [(Criterion, [QPlayer])] = []
            for (i, c) in picks.enumerated() {
                let only = QuizDB.shared.players.filter { p in c.test(p) && !used.contains(p.id)
                    && picks.enumerated().allSatisfy { $0.offset == i || !$0.element.test(p) } }
                guard only.count >= 4 else { break }
                let four = Array(only.sorted { $0.tier < $1.tier }.prefix(10).shuffled(using: &rng).prefix(4))
                four.forEach { used.insert($0.id) }
                groups.append((c, four))
            }
            if groups.count == 4 { return groups }
        }
        return []
    }

    /// Hex board for "Connections": axial coordinates within radius 2 (19 cells).
    static let hexCells: [(q: Int, r: Int)] = {
        var out: [(Int, Int)] = []
        for r in -2...2 { for q in -2...2 where abs(q + r) <= 2 { out.append((q, r)) } }
        return out
    }()
    static func hexNeighbours(_ i: Int) -> [Int] {
        let (q, r) = hexCells[i]
        let dirs = [(1, 0), (-1, 0), (0, 1), (0, -1), (1, -1), (-1, 1)]
        return dirs.compactMap { d in hexCells.firstIndex { $0.q == q + d.0 && $0.r == r + d.1 } }
    }
    static func hexBoard(rng: inout SeededRNG) -> [Criterion] {
        let clubs = Criterion.clubs(minPlayers: 6).shuffled(using: &rng)
        let nations = Criterion.nations(minPlayers: 6).shuffled(using: &rng)
        var picks = Array(clubs.prefix(11)) + Array(nations.prefix(5)) + Criterion.tags + [Criterion.positions.randomElement(using: &rng)!]
        picks = Array(picks.prefix(hexCells.count)).shuffled(using: &rng)
        return picks
    }
}
