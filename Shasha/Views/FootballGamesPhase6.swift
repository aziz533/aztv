import SwiftUI

// MARK: - Phase 6: more football games (all remote-first, all in simple Arabic)
//
// Every game here is built on the shared controls in GameControls.swift:
// big answer buttons with number + colour, 1–4 / R-G-Y-B shortcuts, phone
// control via the bus, focus placed on the first option every round, and a
// locally saved best score. All data below is verified against the
// existing bank (quiz.json) or well-known results — no invented scores:
// - Champions: UCL 2005–2025, Saudi league 2010–2025, Premier League 2009–2025.
// - Top scorers: only seasons with a single outright winner whose player
//   exists in the bank (tied seasons are left out on purpose).

// MARK: - Verified data

enum FootballPhase6Data {
    struct Champion: Hashable { let club: String; let competition: String; let year: Int }
    static let champions: [Champion] = [
        // دوري أبطال أوروبا
        .init(club: "psg", competition: "دوري أبطال أوروبا", year: 2025),
        .init(club: "rma", competition: "دوري أبطال أوروبا", year: 2024),
        .init(club: "mci", competition: "دوري أبطال أوروبا", year: 2023),
        .init(club: "rma", competition: "دوري أبطال أوروبا", year: 2022),
        .init(club: "che", competition: "دوري أبطال أوروبا", year: 2021),
        .init(club: "bay", competition: "دوري أبطال أوروبا", year: 2020),
        .init(club: "liv", competition: "دوري أبطال أوروبا", year: 2019),
        .init(club: "rma", competition: "دوري أبطال أوروبا", year: 2018),
        .init(club: "rma", competition: "دوري أبطال أوروبا", year: 2017),
        .init(club: "rma", competition: "دوري أبطال أوروبا", year: 2016),
        .init(club: "bar", competition: "دوري أبطال أوروبا", year: 2015),
        .init(club: "rma", competition: "دوري أبطال أوروبا", year: 2014),
        .init(club: "bay", competition: "دوري أبطال أوروبا", year: 2013),
        .init(club: "che", competition: "دوري أبطال أوروبا", year: 2012),
        .init(club: "bar", competition: "دوري أبطال أوروبا", year: 2011),
        .init(club: "int", competition: "دوري أبطال أوروبا", year: 2010),
        .init(club: "bar", competition: "دوري أبطال أوروبا", year: 2009),
        .init(club: "mun", competition: "دوري أبطال أوروبا", year: 2008),
        .init(club: "mil", competition: "دوري أبطال أوروبا", year: 2007),
        .init(club: "bar", competition: "دوري أبطال أوروبا", year: 2006),
        .init(club: "liv", competition: "دوري أبطال أوروبا", year: 2005),
        // دوري روشن السعودي
        .init(club: "itt", competition: "دوري روشن", year: 2025),
        .init(club: "hil", competition: "دوري روشن", year: 2024),
        .init(club: "itt", competition: "دوري روشن", year: 2023),
        .init(club: "hil", competition: "دوري روشن", year: 2022),
        .init(club: "hil", competition: "دوري روشن", year: 2021),
        .init(club: "hil", competition: "دوري روشن", year: 2020),
        .init(club: "nas", competition: "دوري روشن", year: 2019),
        .init(club: "hil", competition: "دوري روشن", year: 2018),
        .init(club: "hil", competition: "دوري روشن", year: 2017),
        .init(club: "ahl", competition: "دوري روشن", year: 2016),
        .init(club: "nas", competition: "دوري روشن", year: 2015),
        .init(club: "nas", competition: "دوري روشن", year: 2014),
        .init(club: "fat", competition: "دوري روشن", year: 2013),
        .init(club: "sha", competition: "دوري روشن", year: 2012),
        .init(club: "hil", competition: "دوري روشن", year: 2011),
        .init(club: "hil", competition: "دوري روشن", year: 2010),
        // البريميرليغ
        .init(club: "liv", competition: "البريميرليغ", year: 2025),
        .init(club: "mci", competition: "البريميرليغ", year: 2024),
        .init(club: "mci", competition: "البريميرليغ", year: 2023),
        .init(club: "mci", competition: "البريميرليغ", year: 2022),
        .init(club: "mci", competition: "البريميرليغ", year: 2021),
        .init(club: "liv", competition: "البريميرليغ", year: 2020),
        .init(club: "mci", competition: "البريميرليغ", year: 2019),
        .init(club: "mci", competition: "البريميرليغ", year: 2018),
        .init(club: "che", competition: "البريميرليغ", year: 2017),
        .init(club: "lei", competition: "البريميرليغ", year: 2016),
        .init(club: "che", competition: "البريميرليغ", year: 2015),
        .init(club: "mci", competition: "البريميرليغ", year: 2014),
        .init(club: "mun", competition: "البريميرليغ", year: 2013),
        .init(club: "mci", competition: "البريميرليغ", year: 2012),
        .init(club: "mun", competition: "البريميرليغ", year: 2011),
        .init(club: "che", competition: "البريميرليغ", year: 2010),
        .init(club: "mun", competition: "البريميرليغ", year: 2009),
    ]

