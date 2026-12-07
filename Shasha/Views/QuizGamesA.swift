import SwiftUI

// MARK: - The Grid (الشبكة)

struct TheGridGame: View {
    @State private var level: QuizLevel?
    @State private var rows: [Criterion] = []
    @State private var cols: [Criterion] = []
    @State private var answers: [Int: QPlayer] = [:]
    @State private var selected: Int?
    @State private var wrong: Int?
    @State private var revealed = false
    @State private var offset = 0

    private var db: QuizDB { .shared }
    private var points: Double { Double(answers.count) * (level?.multiplier ?? 1) }

    var body: some View {
        if let level {
            HStack(alignment: .top, spacing: px(46)) {
                board
                VStack(alignment: .leading, spacing: px(18)) {
                    GameStatusBar(score: "الصحيح \(answers.count) / ٩ · \(points.formatted()) نقطة")
                    Text("مستوى \(level.arabic)").font(.system(size: px(22), weight: .bold))
                    if revealed {
                        ResultBanner(title: answers.count == 9 ? "كاملة! 🔥" : "انتهت الجولة", detail: "جمعت \(points.formatted()) نقطة — الخانات الفارغة فيها إجابات صحيحة")
                    } else if let s = selected {
                        Text("\(rows[s / 3].label) + \(cols[s % 3].label)").font(.system(size: px(22))).foregroundStyle(Theme.yellow)
                        AnswerBox(pool: db.players) { p in guess(p, cell: s) }
                        if wrong == s { Text("لا، هذا اللاعب لا يجمع الشرطين (أو استخدمته من قبل)").foregroundStyle(QuizStyle.bad) }
                    } else {
                        Text("اختر خانة، واكتب اسم لاعب يجمع شرط الصف وشرط العمود. كل لاعب مرة واحدة فقط.")
                            .font(.system(size: px(21))).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    HStack(spacing: px(20)) {
                        if !revealed { Button("استسلم وأظهر الحلول") { finish() } }
                        Button("لغز جديد") { offset += 1; start(level) }
                        Button("غيّر المستوى") { self.level = nil }
                    }
                }
                .frame(maxWidth: px(760), alignment: .leading)
            }
        } else {
            VStack(alignment: .leading, spacing: px(30)) {
                RulesCard(rules: [("كيف تلعب", "كل خانة لها شرطان: الذي فوقها والذي بجانبها. اكتب اسم لاعب يجمع الشرطين — بالعربية أو الإنجليزية أو بصوتك."),
                                  ("المحاولات", "محاولات مفتوحة. لو وقفت، استسلم وتشوف إجابات للخانات الفاضية."),
                                  ("النقاط", "كل خانة بنقطة، والمجموع يتضرب في المستوى.")])
                LevelPicker(levels: QuizLevel.allCases, blurbs: [.easy: "أشهر الأندية، ولكل خانة إجابات كثيرة", .medium: "أندية وجنسيات", .hard: "أي نادي وأي شرط"]) { start($0) }
            }
        }
    }

    private var board: some View {
        VStack(spacing: px(12)) {
            HStack(spacing: px(12)) {
                Color.clear.frame(width: px(190), height: px(110))
                ForEach(cols) { c in CriterionBadge(criterion: c).frame(width: px(210), height: px(110)) }
            }
            ForEach(0..<rows.count, id: \.self) { r in
                HStack(spacing: px(12)) {
                    CriterionBadge(criterion: rows[r]).frame(width: px(190), height: px(150))
                    ForEach(0..<3, id: \.self) { c in cell(r * 3 + c) }
                }
            }
        }
    }

    private func cell(_ i: Int) -> some View {
        let answer = answers[i]
        let solutions = revealed && answer == nil ? rows[i / 3].answers(cols[i % 3]).sorted { $0.tier < $1.tier } : []
        return Button { if !revealed { selected = i; wrong = nil } } label: {
            VStack(spacing: px(4)) {
                if let p = answer ?? solutions.first {
                    PlayerPhoto(player: p, size: px(84))
                    Text(p.name).font(.system(size: px(17), weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
                    if answer == nil && solutions.count > 1 { Text("+\(solutions.count - 1) غيره").font(.system(size: px(13))).foregroundStyle(.secondary) }
                } else {
                    Image(systemName: "plus").font(.system(size: px(36), weight: .bold)).foregroundStyle(.secondary)
                }
            }
            .frame(width: px(210), height: px(150))
            .background(answer != nil ? QuizStyle.green.opacity(0.3) : Color.white.opacity(revealed ? 0.12 : 0.05))
            .overlay(RoundedRectangle(cornerRadius: px(14)).stroke(answer != nil ? QuizStyle.green : wrong == i ? QuizStyle.bad : (selected == i ? Theme.yellow : .clear), lineWidth: px(5)))
            .clipShape(RoundedRectangle(cornerRadius: px(14)))
        }
        .buttonStyle(.plain)
    }

    private func start(_ l: QuizLevel) {
        var rng = Daily.rng("grid\(l.rawValue)", offset: offset)
        (rows, cols) = PuzzleMaker.grid(level: l, rng: &rng)
        answers = [:]; selected = nil; wrong = nil; revealed = false
        level = l
    }

    private func guess(_ p: QPlayer, cell: Int) {
        if rows[cell / 3].test(p) && cols[cell % 3].test(p) && !answers.values.contains(p) {
            answers[cell] = p; wrong = nil
            selected = (0..<9).first { answers[$0] == nil }
            if answers.count == 9 { finish() }
        } else { wrong = cell }
    }
    private func finish() { if !revealed { revealed = true; selected = nil; QuizScores.add(points) } }
}

// MARK: - Top 10 (توب ١٠)

struct Top10Game: View {
    @State private var level: QuizLevel?
    @State private var list: QTop10?
    @State private var found: Set<Int> = []
    @State private var mistakes = 0
    @State private var lastWrong: String?
    @State private var over = false
    @State private var offset = 0

    private var maxMistakes: Int { level == .hard ? 3 : 5 }
    private var points: Double { Double(found.count) * (level == .hard ? 1.5 : 1) }

    var body: some View {
        if let level, let list {
            HStack(alignment: .top, spacing: px(50)) {
                VStack(alignment: .leading, spacing: px(8)) {
                    Text(list.title).font(.system(size: px(30), weight: .heavy))
                    Text(list.note).font(.system(size: px(18))).foregroundStyle(.secondary)
                    ScrollView {
                        VStack(spacing: px(8)) { ForEach(list.items.indices, id: \.self) { slot($0, list.items[$0]) } }
                    }
                    .frame(maxHeight: px(720))
                }
                .frame(width: px(780))
                VStack(alignment: .leading, spacing: px(18)) {
                    GameStatusBar(score: "\(found.count) / \(list.items.count) · \(points.formatted()) نقطة", lives: (maxMistakes - mistakes, maxMistakes))
                    if over {
                        ResultBanner(title: found.count == list.items.count ? "القائمة كاملة! 🔥" : "انتهت المحاولات", detail: "جمعت \(points.formatted()) نقطة", good: found.count >= list.items.count / 2)
                    } else if list.kind == "club" {
                        ClubAnswerBox { guess($0) }
                    } else {
                        AnswerBox(pool: QuizDB.shared.players) { guess($0.id) }
                    }
                    if let lastWrong, !over { Text("«\(lastWrong)» ليس في القائمة").foregroundStyle(QuizStyle.bad) }
                    HStack(spacing: px(20)) {
                        if !over { Button("توقف وشاهد القائمة") { finish() } }
                        Button("قائمة أخرى") { offset += 1; start(level) }
                        Button("غيّر المستوى") { self.level = nil }
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: px(30)) {
                RulesCard(rules: [("كيف تلعب", "أمامك قائمة فيها ١٠ أسماء (وأحيانًا أكثر عند التعادل). اكتب أي اسم منها، وإن كان صحيحًا يظهر في مكانه."),
                                  ("المستويات", "سهل: الحروف الأولى من كل اسم ظاهرة و٥ أخطاء. صعب: من دون حروف و٣ أخطاء، والعلم بجانب كل خانة."),
                                  ("النقاط", "نقطة لكل اسم، ×١ في السهل و×١٫٥ في الصعب.")])
                LevelPicker(levels: [.easy, .hard], blurbs: [.easy: "الحروف الأولى من كل اسم ظاهرة، و٥ أخطاء", .hard: "من دون حروف، و٣ أخطاء"]) { start($0) }
            }
        }
    }

    private func slot(_ i: Int, _ item: QTop10.Item) -> some View {
        let db = QuizDB.shared
        let shown = found.contains(i) || over
        let player = list?.kind == "player" ? db.byID[item.id] : nil
        let name = player?.name ?? db.clubName(item.id)
        return HStack(spacing: px(14)) {
            Text("\(i + 1)").font(.system(size: px(22), weight: .heavy)).monospacedDigit().frame(width: px(40))
            if let player {
                PlayerPhoto(player: player, size: px(50), hidden: !shown)
                if level == .hard && !shown { FlagImage(code: player.nat, width: px(40)) }
            } else if shown { ClubCrest(key: item.id, size: px(50)) } else { Image(systemName: "shield").frame(width: px(50)).foregroundStyle(.secondary) }
            Text(shown ? name : (level == .easy ? hint(name) : "؟")).font(.system(size: px(22), weight: shown ? .bold : .regular))
                .foregroundStyle(found.contains(i) ? .white : shown ? QuizStyle.bad : .secondary)
            Spacer()
            if shown && !item.v.isEmpty { Text(item.v).font(.system(size: px(20), weight: .heavy)).foregroundStyle(Theme.yellow) }
        }
        .padding(.horizontal, px(16)).frame(height: px(66))
        .background(found.contains(i) ? QuizStyle.green.opacity(0.25) : Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: px(12)))
    }

    private func hint(_ name: String) -> String {
        name.split(separator: " ").map { w in String(w.prefix(w.hasPrefix("ال") ? 3 : 1)) + String(repeating: "ـ", count: max(1, w.count - 2)) }.joined(separator: " ")
    }

    private func start(_ l: QuizLevel) {
        var rng = Daily.rng("top10", offset: offset)
        list = QuizDB.shared.top10.randomElement(using: &rng)
        found = []; mistakes = 0; lastWrong = nil; over = false; level = l
    }

    private func guess(_ id: String) {
        guard let list, !over else { return }
        if let i = list.items.firstIndex(where: { $0.id == id }) {
            found.insert(i); lastWrong = nil
            if found.count == list.items.count { finish() }
        } else {
            mistakes += 1
            lastWrong = QuizDB.shared.byID[id]?.name ?? QuizDB.shared.clubName(id)
            if mistakes >= maxMistakes { finish() }
        }
    }
    private func finish() { if !over { over = true; QuizScores.add(points) } }
}

// MARK: - Career path (مسيرة لاعب)

struct CareerPathGame: View {
    @State private var players: [QPlayer] = []
    @State private var index = 0
    @State private var misses = 0
    @State private var results: [Double] = []
    @State private var lastWrong: String?
    @State private var showAnswer = false
    @State private var offset = 0

    var body: some View {
        VStack(alignment: .leading, spacing: px(26)) {
            GameStatusBar(score: "اللاعب \(min(index + 1, 5)) من ٥ · \(results.reduce(0, +).formatted()) / ٥")
            if index < players.count {
                let p = players[index]
                Text(["سهل جدًا", "سهل", "متوسط", "صعب", "صعب جدًا"][index]).font(.system(size: px(22), weight: .bold)).foregroundStyle(Theme.yellow)
                careerStrip(p)
                if showAnswer {
                    HStack(spacing: px(20)) {
                        PlayerPhoto(player: p, size: px(130))
                        VStack(alignment: .leading) {
                            ResultBanner(title: results.last ?? 0 > 0 ? "صحيح! \(p.name)" : "اللاعب هو \(p.name)", detail: "\(p.nation) · \(p.positionArabic)", good: results.last ?? 0 > 0)
                            Button(index == players.count - 1 ? "النتيجة" : "اللاعب التالي") { next() }
                        }
                    }
                } else {
                    if misses == 1 {
                        Text("تلميح: \(NameMatcher.initials(p)) · \(p.nation)").font(.system(size: px(24), weight: .semibold)).foregroundStyle(QuizStyle.blue)
                    }
                    AnswerBox(pool: QuizDB.shared.players) { guess($0) }
                    if let lastWrong { Text("«\(lastWrong)» خطأ").foregroundStyle(QuizStyle.bad) }
                }
            } else if !players.isEmpty {
                ResultBanner(title: "النتيجة: \(results.reduce(0, +).formatted()) من ٥", detail: "عُد غدًا لخمسة لاعبين جدد", good: results.reduce(0, +) >= 2.5)
                Button("خمسة لاعبين آخرين") { offset += 1; start() }
            }
        }
        .onAppear { if players.isEmpty { start() } }
    }

    private func careerStrip(_ p: QPlayer) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: px(12)) {
                ForEach(Array(p.career.enumerated()), id: \.offset) { i, c in
                    if i > 0 { Image(systemName: "arrow.left").font(.system(size: px(26), weight: .bold)).foregroundStyle(.secondary) }
                    VStack(spacing: px(8)) {
                        ClubCrest(key: c, size: px(110))
                        Text(showAnswer ? QuizDB.shared.clubName(c) : " ").font(.system(size: px(17)))
                    }
                    .padding(px(16)).background(Color.white.opacity(0.92), in: RoundedRectangle(cornerRadius: px(20)))
                    .foregroundStyle(Theme.ink)
                }
            }
            .padding(.vertical, px(10))
        }
        .environment(\.layoutDirection, .rightToLeft)
    }

    private func start() {
        var rng = Daily.rng("career", offset: offset)
        let pool = QuizDB.shared.players.filter { $0.hasFullCareer && $0.career.count >= 3 }
        let t1 = pool.filter { $0.tier == 1 }.shuffled(using: &rng), t2 = pool.filter { $0.tier == 2 }.shuffled(using: &rng)
        let t3 = pool.filter { $0.tier == 3 }.shuffled(using: &rng)
        players = Array(t1.prefix(2)) + Array(t2.prefix(2)) + Array((t3.isEmpty ? t2.dropFirst(2) : t3[...]).prefix(1))
        index = 0; misses = 0; results = []; showAnswer = false; lastWrong = nil
    }
    private func guess(_ g: QPlayer) {
        let p = players[index]
        // Two players can share a career (same clubs in the same order): both count.
        if g.id == p.id || g.career == p.career {
            results.append(misses == 0 ? 1 : 0.5); showAnswer = true; lastWrong = nil
        } else {
            misses += 1; lastWrong = g.name
            if misses >= 2 { results.append(0); showAnswer = true }
        }
    }
    private func next() {
        index += 1; misses = 0; showAnswer = false; lastWrong = nil
        if index == players.count { QuizScores.add(results.reduce(0, +)) }
    }
}

// MARK: - Pitch layout shared by the two line-up games

struct PitchView<Cell: View>: View {
    let formation: String
    let cell: (Int) -> Cell

