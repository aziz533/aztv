import SwiftUI

// MARK: - Catalogue

enum FootballGame: String, CaseIterable, Identifiable {
    case grid, top10, career, whoseXI, whoFits, nameXI, draw, regulars, rankSix, hex, board, threes, higherLower, badge, scout
    case quiz, speed, penalties, champYear, topScorer, guessPhoto, posXI, nation
    var id: String { rawValue }
    var title: String {
        ["grid": "THE GRID", "top10": "TOP 10", "career": "CAREER PATH", "whoseXI": "WHOSE XI?", "whoFits": "WHO FITS",
         "nameXI": "NAME THE XI", "draw": "THE DRAW", "regulars": "REGULARS", "rankSix": "RANK SIX", "hex": "CONNECTIONS",
         "board": "QUESTION BOARD", "threes": "THREE THREES", "higherLower": "HIGHER OR LOWER", "badge": "GUESS THE BADGE", "scout": "SCOUT",
         "quiz": "FOOTBALL QUIZ", "speed": "SPEED QUIZ", "penalties": "PENALTIES", "champYear": "CHAMPION YEAR",
         "topScorer": "TOP SCORER", "guessPhoto": "GUESS THE PHOTO", "posXI": "POSITION XI", "nation": "NATIONALITY"][rawValue]!
    }
    var arabic: String {
        ["grid": "الشبكة", "top10": "توب ١٠", "career": "مسيرة لاعب", "whoseXI": "تشكيلة من؟", "whoFits": "من يجمعهم؟",
         "nameXI": "سمّ الـXI", "draw": "القرعة", "regulars": "العشرة", "rankSix": "رتّب الستة", "hex": "الخلية",
         "board": "لوحة الأسئلة", "threes": "الثلاث ثلاثات", "higherLower": "أعلى ولا أقل", "badge": "خمّن الشعار", "scout": "الكشّاف",
         "quiz": "اختبار المعلومات", "speed": "تحدي الدقيقة", "penalties": "ركلات الترجيح", "champYear": "بطل أي سنة؟",
         "topScorer": "هداف الموسم", "guessPhoto": "خمّن اللاعب من الصورة", "posXI": "لاعب المركز", "nation": "جنسية اللاعب"][rawValue]!
    }
    var blurb: String {
        switch self {
        case .grid: return "اكتب اسم لاعب يجمع الذي فوقه والذي بجانبه، ويوضع في الخانة. ٣ مستويات."
        case .top10: return "اذكر اللاعبين في القائمة. أي اسم ليس فيها يحسب خطأ."
        case .career: return "٥ لاعبين من الأسهل إلى الأصعب: من شعارات أنديته بالترتيب، اعرف من هو."
        case .whoseXI: return "١١ علم في الملعب: اعرف الفريق من جنسيات تشكيلته."
        case .whoFits: return "٣ شروط و١٥ ثانية: اذكر لاعبًا يجمعها. ٥ أسئلة."
        case .nameXI: return "مباراة كبيرة: اذكر الـ١١ الذين بدأوها."
        case .draw: return "١٦ لاعبًا: قسّمهم إلى ٤ مجموعات، كل ٤ يجمعهم شيء. ٤ أخطاء."
        case .regulars: return "اذكر ١٠ لاعبين لعبوا بجانب لاعب اليوم."
        case .rankSix: return "رتّب ٦ حسب رقم في ٥ محاولات."
        case .hex: return "لاعب يضيء أكثر خانات متجاورة، والنقاط تتضاعف."
        case .board: return "فريقين، ٦ تصنيفات و٣٦ سؤال، ووسائل مساعدة. للجمعات."
        case .threes: return "٦٠ مربعًا: الإجابة الصحيحة تمنحك مربعًا، وأول فريق يكمل ٣ ثلاثيات يفوز."
        case .higherLower: return "نقاط فانتسي اللاعب التالي أكثر أم أقل؟ أول خطأ وتخرج."
        case .badge: return "جزء مكبّر من شعار نادي: اعرف النادي. ٥ شعارات."
        case .scout: return "لاعب سرّي في البريميرليغ و٨ محاولات: كل اسم يوضح لك إن كان قريبًا أم بعيدًا."
        case .quiz: return "١٠ أسئلة معلومات من بنك الأسئلة: اختر الإجابة الصحيحة من ٤ اختيارات."
        case .speed: return "٦٠ ثانية: أجب عن أكبر عدد من الأسئلة قبل انتهاء الوقت."
        case .penalties: return "٥ ركلات: اختر زاوية التسديد قبل أن يتحرك الحارس."
        case .champYear: return "٨ جولات: من بطل البطولة في هذه السنة؟ أو في أي سنة فاز هذا النادي؟"
        case .topScorer: return "٨ جولات: من هداف الدوري في هذا الموسم؟"
        case .guessPhoto: return "٥ لاعبين: الصورة ضبابية في البداية، وتتوضح مع كل محاولة."
        case .posXI: return "٥ جولات: من لعب في هذا المركز في مباراة مشهورة؟"
        case .nation: return "٥ جولات: ما جنسية هذا اللاعب؟"
        }
    }
    var minutes: String {
        ["grid": "٥ دقائق", "top10": "٣ دقائق", "career": "٣ دقائق", "whoseXI": "دقيقتين", "whoFits": "دقيقتين", "nameXI": "٥ دقائق",
         "draw": "٤ دقائق", "regulars": "٤ دقائق", "rankSix": "دقيقتين", "hex": "٥ دقائق", "board": "٣٠ دقيقة", "threes": "٣٠ دقيقة",
         "higherLower": "دقيقة", "badge": "دقيقتين", "scout": "٣ دقائق",
         "quiz": "٤ دقائق", "speed": "دقيقة", "penalties": "دقيقتين", "champYear": "٣ دقائق",
         "topScorer": "٣ دقائق", "guessPhoto": "٣ دقائق", "posXI": "٣ دقائق", "nation": "دقيقتين"][rawValue]!
    }
    var isParty: Bool { self == .board || self == .threes }
    /// Uses the live fantasy data (only these wait for it).
    var needsFantasy: Bool { [.higherLower, .badge, .scout].contains(self) }
    /// Phase 6: the phone controller can answer this game (buttons, not typing).
    var supportsPhoneAnswers: Bool {
        switch self {
        case .higherLower, .badge, .quiz, .speed, .penalties, .champYear, .topScorer, .posXI, .nation: return true
        default: return false
        }
    }
}

