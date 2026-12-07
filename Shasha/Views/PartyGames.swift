import SwiftUI

// MARK: - Shared: teams, helpers, question deck

enum Helper: String, CaseIterable, Identifiable {
    case double, reduce, block, call, two, change, choices, bomb, hint
    var id: String { rawValue }
    var title: String {
        ["double": "ضاعفها", "reduce": "تخفيف", "block": "الحظر", "call": "اتصال بصديق", "two": "إجابتين",
         "change": "تغيير السؤال", "choices": "اختيارات", "bomb": "القنبلة", "hint": "التلميح"][rawValue]!
    }
    var icon: String {
        ["double": "multiply.circle.fill", "reduce": "arrow.down.square.fill", "block": "nosign", "call": "phone.fill",
         "two": "text.bubble.fill", "change": "arrow.triangle.2.circlepath", "choices": "list.bullet",
         "bomb": "flame.fill", "hint": "lightbulb.fill"][rawValue]!
    }
    var detail: String {
        switch self {
        case .double: return "قبل اختيار السؤال: إن كانت إجابتكم صحيحة تُحسب النقاط مضاعفة."
        case .reduce: return "قبل اختيار المربع: مربع متوسط أو صعب تنخفض صعوبته درجة."
        case .block: return "داخل السؤال: تمنعون الفريق الثاني من الإجابة."
        case .call: return "اتصلوا بأي شخص، ومعكم دقيقة واحدة."
        case .two: return "قدّموا إجابتين، وإن كانت إحداهما صحيحة تُحسب لكم."
        case .change: return "سؤال آخر من نفس التصنيف والصعوبة."
        case .choices: return "تظهر ٤ اختيارات وتختارون منها."
        case .bomb: return "السؤال ينتقل إلى الفريق الثاني: إن أجاب إجابة صحيحة أخذ النقاط، وإن أخطأ خسرها."
        case .hint: return "تلميح يقرّبكم من الجواب من دون أن يكشفه."
        }
    }
}

struct PartyTeam: Identifiable, Hashable {
    let id = UUID()
    var name: String
    var helpers: Set<Helper> = []
    var used: Set<Helper> = []
    var score = 0
    func has(_ h: Helper) -> Bool { helpers.contains(h) && !used.contains(h) }
}

let partyColors: [Color] = [Color(red: 0.2, green: 0.4, blue: 0.85), Color(red: 0.9, green: 0.45, blue: 0.15),
                            Color(red: 0.1, green: 0.7, blue: 0.7), Color(red: 0.6, green: 0.35, blue: 0.85)]

final class TriviaDeck {
    private var used = Set<String>()
    private let all = QuizDB.shared.trivia
    func draw(_ cat: String, _ level: Int, excluding: QTrivia? = nil) -> QTrivia? {
        var pool = all.filter { $0.cat == cat && $0.level == level && $0 != excluding }
        if pool.isEmpty { pool = all.filter { $0.cat == cat && $0 != excluding } }
        var fresh = pool.filter { !used.contains($0.q) }
        if fresh.isEmpty { pool.forEach { used.remove($0.q) }; fresh = pool }
        let q = fresh.randomElement()
        if let q { used.insert(q.q) }
        return q
    }
}

/// Team names + 3 helpers each + timer, before a party game starts.
struct PartySetup: View {
    let title: String
    let minTeams: Int
    let maxTeams: Int
    let helpers: [Helper]
    let onStart: ([PartyTeam], Int) -> Void

