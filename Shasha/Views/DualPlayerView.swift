import SwiftUI
#if os(tvOS)
import TVVLCKit
import UIKit
#else
import AppKit
import VLCKit
#endif

/// One channel in the two-channel mode (VLC on Mac, KSPlayer on Apple TV).
@MainActor
protocol DualStream: AnyObject {
    var engineName: String { get }
    func play()
    func pause()
    func stop()
    func setMuted(_ muted: Bool)
    func setVolume(_ volume: Float)
    /// The sound channel's own picture is only decoded while syncing side by side.
    func setPictureEnabled(_ on: Bool)
    func makeView(onReady: @escaping () -> Void) -> AnyView
    func info(name: String) -> StreamInfo
    /// 48x27 grey thumbnail of the picture on screen now, for automatic sync (nil = no frame yet).
    func grabThumbnail() async -> [Float]?
}

/// VLC-backed channel.
@MainActor
final class VLCDualStream: DualStream {
    let player = VLCMediaPlayer(options: ["--no-snapshot-preview", "--no-osd"])
    private var savedVideoTrack: Int32?
    private let pictureOnly: Bool

    init(url: URL, pictureOnly: Bool) {
        self.pictureOnly = pictureOnly
        let media = VLCMedia(url: url)
        media.addOption(":network-caching=1500")
        if pictureOnly { media.addOption(":no-audio") }
        player.media = media
    }

    var engineName: String { "VLC" }
    func play() { player.play() }
    func pause() { player.pause() }
    func stop() { player.stop() }
    func setMuted(_ muted: Bool) { player.audio?.isMuted = muted }
    func setVolume(_ volume: Float) { player.audio?.volume = Int32(volume * 100) }
    func setPictureEnabled(_ on: Bool) {
        if on {
            if let t = savedVideoTrack { player.currentVideoTrackIndex = t; savedVideoTrack = nil }
        } else {
            let current = player.currentVideoTrackIndex
            if current >= 0 { savedVideoTrack = current }
            player.currentVideoTrackIndex = -1
        }
    }
    func makeView(onReady: @escaping () -> Void) -> AnyView {
        AnyView(VLCDrawable(onReady: { [weak self] in self?.player.drawable = $0; onReady() }))
    }
    func info(name: String) -> StreamInfo { StreamInfoReader.fromVLC(player, name: name) }

    // VLC hands frames out only as snapshot files: a tiny one, taken off the main thread.
    private let snapQueue = DispatchQueue(label: "az.dual.snapshot")
    private let snapPath = FileManager.default.temporaryDirectory.appendingPathComponent("az-dual-\(UUID().uuidString).png")
    private var snapBusy = false
    func grabThumbnail() async -> [Float]? {
        guard !snapBusy, player.isPlaying else { return nil }
        snapBusy = true
        defer { snapBusy = false }
        nonisolated(unsafe) let p = player
        let path = snapPath
        return await withCheckedContinuation { (c: CheckedContinuation<[Float]?, Never>) in
            snapQueue.async {
                try? FileManager.default.removeItem(at: path)
                p.saveVideoSnapshot(at: path.path, withWidth: Int32(AutoSync.width), andHeight: Int32(AutoSync.height))
                c.resume(returning: AutoSync.thumbnail(file: path))
            }
        }
    }
    deinit { try? FileManager.default.removeItem(at: snapPath) }
}

/// Plays the picture of one channel and the sound of another, and lets the user line them up
/// by holding back either stream — like pausing one source on a remote until both match.
@Observable
@MainActor
final class DualPlaybackController {
    let videoChannel: Channel
    private(set) var audioChannel: Channel
    // Created on first use (when the screen actually appears): SwiftUI may build this screen more than
    // once, and players created up front would open extra connections that the IPTV account refuses.
    @ObservationIgnored private var videoStream: (any DualStream)?
    @ObservationIgnored private var audioStream: (any DualStream)?
    @ObservationIgnored private var stopped = false
    var video: any DualStream {
        if let videoStream { return videoStream }
        let s = Self.makeStream(videoChannel.url, picture: true)
        videoStream = s
        return s
    }
    var audio: any DualStream {
        if let audioStream { return audioStream }
        let s = Self.makeStream(audioChannel.url, picture: false)
        audioStream = s
        return s
    }
    @ObservationIgnored private var started = false

    private(set) var videoPaused = false
    private(set) var audioPaused = false
    /// Positive = sound is held back behind the picture; negative = picture held back behind the sound.
    private(set) var offset: Double = 0
    var step: Double = 0.5
    /// The commentator channel's volume (0…1). The didSet only
    /// touches a stream that already exists — creating one early
    /// would open an extra connection the IPTV account refuses.
    var volume: Float = 1 { didSet { audioStream?.setVolume(volume) } }
    /// Phase 7: the picture channel's own volume (0…1). 0 = muted
    /// (the original behaviour — the match picture plays silent
    /// while the commentator talks); above 0 the picture channel is
    /// unmuted and mixed in at this level.
    var videoVolume: Float = 0 {
        didSet {
            videoStream?.setMuted(videoVolume <= 0)
            if videoVolume > 0 { videoStream?.setVolume(videoVolume) }
        }
    }
    /// Phase 7: a saved combo's offset, applied once both streams
    /// are running (see startBoth).
    @ObservationIgnored private var initialOffset: Double = 0

    private var videoPausedAt: Date?
    private var audioPausedAt: Date?
    private var videoHolds = 0
    private var audioHolds = 0