struct GameTile: View {
    let game: FootballGame
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                GameArt(game: game).frame(maxWidth: .infinity).frame(height: px(190))
                    .background(Color(red: 0.08, green: 0.10, blue: 0.22))
                VStack(alignment: .leading, spacing: px(6)) {
                    Text(game.title).font(Theme.display(34)).foregroundStyle(Theme.cream)
                    Text(game.arabic).font(.system(size: px(26), weight: .bold))
                    Text(game.blurb).font(.system(size: px(17))).foregroundStyle(.secondary).lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: px(4))
                    HStack {
                        Text(game.isParty ? "للجمعات" : "العب").font(.system(size: px(18), weight: .heavy)).foregroundStyle(Theme.ink)
                            .padding(.horizontal, px(20)).padding(.vertical, px(7))
                            .background(game.isParty ? Theme.yellow : QuizStyle.green, in: Capsule())
                        Spacer()
                        Label(game.minutes, systemImage: "stopwatch").font(.system(size: px(15))).foregroundStyle(.secondary)
                    }
                }
                .padding(px(22))
            }
            .frame(width: px(540), height: px(440), alignment: .topLeading)
            .background(QuizStyle.card)
        }
        .cardButtonStyle()
    }
}

private struct GameArt: View {
    let game: FootballGame
    private let blue = QuizStyle.blue
    var body: some View {
        switch game {
        case .grid:
            VStack(spacing: px(6)) {
                ForEach(0..<3) { r in
                    HStack(spacing: px(6)) {
                        ForEach(0..<3) { c in
                            RoundedRectangle(cornerRadius: px(6)).fill([0, 4, 5, 7].contains(r * 3 + c) ? blue : Color.white.opacity(0.08))
                                .frame(width: px(44), height: px(36))
                        }
                    }
                }
            }
        case .top10:
            VStack(alignment: .leading, spacing: px(5)) {
                ForEach(0..<5) { i in
                    HStack(spacing: px(8)) {
                        Text("\(i + 1)").font(.system(size: px(15), weight: .heavy)).foregroundStyle(Theme.yellow)
                        RoundedRectangle(cornerRadius: 4).fill(i % 2 == 0 ? blue : Color.white.opacity(0.1)).frame(width: px(160), height: px(18))
                    }
                }
            }
        case .career:
            HStack(spacing: px(8)) {
                ForEach(["shield.fill", "arrow.left", "shield.lefthalf.filled", "arrow.left", "shield.fill"], id: \.self) {
                    Image(systemName: $0).font(.system(size: px($0.hasPrefix("arrow") ? 22 : 52))).foregroundStyle($0.hasPrefix("arrow") ? .secondary : blue)
                }
            }
        case .whoseXI, .nameXI:
            ZStack {
                RoundedRectangle(cornerRadius: px(10)).fill(Color(red: 0.1, green: 0.45, blue: 0.22)).frame(width: px(250), height: px(160))
                VStack(spacing: px(14)) {
                    ForEach([1, 3, 3, 4].reversed(), id: \.self) { n in
                        HStack(spacing: px(22)) { ForEach(0..<n, id: \.self) { i in
                            if game == .whoseXI { Image(systemName: "flag.fill").foregroundStyle(i % 2 == 0 ? .white : Theme.yellow) }
                            else { Circle().fill(i % 2 == 0 ? .white : Theme.yellow).frame(width: px(16)) }
                        } }
                    }
                }.font(.system(size: px(14)))
            }
        case .whoFits:
            HStack(spacing: px(10)) {
                Image(systemName: "shield.fill").foregroundStyle(blue)
                Text("+").foregroundStyle(.secondary)
                Image(systemName: "shield.fill").foregroundStyle(QuizStyle.bad)
                Text("+").foregroundStyle(.secondary)
                Image(systemName: "flag.fill").foregroundStyle(Theme.yellow)
            }.font(.system(size: px(48), weight: .bold))
        case .draw:
            HStack(spacing: px(10)) {
                ForEach(0..<4) { g in
                    VStack(spacing: px(6)) { ForEach(0..<4) { i in Circle().fill([Theme.yellow, QuizStyle.green, blue, QuizStyle.bad][(g + i) % 4]).frame(width: px(24)) } }
                        .padding(px(8)).background(Color.white.opacity(0.06), in: Capsule())
                }
            }
        case .regulars:
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(px(40))), count: 5), spacing: px(8)) {
                ForEach(0..<10) { i in RoundedRectangle(cornerRadius: 5).fill(i < 4 ? blue : Color.white.opacity(0.1)).frame(height: px(34)) }
            }.frame(width: px(240))
        case .rankSix:
            VStack(alignment: .trailing, spacing: px(6)) {
                ForEach(0..<6) { i in RoundedRectangle(cornerRadius: 4).fill(i < 3 ? blue : Color.white.opacity(0.1)).frame(width: px(200 - CGFloat(i) * 22), height: px(16)) }
            }
        case .hex:
            ZStack {
                ForEach(0..<7) { i in
                    let a = Double(i) * .pi / 3
                    Hexagon().fill(i == 0 ? Theme.yellow : (i % 2 == 0 ? QuizStyle.green : Color.white.opacity(0.1)))
                        .frame(width: px(56), height: px(64))
                        .offset(x: i == 0 ? 0 : px(54) * cos(a), y: i == 0 ? 0 : px(54) * sin(a))
                }
            }
        case .board:
            VStack(spacing: px(5)) {
                ForEach(0..<4) { r in
                    HStack(spacing: px(5)) { ForEach(0..<6) { c in
                        Text(r == 0 ? "" : "\(r * 200)").font(.system(size: px(10), weight: .heavy)).frame(width: px(38), height: px(26))
                            .background(r == 0 ? Theme.yellow.opacity(0.5) : ((r + c) % 3 == 0 ? blue : Color.white.opacity(0.1)), in: RoundedRectangle(cornerRadius: 3))
                    } }
                }
            }
        case .threes:
            VStack(spacing: px(4)) {
                ForEach(0..<4) { r in
                    HStack(spacing: px(4)) { ForEach(0..<7) { c in
                        RoundedRectangle(cornerRadius: 3).fill(r == 1 && (2...4).contains(c) ? partyColors[0] : [QuizStyle.green, Theme.yellow, QuizStyle.bad][(r * 7 + c) % 7 == 0 ? 2 : (r + c) % 3 == 0 ? 1 : 0])
                            .frame(width: px(30), height: px(26))
                    } }
                }
            }
        case .higherLower:
            HStack(spacing: px(14)) {
                Text("١٢٤").font(.system(size: px(40), weight: .black)).foregroundStyle(blue)
                VStack { Image(systemName: "arrowtriangle.up.fill").foregroundStyle(.green); Image(systemName: "arrowtriangle.down.fill").foregroundStyle(Theme.red) }
                Text("؟").font(.system(size: px(44), weight: .black)).frame(width: px(80), height: px(100))
                    .overlay(RoundedRectangle(cornerRadius: px(10)).stroke(Theme.yellow, lineWidth: 3))
            }
        case .badge:
            ZStack {
                Image(systemName: "shield.lefthalf.filled").font(.system(size: px(110))).foregroundStyle(Theme.yellow, blue)
                Image(systemName: "magnifyingglass").font(.system(size: px(50))).offset(x: px(56), y: -px(44))
            }
        case .scout:
            HStack(spacing: px(8)) {
                ForEach([Color.green, Theme.yellow, Color.white.opacity(0.1), Color.green, Theme.yellow], id: \.self) {
                    RoundedRectangle(cornerRadius: px(8)).fill($0).frame(width: px(36), height: px(36))
                }
            }
        case .quiz:
            HStack(spacing: px(10)) {
                Image(systemName: "questionmark.circle.fill").font(.system(size: px(64))).foregroundStyle(Theme.yellow)
                VStack(alignment: .leading, spacing: px(6)) {
                    ForEach(0..<3, id: \.self) { _ in RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.25)).frame(width: px(130), height: px(16)) }
                }
            }
        case .speed:
            HStack(spacing: px(10)) {
                Image(systemName: "timer").font(.system(size: px(64))).foregroundStyle(Theme.yellow)
                Text("٦٠").font(.system(size: px(56), weight: .black)).foregroundStyle(.white)
            }
        case .penalties:
            HStack(spacing: px(10)) {
                Image(systemName: "soccerball").font(.system(size: px(64))).foregroundStyle(.white)
                Text("×٥").font(.system(size: px(40), weight: .black)).foregroundStyle(Theme.yellow)
            }
        case .champYear:
            Image(systemName: "trophy.fill").font(.system(size: px(72))).foregroundStyle(Theme.yellow)
        case .topScorer:
            HStack(spacing: px(10)) {
                Image(systemName: "target").font(.system(size: px(64))).foregroundStyle(QuizStyle.green)
                Text("⚽").font(.system(size: px(48)))
            }
        case .guessPhoto:
            HStack(spacing: px(10)) {
                Image(systemName: "photo.fill").font(.system(size: px(64))).foregroundStyle(blue)
                Image(systemName: "eye.slash.fill").font(.system(size: px(40))).foregroundStyle(.secondary)
            }
        case .posXI:
            HStack(spacing: px(10)) {
                Image(systemName: "person.3.fill").font(.system(size: px(64))).foregroundStyle(blue)
                Image(systemName: "mappin.circle.fill").font(.system(size: px(40))).foregroundStyle(Theme.yellow)
            }
        case .nation:
            HStack(spacing: px(10)) {
                Image(systemName: "flag.fill").font(.system(size: px(64))).foregroundStyle(Theme.yellow)
                Image(systemName: "globe").font(.system(size: px(48))).foregroundStyle(blue)
            }
        }
    }
}