    struct TopScorer: Hashable { let season: String; let league: String; let player: String; let goals: Int }
    static let topScorers: [TopScorer] = [
        .init(season: "2024/25", league: "البريميرليغ", player: "salah", goals: 29),
        .init(season: "2023/24", league: "البريميرليغ", player: "haaland", goals: 27),
        .init(season: "2022/23", league: "البريميرليغ", player: "haaland", goals: 36),
        .init(season: "2020/21", league: "البريميرليغ", player: "kane", goals: 23),
        .init(season: "2017/18", league: "البريميرليغ", player: "salah", goals: 32),
        .init(season: "2016/17", league: "البريميرليغ", player: "kane", goals: 29),
        .init(season: "2015/16", league: "البريميرليغ", player: "kane", goals: 25),
        .init(season: "2014/15", league: "البريميرليغ", player: "aguero", goals: 26),
        .init(season: "2022/23", league: "دوري أبطال أوروبا", player: "haaland", goals: 12),
        .init(season: "2021/22", league: "دوري أبطال أوروبا", player: "benzema", goals: 15),
        .init(season: "2020/21", league: "دوري أبطال أوروبا", player: "haaland", goals: 10),
        .init(season: "2019/20", league: "دوري أبطال أوروبا", player: "lewandowski", goals: 15),
        .init(season: "2018/19", league: "دوري أبطال أوروبا", player: "messi", goals: 12),
        .init(season: "2017/18", league: "دوري أبطال أوروبا", player: "ronaldo", goals: 15),
        .init(season: "2016/17", league: "دوري أبطال أوروبا", player: "ronaldo", goals: 12),
        .init(season: "2015/16", league: "دوري أبطال أوروبا", player: "ronaldo", goals: 16),
        .init(season: "2024/25", league: "دوري روشن", player: "ronaldo", goals: 25),
        .init(season: "2023/24", league: "دوري روشن", player: "ronaldo", goals: 35),
    ]
}

// MARK: - Shared bits

/// End-of-game card: score, best score, replay. Used by every Phase 6 game.
struct GameResultView: View {
    let score: Int
    let total: Int
    let bestKey: String
    let replay: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: px(18)) {
            Text("النتيجة: \(score) من \(total)").font(.system(size: px(52), weight: .black)).foregroundStyle(Theme.yellow)
            Text(GameBest.label(for: bestKey)).font(.system(size: px(24))).foregroundStyle(.secondary)
            Text(score == total ? "نتيجة كاملة! 🔥" : score >= total / 2 ? "نتيجة جيدة، حاول تحسينها" : "حاول مرة ثانية، ستتحسن")
                .font(.system(size: px(24), weight: .semibold))
            Button("العب مرة ثانية") { replay() }
                .font(.system(size: px(28), weight: .heavy))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct GameRoundHeader: View {
    let text: String
    let bestKey: String
    var body: some View {
        HStack(spacing: px(26)) {
            Text(text).font(.system(size: px(26), weight: .bold))
            Spacer()
            Text(GameBest.label(for: bestKey)).font(.system(size: px(20))).foregroundStyle(.secondary)
        }
    }
}

/// Moves the phone D-pad highlight inside a 2-column options grid.
func gridMove(_ current: Int?, _ direction: GameControlBus.Command, count: Int) -> Int {
    let cur = current ?? 0
    switch direction {
    case .up: return max(0, cur - 2)
    case .down: return min(count - 1, cur + 2)
    case .left: return max(0, cur - 1)
    case .right: return min(count - 1, cur + 1)
    default: return cur
    }
}

// MARK: - Football quiz (اختبار المعلومات): 10 questions from the bank

struct FootballQuizGame: View {
    @Environment(\.dismiss) private var dismiss
    @State private var questions: [QTrivia] = []
    @State private var index = 0
    @State private var score = 0
    @State private var options: [String] = []
    @State private var chosen: Int?
    @State private var over = false
    @FocusState private var focusedOption: Int?

    private let total = 10
    private let bestKey = "quiz"

    var body: some View {
        VStack(alignment: .leading, spacing: px(24)) {
            if over {
                GameResultView(score: score, total: total, bestKey: bestKey) { start() }
            } else if index < questions.count {
                let q = questions[index]
                GameRoundHeader(text: "السؤال \(index + 1) من \(total) · النتيجة \(score)", bestKey: bestKey)
                Text(QuizDB.shared.cats.first { $0.id == q.cat }?.ar ?? "").font(.system(size: px(22), weight: .bold)).foregroundStyle(Theme.yellow)
                Text(q.q).font(.system(size: px(44), weight: .heavy)).fixedSize(horizontal: false, vertical: true)
                if !q.hint.isEmpty && chosen != nil {
                    Label(q.hint, systemImage: "lightbulb.fill").font(.system(size: px(22))).foregroundStyle(QuizStyle.blue)
                }
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: px(20)) {
                    ForEach(options.indices, id: \.self) { i in
                        GameAnswerButton(index: i, mark: mark(i), action: { choose(i) }) {
                            Text(options[i]).font(.system(size: px(26), weight: .bold)).lineLimit(2).minimumScaleFactor(0.8)
                        }
                        .focused($focusedOption, equals: i)
                    }
                }
                .gameAnswerKeys(count: options.count, enabled: chosen == nil) { choose($0) }
                if let chosen {
                    Text(chosen == correctIndex ? "إجابة صحيحة! ✓" : "الإجابة الصحيحة: \(q.a)")
                        .font(.system(size: px(26), weight: .bold))
                        .foregroundStyle(chosen == correctIndex ? QuizStyle.green : QuizStyle.bad)
                }
            }
        }
        .frame(maxWidth: px(1500), alignment: .leading)
        .onAppear { if questions.isEmpty { start() } }
        .gameBusCommands { cmd in
            switch cmd {
            case .answer(let i): choose(i)
            case .up, .down, .left, .right: focusedOption = gridMove(focusedOption, cmd, count: options.count)
            case .select: if let f = focusedOption { choose(f) }
            case .back: dismiss()
            case .replay: start()
            }
        }
    }

    private var correctIndex: Int {
        guard index < questions.count else { return -1 }
        return options.firstIndex(of: questions[index].a) ?? -1
    }

    private func mark(_ i: Int) -> AnswerMark {
        guard let chosen else { return .none }
        if i == correctIndex { return .correct }
        if i == chosen { return .wrong }
        return .dimmed
    }

    private func start() {
        questions = Array(QuizDB.shared.trivia.shuffled().prefix(total))
        index = 0; score = 0; chosen = nil; over = false
        nextOptions()
        focusedOption = 0
    }

    private func nextOptions() {
        guard index < questions.count else { return }
        let q = questions[index]
        options = ([q.a] + q.wrong).shuffled()
        chosen = nil
        focusedOption = 0
    }

    private func choose(_ i: Int) {
        guard !over, chosen == nil, options.indices.contains(i) else { return }
        chosen = i
        if i == correctIndex { score += 1 }
        let asked = index
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.4))
            guard asked == index, !over else { return }
            index += 1
            if index >= total {
                over = true
                GameBest.save(score, for: bestKey)
                QuizScores.add(Double(score))
            } else { nextOptions() }
        }
    }
}

