import SwiftUI

// MARK: - Who fits? (من يجمعهم؟) — 3 conditions, 15 seconds, 5 questions

struct WhoFitsGame: View {
    @State private var questions: [[Criterion]] = []
    @State private var index = 0
    @State private var deadline = Date()
    @State private var answer: QPlayer?
    @State private var timedOut = false
    @State private var lastWrong: String?
    @State private var score = 0
    @State private var offset = 0

    private let seconds = 15.0

    var body: some View {
        VStack(alignment: .leading, spacing: px(26)) {
            GameStatusBar(score: "السؤال \(min(index + 1, 5)) من ٥ · \(score) نقطة")
            if index < questions.count {
                let q = questions[index]
                HStack(spacing: px(20)) {
                    ForEach(Array(q.enumerated()), id: \.offset) { i, c in
                        if i > 0 { Image(systemName: "plus").font(.system(size: px(34), weight: .heavy)).foregroundStyle(.secondary) }
                        CriterionBadge(criterion: c, size: px(80))
                            .frame(width: px(250), height: px(170))
                            .background(QuizStyle.card, in: RoundedRectangle(cornerRadius: px(22)))
                    }
                    Spacer()
                    if answer == nil && !timedOut {
                        TimelineView(.periodic(from: .now, by: 0.2)) { ctx in
                            let left = max(0, deadline.timeIntervalSince(ctx.date))
                            Text("\(Int(left.rounded(.up)))").font(.system(size: px(80), weight: .black)).monospacedDigit()
                                .foregroundStyle(left < 5 ? QuizStyle.bad : .white)
                                .onChange(of: left == 0) { _, zero in if zero { timedOut = true } }
                        }
                    }
                }
                if let answer {
                    HStack(spacing: px(16)) {
                        PlayerPhoto(player: answer, size: px(110))
                        ResultBanner(title: "صحيح! \(answer.name)", detail: "+١ نقطة")
                    }
                    Button(index == 4 ? "النتيجة" : "السؤال التالي") { next() }
                } else if timedOut {
                    let sample = q[0].answers(q[1], q[2]).sorted { $0.tier < $1.tier }.prefix(4)
                    Text("انتهى الوقت! من الإجابات:").font(.system(size: px(24), weight: .bold)).foregroundStyle(QuizStyle.bad)
                    HStack(spacing: px(16)) {
                        ForEach(Array(sample)) { p in VStack { PlayerPhoto(player: p, size: px(80)); Text(p.name).font(.system(size: px(16))) } }
                    }
                    Button(index == 4 ? "النتيجة" : "السؤال التالي") { next() }
                } else {
                    Text("اذكر لاعبًا يجمع الشروط الثلاثة").font(.system(size: px(24), weight: .semibold))
                    AnswerBox(pool: QuizDB.shared.players) { guess($0, q) }
                    if let lastWrong { Text("«\(lastWrong)» لا يجمعها").foregroundStyle(QuizStyle.bad) }
                }
            } else if !questions.isEmpty {
                ResultBanner(title: "النتيجة: \(score) من ٥", detail: "", good: score >= 3)
                Button("٥ أسئلة جديدة") { offset += 1; start() }
            }
        }
        .onAppear { if questions.isEmpty { start() } }
    }

    private func start() {
        var rng = Daily.rng("fits", offset: offset)
        var qs: [[Criterion]] = []
        while qs.count < 5 { let q = PuzzleMaker.fits(rng: &rng); if !qs.contains(q) { qs.append(q) } }
        questions = qs; index = 0; score = 0; reset()
    }
    private func reset() { answer = nil; timedOut = false; lastWrong = nil; deadline = Date().addingTimeInterval(seconds) }
    private func guess(_ p: QPlayer, _ q: [Criterion]) {
        guard !timedOut else { return }
        if q.allSatisfy({ $0.test(p) }) { answer = p; score += 1 } else { lastWrong = p.name }
    }
    private func next() {
        index += 1; reset()
        if index == questions.count { QuizScores.add(Double(score)) }
    }
}

// MARK: - The Draw (القرعة) — 16 players, 4 groups of 4