    static let steps: [Double] = [0.1, 0.25, 0.5, 1, 2, 5]

    /// Line the two channels up by themselves as soon as both play (off: only when you press the sync button).
    let autoSyncOnStart: Bool

    init(video: Channel, audio: Channel, autoSync: Bool = false,
         offset: Double = 0, videoVolume: Float = 0, audioVolume: Float = 1) {
        videoChannel = video
        audioChannel = audio
        autoSyncOnStart = autoSync
        initialOffset = offset
        self.videoVolume = videoVolume
        self.volume = audioVolume
    }

    // MARK: Automatic sync (same steps as the Android build)

    /// Shown on screen while it works / when it is done.
    var syncStatus: String?
    private(set) var syncing = false
    @ObservationIgnored private var syncTask: Task<Void, Never>?
    /// True while both pictures are being recorded (a manual change then spoils the measurement).
    @ObservationIgnored private var recording = false
    @ObservationIgnored private var verifyPasses = 0
    @ObservationIgnored private var weakTries = 0
    /// Set by the screen: whether both pictures are on screen (automatic sync needs them side by side).
    @ObservationIgnored var bothPicturesShown: () -> Bool = { true }
    /// Called with a short message for the toast.
    @ObservationIgnored var onSyncMessage: (String) -> Void = { _ in }

    func startAutoSync() {
        if syncing { cancelAutoSync("أُلغيت المزامنة"); return }
        verifyPasses = 0
        weakTries = 0
        runSync(verify: false, after: 0)
    }

    func cancelAutoSync(_ why: String? = nil) {
        guard syncing || syncTask != nil else { return }
        syncTask?.cancel()
        syncTask = nil
        syncing = false
        recording = false
        syncStatus = nil
        if let why { onSyncMessage(why) }
    }

    private func runSync(verify: Bool, after delay: Double) {
        syncTask?.cancel()
        syncing = true
        syncTask = Task { @MainActor [weak self] in
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard let self, !Task.isCancelled, !self.stopped else { return }
            guard self.bothPicturesShown() else { self.syncing = false; self.syncStatus = nil; return }
            if self.videoPaused { self.toggleVideo() }
            if self.audioPaused { self.toggleAudio() }
            let seconds = verify ? 14 : 15, range = verify ? 4 : 15
            let label = verify ? "🔄 تدقيق المزامنة…" : "🔄 جارِ مطابقة القناتين…"
            self.syncStatus = "\(label) \(seconds) ث"
            let video = self.video, audio = self.audio
            self.recording = true
            defer { self.recording = false }
            let result = await AutoSync.run(seconds: seconds, maxLag: range,
                                            picture: { await video.grabThumbnail() },
                                            sound: { await audio.grabThumbnail() },
                                            progress: { [weak self] left in
                                                // a stopped sync must not put its banner back
                                                guard !Task.isCancelled else { return }
                                                self?.syncStatus = "\(label) \(left) ث"
                                            })
            guard !Task.isCancelled, !self.stopped else {
                if !self.syncing { self.syncStatus = nil }
                return
            }
            self.syncing = false
            self.syncStatus = nil
            self.syncTask = nil
            self.handle(result, verify: verify)
        }
    }

    private func handle(_ result: Result<AutoSync.Match, AutoSync.Failure>, verify: Bool) {
        switch result {
        case .success(let m):
            let lag = m.lag, value = abs(lag)
            if verify && value < 0.2 { onSyncMessage("✓ القناتان متزامنتان — \(offsetText)"); return }
            if value >= 0.05 {
                // lag > 0: the sound channel is behind, so the picture waits (and the other way round)
                if lag > 0 { offset -= value } else { offset += value }
                hold(isAudio: lag < 0, seconds: value)
            }
            onSyncMessage((lag > 0 ? "✓ تم تأخير الصورة " : "✓ تم تأخير الصوت ") + String(format: "%.1f ث", value))
            // check again (and fine-tune) until the two agree, at most three checks
            if verifyPasses < 3 {
                verifyPasses += 1
                runSync(verify: true, after: value + 2.5)
            }
        case .failure(.weak) where !verify && weakTries < 2:
            // nothing distinctive happened on screen (slow pan, still shot): look at the next half minute
            weakTries += 1
            onSyncMessage("🔄 أحتاج لقطات أوضح… محاولة \(weakTries + 1) من 3")
            runSync(verify: false, after: 1)
        case .failure(.cancelled):
            break
        case .failure(let f):
            if verify { onSyncMessage("✓ تمت المزامنة — \(offsetText)"); return }
            onSyncMessage(f == .noFrame ? "تعذرت المزامنة: صورة إحدى القناتين لا تظهر"
                                        : "ما قدرت أطابقهم تلقائياً (ربما الصورتان مختلفتان) — طابق بأزرار الإيقاف والتأخير")
        }
    }

    /// Apple TV: KSPlayer (hardware decoding, real HDR, the picture channel sets the TV's mode).
    /// Internal (not private) on purpose: the Phase 3 Multiview reuses the
    /// same stream factory instead of building a second player stack.
    static func makeStream(_ url: URL, picture: Bool) -> any DualStream {
        #if os(tvOS) && canImport(KSPlayer)
        let stream = KSDualStream(url: url, drivesDisplay: picture)
        if picture { stream.setMuted(true) }
        return stream
        #else
        return VLCDualStream(url: url, pictureOnly: picture)
        #endif
    }

    var engineName: String { video.engineName }

