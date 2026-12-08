import SwiftUI
import Network
import CoreImage
import CoreImage.CIFilterBuiltins
#if canImport(Darwin)
import Darwin
#endif

// MARK: - Phase 6: one remote-control system for every game
//
// 1. Big buttons — `GameAnswerButton`: large (min 96pt tall), number badge
//    + colour chip on every option, and a bright yellow frame + slight lift
//    on the focused button, so the selection is unmistakable on a TV.
// 2. Number shortcuts — pressing 1/2/3/4 answers directly (Mac keyboard,
//    or a Bluetooth keyboard on Apple TV). Implemented twice on purpose:
//    `.keyboardShortcut` on the button (works with no focus on Mac) and
//    `.gameAnswerKeys` on the options container (works when focus is inside
//    the game). Game handlers are idempotent, so a double fire is harmless.
// 3. Colour shortcuts — the remote's colour buttons map to the four
//    answers (red = 1, green = 2, yellow = 3, blue = 4). The Siri Remote
//    has no physical colour buttons, so on the TV they are the R/G/Y/B keys
//    on a keyboard and the coloured buttons on the phone controller — the
//    colour chip is drawn on every answer so the mapping is always visible.
// 4. Navigation — arrows move focus (tvOS focus engine; rows are focus
//    sections), Menu/Esc exits the game safely (`.onExitCommand` on the
//    game screen), and focus is re-placed on the primary button after
//    every round so it can never be lost.
// 5. Phone as controller — the TV runs a tiny HTTP server on the local
//    network (Network framework, no outside server) and shows a QR code;
//    the phone opens the page and taps answers / arrows / OK / back.
//    See `PhoneControllerServer` below for the honest limits.

// MARK: - Answer colours (remote colour buttons)

enum GameAnswerColor: Int, CaseIterable {
    case red, green, yellow, blue

    var color: Color {
        switch self {
        case .red: return Color(red: 0.95, green: 0.4, blue: 0.4)
        case .green: return QuizStyle.green
        case .yellow: return Theme.yellow
        case .blue: return QuizStyle.blue
        }
    }
    /// Keyboard letter for this colour (R/G/Y/B).
    var key: String { ["r", "g", "y", "b"][rawValue] }
    var arabicName: String { ["أحمر", "أخضر", "أصفر", "أزرق"][rawValue] }
    static func of(_ index: Int) -> GameAnswerColor { allCases[index % allCases.count] }
}

// MARK: - Big answer button

enum AnswerMark { case none, correct, wrong, dimmed }

struct GameAnswerButton<Label: View>: View {
    let index: Int
    var mark: AnswerMark = .none
    var enabled = true
    let action: () -> Void
    @ViewBuilder var label: Label

    @Environment(\.isFocused) private var isFocused

    private var color: Color { GameAnswerColor.of(index).color }

    var body: some View {
        Button(action: action) {
            HStack(spacing: px(16)) {
                ZStack {
                    Circle().fill(color).frame(width: px(54), height: px(54))
                    Text("\(index + 1)").font(.system(size: px(26), weight: .black)).foregroundStyle(.white)
                }
                label
                Spacer()
            }
            .padding(.horizontal, px(22))
            .frame(minWidth: px(420), minHeight: px(96), alignment: .leading)
            .background(backgroundColor, in: RoundedRectangle(cornerRadius: px(18)))
            .overlay(
                RoundedRectangle(cornerRadius: px(18))
                    .stroke(borderColor, lineWidth: isFocused ? px(6) : (mark == .none ? px(2) : px(4)))
            )
            .scaleEffect(isFocused ? 1.04 : 1.0)
            .animation(.easeOut(duration: Theme.motionFast), value: isFocused)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        // Number shortcut: works on Mac with no focus at all.
        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [])
    }

    private var backgroundColor: Color {
        switch mark {
        case .correct: return QuizStyle.green.opacity(0.45)
        case .wrong: return QuizStyle.bad.opacity(0.45)
        case .dimmed: return Color.white.opacity(0.03)
        case .none: return isFocused ? QuizStyle.cardHi : QuizStyle.card
        }
    }

    private var borderColor: Color {
        switch mark {
        case .correct: return QuizStyle.green
        case .wrong: return QuizStyle.bad
        case .dimmed: return Color.white.opacity(0.1)
        case .none: return isFocused ? Theme.yellow : Color.white.opacity(0.18)
        }
    }
}

// MARK: - Number + colour shortcuts on an options container