// MARK: - Speed quiz (تحدي الدقيقة): 60 seconds, as many as you can

struct SpeedQuizGame: View {
    @Environment(\.dismiss) private var dismiss
    @State private var questions: [QTrivia] = []
    @State private var index = 0
    @State private var score = 0
    @State private var options: [String] = []
    @State private var chosen: Int?
    @State private var deadline = Date().addingTimeInterval(60)
    @State private var over = false
    @FocusState private var focusedOption: Int?

    private let bestKey = "speed"

    var body: some View {
        VStack(alignment: .leading, spacing: px(24)) {
            if over {
                Text("انتهى الوقت!").font(.system(size: px(52), weight: .black)).foregroundStyle(Theme.yellow)
                GameResultView(score: score, total: max(index, 1), bestKey: bestKey) { start() }
            } else if index < questions.count {
                HStack(spacing: px(26)) {
                    Text("النتيجة \(score)").font(.system(size: px(26), weight: .bold))
                    Spacer()
                    TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
                        let left = max(0, Int(deadline.timeIntervalSince(ctx.date).rounded(.up)))
                        Text("\(left) ث").font(.system(size: px(44), weight: .black)).monospacedDigit()
                            .foregroundStyle(left <= 10 ? QuizStyle.bad : .white)
                            .onChange(of: left == 0) { _, zero in if zero { finish() } }
                    }
                    Text(GameBest.label(for: bestKey)).font(.system(size: px(20))).foregroundStyle(.secondary)
                }
                let q = questions[index]
                Text(q.q).font(.system(size: px(40), weight: .heavy)).fixedSize(horizontal: false, vertical: true)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: px(20)) {
                    ForEach(options.indices, id: \.self) { i in
                        GameAnswerButton(index: i, mark: mark(i), action: { choose(i) }) {
                            Text(options[i]).font(.system(size: px(26), weight: .bold)).lineLimit(2).minimumScaleFactor(0.8)
                        }
                        .focused($focusedOption, equals: i)
                    }
                }
                .gameAnswerKeys(count: options.count, enabled: chosen == nil) { choose($0) }
            }
        }
        .frame(maxWidth: px(1500), alignment: .leading)
        .onAppear { if questions.isEmpty { start() } }
        .gameBusCommands { cmd in
            switch cmd {
            case .answer(let i): choose(i)
            case .up, .down, .left, .right: focusedOption = gridMove(focusedOption, cmd, count: options.count)
            case .select: if let f = focusedOption { choose(f) }
            case .back: dismiss()
            case .replay: start()
            }
        }
    }

    private var correctIndex: Int {
        guard index < questions.count else { return -1 }
        return options.firstIndex(of: questions[index].a) ?? -1
    }

    private func mark(_ i: Int) -> AnswerMark {
        guard let chosen else { return .none }
        if i == correctIndex { return .correct }
        if i == chosen { return .wrong }
        return .dimmed
    }

    private func start() {
        questions = QuizDB.shared.trivia.shuffled()
        index = 0; score = 0; chosen = nil; over = false
        deadline = Date().addingTimeInterval(60)
        nextOptions()
    }

    private func nextOptions() {
        guard index < questions.count else { return }
        let q = questions[index]
        options = ([q.a] + q.wrong).shuffled()
        chosen = nil
        focusedOption = 0
    }

    private func choose(_ i: Int) {
        guard !over, chosen == nil, options.indices.contains(i) else { return }
        chosen = i
        if i == correctIndex { score += 1 }
        let asked = index
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.9))
            guard asked == index, !over else { return }
            index += 1
            if index >= questions.count { finish() } else { nextOptions() }
        }
    }

    private func finish() {
        guard !over else { return }
        over = true
        GameBest.save(score, for: bestKey)
        QuizScores.add(Double(score))
    }
}

