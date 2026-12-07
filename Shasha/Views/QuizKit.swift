import SwiftUI
#if os(macOS)
import Speech
import AVFoundation
#endif

// MARK: - Look

enum QuizStyle {
    static let card = Color(red: 0.10, green: 0.13, blue: 0.27)
    static let cardHi = Color(red: 0.14, green: 0.18, blue: 0.36)
    static let blue = Color(red: 0.5, green: 0.6, blue: 1)
    static let green = Color(red: 0.25, green: 0.78, blue: 0.5)
    static let bad = Color(red: 0.95, green: 0.4, blue: 0.4)
}

struct PlayerPhoto: View {
    let player: QPlayer?
    var size: CGFloat = 120
    var hidden = false

    var body: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(colors: [QuizStyle.cardHi, Color(red: 0.05, green: 0.35, blue: 0.4)], startPoint: .top, endPoint: .bottom)
            if hidden || player == nil {
                Image(systemName: "person.fill").font(.system(size: size * 0.55)).foregroundStyle(.white.opacity(0.25))
                    .padding(.bottom, size * 0.05)
            } else {
                RemoteImage(url: player?.photo, width: size, height: size * 1.1, fit: true, placeholder: "person.fill")
            }
        }
        .frame(width: size, height: size * 1.1)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.12))
    }
}

struct ClubCrest: View {
    let key: String
    var size: CGFloat = 60
    var body: some View {
        RemoteImage(url: QuizDB.shared.club(key)?.logoURL, width: size, height: size, fit: true, placeholder: "shield")
    }
}

struct FlagImage: View {
    let code: String
    var width: CGFloat = 54
    var body: some View {
        RemoteImage(url: Nations.flag(code), width: width, height: width * 0.66, fit: true, placeholder: "flag")
            .clipShape(RoundedRectangle(cornerRadius: 4))
    }
}

struct CriterionBadge: View {
    let criterion: Criterion
    var size: CGFloat = 56
    var body: some View {
        VStack(spacing: px(6)) {
            if criterion.kind == .nation { FlagImage(code: criterion.key, width: size * 1.1) }
            else if let img = criterion.image { RemoteImage(url: img, width: size, height: size, fit: true, placeholder: "shield") }
            else { Image(systemName: criterion.symbol).font(.system(size: size * 0.6)).foregroundStyle(Theme.yellow).frame(height: size) }
            Text(criterion.shortLabel).font(.system(size: px(18), weight: .bold)).multilineTextAlignment(.center).lineLimit(2)
                .minimumScaleFactor(0.7)
        }
    }
}

/// Small top line for every game: puzzle number, score and an optional "new puzzle" button.
struct GameStatusBar: View {
    var number: Int = Daily.number
    var score: String?
    var lives: (left: Int, total: Int)?
    var body: some View {
        HStack(spacing: px(26)) {
            Text("لغز رقم \(number)").font(.system(size: px(20))).foregroundStyle(.secondary)
            if let lives {
                HStack(spacing: px(6)) {
                    ForEach(0..<lives.total, id: \.self) { i in
                        Image(systemName: i < lives.left ? "heart.fill" : "heart").foregroundStyle(i < lives.left ? QuizStyle.bad : .secondary)
                    }
                }.font(.system(size: px(22)))
            }
            if let score { Text(score).font(.system(size: px(24), weight: .heavy)).foregroundStyle(Theme.yellow) }
        }
    }
}