    @ObservationIgnored private var videoReady = false
    @ObservationIgnored private var audioViewReady = false

    /// The picture channel's surface.
    func videoView() -> AnyView {
        video.makeView { [weak self] in self?.videoReady = true; self?.startWhenReady() }
    }

    @ObservationIgnored private var audioPictureOn = true

    /// Second screen (sync mode): the sound channel's own picture.
    func audioView() -> AnyView {
        if !audioPictureOn {
            audioPictureOn = true
            audio.setPictureEnabled(true)
        }
        return audio.makeView { [weak self] in self?.audioViewReady = true; self?.startWhenReady() }
    }

    /// Sync done: stop decoding the sound channel's picture.
    func applySync() {
        guard audioPictureOn else { return }
        audioPictureOn = false
        audio.setPictureEnabled(false)
    }

    /// Both channels start together, once their surfaces exist.
    private func startWhenReady() {
        guard !started, videoReady else { return }
        if !audioViewReady {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(400))
                if !started { startBoth() }
            }
            return
        }
        startBoth()
    }

    /// Starts both streams, then replays a saved combo's sync offset
    /// (one stream is held for the difference the moment both run).
    private func startBoth() {
        started = true
        video.play()
        audio.play()
        ensureAudible()
        scheduleAutoSync()
        if initialOffset != 0 {
            let pending = initialOffset
            initialOffset = 0
            setOffset(pending)
        }
    }

    /// First automatic sync: once both channels have been playing for a few seconds.
    private func scheduleAutoSync() {
        guard autoSyncOnStart else {
            onSyncMessage("لمطابقة القناتين اضغط «مزامنة تلقائية» (١٥ ثانية)")
            return
        }
        onSyncMessage("🔄 ستتم مزامنة القناتين تلقائياً بعد بدء التشغيل…")
        verifyPasses = 0
        weakTries = 0
        runSync(verify: false, after: 8)
    }

    func stop() {
        guard !stopped else { return }
        stopped = true
        syncTask?.cancel()
        videoStream?.stop()
        audioStream?.stop()
    }

    func changeAudio(to channel: Channel) {
        audioStream?.stop()
        audioChannel = channel
        audioStream = Self.makeStream(channel.url, picture: false)
        audioPictureOn = true
        offset = 0
        initialOffset = 0
        audioPaused = false
        audioPausedAt = nil
        audio.play()
        ensureAudible()
        cancelAutoSync()
        if autoSyncOnStart { verifyPasses = 0; weakTries = 0; runSync(verify: false, after: 8) }
    }

    // MARK: Phase 7 — direct sync offset (-5…+5 s, 0.1 s steps)

    /// Sets the sync offset directly: positive = the sound channel
    /// lags the picture. Uses the same pause-hold as the manual
    /// delay buttons (the lagging stream is held for the difference,
    /// then both run on together), so a saved combo replays exactly
    /// the delay its owner set. While a stream is paused the hold
    /// still counts in wall-clock time — the paused stream was frozen
    /// anyway — so the offset stays right when it resumes.
    func setOffset(_ target: Double) {
        if recording { cancelManual() }
        let rounded = (target * 10).rounded() / 10
        let value = min(5, max(-5, rounded))
        let delta = value - offset
        guard abs(delta) >= 0.05 else { offset = value; return }
        offset = value
        hold(isAudio: delta > 0, seconds: abs(delta))
    }

    /// Back to both channels in step (no delay either way).
    func resetOffset() { setOffset(0) }

    /// One 0.1 s step towards (or away from) the sound lagging.
    func nudgeOffset(by step: Double) { setOffset(offset + step) }

    // MARK: Phase 7 — pause both together, volumes per source

    /// Pause/resume both streams together. Pausing the picture pauses
    /// the commentator too, so the two never drift apart while you
    /// are away — the single-stream toggles in the panel stay for
    /// sync work only. (Each toggle accounts its own paused time, so
    /// pausing and resuming both together leaves the offset as it was.)
    var allPaused: Bool { videoPaused && audioPaused }

    func toggleAll() {
        if recording { cancelManual() }
        if videoPaused && audioPaused {
            toggleVideo()
            toggleAudio()
        } else {
            if !videoPaused { toggleVideo() }
            if !audioPaused { toggleAudio() }
        }
    }

    /// Steps of 10%, clamped to 0…100%.
    func changeVideoVolume(by delta: Float) {
        videoVolume = min(1, max(0, ((videoVolume + delta) * 10).rounded() / 10))
    }

    // MARK: Pause / resume each source

    func toggleAudio() {
        if recording { cancelManual() }
        if audioPaused {
            if let since = audioPausedAt { offset += Date().timeIntervalSince(since) }
            audioPaused = false
            audioPausedAt = nil
            if audioHolds == 0 { audio.play() }
        } else {
            audioPaused = true
            audioPausedAt = Date()
            audio.pause()
        }
    }

    func toggleVideo() {
        if recording { cancelManual() }
        if videoPaused {
            if let since = videoPausedAt { offset -= Date().timeIntervalSince(since) }
            videoPaused = false
            videoPausedAt = nil
            if videoHolds == 0 { video.play() }
        } else {
            videoPaused = true
            videoPausedAt = Date()
            video.pause()
        }
    }

    // MARK: Fine nudges (pause one source for a precise moment)

    /// A manual change while the automatic sync records would spoil its measurement.
    private func cancelManual() { cancelAutoSync("أُلغيت المزامنة التلقائية") }

    func delayAudio() {
        guard !audioPaused else { return }
        if recording { cancelManual() }
        offset += step
        hold(isAudio: true, seconds: step)
    }

    func delayVideo() {
        guard !videoPaused else { return }
        if recording { cancelManual() }
        offset -= step
        hold(isAudio: false, seconds: step)
    }

    @ObservationIgnored private var audioHoldUntil = Date.distantPast
    @ObservationIgnored private var videoHoldUntil = Date.distantPast

    /// Pauses one stream; repeated presses add up (2 × 0.5 s = a real 1 s delay).
    private func hold(isAudio: Bool, seconds: Double) {
        let now = Date()
        let start = max(now, isAudio ? audioHoldUntil : videoHoldUntil)
        let until = start.addingTimeInterval(seconds)
        if isAudio { audioHoldUntil = until; audioHolds += 1 } else { videoHoldUntil = until; videoHolds += 1 }
        (isAudio ? audio : video).pause()
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(until.timeIntervalSince(now)))
            if isAudio {
                audioHolds -= 1
                if audioHolds == 0 && !audioPaused { audio.play() }
            } else {
                videoHolds -= 1
                if videoHolds == 0 && !videoPaused { video.play() }
            }
        }
    }

    func cycleStep() {
        let index = Self.steps.firstIndex(of: step) ?? 0
        step = Self.steps[(index + 1) % Self.steps.count]
    }

    /// Engines can keep a muted/zero output from an earlier session; force the chosen level once audio starts.
    private func ensureAudible() {
        Task { @MainActor in
            for _ in 0..<5 {
                try? await Task.sleep(for: .seconds(1))
                audio.setMuted(false)
                audio.setVolume(volume)
                // Phase 7: the picture channel is audible only when
                // its own volume is above zero — otherwise it stays
                // muted, as before.
                video.setMuted(videoVolume <= 0)
                if videoVolume > 0 { video.setVolume(videoVolume) }
            }
        }
    }

    /// Steps of 10%, clamped to 0…100%.
    func changeVolume(by delta: Float) {
        volume = min(1, max(0, ((volume + delta) * 10).rounded() / 10))
    }

    var offsetText: String {
        let value = abs(offset)
        if value < 0.05 { return "بدون تأخير" }
        let s = String(format: "%.2f", value)
        return offset > 0 ? "الصوت مؤخَّر \(s) ث" : "الصورة مؤخَّرة \(s) ث"
    }
}