// MARK: - Penalties (ركلات الترجيح): 5 kicks, pick a corner

struct PenaltiesGame: View {
    @Environment(\.dismiss) private var dismiss
    @State private var kick = 0
    @State private var goals = 0
    @State private var playerZone: Int?
    @State private var keeperZone: Int?
    @State private var over = false
    @FocusState private var focusedZone: Int?

    private let total = 5
    private let bestKey = "pen"
    private let zones = ["أعلى اليسار", "أعلى الوسط", "أعلى اليمين", "أسفل اليسار", "أسفل الوسط", "أسفل اليمين"]

    var body: some View {
        VStack(alignment: .leading, spacing: px(24)) {
            if over {
                GameResultView(score: goals, total: total, bestKey: bestKey) { start() }
            } else {
                GameRoundHeader(text: "الركلة \(kick + 1) من \(total) · الأهداف \(goals)", bestKey: bestKey)
                Text("اختر زاوية التسديد قبل أن يتحرك الحارس.").font(.system(size: px(26), weight: .semibold))
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: px(20)), count: 3), spacing: px(20)) {
                    ForEach(zones.indices, id: \.self) { i in
                        GameAnswerButton(index: i, mark: mark(i), action: { shoot(i) }) {
                            Text(zones[i]).font(.system(size: px(26), weight: .bold))
                        }
                        .focused($focusedZone, equals: i)
                    }
                }
                .gameAnswerKeys(count: 4, enabled: playerZone == nil) { shoot($0) }
                .onKeyPress(KeyEquivalent("5")) { guard playerZone == nil else { return .ignored }; shoot(4); return .handled }
                .onKeyPress(KeyEquivalent("6")) { guard playerZone == nil else { return .ignored }; shoot(5); return .handled }
                if let playerZone, let keeperZone {
                    HStack(spacing: px(30)) {
                        Label("تسديدتك: \(zones[playerZone])", systemImage: "soccerball")
                        Label("الحارس قفز إلى: \(zones[keeperZone])", systemImage: "person.fill")
                        Text(playerZone == keeperZone ? "تصدى لها الحارس!" : "هدف! ⚽")
                            .font(.system(size: px(32), weight: .black))
                            .foregroundStyle(playerZone == keeperZone ? QuizStyle.bad : QuizStyle.green)
                    }
                    .font(.system(size: px(24)))
                }
            }
        }
        .frame(maxWidth: px(1500), alignment: .leading)
        .onAppear { if playerZone == nil && kick == 0 && !over { focusedZone = 0 } }
        .gameBusCommands { cmd in
            switch cmd {
            case .answer(let i): shoot(i)
            case .up, .down, .left, .right: focusedZone = gridMove3(focusedZone, cmd)
            case .select: if let f = focusedZone { shoot(f) }
            case .back: dismiss()
            case .replay: start()
            }
        }
    }

    private func gridMove3(_ current: Int?, _ direction: GameControlBus.Command) -> Int {
        let cur = current ?? 0
        switch direction {
        case .up: return max(0, cur - 3)
        case .down: return min(zones.count - 1, cur + 3)
        case .left: return max(0, cur - 1)
        case .right: return min(zones.count - 1, cur + 1)
        default: return cur
        }
    }

    private func mark(_ i: Int) -> AnswerMark {
        guard let playerZone, let keeperZone else { return .none }
        if i == playerZone && playerZone != keeperZone { return .correct }
        if i == playerZone { return .wrong }
        if i == keeperZone { return .dimmed }
        return .dimmed
    }

    private func start() {
        kick = 0; goals = 0; playerZone = nil; keeperZone = nil; over = false
        focusedZone = 0
    }

    private func shoot(_ zone: Int) {
        guard !over, playerZone == nil, zones.indices.contains(zone) else { return }
        playerZone = zone
        keeperZone = Int.random(in: 0..<zones.count)
        if zone != keeperZone { goals += 1 }
        let kicked = kick
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.8))
            guard kicked == kick, !over else { return }
            kick += 1
            if kick >= total {
                over = true
                GameBest.save(goals, for: bestKey)
                QuizScores.add(Double(goals))
            } else {
                playerZone = nil; keeperZone = nil
                focusedZone = 0
            }
        }
    }
}

// MARK: - Champion year (بطل أي سنة؟)