    @State private var teams: [PartyTeam] = [PartyTeam(name: "الصقور"), PartyTeam(name: "النمور")]
    @State private var timer = 60

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: px(24)) {
                Text("كل فريق يختار اسمه و٣ وسائل مساعدة").font(.system(size: px(26), weight: .bold))
                ForEach(teams.indices, id: \.self) { i in
                    VStack(alignment: .leading, spacing: px(12)) {
                        HStack(spacing: px(16)) {
                            Circle().fill(partyColors[i]).frame(width: px(26))
                            TextField("اسم الفريق", text: $teams[i].name).font(.system(size: px(26))).frame(maxWidth: px(420))
                            Text("\(teams[i].helpers.count) / ٣").foregroundStyle(teams[i].helpers.count == 3 ? QuizStyle.green : .secondary)
                            if teams.count > minTeams { Button("حذف") { teams.remove(at: i) } }
                        }
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: px(12)) {
                                ForEach(helpers) { h in
                                    let on = teams[i].helpers.contains(h)
                                    Button {
                                        if on { teams[i].helpers.remove(h) } else if teams[i].helpers.count < 3 { teams[i].helpers.insert(h) }
                                    } label: {
                                        Label(h.title, systemImage: h.icon).font(.system(size: px(19), weight: on ? .heavy : .regular))
                                    }
                                    .tint(on ? partyColors[i] : nil)
                                }
                            }.padding(.vertical, px(10))
                        }.scrollClipDisabled()
                    }
                    .padding(px(20)).background(QuizStyle.card, in: RoundedRectangle(cornerRadius: px(20)))
                }
                if teams.count < maxTeams {
                    Button("أضف فريق") { teams.append(PartyTeam(name: ["الفهود", "الذئاب"][teams.count - 2])) }
                }
                HStack(spacing: px(16)) {
                    Text("مؤقت السؤال:").font(.system(size: px(22)))
                    ForEach([0, 30, 60, 90], id: \.self) { s in
                        Button(s == 0 ? "بدون" : "\(s) ث") { timer = s }.tint(timer == s ? Theme.yellow : nil)
                    }
                }
                Text("الوسائل:").font(.system(size: px(20), weight: .bold))
                ForEach(helpers) { h in Text("• \(h.title): \(h.detail)").font(.system(size: px(17))).foregroundStyle(.secondary) }
                Button("ابدأ") { onStart(teams, timer) }
                    .font(.system(size: px(28), weight: .heavy))
                    .disabled(teams.contains { $0.name.trimmingCharacters(in: .whitespaces).isEmpty })
            }
        }
    }
}

/// The open question: helpers, timer, reveal, then who answered.
struct PartyQuestion: View {
    struct Outcome { var winner: Int?; var bombTarget: Int?; var blocked = false; var doubled = false }

    @State var question: QTrivia
    let levelText: String
    let teams: [PartyTeam]
    let current: Int
    let allowed: Set<Helper>          // helpers usable inside a question for the team on turn
    let timer: Int
    let replacement: (QTrivia) -> QTrivia?
    let onHelper: (Helper) -> Void
    let onDone: (Outcome) -> Void