struct FootballGameScreen: View {
    let game: FootballGame
    let snapshot: FantasySnapshot?
    let crests: [Club]
    @Environment(\.dismiss) private var dismiss
    @State private var showPhone = false
    /// Phase 6 scroll fix: keyboard arrows / wheel position (Mac) and PageUp/Down.
    @State private var scrollPoint = CGPoint.zero

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: px(20)) {
                HStack(alignment: .firstTextBaseline, spacing: px(18)) {
                    Text(game.title).font(Theme.display(52)).foregroundStyle(Theme.cream)
                    Text(game.arabic).font(.system(size: px(34), weight: .bold))
                    Spacer()
                    Text("نقاطك اليوم: \(QuizScores.today.formatted())").font(.system(size: px(20))).foregroundStyle(.secondary)
                    Button { showPhone = true } label: { Label("الجوال", systemImage: "iphone") }
                        .font(.system(size: px(20), weight: .bold))
                    #if os(macOS)
                    Button { dismiss() } label: { Label("إغلاق", systemImage: "xmark.circle.fill") }
                        .keyboardShortcut(.cancelAction)
                    #endif
                }
                content
            }
            .padding(px(60))
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .verticalScrollInput(point: $scrollPoint)
        // Phase 6: Menu / Esc leaves the game safely, never trapped.
        .onExitCommand { dismiss() }
        .fullScreen(isPresented: $showPhone) { PhoneControllerView() }
        .onAppear {
            GameControlBus.shared.currentGameTitle = game.arabic
            GameControlBus.shared.phoneAnswersSupported = game.supportsPhoneAnswers
        }
    }

    @ViewBuilder
    private var content: some View {
        switch game {
        case .grid: TheGridGame()
        case .top10: Top10Game()
        case .career: CareerPathGame()
        case .whoseXI: WhoseXIGame()
        case .whoFits: WhoFitsGame()
        case .nameXI: NameXIGame()
        case .draw: DrawGame()
        case .regulars: RegularsGame()
        case .rankSix: RankSixGame()
        case .hex: HexGame()
        case .board: QuestionBoardGame()
        case .threes: ThreeThreesGame()
        case .higherLower:
            if let snapshot { HigherLowerGame(players: snapshot.regulars) } else { ProgressView() }
        case .badge: BadgeGame(clubs: crests)
        case .scout:
            if let snapshot { ScoutGame(players: snapshot.regulars) } else { ProgressView() }
        case .quiz: FootballQuizGame()
        case .speed: SpeedQuizGame()
        case .penalties: PenaltiesGame()
        case .champYear: ChampionYearGame()
        case .topScorer: TopScorerGame()
        case .guessPhoto: GuessPhotoGame()
        case .posXI: PositionXIGame()
        case .nation: NationGame()
        }
    }
}