struct LevelPicker: View {
    let levels: [QuizLevel]
    var blurbs: [QuizLevel: String] = [:]
    let onPick: (QuizLevel) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: px(18)) {
            Text("اختر المستوى وابدأ").font(.system(size: px(34), weight: .heavy))
            HStack(spacing: px(26)) {
                ForEach(levels) { l in
                    Button { onPick(l) } label: {
                        VStack(alignment: .leading, spacing: px(10)) {
                            Text(l.arabic).font(.system(size: px(38), weight: .black))
                                .foregroundStyle([QuizStyle.green, QuizStyle.blue, QuizStyle.bad][l.rawValue])
                            if let b = blurbs[l] { Text(b).font(.system(size: px(19))).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                            Text("النقاط ×\(l.multiplier.formatted())").font(.system(size: px(17))).foregroundStyle(.secondary)
                        }
                        .padding(px(28)).frame(width: px(420), height: px(220), alignment: .topLeading)
                        .background(QuizStyle.card)
                    }
                    .cardButtonStyle()
                }
            }
        }
    }
}

// MARK: - Daily points

enum QuizScores {
    private static var key: String { "quiz.points.\(Daily.number)" }
    static var today: Double { UserDefaults.standard.double(forKey: key) }
    static func add(_ points: Double) { UserDefaults.standard.set(today + points, forKey: key) }
}

// MARK: - Answer box: Arabic or English, typed or spoken

struct AnswerBox: View {
    let pool: [QPlayer]
    var prompt = "اكتب اسم اللاعب بالعربي أو الإنجليزي"
    let onPick: (QPlayer) -> Void

    @State private var query = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: px(12)) {
            HStack(spacing: px(14)) {
                TextField(prompt, text: $query)
                    .font(.system(size: px(26)))
                    .plainInput()
                    .focused($focused)
                    .frame(maxWidth: px(720))
                    .onSubmit(submit)
                #if os(macOS)
                MicButton { spoken in query = spoken; submit() }
                #endif
            }
            let hits = NameMatcher.suggestions(query, in: pool)
            if !hits.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: px(300)), spacing: px(14), alignment: .leading)], alignment: .leading, spacing: px(12)) {
                        ForEach(hits) { p in
                            Button { pick(p) } label: {
                                HStack(spacing: px(10)) {
                                    PlayerPhoto(player: p, size: px(48))
                                    VStack(alignment: .leading, spacing: 0) {
                                        Text(p.name).font(.system(size: px(20), weight: .bold))
                                        Text(p.en).font(.system(size: px(14))).foregroundStyle(.secondary)
                                    }
                                }
                                .padding(.horizontal, px(10))
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                }
                .padding(.vertical, px(10))
            } else if query.count >= 2 {
                Text("لم أجد لاعبًا بهذا الاسم — جرّب كتابة أخرى").font(.system(size: px(18))).foregroundStyle(.secondary)
            } else {
                #if os(tvOS)
                Text("🎤 يمكنك الإجابة بصوتك: افتح خانة الكتابة واضغط زر المايك في الريموت").font(.system(size: px(17))).foregroundStyle(.secondary)
                #else
                Text("🎤 يمكنك الإجابة بصوتك: اضغط زر المايك وقل اسم اللاعب").font(.system(size: px(17))).foregroundStyle(.secondary)
                #endif
            }
        }
    }

    private func submit() {
        if let p = NameMatcher.confident(query, in: pool) { pick(p) }
        else if let only = NameMatcher.suggestions(query, in: pool, limit: 2).first, NameMatcher.suggestions(query, in: pool, limit: 2).count == 1 { pick(only) }
    }
    private func pick(_ p: QPlayer) {
        onPick(p)
        query = ""
    }
}

struct ClubAnswerBox: View {
    var prompt = "اكتب اسم النادي"
    let onPick: (String) -> Void
    @State private var query = ""

    var body: some View {
        VStack(alignment: .leading, spacing: px(12)) {
            HStack(spacing: px(14)) {
                TextField(prompt, text: $query).font(.system(size: px(26))).plainInput().frame(maxWidth: px(720))
                    .onSubmit { if let k = NameMatcher.clubs(query, limit: 1).first { pick(k) } }
                #if os(macOS)
                MicButton { spoken in query = spoken; if let k = NameMatcher.clubs(spoken, limit: 1).first { pick(k) } }
                #endif
            }
            let hits = NameMatcher.clubs(query)
            if !hits.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: px(16)) {
                        ForEach(hits, id: \.self) { k in
                            Button { pick(k) } label: {
                                HStack(spacing: px(10)) {
                                    ClubCrest(key: k, size: px(40))
                                    Text(QuizDB.shared.clubName(k)).font(.system(size: px(20), weight: .bold))
                                }.padding(.horizontal, px(10))
                            }
                        }
                    }.padding(.vertical, px(14))
                }.scrollClipDisabled()
            }
        }
    }
    private func pick(_ k: String) { onPick(k); query = "" }
}