struct ChampionYearGame: View {
    @Environment(\.dismiss) private var dismiss
    @State private var entries: [FootballPhase6Data.Champion] = []
    @State private var askYear: [Bool] = []
    @State private var index = 0
    @State private var score = 0
    @State private var options: [String] = []
    @State private var optionYears: [Int] = []
    @State private var optionClubs: [String] = []
    @State private var chosen: Int?
    @State private var over = false
    @FocusState private var focusedOption: Int?

    private let total = 8
    private let bestKey = "champyear"

    var body: some View {
        VStack(alignment: .leading, spacing: px(24)) {
            if over {
                GameResultView(score: score, total: total, bestKey: bestKey) { start() }
            } else if index < entries.count {
                let e = entries[index]
                GameRoundHeader(text: "الجولة \(index + 1) من \(total) · النتيجة \(score)", bestKey: bestKey)
                HStack(spacing: px(20)) {
                    ClubCrest(key: e.club, size: px(90))
                    Text(askYear[index]
                         ? "في أي سنة فاز \(QuizDB.shared.clubName(e.club)) بـ\(e.competition)؟"
                         : "من بطل \(e.competition) عام \(e.year)؟")
                    .font(.system(size: px(40), weight: .heavy)).fixedSize(horizontal: false, vertical: true)
                }
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: px(20)) {
                    ForEach(options.indices, id: \.self) { i in
                        GameAnswerButton(index: i, mark: mark(i), action: { choose(i) }) {
                            HStack(spacing: px(12)) {
                                if !askYear[index] { ClubCrest(key: optionClubs[i], size: px(56)) }
                                Text(options[i]).font(.system(size: px(28), weight: .bold))
                            }
                        }
                        .focused($focusedOption, equals: i)
                    }
                }
                .gameAnswerKeys(count: options.count, enabled: chosen == nil) { choose($0) }
                if let chosen {
                    Text(chosen == correctIndex ? "إجابة صحيحة! ✓" : "الإجابة الصحيحة: \(options[correctIndex])")
                        .font(.system(size: px(26), weight: .bold))
                        .foregroundStyle(chosen == correctIndex ? QuizStyle.green : QuizStyle.bad)
                }
            }
        }
        .frame(maxWidth: px(1500), alignment: .leading)
        .onAppear { if entries.isEmpty { start() } }
        .gameBusCommands { cmd in
            switch cmd {
            case .answer(let i): choose(i)
            case .up, .down, .left, .right: focusedOption = gridMove(focusedOption, cmd, count: options.count)
            case .select: if let f = focusedOption { choose(f) }
            case .back: dismiss()
            case .replay: start()
            }
        }
    }

    private var correctIndex: Int {
        guard index < entries.count else { return -1 }
        let e = entries[index]
        if askYear[index] { return optionYears.firstIndex(of: e.year) ?? -1 }
        return optionClubs.firstIndex(of: e.club) ?? -1
    }

    private func mark(_ i: Int) -> AnswerMark {
        guard let chosen else { return .none }
        if i == correctIndex { return .correct }
        if i == chosen { return .wrong }
        return .dimmed
    }

    private func start() {
        entries = Array(FootballPhase6Data.champions.shuffled().prefix(total))
        askYear = entries.map { _ in Bool.random() }
        index = 0; score = 0; chosen = nil; over = false
        nextOptions()
    }

    private func nextOptions() {
        guard index < entries.count else { return }
        let e = entries[index]
        if askYear[index] {
            var years = Set([e.year])
            for d in [1, -1, 2, -2, 3, 5, -3] {
                if years.count >= 4 { break }
                let y = e.year + d
                if y >= 2000 && y <= 2025 { years.insert(y) }
            }
            optionYears = Array(years).shuffled()
            optionClubs = []
            options = optionYears.map { String($0) }
        } else {
            var clubs = Set([e.club])
            let same = FootballPhase6Data.champions.filter { $0.competition == e.competition }.map(\.club)
            for c in same.shuffled() where clubs.count < 4 { clubs.insert(c) }
            optionClubs = Array(clubs).shuffled()
            optionYears = []
            options = optionClubs.map { QuizDB.shared.clubName($0) }
        }
        chosen = nil
        focusedOption = 0
    }

    private func choose(_ i: Int) {
        guard !over, chosen == nil, options.indices.contains(i) else { return }
        chosen = i
        if i == correctIndex { score += 1 }
        let asked = index
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.4))
            guard asked == index, !over else { return }
            index += 1
            if index >= total {
                over = true
                GameBest.save(score, for: bestKey)
                QuizScores.add(Double(score))
            } else { nextOptions() }
        }
    }
}

// MARK: - Top scorer (هداف الموسم)

struct TopScorerGame: View {
    @Environment(\.dismiss) private var dismiss
    @State private var entries: [FootballPhase6Data.TopScorer] = []
    @State private var index = 0
    @State private var score = 0
    @State private var options: [QPlayer] = []
    @State private var chosen: Int?
    @State private var over = false
    @FocusState private var focusedOption: Int?

    private let total = 8
    private let bestKey = "topscorer"