// MARK: - Shared player picker (type a name → pick from matches)

struct PlayerPicker: View {
    let players: [FPLPlayer]
    let prompt: String
    let onPick: (FPLPlayer) -> Void
    @State private var query = ""

    var body: some View {
        VStack(alignment: .leading, spacing: px(12)) {
            TextField(prompt, text: $query)
                .font(.system(size: px(26)))
                .autocorrectionDisabled()
                .environment(\.layoutDirection, .leftToRight)
                .frame(maxWidth: px(700))
            let hits = PlayerSearch.suggestions(query, in: players)
            if !hits.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: px(16)) {
                        ForEach(hits) { p in
                            Button {
                                onPick(p)
                                query = ""
                            } label: {
                                HStack(spacing: px(10)) {
                                    RemoteImage(url: p.team.badge, width: px(34), height: px(34), fit: true, placeholder: "")
                                    VStack(alignment: .leading, spacing: 0) {
                                        Text(p.webName).font(.system(size: px(20), weight: .bold))
                                        Text(p.fullName).font(.system(size: px(14))).foregroundStyle(.secondary)
                                    }
                                }
                                .padding(.horizontal, px(10))
                            }
                        }
                    }
                    .padding(.vertical, px(16))
                }
                .scrollClipDisabled()
            } else if query.count >= 2 {
                Text("لم أجد لاعبًا بهذا الاسم — اكتب الاسم بالإنجليزية").font(.system(size: px(18))).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Higher or Lower

struct HigherLowerGame: View {
    let players: [FPLPlayer]
    @State private var current: FPLPlayer?
    @State private var next: FPLPlayer?
    @State private var streak = 0
    @State private var best = UserDefaults.standard.integer(forKey: "game.hl.best")
    @State private var reveal = false
    @State private var lost = false
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedOption: Int?

    var body: some View {
        VStack(spacing: px(30)) {
            Text("أيهم جمع نقاط فانتسي أكثر هذا الموسم؟").font(.system(size: px(28), weight: .semibold))
            HStack(spacing: px(60)) {
                if let current { card(current, showValue: true) }
                Text("VS").font(.system(size: px(50), weight: .black)).foregroundStyle(Theme.yellow)
                if let next { card(next, showValue: reveal) }
            }
            if lost {
                Text("خسرت! السلسلة: \(streak) · أفضل نتيجة: \(best)").font(.system(size: px(30), weight: .heavy)).foregroundStyle(Theme.red)
                Button("حاول مرة ثانية") { start() }
            } else {
                HStack(spacing: px(24)) {
                    GameAnswerButton(index: 0, action: { guess(higher: true) }) {
                        Label("أكثر", systemImage: "arrowtriangle.up.fill").font(.system(size: px(28), weight: .bold))
                    }
                    .focused($focusedOption, equals: 0)
                    GameAnswerButton(index: 1, action: { guess(higher: false) }) {
                        Label("أقل", systemImage: "arrowtriangle.down.fill").font(.system(size: px(28), weight: .bold))
                    }
                    .focused($focusedOption, equals: 1)
                }
                .gameAnswerKeys(count: 2, enabled: !lost && !reveal) { guess(higher: $0 == 0) }
                Text("السلسلة: \(streak) · أفضل نتيجة: \(best)").font(.system(size: px(24))).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .onAppear { if current == nil { start() } }
        .gameBusCommands { cmd in
            switch cmd {
            case .answer(let i): guess(higher: i == 0)
            case .left, .right, .up, .down: focusedOption = (focusedOption ?? 0) == 0 ? 1 : 0
            case .select: if let f = focusedOption { guess(higher: f == 0) }
            case .back: dismiss()
            case .replay: start()
            }
        }
    }

    private func card(_ p: FPLPlayer, showValue: Bool) -> some View {
        VStack(spacing: px(10)) {
            RemoteImage(url: p.photo, width: px(220), height: px(280), fit: true, placeholder: "person.fill")
            Text(p.webName).font(.system(size: px(32), weight: .bold))
            Text("\(p.team.arabic) · \(p.position.arabic)").font(.system(size: px(20))).foregroundStyle(.secondary)
            Text(showValue ? "\(p.points) نقطة" : "؟").font(.system(size: px(46), weight: .black))
                .foregroundStyle(showValue ? Color(red: 0.5, green: 0.6, blue: 1) : .white)
        }
        .padding(px(30))
        .frame(width: px(460))
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: px(28)))
    }

    private func start() {
        streak = 0; lost = false; reveal = false; focusedOption = 0
        current = players.randomElement()
        next = pick(other: current)
    }

    private func pick(other: FPLPlayer?) -> FPLPlayer? {
        players.filter { $0.id != other?.id && $0.points != other?.points }.randomElement()
    }

    private func guess(higher: Bool) {
        guard !lost, !reveal, let current, let next else { return }
        reveal = true
        let right = higher ? next.points > current.points : next.points < current.points
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.2))
            if right {
                streak += 1
                if streak > best { best = streak; UserDefaults.standard.set(best, forKey: "game.hl.best") }
                self.current = next
                self.next = pick(other: next)
                reveal = false
            } else {
                lost = true
            }
        }
    }
}