/// Bare video surface (no system controls) so the remote drives our own sync controls.


struct DualPlayerView: View {
    let request: DualRequest
    @State private var controller: DualPlaybackController
    @State private var panelVisible = true
    @State private var visible = false
    @State private var hideTask: Task<Void, Never>?
    @State private var toast: String?
    @State private var toastTask: Task<Void, Never>?
    @State private var choosingAudio = false
    /// Phase 7: saving this pairing, and reopening a saved one.
    @State private var showSaveCombo = false
    @State private var showCombos = false
    @FocusState private var catcherFocused: Bool
    /// Which panel button the remote is on (panel open = the remote moves between buttons).
    @FocusState private var focusedControl: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(IPTVStore.self) private var iptv

    var onClose: (() -> Void)? = nil
    @State private var syncMode = true
    @State private var info = StreamInfoModel()

    init(request: DualRequest, controller: DualPlaybackController? = nil, onClose: (() -> Void)? = nil) {
        self.request = request
        self.onClose = onClose
        // Phase 7: a saved combo replays its own offset and volumes.
        _controller = State(initialValue: controller ?? DualPlaybackController(
            video: request.video, audio: request.audio,
            offset: request.offset, videoVolume: request.videoVolume, audioVolume: request.audioVolume))
    }

    private func close() {
        controller.stop()
        if let onClose { onClose() } else { dismiss() }
    }