    var body: some View {
        VStack(alignment: .leading, spacing: px(24)) {
            if over {
                GameResultView(score: score, total: total, bestKey: bestKey) { start() }
            } else if index < entries.count {
                let e = entries[index]
                GameRoundHeader(text: "الجولة \(index + 1) من \(total) · النتيجة \(score)", bestKey: bestKey)
                Text("من سجل \(e.goals) هدفًا في \(e.league) موسم \(e.season)؟")
                    .font(.system(size: px(40), weight: .heavy)).fixedSize(horizontal: false, vertical: true)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: px(20)) {
                    ForEach(options.indices, id: \.self) { i in
                        let p = options[i]
                        GameAnswerButton(index: i, mark: mark(i), action: { choose(i) }) {
                            HStack(spacing: px(14)) {
                                PlayerPhoto(player: p, size: px(64))
                                Text(p.name).font(.system(size: px(26), weight: .bold)).lineLimit(2).minimumScaleFactor(0.8)
                            }
                        }
                        .focused($focusedOption, equals: i)
                    }
                }
                .gameAnswerKeys(count: options.count, enabled: chosen == nil) { choose($0) }
                if let chosen {
                    let p = QuizDB.shared.byID[entries[index].player]
                    Text(chosen == correctIndex ? "إجابة صحيحة! ✓" : "الإجابة الصحيحة: \(p?.name ?? "") (\(entries[index].goals) هدفًا)")
                        .font(.system(size: px(26), weight: .bold))
                        .foregroundStyle(chosen == correctIndex ? QuizStyle.green : QuizStyle.bad)
                }
            }
        }
        .frame(maxWidth: px(1500), alignment: .leading)
        .onAppear { if entries.isEmpty { start() } }
        .gameBusCommands { cmd in
            switch cmd {
            case .answer(let i): choose(i)
            case .up, .down, .left, .right: focusedOption = gridMove(focusedOption, cmd, count: options.count)
            case .select: if let f = focusedOption { choose(f) }
            case .back: dismiss()
            case .replay: start()
            }
        }
    }

    private var correctIndex: Int {
        guard index < entries.count else { return -1 }
        return options.firstIndex { $0.id == entries[index].player } ?? -1
    }

    private func mark(_ i: Int) -> AnswerMark {
        guard let chosen else { return .none }
        if i == correctIndex { return .correct }
        if i == chosen { return .wrong }
        return .dimmed
    }

    private func start() {
        entries = Array(FootballPhase6Data.topScorers.shuffled().prefix(total))
        index = 0; score = 0; chosen = nil; over = false
        nextOptions()
    }

    private func nextOptions() {
        guard index < entries.count else { return }
        let e = entries[index]
        var ids = [e.player]
        let sameLeague = Array(Set(FootballPhase6Data.topScorers.filter { $0.league == e.league }.map(\.player))).shuffled()
        let anyLeague = Array(Set(FootballPhase6Data.topScorers.map(\.player))).shuffled()
        for id in sameLeague + anyLeague where ids.count < 4 && !ids.contains(id) { ids.append(id) }
        ids.shuffle()
        options = ids.compactMap { QuizDB.shared.byID[$0] }
        chosen = nil
        focusedOption = 0
    }

    private func choose(_ i: Int) {
        guard !over, chosen == nil, options.indices.contains(i) else { return }
        chosen = i
        if i == correctIndex { score += 1 }
        let asked = index
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.4))
            guard asked == index, !over else { return }
            index += 1
            if index >= total {
                over = true
                GameBest.save(score, for: bestKey)
                QuizScores.add(Double(score))
            } else { nextOptions() }
        }
    }
}

// MARK: - Guess the player from the photo (خمّن اللاعب من الصورة)

struct GuessPhotoGame: View {
    @Environment(\.dismiss) private var dismiss
    @State private var players: [QPlayer] = []
    @State private var index = 0
    @State private var score = 0
    @State private var misses = 0
    @State private var blur: CGFloat = 30
    @State private var lastWrong: String?
    @State private var revealed = false
    @State private var over = false

    private let total = 5
    private let bestKey = "photo"