    @State private var revealed = false
    @State private var showChoices = false
    @State private var showHint = false
    @State private var blocked = false
    @State private var bombTarget: Int?
    @State private var choosingBomb = false
    @State private var used: Set<Helper> = []
    @State private var deadline: Date?
    @State private var callDeadline: Date?
    @State private var choices: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: px(22)) {
            HStack {
                Text("\(QuizDB.shared.cats.first { $0.id == question.cat }?.ar ?? "") · \(levelText)")
                    .font(.system(size: px(22), weight: .bold)).foregroundStyle(Theme.yellow)
                Spacer()
                Text("الدور: \(teams[current].name)").font(.system(size: px(22), weight: .heavy)).foregroundStyle(partyColors[current])
                if let deadline { countdown(deadline, label: "") }
            }
            Text(question.q).font(.system(size: px(46), weight: .heavy)).fixedSize(horizontal: false, vertical: true)
            if showHint && !revealed { Label(question.hint, systemImage: "lightbulb.fill").font(.system(size: px(26))).foregroundStyle(QuizStyle.blue) }
            if showChoices && !revealed {
                HStack(spacing: px(20)) {
                    ForEach(choices, id: \.self) { c in
                        Text(c).font(.system(size: px(24), weight: .bold)).padding(px(18)).frame(minWidth: px(260))
                            .background(QuizStyle.card, in: RoundedRectangle(cornerRadius: px(14)))
                    }
                }
            }
            if let callDeadline { countdown(callDeadline, label: "اتصال بصديق: ") }
            if blocked { Text("🚫 الفرق الثانية محظورة من هذا السؤال").font(.system(size: px(20))).foregroundStyle(QuizStyle.bad) }
            if let bombTarget { Text("💣 السؤال لـ\(teams[bombTarget].name) وحده").font(.system(size: px(22), weight: .bold)).foregroundStyle(QuizStyle.bad) }

            if revealed {
                HStack(spacing: px(26)) {
                    if let img = QuizDB.shared.image(question.img) {
                        RemoteImage(url: img, width: px(170), height: px(170), fit: true, placeholder: "")
                            .background(Color.white.opacity(question.img.hasPrefix("c:") ? 0.9 : 0), in: RoundedRectangle(cornerRadius: px(20)))
                    }
                    VStack(alignment: .leading, spacing: px(6)) {
                        Text("الجواب").font(.system(size: px(20))).foregroundStyle(.secondary)
                        Text(question.a).font(.system(size: px(48), weight: .black)).foregroundStyle(QuizStyle.green)
                    }
                }
                Text(bombTarget != nil ? "\(teams[bombTarget!].name) أجاب إجابة صحيحة؟" : "من أجاب إجابة صحيحة؟").font(.system(size: px(24), weight: .bold))
                HStack(spacing: px(18)) {
                    if let t = bombTarget {
                        Button("صحيح ✓") { finish(winner: t) }.tint(QuizStyle.green)
                        Button("خطأ ✗") { finish(winner: nil) }.tint(QuizStyle.bad)
                    } else {
                        ForEach(teams.indices, id: \.self) { i in
                            if !(blocked && i != current) { Button(teams[i].name) { finish(winner: i) }.tint(partyColors[i]) }
                        }
                        Button("ولا أحد") { finish(winner: nil) }
                    }
                }
            } else {
                if choosingBomb {
                    HStack(spacing: px(16)) {
                        Text("على من ترمونها؟").font(.system(size: px(22)))
                        ForEach(teams.indices.filter { $0 != current }, id: \.self) { i in
                            Button(teams[i].name) { bombTarget = i; choosingBomb = false; use(.bomb) }.tint(partyColors[i])
                        }
                    }
                }
                let usable = allowed.subtracting(used)
                if !usable.isEmpty {
                    HStack(spacing: px(14)) {
                        Text("وسائل \(teams[current].name):").font(.system(size: px(19))).foregroundStyle(.secondary)
                        ForEach(Array(usable).sorted { $0.rawValue < $1.rawValue }) { h in
                            if !((h == .block && bombTarget != nil) || (h == .bomb && blocked)) {
                                Button { apply(h) } label: { Label(h.title, systemImage: h.icon).font(.system(size: px(19))) }
                            }
                        }
                    }
                }
                Button("اكشف الإجابة") { revealed = true }.font(.system(size: px(26), weight: .heavy))
            }
        }
        .padding(px(60))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            if timer > 0 { deadline = Date().addingTimeInterval(Double(timer)) }
            choices = ([question.a] + question.wrong).shuffled()
        }
    }

    private func countdown(_ end: Date, label: String) -> some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
            let left = max(0, Int(end.timeIntervalSince(ctx.date).rounded(.up)))
            Text("\(label)\(left) ث").font(.system(size: px(30), weight: .black)).monospacedDigit()
                .foregroundStyle(left <= 10 ? QuizStyle.bad : .white)
        }
    }

    private func use(_ h: Helper) { used.insert(h); onHelper(h) }

    private func apply(_ h: Helper) {
        switch h {
        case .block: blocked = true; use(h)
        case .call: callDeadline = Date().addingTimeInterval(60); use(h)
        case .two: use(h)
        case .change:
            if let q = replacement(question) {
                question = q; choices = ([q.a] + q.wrong).shuffled(); showHint = false
                if timer > 0 { deadline = Date().addingTimeInterval(Double(timer)) }
                use(h)
            }
        case .choices: showChoices = true; use(h)
        case .hint: showHint = true; use(h)
        case .bomb:
            let others = teams.indices.filter { $0 != current }
            if others.count == 1 { bombTarget = others[0]; use(h) } else { choosingBomb = true }
        case .double, .reduce: break
        }
    }

    private func finish(winner: Int?) { onDone(Outcome(winner: winner, bombTarget: bombTarget, blocked: blocked)) }
}