extension View {
    /// Digits 1–4 and colour letters R/G/Y/B select an answer. Attach to
    /// the container holding the options; fires whenever focus is inside it.
    func gameAnswerKeys(count: Int, enabled: Bool = true, onSelect: @escaping (Int) -> Void) -> some View {
        self
            .onKeyPress(KeyEquivalent("1")) { guard enabled, count > 0 else { return .ignored }; onSelect(0); return .handled }
            .onKeyPress(KeyEquivalent("2")) { guard enabled, count > 1 else { return .ignored }; onSelect(1); return .handled }
            .onKeyPress(KeyEquivalent("3")) { guard enabled, count > 2 else { return .ignored }; onSelect(2); return .handled }
            .onKeyPress(KeyEquivalent("4")) { guard enabled, count > 3 else { return .ignored }; onSelect(3); return .handled }
            .onKeyPress(KeyEquivalent("r")) { guard enabled, count > 0 else { return .ignored }; onSelect(0); return .handled }
            .onKeyPress(KeyEquivalent("g")) { guard enabled, count > 1 else { return .ignored }; onSelect(1); return .handled }
            .onKeyPress(KeyEquivalent("y")) { guard enabled, count > 2 else { return .ignored }; onSelect(2); return .handled }
            .onKeyPress(KeyEquivalent("b")) { guard enabled, count > 3 else { return .ignored }; onSelect(3); return .handled }
    }
}

// MARK: - Command bus (phone controller → the active game)

/// Observe in a game view — the game takes each command once:
/// `.gameBusCommands { cmd in ... }`. Only the top-level game view
/// observes, so a command is never consumed twice.
extension View {
    func gameBusCommands(onCommand: @escaping (GameControlBus.Command) -> Void) -> some View {
        onChange(of: GameControlBus.shared.commandID) { _, _ in
            if let cmd = GameControlBus.shared.take() { onCommand(cmd) }
        }
    }
}

@MainActor @Observable
final class GameControlBus {
    static let shared = GameControlBus()

    enum Command: Equatable {
        case answer(Int)   // 0-based option index
        case up, down, left, right
        case select        // OK / confirm the highlighted option
        case back
        case replay
    }

    var command: Command?
    var commandID = UUID()

    /// What the phone page shows: the current game, and whether it takes answers.
    var currentGameTitle = ""
    var phoneAnswersSupported = false
    var lastAction = ""

    func send(_ command: Command) {
        self.command = command
        commandID = UUID()
    }

    /// Observe in a game view: `.onChange(of: GameControlBus.shared.commandID)`.
    func take() -> Command? {
        let c = command
        command = nil
        return c
    }
}

// MARK: - Best score, saved locally per game

enum GameBest {
    static func best(for key: String) -> Int { UserDefaults.standard.integer(forKey: "game.best.\(key)") }
    static func save(_ score: Int, for key: String) {
        if score > best(for: key) { UserDefaults.standard.set(score, forKey: "game.best.\(key)") }
    }
    static func label(for key: String) -> String {
        let b = best(for: key)
        return b > 0 ? "أفضل نتيجة: \(b)" : "لم تلعب بعد"
    }
}

// MARK: - Phone as a controller (local HTTP server + QR, no outside server)

/// Serves a small control page on the local network (same Wi-Fi) and
/// forwards taps to `GameControlBus`.
///
/// Honest limits — these are real, not fine print:
/// - It only works while this app is open in the foreground; tvOS
///   suspends the app (and the server) in the background.
/// - The phone must be on the same Wi-Fi network as the TV/Mac.
/// - The page is plain HTTP on the local network (no TLS); it never
///   leaves your home network and has no login — anyone on your Wi-Fi
///   could press buttons, which is the same trust as the remote itself.
/// - If the listener cannot start (port blocked, no network), `error`
///   is set and the sheet says so instead of pretending it works.
@Observable
final class PhoneControllerServer {
    static let shared = PhoneControllerServer()