    var body: some View {
        VStack(alignment: .leading, spacing: px(24)) {
            if over {
                GameResultView(score: score, total: total * 3, bestKey: bestKey) { start() }
            } else if index < players.count {
                let p = players[index]
                GameRoundHeader(text: "اللاعب \(index + 1) من \(total) · النتيجة \(score)", bestKey: bestKey)
                Text("من هذا اللاعب؟ الصورة تتوضح مع كل محاولة.")
                    .font(.system(size: px(26), weight: .semibold))
                HStack(alignment: .top, spacing: px(40)) {
                    RemoteImage(url: p.photo, width: px(380), height: px(460), fit: true, placeholder: "person.fill")
                        .blur(radius: revealed ? 0 : blur)
                        .clipShape(RoundedRectangle(cornerRadius: px(24)))
                        .animation(.easeOut(duration: 0.5), value: blur)
                    VStack(alignment: .leading, spacing: px(16)) {
                        Text("\(p.nation) · \(p.positionArabic)").font(.system(size: px(24), weight: .bold)).foregroundStyle(Theme.yellow)
                        if revealed {
                            ResultBanner(title: "اللاعب هو \(p.name)", detail: "٣ نقاط من أول محاولة، ٢ من الثانية، ١ من الثالثة", good: score > 0)
                            Button(index == players.count - 1 ? "النتيجة" : "اللاعب التالي") { next() }
                        } else {
                            if misses == 1 {
                                Text("تلميح: \(NameMatcher.initials(p))").font(.system(size: px(24), weight: .semibold)).foregroundStyle(QuizStyle.blue)
                            } else if misses == 2 {
                                Text("تلميح: يلعب في \(QuizDB.shared.clubName(p.clubs.last ?? ""))").font(.system(size: px(24), weight: .semibold)).foregroundStyle(QuizStyle.blue)
                            }
                            AnswerBox(pool: QuizDB.shared.players) { guess($0) }
                            if let lastWrong { Text("«\(lastWrong)» ليس هو").foregroundStyle(QuizStyle.bad) }
                            Text("المحاولة \(misses + 1) من ٣").font(.system(size: px(20))).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: px(760), alignment: .leading)
                }
            }
        }
        .frame(maxWidth: px(1500), alignment: .leading)
        .onAppear { if players.isEmpty { start() } }
        .gameBusCommands { cmd in
            if cmd == .back { dismiss() }
            if cmd == .replay { start() }
        }
    }

    private func start() {
        let pool = QuizDB.shared.players.filter { $0.tier <= 2 && $0.img != nil }
        players = Array(pool.shuffled().prefix(total))
        index = 0; score = 0; misses = 0; blur = 30; lastWrong = nil; revealed = false; over = false
    }

    private func guess(_ g: QPlayer) {
        let p = players[index]
        guard !revealed else { return }
        if g.id == p.id {
            score += (misses == 0 ? 3 : misses == 1 ? 2 : 1)
            revealed = true
            lastWrong = nil
        } else {
            misses += 1
            lastWrong = g.name
            blur = max(0, blur - 12)
            if misses >= 3 { revealed = true }
        }
    }

    private func next() {
        index += 1
        misses = 0; blur = 30; lastWrong = nil; revealed = false
        if index >= players.count {
            over = true
            GameBest.save(score, for: bestKey)
            QuizScores.add(Double(score))
        }
    }
}

// MARK: - Position XI (لاعب المركز): who played this position in a famous match

struct PositionXIGame: View {
    @Environment(\.dismiss) private var dismiss
    @State private var xis: [QXI] = []
    @State private var slots: [Int] = []
    @State private var index = 0
    @State private var score = 0
    @State private var options: [QPlayer] = []
    @State private var chosen: Int?
    @State private var over = false
    @FocusState private var focusedOption: Int?

    private let total = 5
    private let bestKey = "posxi"

    var body: some View {
        VStack(alignment: .leading, spacing: px(24)) {
            if over {
                GameResultView(score: score, total: total, bestKey: bestKey) { start() }
            } else if index < xis.count {
                let xi = xis[index]
                let slot = slots[index]
                let target = QuizDB.shared.byID[xi.playerIDs[slot]]
                GameRoundHeader(text: "الجولة \(index + 1) من \(total) · النتيجة \(score)", bestKey: bestKey)
                HStack(spacing: px(16)) {
                    ClubCrest(key: xi.team, size: px(90))
                    VStack(alignment: .leading) {
                        Text(xi.match).font(.system(size: px(30), weight: .heavy))
                        Text("\(xi.comp) \(String(xi.year)) — من لعب في مركز \(target?.positionArabic ?? "")؟")
                            .font(.system(size: px(24))).foregroundStyle(.secondary)
                    }
                }
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: px(20)) {
                    ForEach(options.indices, id: \.self) { i in
                        let p = options[i]
                        GameAnswerButton(index: i, mark: mark(i), action: { choose(i) }) {
                            HStack(spacing: px(14)) {
                                PlayerPhoto(player: p, size: px(64))
                                Text(p.name).font(.system(size: px(26), weight: .bold)).lineLimit(2).minimumScaleFactor(0.8)
                            }
                        }
                        .focused($focusedOption, equals: i)
                    }
                }
                .gameAnswerKeys(count: options.count, enabled: chosen == nil) { choose($0) }
                if let chosen, let target {
                    Text(chosen == correctIndex ? "إجابة صحيحة! ✓" : "الإجابة الصحيحة: \(target.name)")
                        .font(.system(size: px(26), weight: .bold))
                        .foregroundStyle(chosen == correctIndex ? QuizStyle.green : QuizStyle.bad)
                }
            }
        }
        .frame(maxWidth: px(1500), alignment: .leading)
        .onAppear { if xis.isEmpty { start() } }
        .gameBusCommands { cmd in
            switch cmd {
            case .answer(let i): choose(i)
            case .up, .down, .left, .right: focusedOption = gridMove(focusedOption, cmd, count: options.count)
            case .select: if let f = focusedOption { choose(f) }
            case .back: dismiss()
            case .replay: start()
            }
        }
    }

    private var correctIndex: Int {
        guard index < xis.count else { return -1 }
        let xi = xis[index]
        return options.firstIndex { $0.id == xi.playerIDs[slots[index]] } ?? -1
    }