// MARK: - Question board (لوحة الأسئلة): 6 categories x 6 questions, two teams

struct QuestionBoardGame: View {
    private struct Cell: Hashable { let cat: String; let level: Int; var done = false; var winner: Int? }

    @State private var teams: [PartyTeam] = []
    @State private var timer = 60
    @State private var hideLevels = false
    @State private var cats: [String] = QuizDB.shared.cats.prefix(6).map(\.id)
    @State private var cells: [[Cell]] = []
    @State private var turn = 0
    @State private var doubleArmed = false
    @State private var open: (col: Int, row: Int, q: QTrivia)?
    @State private var deck = TriviaDeck()

    private func value(_ c: Cell) -> Int { [200, 400, 600][c.level - 1] }

    var body: some View {
        if teams.isEmpty {
            VStack(alignment: .leading, spacing: px(18)) {
                Text("اختاروا ٦ تصنيفات").font(.system(size: px(26), weight: .bold))
                HStack(spacing: px(12)) {
                    ForEach(QuizDB.shared.cats) { c in
                        let on = cats.contains(c.id)
                        Button(c.ar) {
                            if on { cats.removeAll { $0 == c.id } } else if cats.count < 6 { cats.append(c.id) }
                        }.tint(on ? Theme.yellow : nil)
                    }
                }
                Toggle("إخفاء صعوبة الأسئلة", isOn: $hideLevels).frame(maxWidth: px(520))
                PartySetup(title: "لوحة الأسئلة", minTeams: 2, maxTeams: 2,
                           helpers: [.double, .block, .call, .two, .change, .choices, .bomb, .hint]) { t, s in
                    guard cats.count == 6 else { return }
                    timer = s; build(); teams = t
                }
            }
        } else if let open {
            PartyQuestion(question: open.q, levelText: "\(value(cells[open.col][open.row])) نقطة", teams: teams, current: turn,
                          allowed: teams[turn].helpers.subtracting(teams[turn].used).subtracting([.double]), timer: timer,
                          replacement: { deck.draw($0.cat, $0.level, excluding: $0) },
                          onHelper: { teams[turn].used.insert($0) }) { resolve($0) }
        } else if cells.allSatisfy({ $0.allSatisfy(\.done) }) {
            finale
        } else {
            board
        }
    }

    private var scoreBar: some View {
        HStack(spacing: px(30)) {
            ForEach(teams.indices, id: \.self) { i in
                HStack(spacing: px(12)) {
                    if i == turn { Image(systemName: "arrowtriangle.left.fill").foregroundStyle(partyColors[i]) }
                    Text(teams[i].name).font(.system(size: px(28), weight: .heavy))
                    Text("\(teams[i].score)").font(.system(size: px(34), weight: .black)).monospacedDigit().foregroundStyle(Theme.yellow)
                    HStack(spacing: px(4)) {
                        ForEach(Array(teams[i].helpers).sorted { $0.rawValue < $1.rawValue }) { h in
                            Image(systemName: h.icon).opacity(teams[i].used.contains(h) ? 0.25 : 1)
                        }
                    }.font(.system(size: px(18)))
                }
                .padding(.horizontal, px(22)).padding(.vertical, px(12))
                .background(partyColors[i].opacity(i == turn ? 0.45 : 0.18), in: RoundedRectangle(cornerRadius: px(18)))
            }
            Spacer()
            if teams[turn].has(.double) {
                Button { doubleArmed.toggle() } label: { Label(doubleArmed ? "المضاعفة مفعّلة ✓" : "ضاعف نقاط السؤال التالي", systemImage: Helper.double.icon) }
                    .tint(doubleArmed ? Theme.yellow : nil)
            }
        }
    }