    var running = false
    var urlString: String?
    var error: String?

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "aztv.phone-controller")

    var qrImage: CGImage? {
        guard let urlString else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(urlString.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
        return CIContext().createCGImage(scaled, from: scaled.extent)
    }

    func start() {
        guard !running else { return }
        error = nil
        do {
            let listener = try NWListener(using: .tcp, on: 0)
            self.listener = listener
            listener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        guard let port = self.listener?.port else { return }
                        let ip = Self.localIPAddress() ?? "localhost"
                        self.urlString = "http://\(ip):\(port.rawValue)/"
                        self.running = true
                    case .failed(let e):
                        self.error = "تعذّر تشغيل خادم التحكم: \(e.localizedDescription)"
                        self.running = false
                    case .cancelled:
                        self.running = false
                        self.urlString = nil
                    default: break
                    }
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                self?.handle(connection)
            }
            listener.start(queue: queue)
        } catch {
            self.error = "تعذّر تشغيل خادم التحكم: \(error.localizedDescription)"
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        running = false
        urlString = nil
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, _, _ in
            guard let self, let data, let request = String(data: data, encoding: .utf8) else {
                connection.cancel()
                return
            }
            let firstLine = request.split(separator: "\n").first.map(String.init) ?? ""
            let path = firstLine.split(separator: " ").dropFirst().first.map(String.init) ?? "/"
            if path == "/" || path.hasPrefix("/?") {
                self.send(connection, Self.controlPage, contentType: "text/html; charset=utf-8")
            } else if path.hasPrefix("/cmd") {
                let query = path.split(separator: "?", maxSplits: 1).last.map(String.init) ?? ""
                let value = query.split(separator: "&").first(where: { $0.hasPrefix("c=") })?.dropFirst(2).map(String.init) ?? ""
                Task { @MainActor in Self.dispatch(value) }
                self.send(connection, "OK")
            } else if path.hasPrefix("/state") {
                Task { @MainActor in
                    let bus = GameControlBus.shared
                    let json = """
                    {"game":"\(bus.currentGameTitle)","answers":\(bus.phoneAnswersSupported ? "true" : "false"),"last":"\(bus.lastAction)"}
                    """
                    self.send(connection, json, contentType: "application/json; charset=utf-8")
                }
            } else {
                self.send(connection, "not found", status: "404 Not Found")
            }
        }
    }

    private nonisolated func send(_ connection: NWConnection, _ body: String,
                                  status: String = "200 OK",
                                  contentType: String = "text/plain; charset=utf-8") {
        let data = Data(body.utf8)
        let header = "HTTP/1.1 \(status)\r\nContent-Type: \(contentType)\r\nContent-Length: \(data.count)\r\nConnection: close\r\n\r\n"
        var response = Data(header.utf8)
        response.append(data)
        connection.send(content: response, completion: .contentProcessed { _ in connection.cancel() })
    }

    @MainActor
    private static func dispatch(_ value: String) {
        let bus = GameControlBus.shared
        switch value {
        case "a0": bus.send(.answer(0)); bus.lastAction = "اخترت الإجابة ١"
        case "a1": bus.send(.answer(1)); bus.lastAction = "اخترت الإجابة ٢"
        case "a2": bus.send(.answer(2)); bus.lastAction = "اخترت الإجابة ٣"
        case "a3": bus.send(.answer(3)); bus.lastAction = "اخترت الإجابة ٤"
        case "up": bus.send(.up)
        case "down": bus.send(.down)
        case "left": bus.send(.left)
        case "right": bus.send(.right)
        case "ok": bus.send(.select); bus.lastAction = "تأكيد"
        case "back": bus.send(.back); bus.lastAction = "رجوع"
        case "replay": bus.send(.replay); bus.lastAction = "إعادة اللعب"
        default: break
        }
    }

    /// The device's LAN IPv4 address (Wi-Fi first), for the QR code.
    static func localIPAddress() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        var result: String?
        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let flags = Int32(ptr.pointee.ifa_flags)
            guard (flags & Int32(IFF_UP)) != 0, (flags & Int32(IFF_LOOPBACK)) == 0,
                  let addrPtr = ptr.pointee.ifa_addr else { continue }
            let addr = addrPtr.pointee
            guard addr.sa_family == UInt8(AF_INET) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let len = socklen_t(MemoryLayout<sockaddr_in>.size)
            if getnameinfo(addrPtr, len, &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                let name = String(cString: host)
                let ifname = String(cString: ptr.pointee.ifa_name)
                if ifname == "en0" { return name }
                result = result ?? name
            }
        }
        return result
    }

    /// The page the phone opens: 4 coloured answers, D-pad, OK, back, replay.
    static let controlPage = """
    <!DOCTYPE html><html lang="ar" dir="rtl"><head><meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no">
    <title>تحكم AZ TV</title>
    <style>
    body{background:#0f0f12;color:#f2ebdb;font-family:sans-serif;text-align:center;margin:0;padding:20px}
    h1{font-size:22px;margin:8px 0} p{color:#a8a29a;font-size:15px}
    .ans{display:block;width:100%;padding:18px;margin:10px 0;font-size:20px;font-weight:800;color:#fff;border:0;border-radius:14px}
    .a0{background:#e6332a}.a1{background:#22b573}.a2{background:#f5c21a;color:#111}.a3{background:#2942db}
    .pad{display:grid;grid-template-columns:1fr 1fr 1fr;gap:8px;max-width:320px;margin:18px auto}
    .pad button{padding:18px 0;font-size:22px;border-radius:12px;border:0;background:#211f1f;color:#f2ebdb}
    .ok{background:#f5c21a!important;color:#111!important;font-weight:800}
    .row{display:flex;gap:10px;max-width:320px;margin:10px auto}
    .row button{flex:1;padding:16px;font-size:18px;border-radius:12px;border:0;background:#211f1f;color:#f2ebdb}
    #st{margin-top:14px;font-size:15px;color:#f5c21a;min-height:20px}
    </style></head><body>
    <h1>🎮 تحكم AZ TV</h1>
    <p id="game">جارٍ الاتصال بالتلفاز…</p>
    <div id="answers">
    <button class="ans a0" onclick="cmd('a0')">١ — أحمر</button>
    <button class="ans a1" onclick="cmd('a1')">٢ — أخضر</button>
    <button class="ans a2" onclick="cmd('a2')">٣ — أصفر</button>
    <button class="ans a3" onclick="cmd('a3')">٤ — أزرق</button>
    </div>
    <div class="pad">
    <span></span><button onclick="cmd('up')">▲</button><span></span>
    <button onclick="cmd('left')">◀</button><button class="ok" onclick="cmd('ok')">تأكيد</button><button onclick="cmd('right')">▶</button>
    <span></span><button onclick="cmd('down')">▼</button><span></span>
    </div>
    <div class="row"><button onclick="cmd('replay')">↻ إعادة</button><button onclick="cmd('back')">⟵ رجوع</button></div>
    <div id="st"></div>
    <script>
    function cmd(c){fetch('/cmd?c='+c).catch(()=>{});}
    setInterval(()=>{fetch('/state').then(r=>r.json()).then(j=>{
      document.getElementById('game').textContent = j.game ? 'اللعبة: '+j.game : 'لا توجد لعبة مفتوحة';
      document.getElementById('answers').style.display = j.answers ? 'block' : 'none';
      document.getElementById('st').textContent = j.last || '';
    }).catch(()=>{});}, 2000);
    </script></body></html>
    """
}