// MARK: - Guess the badge

struct BadgeGame: View {
    let clubs: [Club]
    @State private var round = 0
    @State private var score = 0
    @State private var answer: Club?
    @State private var options: [Club] = []
    @State private var offset = CGSize.zero
    @State private var chosen: Club?
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedOption: Int?

    var body: some View {
        VStack(spacing: px(30)) {
            Text(round < 5 ? "الشعار \(round + 1) من ٥ · النتيجة \(score)" : "النتيجة النهائية: \(score) من ٥")
                .font(.system(size: px(28), weight: .semibold))
            if round < 5, let answer {
                RemoteImage(url: answer.logo, width: px(900), height: px(900), fit: true, placeholder: "shield")
                    .offset(chosen == nil ? offset : .zero)
                    .scaleEffect(chosen == nil ? 1 : 0.38)
                    .frame(width: px(380), height: px(380))
                    .clipShape(RoundedRectangle(cornerRadius: px(30)))
                    .background(Color.white.opacity(0.9), in: RoundedRectangle(cornerRadius: px(30)))
                    .animation(.spring(duration: 0.6), value: chosen)
                VStack(spacing: px(16)) {
                    ForEach(options.indices, id: \.self) { i in
                        let c = options[i]
                        GameAnswerButton(index: i, mark: mark(c), action: { choose(c) }) {
                            Text(c.arabic).font(.system(size: px(26), weight: .bold))
                        }
                        .focused($focusedOption, equals: i)
                    }
                }
                .gameAnswerKeys(count: options.count, enabled: chosen == nil) { choose(options[$0]) }
            } else {
                Button("العب مرة ثانية") { round = 0; score = 0; next() }
            }
        }
        .frame(maxWidth: .infinity)
        .onAppear { if answer == nil { next() } }
        .gameBusCommands { cmd in
            switch cmd {
            case .answer(let i): if options.indices.contains(i) { choose(options[i]) }
            case .up, .down, .left, .right: focusedOption = gridMove(focusedOption, cmd, count: options.count)
            case .select: if let f = focusedOption, options.indices.contains(f) { choose(options[f]) }
            case .back: dismiss()
            case .replay: round = 0; score = 0; next()
            }
        }
    }