    /// Phase 7: reopen a saved combo — the current dual screen closes
    /// first, then the combo opens with its own sync offset and
    /// volumes (the same 600 ms hand-off the audio picker uses).
    private func openCombo(_ combo: DualAudioCombo) {
        guard let pair = DualAudioComboStore.shared.resolve(combo, in: iptv.allChannels) else {
            flash("تعذّر فتح التركيبة — رابط إحدى القناتين لم يعد صالحاً")
            return
        }
        showCombos = false
        close()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            iptv.dual = DualRequest(video: pair.video, audio: pair.audio,
                                    offset: combo.offset, videoVolume: combo.videoVolume,
                                    audioVolume: combo.audioVolume)
        }
    }

    /// Side by side while syncing, the picture channel alone afterwards.
    private var screens: some View {
        GeometryReader { geo in
            let half = (geo.size.width - 12) / 2
            // Leave room for the control panel under the two screens.
            let paneHeight = syncMode ? min(half * 9 / 16, geo.size.height - px(330)) : geo.size.height
            HStack(alignment: .top, spacing: syncMode ? 12 : 0) {
                controller.videoView()
                    .frame(width: syncMode ? half : geo.size.width, height: paneHeight)
                    .overlay(alignment: .bottomLeading) { if syncMode && panelVisible { paneLabel("الصورة", controller.videoChannel.name, "tv") } }
                if syncMode {
                    controller.audioView()
                        .frame(width: half, height: paneHeight)
                        .overlay(alignment: .bottomLeading) { if panelVisible { paneLabel("الصوت", controller.audioChannel.name, "speaker.wave.2.fill") } }
                }
            }
            .padding(.top, syncMode ? px(60) : 0)
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        }
        .environment(\.layoutDirection, .leftToRight)
        .animation(.smooth(duration: Theme.motionSlow), value: syncMode)
    }

    private func paneLabel(_ role: String, _ name: String, _ icon: String) -> some View {
        // 2026-12-08: the label used to size itself from its text, so a
        // long channel name ran past the pane and the "الصورة:" end was
        // cut off at the pane edge. It now takes at most the pane width
        // and truncates the name instead of overflowing it.
        Label("\(role): \(name)", systemImage: icon)
            .font(.system(size: px(22), weight: .bold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .truncationMode(.tail)
            .padding(.horizontal, px(14)).padding(.vertical, px(8))
            .background(.black.opacity(0.65), in: Capsule())
            .padding(px(12))
            .frame(maxWidth: .infinity, alignment: .leading)
            .environment(\.layoutDirection, .rightToLeft)
    }

    private func applyAndFullScreen() {
        controller.cancelAutoSync()
        controller.applySync()
        syncMode = false
        hidePanel()
        flash("✓ اعتُمدت المزامنة — \(controller.offsetText)")
        #if os(macOS)
        if let window = NSApp.keyWindow, !window.styleMask.contains(.fullScreen) { window.toggleFullScreen(nil) }
        #endif
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            screens
                .ignoresSafeArea()

            // Invisible focus target: receives remote presses while the panel is hidden.
            Color.clear
                .contentShape(Rectangle())
                .focusable(!panelVisible)
                .disabled(panelVisible)
                .focusEffectDisabled()
                .focused($catcherFocused)
                .onTapGesture { showPanel() }
                .ignoresSafeArea()
                .environment(\.layoutDirection, .leftToRight)
                .onMoveCommand { direction in
                    switch direction {
                    case .left: controller.delayAudio(); flash("⏪ تأخير الصوت \(stepText) — \(controller.offsetText)")
                    case .right: controller.delayVideo(); flash("⏩ تأخير الصورة \(stepText) — \(controller.offsetText)")
                    case .up: controller.changeVolume(by: 0.1); flash("🔊 الصوت \(Int(controller.volume * 100))٪")
                    case .down: controller.changeVolume(by: -0.1); flash("🔉 الصوت \(Int(controller.volume * 100))٪")
                    @unknown default: break
                    }
                }

            if panelVisible {
                panel
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            #if os(macOS)
            if !panelVisible {
                // Always-reachable way back to the sync panel on Mac.
                Button { showPanel() } label: {
                    Label("التحكم", systemImage: "slider.horizontal.3")
                        .padding(.horizontal, 6)
                }
                .controlSize(.large)
                .opacity(0.85)
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .transition(.opacity)
            }
            #endif

            // The ⓘ button follows the sync panel: it fades out with the
            // panel on the same auto-hide timer (`scheduleHide`) and comes
            // back with it — never a fixed button on the picture.
            StreamInfoCorner(model: info, controlsVisible: panelVisible)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .environment(\.layoutDirection, .leftToRight)

            if let status = controller.syncStatus {
                Label(status, systemImage: "waveform.path.ecg")
                    .font(.title3.weight(.semibold))
                    .padding(.horizontal, 30).padding(.vertical, 16)
                    .background(Theme.red, in: Capsule())
                    .foregroundStyle(.white)
                    .contentTransition(.numericText())
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, toast == nil ? 60 : 140)
            }

            if let toast {
                Text(toast)
                    .font(.title3.weight(.semibold))
                    .padding(.horizontal, 30).padding(.vertical, 16)
                    .background(.ultraThinMaterial, in: Capsule())
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, 60)
                    .transition(.opacity.combined(with: .scale(scale: 0.95)))
            }
        }
        .background(Color.black)
        .onPlayPause {
            // Phase 7: one press pauses the picture AND the
            // commentator, so the two never drift apart.
            controller.toggleAll()
            flash(controller.allPaused ? "⏸ الصورة والصوت متوقفان معاً"
                                       : "▶️ الصورة والصوت يعملان — \(controller.offsetText)")
            if panelVisible { scheduleHide() }
        }
        .onExitCommand {
            if panelVisible && !syncMode {
                hidePanel()
            } else {
                close()
            }
        }
        .onChange(of: focusedControl) { _, value in
            if value != nil { scheduleHide() }      // moving between buttons keeps the panel open
        }
        .onChange(of: syncMode) { _, _ in if panelVisible { focusFirstControl() } }
        .onAppear {
            visible = true
            PlaybackSettings.configureAudioSession()
            panelVisible = true          // sync mode starts with the controls open
            focusFirstControl()
            let controller = controller
            let sync = $syncMode
            controller.bothPicturesShown = { sync.wrappedValue }
            controller.onSyncMessage = { text in flash(text) }
            info.reader = {
                StreamInfoReader.dual(video: controller.video.info(name: controller.videoChannel.name),
                                      audio: controller.audio.info(name: controller.audioChannel.name),
                                      videoName: controller.videoChannel.name, audioName: controller.audioChannel.name,
                                      engine: controller.engineName)
            }
        }
        .onDisappear {
            // A presentation change can briefly hide and show this screen: only stop when it's really gone.
            let controller = controller
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(600))
                if !visible { controller.stop() }
            }
            visible = false
        }
        // Mac: keyboard acts as the remote even while the panel is visible; moving the mouse shows the panel.
        .macRemoteKeys { key in handleMacKey(key) }
        #if os(macOS)
        .onContinuousHover { phase in
            if case .active = phase { showPanel() }
        }
        #endif
        .fullScreen(isPresented: $choosingAudio) {
            ChannelPickerView(title: "اختر قناة الصوت", exclude: controller.videoChannel) { channel in
                controller.changeAudio(to: channel)
                choosingAudio = false
                flash("🔊 الصوت من: \(channel.name)")
            }
        }
        // Phase 7: save this pairing, or reopen a saved one.
        .sheet(isPresented: $showSaveCombo) {
            DualComboSaveSheet(video: controller.videoChannel, audio: controller.audioChannel,
                               offset: controller.offset, videoVolume: controller.videoVolume,
                               audioVolume: controller.volume) {
                flash("✓ حُفظت التركيبة")
            }
        }
        .sheet(isPresented: $showCombos) {
            DualComboListSheet { combo in openCombo(combo) }
        }
        .animation(.smooth(duration: Theme.motionStandard), value: panelVisible)
        .animation(.smooth(duration: Theme.motionStandard), value: toast)
    }

    private var stepText: String { String(format: "%g ث", controller.step) }

    private func handleMacKey(_ key: RemoteKey) {
        if key != .exit { showPanel() }
        switch key {
        case .left: controller.delayAudio(); flash("⏪ تأخير الصوت \(stepText) — \(controller.offsetText)")
        case .right: controller.delayVideo(); flash("⏩ تأخير الصورة \(stepText) — \(controller.offsetText)")
        case .up: controller.changeVolume(by: 0.1); flash("🔊 الصوت \(Int(controller.volume * 100))٪")
        case .down: controller.changeVolume(by: -0.1); flash("🔉 الصوت \(Int(controller.volume * 100))٪")
        case .playPause:
            // Phase 7: one press pauses the picture AND the commentator.
            controller.toggleAll()
            flash(controller.allPaused ? "⏸ الصورة والصوت متوقفان معاً"
                                       : "▶️ الصورة والصوت يعملان — \(controller.offsetText)")
        case .exit:
            close()
        case .info:
            info.toggle()
        case .options:
            break
        }
    }

    private var shortcutsHint: String {
        #if os(macOS)
        "لوحة المفاتيح:  المسافة إيقاف/تشغيل الصورة والصوت معاً  ·  ← تأخير الصوت  ·  → تأخير الصورة  ·  ↑↓ مستوى صوت المعلق  ·  Esc خروج"
        #else
        "القائمة ظاهرة: حرّك بالريموت بين الأزرار واضغط للاختيار · رجوع يخفيها  —  وهي مخفية: ⏯ إيقاف/تشغيل الصورة والصوت معاً · ◀︎▶︎ تأخير · ▲▼ مستوى صوت المعلق · اضغط لإظهارها"
        #endif
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 16) {
            // 2026-12-08: the old single-row header (two channel names
            // + Spacer + three readouts in one HStack) ran out of room
            // on a Mac window and the names were cut off. Two calm rows
            // now: the channels on their own row (each truncates), the
            // volumes and offset as small chips on the second row — the
            // header can no longer overflow the panel whatever the
            // channel names are.
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 24) {
                    Label(controller.videoChannel.name, systemImage: "tv")
                        .lineLimit(1)
                    Label(controller.audioChannel.name, systemImage: "speaker.wave.2.fill")
                        .lineLimit(1)
                }
                .font(.callout)
                HStack(spacing: 10) {
                    // Phase 7: both volumes in view — the picture channel
                    // (0% = muted) and the commentator channel.
                    statusChip("الصورة \(Int((controller.videoVolume * 100).rounded()))٪",
                               systemImage: controller.videoVolume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill",
                               tint: .secondary)
                    statusChip("الصوت \(Int((controller.volume * 100).rounded()))٪",
                               systemImage: controller.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill",
                               tint: controller.volume == 0 ? Theme.red : .secondary)
                    statusChip(controller.offsetText, systemImage: "arrow.left.and.right",
                               tint: abs(controller.offset) < 0.05 ? .secondary : Theme.red)
                }
                .font(.headline)
            }

            ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                if syncMode {
                    Button { applyAndFullScreen() } label: {
                        DualControlTile(title: "اعتماد وملء الشاشة", icon: "checkmark.circle.fill", highlight: true)
                    }
                    .buttonStyle(.plain)
                    .focused($focusedControl, equals: "apply")
                } else {
                    control("وضع المزامنة", "rectangle.split.2x1") {
                        syncMode = true
                        showPanel()
                    }
                }
                if syncMode {
                    control(controller.syncing ? "إيقاف المزامنة" : "مزامنة تلقائية",
                            controller.syncing ? "xmark.circle" : "wand.and.stars") { controller.startAutoSync() }
                }
                control("تفاصيل البث", "info.circle") { info.toggle() }
                // Phase 7: one press pauses picture AND sound together.
                control(controller.allPaused ? "تشغيل الكل" : "إيقاف الكل", "pause.circle.fill") {
                    controller.toggleAll()
                    flash(controller.allPaused ? "⏸ الصورة والصوت متوقفان معاً"
                                               : "▶️ الصورة والصوت يعملان — \(controller.offsetText)")
                }
                control(controller.videoPaused ? "تشغيل الصورة" : "إيقاف الصورة",
                        controller.videoPaused ? "play.fill" : "pause.fill") { controller.toggleVideo() }
                control(controller.audioPaused ? "تشغيل الصوت" : "إيقاف الصوت",
                        controller.audioPaused ? "play.fill" : "pause.fill") { controller.toggleAudio() }
                // Phase 7: set the sync offset directly (-5…+5 s, 0.1 s steps).
                control("إزاحة −0.1 ث", "minus.circle.fill") {
                    controller.nudgeOffset(by: -0.1)
                    flash("الإزاحة: \(controller.offsetText)")
                }
                control("إزاحة +0.1 ث", "plus.circle.fill") {
                    controller.nudgeOffset(by: 0.1)
                    flash("الإزاحة: \(controller.offsetText)")
                }
                control("تصفير الإزاحة", "arrow.counterclockwise.circle.fill") {
                    controller.resetOffset()
                    flash("الإزاحة: \(controller.offsetText)")
                }
                control("تأخير الصوت", "speaker.wave.2.circle") { controller.delayAudio() }
                control("تأخير الصورة", "film") { controller.delayVideo() }
                control("الخطوة \(stepText)", "ruler") { controller.cycleStep() }
                // Phase 7: a volume for each source, not just the commentator.
                control("صوت الصورة −", "speaker.wave.1.fill") {
                    controller.changeVideoVolume(by: -0.1)
                    flash("🔊 صوت الصورة \(Int((controller.videoVolume * 100).rounded()))٪")
                }
                control("صوت الصورة +", "speaker.wave.3.fill") {
                    controller.changeVideoVolume(by: 0.1)
                    flash("🔊 صوت الصورة \(Int((controller.videoVolume * 100).rounded()))٪")
                }
                control("صوت المعلق −", "speaker.minus.fill") {
                    controller.changeVolume(by: -0.1)
                    flash("🔊 صوت المعلق \(Int((controller.volume * 100).rounded()))٪")
                }
                control("صوت المعلق +", "speaker.plus.fill") {
                    controller.changeVolume(by: 0.1)
                    flash("🔊 صوت المعلق \(Int((controller.volume * 100).rounded()))٪")
                }
                // Phase 7: save this pairing, or reopen a saved one.
                control("حفظ التركيبة", "bookmark.fill") { showSaveCombo = true }
                control("تركيباتي (\(DualAudioComboStore.shared.combos.count))", "list.bullet") { showCombos = true }
                control("قناة صوت أخرى", "arrow.triangle.2.circlepath") { choosingAudio = true }
            }
            .padding(.vertical, 16)
            .padding(.horizontal, 8)
            }
            // 2026-12-08: this used `.scrollClipDisabled()`, which let
            // the button row paint past the panel's rounded edge — the
            // buttons visibly "left the box". The row still scrolls
            // horizontally when it is wider than the panel, but it is
            // clipped to the panel now.
            .focusSection()

            Text(shortcutsHint)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .padding(24)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
        #if os(macOS)
        // A Mac window is far narrower than a TV: cap the panel so it
        // stays a calm centred card instead of a wall-wide strip.
        .frame(maxWidth: 1180)
        #endif
        .padding(20)
    }

    /// One small status readout in the panel header (volume / offset):
    /// a quiet pill, red only when it needs attention.
    private func statusChip(_ text: String, systemImage: String, tint: Color) -> some View {
        Label(text, systemImage: systemImage)
            .foregroundStyle(tint)
            .contentTransition(.numericText())
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Color.white.opacity(0.08), in: Capsule())
            .lineLimit(1)
    }

    private func control(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button {
            action()
            scheduleHide()
        } label: {
            DualControlTile(title: title, icon: icon)
        }
        #if os(tvOS)
        .buttonStyle(.plain)
        #else
        .tint(nil)
        #endif
        .focused($focusedControl, equals: icon)
    }

    private func showPanel() {
        let wasHidden = !panelVisible
        panelVisible = true
        scheduleHide()
        if wasHidden { focusFirstControl() }
    }

    /// Put the remote on the panel's first button (the hidden shortcut layer must not keep it).
    private func focusFirstControl() {
        catcherFocused = false
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            focusedControl = syncMode ? "apply" : "rectangle.split.2x1"
        }
    }

    private func hidePanel() {
        hideTask?.cancel()
        panelVisible = false
        catcherFocused = true
    }

    private func scheduleHide() {
        hideTask?.cancel()
        guard !syncMode else { return }        // controls stay open while syncing
        hideTask = Task {
            try? await Task.sleep(for: .seconds(7))
            if !Task.isCancelled && !choosingAudio { hidePanel() }
        }
    }

    private func flash(_ text: String) {
        toast = text
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(for: .seconds(2.5))
            if !Task.isCancelled { toast = nil }
        }
    }
}