    private func mark(_ i: Int) -> AnswerMark {
        guard let chosen else { return .none }
        if i == correctIndex { return .correct }
        if i == chosen { return .wrong }
        return .dimmed
    }

    private func start() {
        xis = Array(QuizDB.shared.xis.shuffled().prefix(total))
        slots = xis.map { Int.random(in: 0..<$0.playerIDs.count) }
        index = 0; score = 0; chosen = nil; over = false
        nextOptions()
    }

    private func nextOptions() {
        guard index < xis.count else { return }
        let xi = xis[index]
        let targetID = xi.playerIDs[slots[index]]
        let others = xi.playerIDs.filter { $0 != targetID }.shuffled()
        var ids = [targetID]
        for id in others where ids.count < 4 && !ids.contains(id) { ids.append(id) }
        ids.shuffle()
        options = ids.compactMap { QuizDB.shared.byID[$0] }
        chosen = nil
        focusedOption = 0
    }

    private func choose(_ i: Int) {
        guard !over, chosen == nil, options.indices.contains(i) else { return }
        chosen = i
        if i == correctIndex { score += 1 }
        let asked = index
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.4))
            guard asked == index, !over else { return }
            index += 1
            if index >= total {
                over = true
                GameBest.save(score, for: bestKey)
                QuizScores.add(Double(score))
            } else { nextOptions() }
        }
    }
}

// MARK: - Nationality (جنسية اللاعب)

struct NationGame: View {
    @Environment(\.dismiss) private var dismiss
    @State private var players: [QPlayer] = []
    @State private var index = 0
    @State private var score = 0
    @State private var options: [(code: String, name: String)] = []
    @State private var chosen: Int?
    @State private var over = false
    @FocusState private var focusedOption: Int?

    private let total = 5
    private let bestKey = "nation"

    var body: some View {
        VStack(alignment: .leading, spacing: px(24)) {
            if over {
                GameResultView(score: score, total: total, bestKey: bestKey) { start() }
            } else if index < players.count {
                let p = players[index]
                GameRoundHeader(text: "الجولة \(index + 1) من \(total) · النتيجة \(score)", bestKey: bestKey)
                HStack(spacing: px(20)) {
                    PlayerPhoto(player: p, size: px(150))
                    Text("ما جنسية \(p.name)؟").font(.system(size: px(40), weight: .heavy)).fixedSize(horizontal: false, vertical: true)
                }
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: px(20)) {
                    ForEach(options.indices, id: \.self) { i in
                        GameAnswerButton(index: i, mark: mark(i), action: { choose(i) }) {
                            HStack(spacing: px(14)) {
                                FlagImage(code: options[i].code, width: px(64))
                                Text(options[i].name).font(.system(size: px(26), weight: .bold))
                            }
                        }
                        .focused($focusedOption, equals: i)
                    }
                }
                .gameAnswerKeys(count: options.count, enabled: chosen == nil) { choose($0) }
                if let chosen {
                    Text(chosen == correctIndex ? "إجابة صحيحة! ✓" : "الإجابة الصحيحة: \(Nations.arabic(players[index].nat))")
                        .font(.system(size: px(26), weight: .bold))
                        .foregroundStyle(chosen == correctIndex ? QuizStyle.green : QuizStyle.bad)
                }
            }
        }
        .frame(maxWidth: px(1500), alignment: .leading)
        .onAppear { if players.isEmpty { start() } }
        .gameBusCommands { cmd in
            switch cmd {
            case .answer(let i): choose(i)
            case .up, .down, .left, .right: focusedOption = gridMove(focusedOption, cmd, count: options.count)
            case .select: if let f = focusedOption { choose(f) }
            case .back: dismiss()
            case .replay: start()
            }
        }
    }

    private var correctIndex: Int {
        guard index < players.count else { return -1 }
        return options.firstIndex { $0.code == players[index].nat } ?? -1
    }

    private func mark(_ i: Int) -> AnswerMark {
        guard let chosen else { return .none }
        if i == correctIndex { return .correct }
        if i == chosen { return .wrong }
        return .dimmed
    }

    private func start() {
        players = Array(QuizDB.shared.players.shuffled().prefix(total))
        index = 0; score = 0; chosen = nil; over = false
        nextOptions()
    }

    private func nextOptions() {
        guard index < players.count else { return }
        let p = players[index]
        var codes = Set([p.nat])
        let allCodes = Array(Set(QuizDB.shared.players.map(\.nat))).shuffled()
        for c in allCodes where codes.count < 4 { codes.insert(c) }
        options = codes.map { (code: $0, name: Nations.arabic($0)) }.shuffled()
        chosen = nil
        focusedOption = 0
    }

    private func choose(_ i: Int) {
        guard !over, chosen == nil, options.indices.contains(i) else { return }
        chosen = i
        if i == correctIndex { score += 1 }
        let asked = index
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.4))
            guard asked == index, !over else { return }
            index += 1
            if index >= total {
                over = true
                GameBest.save(score, for: bestKey)
                QuizScores.add(Double(score))
            } else { nextOptions() }
        }
    }
}