#if os(macOS)
/// Speak the answer (Arabic speech recognition; English names come out in Arabic letters and still match).
struct MicButton: View {
    let onText: (String) -> Void
    @State private var listener = SpeechListener()

    var body: some View {
        Button {
            if listener.listening { listener.stop() } else { listener.start(onFinal: onText) }
        } label: {
            Image(systemName: listener.listening ? "mic.fill" : "mic")
                .font(.system(size: px(26), weight: .bold))
                .foregroundStyle(listener.listening ? QuizStyle.bad : .primary)
                .symbolEffect(.pulse, isActive: listener.listening)
        }
        .help("قل اسم اللاعب")
        .overlay(alignment: .bottom) {
            if listener.listening, !listener.partial.isEmpty {
                Text(listener.partial).font(.caption).fixedSize().offset(y: px(34))
            }
        }
    }
}

@MainActor @Observable
final class SpeechListener {
    var listening = false
    var partial = ""
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var silence: Task<Void, Never>?

    func start(onFinal: @escaping (String) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            Task { @MainActor in
                guard status == .authorized else { return }
                self.begin(onFinal: onFinal)
            }
        }
    }

    private func begin(onFinal: @escaping (String) -> Void) {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ar-SA")), recognizer.isAvailable else { return }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        self.request = request
        let input = engine.inputNode
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buffer, _ in request.append(buffer) }
        engine.prepare()
        guard (try? engine.start()) != nil else { return }
        listening = true
        partial = ""
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            Task { @MainActor in
                guard let self else { return }
                if let text = result?.bestTranscription.formattedString { self.partial = text; self.armSilence(onFinal) }
                if result?.isFinal == true || error != nil {
                    let text = self.partial
                    self.stop()
                    if !text.isEmpty { onFinal(text) }
                }
            }
        }
        armSilence(onFinal)
    }

    /// Finishes 1.5 s after the last word (or 6 s with nothing said).
    private func armSilence(_ onFinal: @escaping (String) -> Void) {
        silence?.cancel()
        let wait: Double = partial.isEmpty ? 6 : 1.5
        silence = Task { @MainActor in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, listening else { return }
            let text = partial
            stop()
            if !text.isEmpty { onFinal(text) }
        }
    }

    func stop() {
        silence?.cancel()
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        task = nil; request = nil
        listening = false
    }
}
#endif

/// Shared "rules" card shown before each game starts.
struct RulesCard: View {
    let rules: [(String, String)]
    var body: some View {
        VStack(alignment: .leading, spacing: px(14)) {
            ForEach(rules, id: \.0) { r in
                Text(r.0).font(.system(size: px(22), weight: .heavy)).foregroundStyle(Theme.yellow)
                Text(r.1).font(.system(size: px(20))).foregroundStyle(.white.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(px(30))
        .frame(maxWidth: px(900), alignment: .leading)
        .background(QuizStyle.card, in: RoundedRectangle(cornerRadius: px(26)))
    }
}

/// Big result banner.
struct ResultBanner: View {
    let title: String
    let detail: String
    var good = true
    var body: some View {
        VStack(alignment: .leading, spacing: px(6)) {
            Text(title).font(.system(size: px(36), weight: .black)).foregroundStyle(good ? QuizStyle.green : QuizStyle.bad)
            Text(detail).font(.system(size: px(22))).foregroundStyle(.secondary)
        }
    }
}