/// Searchable channel list across all loaded playlists.
struct ChannelPickerView: View {
    let title: String
    var exclude: Channel?
    /// Shown first while the search is empty (e.g. the match's Arabic channels).
    var suggested: [Channel] = []
    var note: String? = nil
    let onPick: (Channel) -> Void

    @Environment(IPTVStore.self) private var iptv
    @State private var query = ""

    private var results: [Channel] {
        let all = iptv.allChannels.filter { $0.id != exclude?.id }
        let term = query.trimmingCharacters(in: .whitespaces)
        guard !term.isEmpty else { return Array(all.prefix(300)) }
        return Array(all.lazy.filter {
            $0.name.localizedCaseInsensitiveContains(term) || $0.group.localizedCaseInsensitiveContains(term)
        }.prefix(300))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let note {
                    Text(note).font(.callout).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 20)
                }
                if !suggested.isEmpty && query.trimmingCharacters(in: .whitespaces).isEmpty {
                    Text("مقترحة").font(.headline).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 20)
                    grid(suggested)
                    Text("كل القنوات").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                }
                grid(results)
            }
            .searchable(text: $query, prompt: "ابحث عن قناة")
            .navigationTitle(title)
        }
    }

    private func grid(_ items: [Channel]) -> some View {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: px(300), maximum: px(300)), spacing: px(40))],
                          alignment: .leading, spacing: 50) {
                    ForEach(items) { channel in
                        VStack(spacing: 12) {
                            Button { onPick(channel) } label: {
                                RemoteImage(url: channel.logo, width: px(300), height: px(170), fit: true, placeholder: "tv")
                                    .background(Color.white.opacity(0.05))
                            }
                            .cardButtonStyle()
                            Text(channel.name).font(.caption).lineLimit(1).frame(width: px(300))
                            Text(channel.group).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
                .padding(.vertical, 30)
    }
}

/// Panel button face: clearly lifts and turns light when the remote is on it.
private struct DualControlTile: View {
    let title: String
    let icon: String
    var highlight = false
    @Environment(\.isFocused) private var focused

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(highlight ? .title2 : .title3)
            // 2026-12-08: the title used `.fixedSize()`, so a long label
            // forced its tile wider than the panel and pushed the row
            // out of the box. Titles now wrap to two lines inside a
            // fixed tile instead of stretching it.
            Text(title).font(highlight ? .caption.bold() : .caption2.weight(.semibold))
                .lineLimit(2).multilineTextAlignment(.center)
        }
        .frame(minWidth: highlight ? 160 : 124, maxWidth: highlight ? 180 : 148, minHeight: 92)
        .padding(.horizontal, 10)
        .foregroundStyle(focused ? Theme.ink : (highlight ? Theme.ink : .white))
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(focused ? Color.white : (highlight ? Theme.red : Color.white.opacity(0.12)))
        )
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(focused ? Theme.red : .clear, lineWidth: 3))
        .scaleEffect(focused ? 1.06 : 1)
        .shadow(color: .black.opacity(focused ? 0.5 : 0), radius: 14, y: 8)
        .animation(.easeOut(duration: Theme.motionFast), value: focused)
    }
}