/// Sheet (Mac) / full-screen (tvOS) with the QR code that turns the
/// phone into a controller.
struct PhoneControllerView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var server = PhoneControllerServer.shared

    var body: some View {
        VStack(alignment: .center, spacing: px(24)) {
            Text("التحكم من الجوال").font(.system(size: px(40), weight: .black))
            Text("افتح كاميرا الجوال ووجّهها إلى الرمز، ثم استخدم الأزرار للعب من الجوال.")
                .font(.system(size: px(22))).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if server.running, let url = server.urlString, let qr = server.qrImage {
                Image(decorative: qr, scale: 1)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: px(360), height: px(360))
                    .background(.white, in: RoundedRectangle(cornerRadius: px(20)))
                    .padding(px(16))
                Text(url).font(.system(size: px(20), weight: .bold)).monospaced()
                Text("الجوال والتلفاز على نفس شبكة الواي فاي، والتطبيق مفتوح.")
                    .font(.system(size: px(18))).foregroundStyle(.secondary)
                Text("الأزرار الملونة في صفحة الجوال = الإجابات ١-٤، والأسهم تتحرك بين الخيارات.")
                    .font(.system(size: px(18))).foregroundStyle(.secondary)
                Button("إيقاف التحكم من الجوال") { server.stop() }
            } else if let error = server.error {
                Text(error).font(.system(size: px(22), weight: .semibold)).foregroundStyle(QuizStyle.bad)
                    .multilineTextAlignment(.center)
                Text("بدلاً من ذلك: استخدم الريموت أو لوحة المفاتيح (الأرقام ١-٤ للإجابة).")
                    .font(.system(size: px(20))).foregroundStyle(.secondary)
                Button("حاول مرة ثانية") { server.start() }
            } else {
                ProgressView()
                    .onAppear { server.start() }
            }
            Button("إغلاق") { dismiss() }
                .font(.system(size: px(24), weight: .bold))
        }
        .padding(px(50))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