    private func mark(_ c: Club) -> AnswerMark {
        guard let chosen else { return .none }
        if c.id == answer?.id { return .correct }
        if c.id == chosen.id { return .wrong }
        return .dimmed
    }

    private func next() {
        chosen = nil; focusedOption = 0
        let pool = clubs.filter { $0.logo != nil }
        guard let a = pool.randomElement() else { return }
        answer = a
        options = ([a] + pool.filter { $0.id != a.id }.shuffled().prefix(3)).shuffled()
        offset = CGSize(width: CGFloat.random(in: -px(220)...px(220)), height: CGFloat.random(in: -px(220)...px(220)))
    }

    private func choose(_ c: Club) {
        guard chosen == nil else { return }
        chosen = c
        if c.id == answer?.id { score += 1 }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.6))
            round += 1
            if round < 5 { next() }
        }
    }
}

// MARK: - Scout (mystery player)

struct ScoutGame: View {
    let players: [FPLPlayer]
    @State private var secret: FPLPlayer?
    @State private var guesses: [FPLPlayer] = []
    private let maxGuesses = 8

    private var won: Bool { guesses.last?.id == secret?.id && secret != nil }
    private var over: Bool { won || guesses.count >= maxGuesses }

    var body: some View {
        HStack(alignment: .top, spacing: px(50)) {
            VStack(alignment: .leading, spacing: px(12)) {
                HStack(spacing: px(10)) {
                    ForEach(["اللاعب", "النادي", "المركز", "السعر", "الأهداف", "الصناعة"], id: \.self) {
                        Text($0).font(.system(size: px(18), weight: .bold)).foregroundStyle(.secondary).frame(width: $0 == "اللاعب" ? px(240) : px(150))
                    }
                }
                ForEach(guesses) { g in row(g) }
                if over, let secret {
                    Text(won ? "🎉 صحيح! اللاعب هو \(secret.webName)" : "انتهت المحاولات — اللاعب هو \(secret.webName) (\(secret.team.arabic))")
                        .font(.system(size: px(28), weight: .heavy)).foregroundStyle(won ? .green : Theme.red)
                    Button("لاعب جديد") { start() }
                }
            }
            if !over {
                VStack(alignment: .leading, spacing: px(16)) {
                    Text("المحاولة \(guesses.count + 1) من \(maxGuesses)").font(.system(size: px(26), weight: .bold))
                    Text("لاعب سرّي يلعب في البريميرليغ هذا الموسم.").font(.system(size: px(20))).foregroundStyle(.secondary)
                    PlayerPicker(players: players.filter { p in !guesses.contains(p) }, prompt: "اكتب اسم لاعب (إنجليزي)") { guesses.append($0) }
                }
            }
        }
        .onAppear { if secret == nil { start() } }
    }