/// Phase 7: name and save the current picture+sound pairing.
/// Internal (not private) so the channel menu can open the list sheet too.
struct DualComboSaveSheet: View {
    let video: Channel
    let audio: Channel
    let offset: Double
    let videoVolume: Float
    let audioVolume: Float
    var onSaved: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("اسم التركيبة") {
                    TextField("مثال: مباراة الهلال — معلق عربي", text: $name)
                }
                Section {
                    Text("الصورة: \(video.name)")
                    Text("الصوت: \(audio.name)")
                    Text("الإزاحة: \(offsetText) · صوت الصورة \(Int((videoVolume * 100).rounded()))٪ · صوت المعلق \(Int((audioVolume * 100).rounded()))٪")
                }
                Section {
                    Button("حفظ التركيبة") {
                        DualAudioComboStore.shared.save(name: name, video: video, audio: audio,
                                                        offset: offset, videoVolume: videoVolume,
                                                        audioVolume: audioVolume)
                        onSaved()
                        dismiss()
                    }
                    Button("إلغاء", role: .cancel) { dismiss() }
                }
            }
            .navigationTitle("حفظ التركيبة")
        }
        .onAppear { if name.isEmpty { name = "\(video.name) + \(audio.name)" } }
    }

    private var offsetText: String {
        if abs(offset) < 0.05 { return "متزامنتان" }
        return offset > 0 ? "الصوت متأخر \(String(format: "%.1f", offset)) ث"
                          : "الصورة متأخرة \(String(format: "%.1f", -offset)) ث"
    }
}