struct DrawGame: View {
    @State private var groups: [(Criterion, [QPlayer])] = []
    @State private var tiles: [QPlayer] = []
    @State private var picked: Set<String> = []
    @State private var solved: [Int] = []
    @State private var mistakes = 0
    @State private var message: String?
    @State private var offset = 0

    private var over: Bool { solved.count == 4 || mistakes >= 4 }
    private let colors: [Color] = [Theme.yellow, QuizStyle.green, QuizStyle.blue, Color(red: 0.75, green: 0.5, blue: 0.95)]

    var body: some View {
        HStack(alignment: .top, spacing: px(40)) {
            VStack(spacing: px(12)) {
                ForEach(solved, id: \.self) { g in
                    HStack(spacing: px(14)) {
                        CriterionBadge(criterion: groups[g].0, size: px(44)).frame(width: px(200))
                        ForEach(groups[g].1) { p in PlayerPhoto(player: p, size: px(60)) }
                        Text(groups[g].1.map(\.name).joined(separator: " · ")).font(.system(size: px(16))).lineLimit(2)
                    }
                    .padding(px(12)).frame(width: px(1000), alignment: .leading)
                    .background(colors[g].opacity(0.35), in: RoundedRectangle(cornerRadius: px(16)))
                }
                let rest = tiles.filter { p in !solved.contains { groups[$0].1.contains(p) } }
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(px(240)), spacing: px(14)), count: 4), spacing: px(14)) {
                    ForEach(rest) { p in tile(p) }
                }
                .frame(width: px(1000))
            }
            VStack(alignment: .leading, spacing: px(18)) {
                GameStatusBar(score: "\(solved.count) / ٤ مجموعات", lives: (4 - mistakes, 4))
                Text("قسّم اللاعبين الـ١٦ إلى ٤ مجموعات، كل ٤ يجمعهم نادٍ أو جنسية.").font(.system(size: px(20))).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let message { Text(message).font(.system(size: px(22), weight: .bold)).foregroundStyle(QuizStyle.bad) }
                if over {
                    ResultBanner(title: mistakes < 4 ? "القرعة كاملة! 🔥" : "انتهت الجولة", detail: "المجموعات كلها ظاهرة فوق", good: mistakes < 4)
                    Button("قرعة جديدة") { offset += 1; start() }
                } else {
                    Button("تأكيد المجموعة (\(picked.count)/٤)") { check() }.disabled(picked.count != 4)
                    Button("مسح الاختيار") { picked = [] }
                    Button("استسلم") { solved += (0..<4).filter { !solved.contains($0) }; mistakes = 4 }
                }
            }
        }
        .onAppear { if groups.isEmpty { start() } }
    }

    private func tile(_ p: QPlayer) -> some View {
        Button {
            if picked.contains(p.id) { picked.remove(p.id) } else if picked.count < 4 { picked.insert(p.id) }
        } label: {
            VStack(spacing: px(6)) {
                PlayerPhoto(player: p, size: px(90))
                Text(p.name).font(.system(size: px(17), weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(width: px(240), height: px(170))
            .background(picked.contains(p.id) ? Theme.yellow.opacity(0.45) : QuizStyle.card)
        }
        .cardButtonStyle()
    }

    private func start() {
        var rng = Daily.rng("draw", offset: offset)
        groups = PuzzleMaker.draw(rng: &rng)
        tiles = groups.flatMap(\.1).shuffled(using: &rng)
        picked = []; solved = []; mistakes = 0; message = nil
    }
    private func check() {
        let sel = tiles.filter { picked.contains($0.id) }
        if let g = groups.indices.first(where: { i in sel.allSatisfy { groups[i].1.contains($0) } }) {
            solved.append(g); message = nil
        } else {
            mistakes += 1
            let best = groups.map { g in sel.filter { g.1.contains($0) }.count }.max() ?? 0
            message = best == 3 ? "قريب! ٣ منهم صحيحة" : "خطأ"
            if mistakes >= 4 { solved = solved + (0..<4).filter { !solved.contains($0) } }
        }
        picked = []
    }
}

// MARK: - Regulars (العشرة) — name 10 players who played next to him

struct RegularsGame: View {
    @State private var item: QRegular?
    @State private var found: [QPlayer] = []
    @State private var mistakes = 0
    @State private var lastWrong: String?
    @State private var over = false
    @State private var offset = 0

    var body: some View {
        if let item, let star = QuizDB.shared.byID[item.player] {
            HStack(alignment: .top, spacing: px(46)) {
                VStack(alignment: .leading, spacing: px(16)) {
                    HStack(spacing: px(20)) {
                        PlayerPhoto(player: star, size: px(150))
                        VStack(alignment: .leading, spacing: px(8)) {
                            Text(star.name).font(.system(size: px(40), weight: .black))
                            HStack { ClubCrest(key: item.club, size: px(44)); Text("مع \(QuizDB.shared.clubName(item.club))").font(.system(size: px(22))) }
                            Text("اذكر ١٠ لاعبين لعبوا بجانبه في \(QuizDB.shared.clubName(item.club))").font(.system(size: px(20))).foregroundStyle(.secondary)
                        }
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(px(150)), spacing: px(12)), count: 5), spacing: px(12)) {
                        ForEach(0..<10, id: \.self) { i in
                            VStack(spacing: px(4)) {
                                PlayerPhoto(player: i < found.count ? found[i] : nil, size: px(80), hidden: i >= found.count)
                                Text(i < found.count ? found[i].name : "\(i + 1)").font(.system(size: px(15), weight: .bold)).lineLimit(1)
                            }
                            .frame(width: px(150), height: px(140))
                            .background(i < found.count ? QuizStyle.green.opacity(0.25) : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: px(14)))
                        }
                    }
                    if over && found.count < 10 {
                        let rest = item.mateIDs.compactMap { QuizDB.shared.byID[$0] }.filter { !found.contains($0) }.prefix(10)
                        Text("ممن فاتك: " + rest.map(\.name).joined(separator: "، ")).font(.system(size: px(18))).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(width: px(900))
                VStack(alignment: .leading, spacing: px(18)) {
                    GameStatusBar(score: "\(found.count) / ١٠", lives: (3 - mistakes, 3))
                    if over {
                        ResultBanner(title: found.count >= 10 ? "العشرة كاملة! 🔥" : "عرفت \(found.count)", detail: "", good: found.count >= 6)
                        Button("لاعب آخر") { offset += 1; start() }
                    } else {
                        AnswerBox(pool: QuizDB.shared.players.filter { $0.id != star.id && !found.contains($0) }) { guess($0) }
                        if let lastWrong { Text("«\(lastWrong)» ليس منهم").foregroundStyle(QuizStyle.bad) }
                        Button("استسلم") { finish() }
                    }
                }
            }
        } else {
            Color.clear.onAppear { start() }
        }
    }

    private func start() {
        var rng = Daily.rng("regulars", offset: offset)
        item = QuizDB.shared.regulars.randomElement(using: &rng)
        found = []; mistakes = 0; lastWrong = nil; over = false
    }
    private func guess(_ p: QPlayer) {
        guard let item else { return }
        if item.mateIDs.contains(p.id) { found.append(p); lastWrong = nil; if found.count >= 10 { finish() } }
        else { mistakes += 1; lastWrong = p.name; if mistakes >= 3 { finish() } }
    }
    private func finish() { if !over { over = true; QuizScores.add(Double(found.count)) } }
}

// MARK: - Rank six (رتّب الستة) — order 6 by a number in 5 tries

struct RankSixGame: View {
    @State private var set: QRank?
    @State private var items: [QRank.Item] = []
    @State private var order: [QRank.Item] = []
    @State private var selected: Int?
    @State private var attempts = 0
    @State private var checked: [Bool] = []
    @State private var solved = false
    @State private var offset = 0

    private var correct: [QRank.Item] {
        (set?.asc ?? false) ? items.sorted { $0.v < $1.v } : items.sorted { $0.v > $1.v }
    }
    private var over: Bool { solved || attempts >= 5 }

    var body: some View {
        HStack(alignment: .top, spacing: px(46)) {
            VStack(alignment: .leading, spacing: px(10)) {
                if let set {
                    Text(set.title).font(.system(size: px(28), weight: .heavy))
                    Text(set.note + ((set.asc ?? false) ? " · الأول = الأقدم/الأصغر" : " · الأول = الأكثر")).font(.system(size: px(18))).foregroundStyle(.secondary)
                }
                ForEach(order.indices, id: \.self) { i in row(i) }
            }
            .frame(width: px(820))
            VStack(alignment: .leading, spacing: px(18)) {
                GameStatusBar(score: "المحاولة \(min(attempts + 1, 5)) من ٥")
                Text("اختر سطرًا، وحرّكه للأعلى أو للأسفل، ثم اضغط «تحقق». الأخضر في مكانه الصحيح.")
                    .font(.system(size: px(20))).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if over {
                    ResultBanner(title: solved ? "مرتبة صحيحة! 🔥" : "انتهت المحاولات", detail: solved ? "+\(6 - attempts) نقاط" : "الترتيب الصح ظاهر", good: solved)
                    Button("قائمة أخرى") { offset += 1; start() }
                } else {
                    HStack(spacing: px(16)) {
                        Button { move(-1) } label: { Label("للأعلى", systemImage: "arrow.up") }.disabled(selected == nil)
                        Button { move(1) } label: { Label("للأسفل", systemImage: "arrow.down") }.disabled(selected == nil)
                    }
                    Button("تحقق") { check() }
                }
            }
        }
        .onAppear { if set == nil { start() } }
    }

    private func row(_ i: Int) -> some View {
        let item = order[i]
        let db = QuizDB.shared
        let isPlayer = set?.kind == "player"
        let ok = i < checked.count ? checked[i] : nil
        return Button { if !over { selected = selected == i ? nil : i } } label: {
            HStack(spacing: px(14)) {
                Text("\(i + 1)").font(.system(size: px(24), weight: .black)).frame(width: px(40))
                if isPlayer { PlayerPhoto(player: db.byID[item.id], size: px(56)) } else { ClubCrest(key: item.id, size: px(56)) }
                Text(isPlayer ? (db.byID[item.id]?.name ?? item.id) : db.clubName(item.id)).font(.system(size: px(22), weight: .bold))
                Spacer()
                if over { Text("\(item.v) \(set?.unit ?? "")").font(.system(size: px(20), weight: .heavy)).foregroundStyle(Theme.yellow) }
            }
            .padding(.horizontal, px(16)).frame(height: px(80))
            .background(ok == true ? QuizStyle.green.opacity(0.4) : ok == false ? QuizStyle.bad.opacity(0.25) : QuizStyle.card)
            .overlay(RoundedRectangle(cornerRadius: px(14)).stroke(selected == i ? Theme.yellow : .clear, lineWidth: px(4)))
            .clipShape(RoundedRectangle(cornerRadius: px(14)))
        }
        .buttonStyle(.plain)
    }

    private func start() {
        var rng = Daily.rng("rank6", offset: offset)
        guard let s = QuizDB.shared.ranks.randomElement(using: &rng) else { return }
        set = s
        items = Array(s.items.shuffled(using: &rng).prefix(6))
        order = items.shuffled(using: &rng)
        if order == correct { order.reverse() }
        attempts = 0; checked = []; solved = false; selected = nil
    }
    private func move(_ d: Int) {
        guard let s = selected, order.indices.contains(s + d) else { return }
        order.swapAt(s, s + d); selected = s + d; checked = []
    }
    private func check() {
        attempts += 1
        checked = order.indices.map { order[$0].v == correct[$0].v }
        if checked.allSatisfy({ $0 }) { solved = true; QuizScores.add(Double(6 - attempts)) }
        else if attempts >= 5 { order = correct; checked = Array(repeating: true, count: 6) }
        selected = nil
    }
}

// MARK: - Connections (الخلية) — a player lights every cell he fits; touching cells multiply the points

struct HexGame: View {
    @State private var board: [Criterion] = []
    @State private var turns: [(QPlayer, Set<Int>, Int)] = []
    @State private var offset = 0
    private let maxTurns = 5

    private var lit: [Int: Int] {   // cell -> turn that lit it last
        var m: [Int: Int] = [:]
        for (t, turn) in turns.enumerated() { for c in turn.1 { m[c] = t } }
        return m
    }
    private var total: Int { turns.map(\.2).reduce(0, +) }
    private let palette: [Color] = [Theme.yellow, QuizStyle.green, QuizStyle.blue, Color(red: 0.95, green: 0.55, blue: 0.3), Color(red: 0.75, green: 0.5, blue: 0.95)]

    var body: some View {
        HStack(alignment: .top, spacing: px(40)) {
            hexBoard.frame(width: px(900), height: px(780))
            VStack(alignment: .leading, spacing: px(16)) {
                GameStatusBar(score: "اللاعب \(min(turns.count + 1, maxTurns)) من \(maxTurns) · \(total) نقطة")
                Text("كل لاعب يضيء الخانات التي تنطبق عليه. الخانات المتجاورة تضاعف النقاط: ١ ← ٢ ← ٤ ← ٨…")
                    .font(.system(size: px(20))).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                ForEach(Array(turns.enumerated()), id: \.offset) { t, turn in
                    HStack(spacing: px(10)) {
                        Circle().fill(palette[t % palette.count]).frame(width: px(18))
                        PlayerPhoto(player: turn.0, size: px(44))
                        Text(turn.0.name).font(.system(size: px(19), weight: .bold))
                        Text("\(turn.1.count) خانات · +\(turn.2)").font(.system(size: px(18))).foregroundStyle(.secondary)
                    }
                }
                if turns.count < maxTurns {
                    AnswerBox(pool: QuizDB.shared.players.filter { p in !turns.contains { $0.0 == p } }) { play($0) }
                } else {
                    ResultBanner(title: "المجموع: \(total) نقطة", detail: "", good: total >= 20)
                    Button("خلية جديدة") { offset += 1; start() }
                }
            }
        }
        .onAppear { if board.isEmpty { start() } }
    }

    private var hexBoard: some View {
        let size = px(92)
        return ZStack {
            ForEach(board.indices, id: \.self) { i in
                let cell = PuzzleMaker.hexCells[i]
                let x = size * sqrt(3) * (CGFloat(cell.q) + CGFloat(cell.r) / 2)
                let y = size * 1.5 * CGFloat(cell.r)
                let turn = lit[i]
                ZStack {
                    Hexagon().fill(turn.map { palette[$0 % palette.count].opacity(0.85) } ?? QuizStyle.card)
                    Hexagon().stroke(Color.white.opacity(0.15), lineWidth: 2)
                    CriterionBadge(criterion: board[i], size: px(40)).padding(px(16)).foregroundStyle(turn == nil ? .white : Theme.ink)
                }
                .frame(width: size * sqrt(3), height: size * 2)
                .offset(x: x, y: y)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private func start() {
        var rng = Daily.rng("hex", offset: offset)
        board = PuzzleMaker.hexBoard(rng: &rng)
        turns = []
    }

    private func play(_ p: QPlayer) {
        let cells = Set(board.indices.filter { board[$0].test(p) })
        // Points: each group of touching cells is worth 2^(size-1).
        var seen = Set<Int>(), points = 0
        for c in cells where !seen.contains(c) {
            var stack = [c], group = 0
            seen.insert(c)
            while let x = stack.popLast() {
                group += 1
                for n in PuzzleMaker.hexNeighbours(x) where cells.contains(n) && !seen.contains(n) { seen.insert(n); stack.append(n) }
            }
            points += 1 << (group - 1)
        }
        turns.append((p, cells, points))
        if turns.count == maxTurns { QuizScores.add(Double(total) / 4) }
    }
}

struct Hexagon: Shape {
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY), r = min(rect.width / sqrt(3), rect.height / 2)
        var p = Path()
        for i in 0..<6 {
            let a = CGFloat.pi / 3 * CGFloat(i) - .pi / 2
            let pt = CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a))
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }
}