    private var board: some View {
        VStack(spacing: px(16)) {
            scoreBar
            HStack(alignment: .top, spacing: px(14)) {
                ForEach(cats.indices, id: \.self) { col in
                    VStack(spacing: px(10)) {
                        Text(QuizDB.shared.cats.first { $0.id == cats[col] }?.ar ?? "").font(.system(size: px(20), weight: .heavy))
                            .multilineTextAlignment(.center).frame(width: px(250), height: px(70))
                            .background(Theme.yellow.opacity(0.25), in: RoundedRectangle(cornerRadius: px(12)))
                        ForEach(cells[col].indices, id: \.self) { row in
                            let cell = cells[col][row]
                            Button {
                                guard !cell.done, let q = deck.draw(cell.cat, cell.level) else { return }
                                open = (col, row, q)
                            } label: {
                                Text(cell.done ? (cell.winner.map { teams[$0].name } ?? "—") : (hideLevels ? "؟" : "\(value(cell))"))
                                    .font(.system(size: px(cell.done ? 18 : 30), weight: .black))
                                    .frame(width: px(250), height: px(92))
                                    .background(cell.done ? (cell.winner.map { partyColors[$0].opacity(0.35) } ?? Color.white.opacity(0.04)) : QuizStyle.card)
                            }
                            .cardButtonStyle()
                            .disabled(cell.done)
                        }
                    }
                }
            }
        }
    }