/// Phase 7: saved picture+sound pairings — tap one to watch it again
/// with its own sync offset and volumes. Internal so the channel menu
/// can open it outside a dual session too.
struct DualComboListSheet: View {
    var onOpen: (DualAudioCombo) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if DualAudioComboStore.shared.combos.isEmpty {
                    VStack(spacing: 16) {
                        Image(systemName: "bookmark.slash").font(.largeTitle).foregroundStyle(.secondary)
                        Text("لا توجد تركيبات محفوظة بعد")
                        Text("من شاشة الصوت الثنائي اضغط «حفظ التركيبة» لحفظ الصورة والصوت الحاليين مع إزاحتهما ومستوى كل منهما.")
                            .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    .padding(40)
                } else {
                    List {
                        ForEach(DualAudioComboStore.shared.combos) { combo in
                            HStack(spacing: 16) {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(combo.name).font(.headline).lineLimit(1)
                                    Text("📺 \(combo.video.name)  ·  🔊 \(combo.audio.name)").font(.callout).lineLimit(1)
                                    Text(combo.detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                }
                                Spacer()
                                Button { onOpen(combo) } label: {
                                    Label("تشغيل", systemImage: "play.fill")
                                }
                                .buttonStyle(.borderedProminent)
                                Button { DualAudioComboStore.shared.delete(combo) } label: {
                                    Label("حذف", systemImage: "trash")
                                }
                                .buttonStyle(.bordered)
                                .tint(.red)
                            }
                            .padding(.vertical, 6)
                        }
                    }
                }
            }
            .navigationTitle("تركيباتي المحفوظة")
            .toolbar {
                Button("إغلاق") { dismiss() }
            }
        }
    }
}