    init(formation: String, @ViewBuilder cell: @escaping (Int) -> Cell) {
        self.formation = formation
        self.cell = cell
    }

    private var rows: [Range<Int>] {
        let lines = [1] + formation.split(separator: "-").compactMap { Int($0) }
        var start = 0
        var out: [Range<Int>] = []
        for n in lines { out.append(start..<(start + n)); start += n }
        return out
    }

    var body: some View {
        VStack(spacing: px(14)) {
            ForEach(Array(rows.enumerated().reversed()), id: \.offset) { _, r in
                HStack(spacing: px(16)) { ForEach(Array(r), id: \.self) { cell($0) } }
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(px(24))
        .background(
            ZStack {
                LinearGradient(colors: [Color(red: 0.10, green: 0.45, blue: 0.22), Color(red: 0.07, green: 0.36, blue: 0.18)], startPoint: .top, endPoint: .bottom)
                Circle().stroke(.white.opacity(0.25), lineWidth: 3).frame(width: px(200))
                Rectangle().fill(.white.opacity(0.25)).frame(height: 3)
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: px(24)))
        .environment(\.layoutDirection, .leftToRight)
    }
}

// MARK: - Whose XI? (تشكيلة من؟)

struct WhoseXIGame: View {
    @State private var xis: [QXI] = []
    @State private var index = 0
    @State private var misses = 0
    @State private var wrongClubs: [String] = []
    @State private var solved: Bool?
    @State private var results: [Int] = []
    @State private var offset = 0

    var body: some View {
        HStack(alignment: .top, spacing: px(46)) {
            if index < xis.count {
                let xi = xis[index]
                PitchView(formation: xi.formation) { i in
                    let p = QuizDB.shared.byID[xi.playerIDs[i]]
                    VStack(spacing: px(4)) {
                        if solved != nil, let p { PlayerPhoto(player: p, size: px(64)) } else { FlagImage(code: p?.nat ?? "", width: px(70)) }
                        Text(solved != nil ? (p?.name ?? "") : (p.map { Nations.arabic($0.nat) } ?? "")).font(.system(size: px(14), weight: .semibold)).lineLimit(1)
                    }
                    .frame(width: px(118))
                }
                .frame(width: px(820))
                VStack(alignment: .leading, spacing: px(18)) {
                    GameStatusBar(score: "الفريق \(index + 1) من \(xis.count) · \(results.reduce(0, +)) نقطة", lives: (3 - misses, 3))
                    Text("١١ علمًا في الملعب: من الفريق؟").font(.system(size: px(26), weight: .bold))
                    if misses >= 1 || solved != nil { Text("السنة: \(String(xi.year))").font(.system(size: px(24), weight: .semibold)).foregroundStyle(QuizStyle.blue) }
                    if misses >= 2 || solved != nil { Text("المباراة: \(xi.match) — \(xi.comp)").font(.system(size: px(22))).foregroundStyle(QuizStyle.blue) }
                    if let solved {
                        HStack(spacing: px(16)) {
                            ClubCrest(key: xi.team, size: px(90))
                            ResultBanner(title: solved ? "صحيح! \(QuizDB.shared.clubName(xi.team))" : "الفريق: \(QuizDB.shared.clubName(xi.team))", detail: "", good: solved)
                        }
                        Button(index == xis.count - 1 ? "النتيجة" : "الفريق التالي") { next() }
                    } else {
                        ClubAnswerBox { guess($0) }
                        if !wrongClubs.isEmpty { Text("ليس: " + wrongClubs.map { QuizDB.shared.clubName($0) }.joined(separator: "، ")).foregroundStyle(QuizStyle.bad) }
                    }
                }
            } else if !xis.isEmpty {
                VStack(alignment: .leading, spacing: px(20)) {
                    ResultBanner(title: "النتيجة: \(results.reduce(0, +)) من \(xis.count * 3)", detail: "٣ نقاط من دون مساعدة، ٢ بعد السنة، ١ بعد المباراة")
                    Button("٣ فرق أخرى") { offset += 1; start() }
                }
            }
        }
        .onAppear { if xis.isEmpty { start() } }
    }

    private func start() {
        var rng = Daily.rng("whosexi", offset: offset)
        xis = Array(QuizDB.shared.xis.shuffled(using: &rng).prefix(3))
        index = 0; misses = 0; wrongClubs = []; solved = nil; results = []
    }
    private func guess(_ club: String) {
        let xi = xis[index]
        if club == xi.team { solved = true; results.append(3 - misses) }
        else {
            misses += 1; wrongClubs.append(club)
            if misses >= 3 { solved = false; results.append(0) }
        }
    }
    private func next() {
        index += 1; misses = 0; wrongClubs = []; solved = nil
        if index == xis.count { QuizScores.add(Double(results.reduce(0, +))) }
    }
}

// MARK: - Name the XI (سمّ الـXI)

struct NameXIGame: View {
    @State private var xi: QXI?
    @State private var found: Set<String> = []
    @State private var lastWrong: String?
    @State private var over = false
    @State private var offset = 0

    var body: some View {
        if let xi {
            HStack(alignment: .top, spacing: px(46)) {
                PitchView(formation: xi.formation) { i in
                    let id = xi.playerIDs[i]
                    let p = QuizDB.shared.byID[id]
                    let shown = found.contains(id) || over
                    VStack(spacing: px(4)) {
                        PlayerPhoto(player: p, size: px(64), hidden: !shown)
                        Text(shown ? (p?.name ?? "") : (p?.positionArabic ?? "")).font(.system(size: px(14), weight: .bold)).lineLimit(1)
                            .foregroundStyle(found.contains(id) ? .white : shown ? QuizStyle.bad : .white.opacity(0.7))
                        if !shown, let p { FlagImage(code: p.nat, width: px(30)) }
                    }
                    .frame(width: px(118))
                }
                .frame(width: px(820))
                VStack(alignment: .leading, spacing: px(18)) {
                    GameStatusBar(score: "\(found.count) / ١١")
                    HStack(spacing: px(16)) {
                        ClubCrest(key: xi.team, size: px(80))
                        VStack(alignment: .leading) {
                            Text(xi.match).font(.system(size: px(26), weight: .heavy))
                            Text("\(xi.comp) \(String(xi.year)) — اذكر الـ١١ الذين بدأوا").font(.system(size: px(19))).foregroundStyle(.secondary)
                        }
                    }
                    if over {
                        ResultBanner(title: found.count == 11 ? "ذكرت التشكيلة كاملة! 🔥" : "عرفت \(found.count) من ١١", detail: "", good: found.count >= 6)
                    } else {
                        AnswerBox(pool: QuizDB.shared.players) { guess($0) }
                        if let lastWrong { Text("«\(lastWrong)» لم يبدأ هذه المباراة").foregroundStyle(QuizStyle.bad) }
                    }
                    HStack(spacing: px(20)) {
                        if !over { Button("استسلم") { finish() } }
                        Button("مباراة أخرى") { offset += 1; start() }
                    }
                }
            }
        } else {
            Color.clear.onAppear { start() }
        }
    }

    private func start() {
        var rng = Daily.rng("namexi", offset: offset)
        xi = QuizDB.shared.xis.randomElement(using: &rng)
        found = []; lastWrong = nil; over = false
    }
    private func guess(_ p: QPlayer) {
        guard let xi else { return }
        if xi.playerIDs.contains(p.id) { found.insert(p.id); lastWrong = nil; if found.count == 11 { finish() } }
        else { lastWrong = p.name }
    }
    private func finish() { if !over { over = true; QuizScores.add(Double(found.count)) } }
}