    private var finale: some View {
        let best = teams.map(\.score).max() ?? 0
        let winners = teams.filter { $0.score == best }
        return VStack(spacing: px(30)) {
            Text(winners.count > 1 ? "تعادل!" : "الفائز: \(winners[0].name) 🏆").font(.system(size: px(64), weight: .black)).foregroundStyle(Theme.yellow)
            ForEach(teams) { t in Text("\(t.name): \(t.score)").font(.system(size: px(34), weight: .bold)) }
            Text("الكل فائز ما دام الجميع مستمتعًا 😄").foregroundStyle(.secondary)
            HStack(spacing: px(20)) {
                Button("جولة أخرى بنفس الفرق") { for i in teams.indices { teams[i].score = 0; teams[i].used = [] }; build(); turn = 0 }
                Button("فرق جديدة") { teams = [] }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func build() {
        let levels = [1, 1, 2, 2, 3, 3]
        cells = cats.map { c in
            var col = levels.map { Cell(cat: c, level: $0) }
            if hideLevels { col.shuffle() }
            return col
        }
        deck = TriviaDeck()
    }

    private func resolve(_ o: PartyQuestion.Outcome) {
        guard let open else { return }
        let base = value(cells[open.col][open.row])
        if let t = o.bombTarget {
            teams[t].score += o.winner == t ? base : -base
        } else if let w = o.winner {
            let doubled = doubleArmed && w == turn
            teams[w].score += doubled ? base * 2 : base
        }
        if doubleArmed { teams[turn].used.insert(.double); doubleArmed = false }
        cells[open.col][open.row].done = true
        cells[open.col][open.row].winner = o.winner
        self.open = nil
        turn = (turn + 1) % teams.count
    }
}

// MARK: - Three threes (الثلاث ثلاثات): 60 squares, make 3 lines of three

struct ThreeThreesGame: View {
    private struct Square: Hashable {
        let cat: String
        var owner: Int?
        var misses = 0
        var fixedLevel: Int?        // set by "reduce"
        var wall: Bool { misses >= 3 && owner == nil }
    }

    @State private var teams: [PartyTeam] = []
    @State private var timer = 60
    @State private var squares: [Square] = []
    @State private var turn = 0
    @State private var reducing = false
    @State private var open: (index: Int, level: Int, q: QTrivia)?
    @State private var deck = TriviaDeck()
    @State private var winner: [Int]?

    private let cols = 10, rows = 6

    var body: some View {
        if teams.isEmpty {
            VStack(alignment: .leading, spacing: px(14)) {
                Text("٧ فئات توزَّع عشوائيًا على ٦٠ مربعًا. الإجابة الصحيحة تمنحكم مربعًا، وأول فريق يكمل ٣ ثلاثيات يفوز.")
                    .font(.system(size: px(21))).foregroundStyle(.secondary)
                PartySetup(title: "الثلاث ثلاثات", minTeams: 2, maxTeams: 4,
                           helpers: [.reduce, .block, .call, .two, .change, .choices, .bomb, .hint]) { t, s in
                    timer = s; build(); teams = t
                }
            }
        } else if let open {
            PartyQuestion(question: open.q, levelText: ["سهل", "متوسط", "صعب"][open.level - 1], teams: teams, current: turn,
                          allowed: teams[turn].helpers.subtracting(teams[turn].used).subtracting([.reduce]), timer: timer,
                          replacement: { deck.draw($0.cat, $0.level, excluding: $0) },
                          onHelper: { teams[turn].used.insert($0) }) { resolve($0) }
        } else {
            boardView
        }
    }

    private var boardView: some View {
        VStack(spacing: px(14)) {
            HStack(spacing: px(20)) {
                ForEach(teams.indices, id: \.self) { i in
                    HStack(spacing: px(10)) {
                        if i == turn && winner == nil { Image(systemName: "arrowtriangle.left.fill") }
                        Text(teams[i].name).font(.system(size: px(24), weight: .heavy))
                        HStack(spacing: px(4)) {
                            ForEach(0..<3, id: \.self) { k in
                                RoundedRectangle(cornerRadius: 3).fill(k < triples(i) ? Color.white : Color.white.opacity(0.2)).frame(width: px(18), height: px(18))
                            }
                        }
                    }
                    .padding(.horizontal, px(18)).padding(.vertical, px(10))
                    .background(partyColors[i].opacity(i == turn ? 0.8 : 0.35), in: RoundedRectangle(cornerRadius: px(14)))
                }
                Spacer()
                if winner == nil && teams[turn].has(.reduce) {
                    Button { reducing.toggle() } label: { Label(reducing ? "اختاروا مربع للتخفيف…" : "تخفيف", systemImage: Helper.reduce.icon) }
                        .tint(reducing ? Theme.yellow : nil)
                }
            }
            if let winner {
                Text(winner.count == 1 ? "الفائز: \(teams[winner[0]].name) 🏆" : "تعادل!").font(.system(size: px(44), weight: .black)).foregroundStyle(Theme.yellow)
                HStack(spacing: px(20)) {
                    Button("جولة أخرى بنفس الفرق") { for i in teams.indices { teams[i].used = [] }; build(); turn = 0 }
                    Button("فرق جديدة") { teams = [] }
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(px(158)), spacing: px(8)), count: cols), spacing: px(8)) {
                ForEach(squares.indices, id: \.self) { i in square(i) }
            }
            .environment(\.layoutDirection, .leftToRight)
            HStack(spacing: px(24)) {
                legend(QuizStyle.green, "سهل"); legend(Theme.yellow, "متوسط: بجانب مربع مأخوذ"); legend(QuizStyle.bad, "صعب: يكمل ثلاثية")
                legend(.gray, "جدار: ٣ أسئلة لم تُجَب")
            }
            .font(.system(size: px(16)))
        }
    }

    private func legend(_ c: Color, _ t: String) -> some View {
        HStack(spacing: px(6)) { RoundedRectangle(cornerRadius: 3).fill(c).frame(width: px(18), height: px(18)); Text(t).foregroundStyle(.secondary) }
    }

    private func square(_ i: Int) -> some View {
        let s = squares[i]
        let level = self.level(i)
        let bg: Color = s.wall ? .gray.opacity(0.5) : s.owner.map { partyColors[$0] } ?? [QuizStyle.green, Theme.yellow, QuizStyle.bad][level - 1].opacity(0.8)
        return Button { pick(i) } label: {
            VStack(spacing: px(2)) {
                if let o = s.owner { Text(teams[o].name).font(.system(size: px(16), weight: .heavy)).lineLimit(1) }
                else if s.wall { Image(systemName: "square.split.2x2.fill") }
                else {
                    Text(QuizDB.shared.cats.first { $0.id == s.cat }?.ar ?? "").font(.system(size: px(14), weight: .bold)).lineLimit(2)
                        .multilineTextAlignment(.center).minimumScaleFactor(0.7)
                    if s.fixedLevel != nil { Image(systemName: "arrow.down").font(.system(size: px(12), weight: .heavy)) }
                }
            }
            .foregroundStyle(s.owner == nil && !s.wall ? Theme.ink : .white)
            .frame(width: px(158), height: px(84))
            .background(bg)
        }
        .cardButtonStyle()
        .disabled(s.owner != nil || s.wall || winner != nil)
    }

    // MARK: rules

    private func build() {
        let ids = QuizDB.shared.cats.map(\.id).shuffled()
        var cats: [String] = []
        for (n, c) in ids.enumerated() { cats += Array(repeating: c, count: n < 4 ? 9 : 8) }
        while cats.count < rows * cols { cats.append(ids[0]) }
        squares = cats.prefix(rows * cols).shuffled().map { Square(cat: $0) }
        winner = nil; reducing = false; deck = TriviaDeck()
    }

    private func neighbours(_ i: Int) -> [Int] {
        let r = i / cols, c = i % cols
        var out: [Int] = []
        for dr in -1...1 { for dc in -1...1 where !(dr == 0 && dc == 0) {
            let nr = r + dr, nc = c + dc
            if nr >= 0, nr < rows, nc >= 0, nc < cols { out.append(nr * cols + nc) }
        } }
        return out
    }

    /// Difficulty: 3 if taking it completes a triple for any team, 2 if next to a taken square, else 1.
    private func level(_ i: Int) -> Int {
        if let f = squares[i].fixedLevel { return f }
        return computedLevel(i)
    }
    private func computedLevel(_ i: Int) -> Int {
        for t in teams.indices {
            var test = squares.map(\.owner)
            let before = countTriples(t, test)
            test[i] = t
            if countTriples(t, test) > before { return 3 }
        }
        return neighbours(i).contains { squares[$0].owner != nil } ? 2 : 1
    }

    private func countTriples(_ team: Int, _ owners: [Int?]) -> Int {
        var n = 0
        for r in 0..<rows { for c in 0..<cols {
            for (dr, dc) in [(0, 1), (1, 0), (1, 1), (1, -1)] {
                let cells = (0..<3).map { (r + dr * $0, c + dc * $0) }
                if cells.allSatisfy({ $0.0 >= 0 && $0.0 < rows && $0.1 >= 0 && $0.1 < cols && owners[$0.0 * cols + $0.1] == team }) { n += 1 }
            }
        } }
        return n
    }
    private func triples(_ t: Int) -> Int { countTriples(t, squares.map(\.owner)) }

    private func pick(_ i: Int) {
        if reducing {
            let l = level(i)
            guard l > 1 else { return }
            squares[i].fixedLevel = l - 1
            teams[turn].used.insert(.reduce); reducing = false
            return
        }
        let l = level(i)
        guard let q = deck.draw(squares[i].cat, l) else { return }
        open = (i, l, q)
    }

    private func resolve(_ o: PartyQuestion.Outcome) {
        guard let open else { return }
        var taker = o.winner
        if let t = o.bombTarget, o.winner != t { taker = turn }      // bomb answered wrong: the throwing team takes it
        if let taker { squares[open.index].owner = taker; squares[open.index].fixedLevel = nil }
        else { squares[open.index].misses += 1 }
        self.open = nil
        let counts = teams.indices.map { triples($0) }
        if let w = counts.firstIndex(where: { $0 >= 3 }) { winner = [w] }
        else if squares.allSatisfy({ $0.owner != nil || $0.wall }) {
            let best = counts.max() ?? 0
            winner = teams.indices.filter { counts[$0] == best }
        }
        turn = (turn + 1) % teams.count
    }
}