    private func start() {
        guesses = []
        secret = players.filter { $0.points >= 25 }.randomElement() ?? players.randomElement()
    }

    private func row(_ g: FPLPlayer) -> some View {
        HStack(spacing: px(10)) {
            HStack(spacing: px(8)) {
                RemoteImage(url: g.photo, width: px(40), height: px(50), fit: true, placeholder: "person.fill")
                Text(g.webName).font(.system(size: px(20), weight: .bold)).lineLimit(1)
            }
            .frame(width: px(240), height: px(70))
            .background(g.id == secret?.id ? Color.green : Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: px(10)))
            tile(g.team.arabic, match: g.team.id == secret?.team.id)
            tile(g.position.arabic, match: g.position == secret?.position)
            compare(g.priceText, g.price, secret?.price ?? 0, close: 0.5)
            compare("\(g.goals)", Double(g.goals), Double(secret?.goals ?? 0), close: 2)
            compare("\(g.assists)", Double(g.assists), Double(secret?.assists ?? 0), close: 2)
        }
    }

    private func tile(_ text: String, match: Bool) -> some View {
        Text(text).font(.system(size: px(17), weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
            .frame(width: px(150), height: px(70))
            .background(match ? Color.green.opacity(0.85) : Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: px(10)))
    }

    /// Green = exact, yellow = close; the arrow says whether the secret player's number is higher or lower.
    private func compare(_ text: String, _ value: Double, _ target: Double, close: Double) -> some View {
        let exact = abs(value - target) < 0.01
        let near = abs(value - target) <= close
        return HStack(spacing: px(6)) {
            Text(text).font(.system(size: px(19), weight: .bold)).monospacedDigit()
            if !exact { Image(systemName: target > value ? "arrow.up" : "arrow.down").font(.system(size: px(18), weight: .heavy)) }
        }
        .environment(\.layoutDirection, .leftToRight)
        .frame(width: px(150), height: px(70))
        .background(exact ? Color.green.opacity(0.85) : near ? Theme.yellow.opacity(0.8) : Color.white.opacity(0.07),
                    in: RoundedRectangle(cornerRadius: px(10)))
        .foregroundStyle(near && !exact ? Theme.ink : .white)
    }
}
