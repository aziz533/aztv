import SwiftUI
#if os(tvOS)
import TVVLCKit
import UIKit
#else
import AppKit
import VLCKit
#endif

/// VLC-backed playback for files Apple's player cannot open (MKV, AVI, raw TS …).
@Observable
@MainActor
final class VLCPlaybackModel: NSObject, VLCMediaPlayerDelegate, PlayerModel {
    let title: String
    let renderer = SubtitleRenderer()
    private(set) var time: Double = 0
    private(set) var duration: Double = 0
    private(set) var isPlaying = false
    private(set) var buffering = true

    @ObservationIgnored let player: VLCMediaPlayer
    /// What the server knows about this copy (HDR type etc.), shown in the details panel.
    @ObservationIgnored var knownBadges: [String] = []
    @ObservationIgnored private let subtitles: SubtitleRequest?
    @ObservationIgnored private var subtitlesResolved = false
    @ObservationIgnored private var onClose: ((Double) -> Void)?
    @ObservationIgnored private var onTick: ((Double, Bool) -> Void)?
    @ObservationIgnored private var lastTick: Double = 0
    @ObservationIgnored var hints = PlaybackHints()
    @ObservationIgnored private var tracksResolved = false
    /// What the TV is set to while this plays (shown at the top of the screen).
    private(set) var outputNote: String?
    private(set) var currentSubtitleId: String?
    private(set) var segments: MediaSegments?
    private(set) var reachedEnd = false
    var hasNextEpisode: Bool { hints.playNext != nil }
    func playNextEpisode() { hints.playNext?() }
    func seek(to seconds: Double) { player.time = VLCTime(int: Int32(max(0, seconds) * 1000)) }
    @ObservationIgnored private var serverTracks: [SubtitleTrack] = []
    @ObservationIgnored private var bestServer: Int?
    @ObservationIgnored private var serverStageDone = false
    /// Phase 5 engine chain: called once when this engine cannot play
    /// the stream at all, so Player can try Apple's player (for
    /// containers it opens) instead of stopping on a black screen.
    var onEngineError: (() -> Void)?
    @ObservationIgnored private var engineErrorFired = false

    private func fireEngineError() {
        guard !engineErrorFired else { return }
        engineErrorFired = true
        onEngineError?()
    }

    init(url: URL, title: String, startAt: Double, subtitles: SubtitleRequest?,
         onTick: ((Double, Bool) -> Void)?, onClose: ((Double) -> Void)?) {
        self.title = title
        self.subtitles = subtitles
        self.onTick = onTick
        self.onClose = onClose
        // Embedded text subtitles that VLC draws itself match ours: system font, yellow, black outline,
        // slightly smaller than VLC's normal size.
        player = VLCMediaPlayer(options: [
            "--freetype-font=\(Self.systemFontFamily)",
            "--freetype-color=16766976",          // 0xFFDB00 yellow
            "--freetype-outline-color=0",         // black
            "--freetype-outline-thickness=4",
            "--freetype-shadow-color=0",
            "--freetype-shadow-opacity=180",
            "--freetype-rel-fontsize=18",
        ])
        super.init()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-vlcVerbose") {
            player.libraryInstance.debugLogging = true
            player.libraryInstance.debugLoggingLevel = 3
        }
        #endif
        player.delegate = self
        let media = VLCMedia(url: url)
        media.addOption(":network-caching=2000")
        if startAt > 5 { media.addOption(":start-time=\(Int(startAt))") }
        player.media = media
    }

    var audioName: String? {
        let names = (player.audioTrackNames as? [String]) ?? []
        let indexes = ((player.audioTrackIndexes as? [NSNumber]) ?? []).map(\.int32Value)
        return zip(names, indexes).first { $0.1 == player.currentAudioTrackIndex }?.0
    }

    func nextAudioTrack() -> String? {
        let names = (player.audioTrackNames as? [String]) ?? []
        let indexes = ((player.audioTrackIndexes as? [NSNumber]) ?? []).map(\.int32Value)
        let real = zip(names, indexes).filter { $0.1 >= 0 }
        guard real.count > 1 else { return audioName }
        let i = real.firstIndex { $0.1 == player.currentAudioTrackIndex } ?? -1
        let next = real[(i + 1) % real.count]
        player.currentAudioTrackIndex = next.1
        return next.0
    }

    var subtitleChoices: [SubtitleChoice] {
        var out = SubtitlePick.choices(serverTracks, best: bestServer)
        let names = (player.videoSubTitlesNames as? [String]) ?? []
        let indexes = ((player.videoSubTitlesIndexes as? [NSNumber]) ?? []).map(\.int32Value)
        for (name, index) in zip(names, indexes) where index >= 0 {
            out.append(SubtitleChoice(id: "embed-\(index)", title: name, detail: "داخل الملف"))
        }
        return out
    }

    func selectSubtitle(_ id: String?) {
        currentSubtitleId = id
        guard let id else {
            renderer.track = nil
            renderer.setCurrent(nil)
            player.currentVideoSubTitleIndex = -1
            return
        }
        if id.hasPrefix("server-"), let i = Int(id.dropFirst(7)), i < serverTracks.count {
            player.currentVideoSubTitleIndex = -1
            renderer.track = serverTracks[i]
            renderer.update(time: time)
        } else if id.hasPrefix("embed-"), let index = Int32(id.dropFirst(6)) {
            renderer.track = nil
            renderer.setCurrent(nil)
            player.currentVideoSubTitleIndex = index
        }
    }

    func videoView(onActivity: @escaping () -> Void) -> AnyView {
        AnyView(VLCDrawable(onReady: { [weak self] in self?.start(on: $0) }, onActivity: onActivity))
    }

    var infoReader: () async -> StreamInfo {
        let player = player, name = title, known = knownBadges, method = hints.playbackMethod
        return {
            var s = StreamInfoReader.fromVLC(player, name: name, known: known)
            s.quality?.method = method
            return s
        }
    }

    static var systemFontFamily: String {
        #if os(tvOS)
        // The system UI font's private name can't be loaded by VLC (Arabic came out as boxes):
        // use Apple's Arabic system font, which also has Latin letters.
        let families = Set(UIFont.familyNames)
        return ["SF Arabic", "Geeza Pro"].first(where: families.contains) ?? "Geeza Pro"
        #else
        NSFont.systemFont(ofSize: 20).familyName ?? "Helvetica"
        #endif
    }

    func start(on drawable: Any) {
        player.drawable = drawable
        player.play()
        // VLC on Mac keeps the output volume process-wide (auhal-volume): if any earlier player
        // went to 0%, new players would start silent. Force full, unmuted sound as playback starts.
        Task { @MainActor in
            let mute = UserDefaults.standard.bool(forKey: "debugMute")
            for _ in 0..<5 {
                try? await Task.sleep(for: .seconds(1))
                player.audio?.isMuted = mute
                player.audio?.volume = mute ? 0 : 100
            }
        }
    }

    func togglePlay() {
        if player.isPlaying { player.pause() } else { player.play() }
    }

    func jump(_ seconds: Int32) {
        if seconds > 0 { player.jumpForward(seconds) } else { player.jumpBackward(-seconds) }
    }

    func stop() {
        DisplayMatch.reset()
        NowPlayingCenter.shared.end()
        onClose?(time)
        onClose = nil
        player.stop()
    }

    nonisolated func mediaPlayerTimeChanged(_ aNotification: Notification) {
        MainActor.assumeIsolated {
            time = Double(player.time.intValue) / 1000
            if let length = player.media?.length.intValue, length > 0 { duration = Double(length) / 1000; NowPlaying.duration = duration }
            buffering = false
            renderer.update(time: time)
            NowPlayingCenter.shared.update(title: title, time: time, duration: duration, playing: player.isPlaying)
            #if DEBUG
            if let text = UserDefaults.standard.string(forKey: "debugSubText") { renderer.setCurrent(text) }
            #endif
            if time - lastTick >= 10 || time < lastTick {
                lastTick = time
                onTick?(time, !player.isPlaying)
            }
            if !subtitlesResolved && subtitles != nil { resolveArabicSubtitles() }
            if !tracksResolved && time > 0.5 { resolveTracks() }
        }
    }

    nonisolated func mediaPlayerStateChanged(_ aNotification: Notification) {
        MainActor.assumeIsolated {
            isPlaying = player.isPlaying
            buffering = player.state == .buffering || player.state == .opening
            if player.state != .stopped { NowPlayingCenter.shared.update(title: title, time: time, duration: duration, playing: isPlaying) }
            if player.state == .ended, duration > 60, time > duration - 30 { reachedEnd = true }
            if player.state == .error {
                buffering = false
                renderer.flash("تعذّر تشغيل هذا البث — تأكد من الاشتراك أو جرّب قناة أخرى", seconds: 10)
                fireEngineError()
            }
        }
    }

    /// Original-language audio and TV frame-rate matching, once VLC knows the file's tracks.
    private func resolveTracks() {
        tracksResolved = true
        if let loader = hints.segments { Task { @MainActor in segments = await loader() } }
        Task { @MainActor in
            // Phase 5: the audio pick is scored — an Atmos track wins
            // over a plain original-language track; the original
            // language / Arabic only break near-ties. The server's
            // stream list (codec + profile + channels) is used when its
            // count matches VLC's tracks, else the VLC track names.
            let lang = await hints.originalLanguage?()
            let names = (player.audioTrackNames as? [String]) ?? []
            let indexes = ((player.audioTrackIndexes as? [NSNumber]) ?? []).map(\.int32Value)
            let real = zip(names, indexes).filter { $0.1 >= 0 }
            if real.count > 1 {
                let aligned = hints.audioStreams.count == real.count
                let scored = real.enumerated().map { (i, pair) -> (Int32, Int) in
                    let server = aligned ? hints.audioStreams[i] : nil
                    let codecText = [
                        server?.codec, server?.profile, server?.displayTitle, pair.0
                    ].compactMap { $0 }.joined(separator: " ")
                    let channels = server?.channels ?? 0
                    let language = server?.language ?? pair.0
                    return (pair.1, AudioTrackScore.score(codecText: codecText, channels: channels,
                                                          language: language, originalLanguage: lang))
                }
                if let pick = scored.max(by: { $0.1 < $1.1 })?.0,
                   pick != player.currentAudioTrackIndex {
                    player.currentAudioTrackIndex = pick
                    let pickedName = real.first { $0.1 == pick }?.0 ?? "الأفضل جودة"
                    renderer.flash("🔊 الصوت: \(pickedName) — الأفضل جودة", seconds: 4)
                }
            }
            // TV frame rate. VLC draws in SDR, so the TV stays in SDR (HDR would only look washed out).
            var fps = hints.frameRate
            if fps == nil || fps == 0 {
                let tracks = (player.media?.tracksInformation as? [[String: Any]]) ?? []
                if let video = tracks.first(where: { ($0[VLCMediaTracksInformationType] as? String) == VLCMediaTracksInformationTypeVideo }),
                   let num = (video[VLCMediaTracksInformationFrameRate] as? NSNumber)?.doubleValue,
                   let den = (video[VLCMediaTracksInformationFrameRateDenominator] as? NSNumber)?.doubleValue, den > 0 {
                    fps = num / den
                }
            }
            DisplayMatch.apply(frameRate: fps, width: hints.width, height: hints.height, hdr: nil)
            let fileRange = Self.rangeLabel(hints.videoRange)
            var note = DisplayMatch.current.map { "الشاشة: \($0)" } ?? "الشاشة: بدون تبديل"
            if !DisplayMatch.matchingEnabled { note += " — فعّل «مطابقة المحتوى» من إعدادات Apple TV" }
            if let fileRange, fileRange != "SDR" { note += "  ·  الملف: \(fileRange) (يُعرض SDR عبر VLC)" }
            #if os(tvOS)
            outputNote = note   // the Mac has no Apple TV display switching, so no note there
            #endif
        }
    }

    static func rangeLabel(_ range: String?) -> String? {
        guard let r = range?.uppercased(), !r.isEmpty else { return nil }
        if r.contains("DOVI") { return "Dolby Vision" }
        if r.contains("HDR10PLUS") || r.contains("HDR10+") { return "HDR10+" }
        if r.contains("HLG") { return "HLG" }
        if r.contains("HDR") { return "HDR10" }
        return "SDR"
    }

    private var videoLength: Double {
        let ms = player.media?.length.intValue ?? 0
        return ms > 0 ? Double(ms) / 1000 : duration
    }

    /// Arabic files found online join the list; if nothing was showing, the best one starts.
    private func searchOnline() {
        guard let q = subtitles?.online else { return }
        Task { @MainActor [weak self] in
            let found = await OnlineSubtitles.find(q)
            while let self, !self.serverStageDone { try? await Task.sleep(for: .milliseconds(300)) }
            self?.addOnline(found)
        }
    }

    private func addOnline(_ found: [SubtitleTrack]) {
        guard !found.isEmpty else {
            if currentSubtitleId == nil { renderer.flash("لم أجد ترجمة عربية لهذا العمل", seconds: 6) }
            return
        }
        let wasOff = currentSubtitleId == nil
        serverTracks += found
        let best = SubtitlePick.best(serverTracks, duration: videoLength)
        bestServer = best
        if wasOff {
            selectSubtitle("server-\(best)")
            renderer.flash("الترجمة العربية: \(SubtitleLabels.name(for: serverTracks[best].url) ?? "من الإنترنت") — ▼ للتغيير", seconds: 6)
        } else {
            renderer.flash("وجدت \(found.count) ترجمة عربية إضافية — ▼ للاختيار", seconds: 4)
        }
    }

    /// Server/folder file first (drawn by us), then the Arabic track inside the file (drawn by VLC).
    private func resolveArabicSubtitles() {
        subtitlesResolved = true
        searchOnline()
        Task { @MainActor in
            async let server = SubtitleLoader.allAvailable(subtitles?.urls ?? [])
            // 1) Arabic track inside the file first.
            let names = (player.videoSubTitlesNames as? [String]) ?? []
            let indexes = (player.videoSubTitlesIndexes as? [NSNumber]) ?? []
            if let i = names.firstIndex(where: { SubtitleSettings.isArabic($0) }), i < indexes.count {
                serverTracks = await server; serverStageDone = true
                bestServer = SubtitlePick.best(serverTracks, duration: videoLength)
                selectSubtitle("embed-\(indexes[i].int32Value)")
                renderer.flash("الترجمة العربية: مدمجة في الملف")
                return
            }
            // 2) A matching Arabic file from your server.
            serverTracks = await server; serverStageDone = true
            if !serverTracks.isEmpty {
                let best = SubtitlePick.best(serverTracks, duration: videoLength)
                bestServer = best
                selectSubtitle("server-\(best)")
                renderer.flash(serverTracks.count > 1
                    ? "الترجمة العربية: الأنسب من \(serverTracks.count) ملفات — ▼ للتغيير"
                    : "الترجمة العربية: ملف من السيرفر", seconds: 5)
                return
            }
            player.currentVideoSubTitleIndex = -1
            renderer.flash(subtitles?.online != nil ? "لا توجد ترجمة عربية في السيرفر — أبحث في الإنترنت…" : "لا توجد ترجمة عربية لهذا الملف", seconds: 6)
        }
    }
}

#if os(tvOS)
/// Plain view VLC draws into.
struct VLCDrawable: UIViewRepresentable {
    let onReady: (Any) -> Void
    var onActivity: () -> Void = {}
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .black
        DispatchQueue.main.async { onReady(view) }
        return view
    }
    func updateUIView(_ view: UIView, context: Context) {}
}
#else
/// Mac view VLC draws into. It keeps mouse events for itself (VLC's own subview would
/// otherwise swallow them) and reports movement/clicks so the controls can appear.
struct VLCDrawable: NSViewRepresentable {
    let onReady: (Any) -> Void
    var onActivity: () -> Void = {}

    final class HostView: NSView {
        var onActivity: () -> Void = {}
        override func hitTest(_ point: NSPoint) -> NSView? {
            frame.contains(point) ? self : nil
        }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect],
                                           owner: self, userInfo: nil))
        }
        override func mouseMoved(with event: NSEvent) { onActivity() }
        override func mouseDown(with event: NSEvent) { onActivity() }
    }

    func makeNSView(context: Context) -> HostView {
        let view = HostView()
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.black.cgColor
        view.onActivity = onActivity
        DispatchQueue.main.async { onReady(view) }
        return view
    }
    func updateNSView(_ view: HostView, context: Context) { view.onActivity = onActivity }
}
#endif

typealias VLCPlayerScreen = PlayerScreen<VLCPlaybackModel>

/// Full-screen player UI shared by VLC and KSPlayer.
struct PlayerScreen<Model: PlayerModel>: View {
    let model: Model
    let close: () -> Void
    @State private var optionsVisible = false
    @State private var optionsPage = OptionsPage.main
    @FocusState private var optionFocus: String?
    @AppStorage(SubtitleSettings.scaleKey) private var subtitleScale = 0.8
    @AppStorage(SubtitleFont.key) private var fontRaw = SubtitleFont.system.rawValue
    @AppStorage(SubtitleWeight.key) private var weightRaw = SubtitleWeight.regular.rawValue
    @AppStorage(SubtitleColor.key) private var colorRaw = SubtitleColor.yellow.rawValue
    @AppStorage(SubtitleEdge.key) private var edgeRaw = SubtitleEdge.bordered.rawValue

    enum OptionsPage { case main, subtitles, fonts }

    @State private var controlsVisible = true
    @State private var info = StreamInfoModel()
    @State private var hideTask: Task<Void, Never>?
    @State private var exitArmed = false
    @FocusState private var focused: Bool
    // Phase 3 auto-skip (off by default): intro / recap / preview jump
    // past on their own. `autoSkippedStarts` remembers which segments
    // this playback already skipped, so seeking back to rewatch an
    // intro does not get skipped again.
    @AppStorage(SettingsKey.autoSkipSegments) private var autoSkipSegments = false
    @State private var autoSkippedStarts: Set<Double> = []

    var body: some View {
        ZStack {
            model.videoView(onActivity: { showControls() }).ignoresSafeArea()
            SubtitleOverlayView(renderer: model.renderer).ignoresSafeArea()

            // Phase 5: the top-left quality badge — what is actually
            // playing (4K / HDR / fps / codec / Atmos / direct vs
            // transcode), read from the decoder, not from labels.
            if let q = info.info?.quality {
                QualityBadgeView(quality: q)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(.top, px(40)).padding(.leading, px(60))
                    .environment(\.layoutDirection, .leftToRight)
                    .allowsHitTesting(false)
            }

            if model.buffering {
                ProgressView().controlSize(.large)
            }

            if controlsVisible {
                controls.transition(.opacity)
                if let note = model.outputNote {
                    Text(note)
                        .font(.system(size: px(20), weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(.horizontal, px(18)).padding(.vertical, px(10))
                        .background(.black.opacity(0.55), in: Capsule())
                        .padding(.top, px(40)).padding(.leading, px(60))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .environment(\.layoutDirection, .leftToRight)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }

            Color.clear
                .contentShape(Rectangle())
                .focusable(!optionsVisible)
                .disabled(optionsVisible)
                .focusEffectDisabled()
                .focused($focused)
                .onTapGesture { if let segment = activeSegment { skip(segment) } else { showControls() } }
                .environment(\.layoutDirection, .leftToRight)
                .onMoveCommand { direction in
                    switch direction {
                    case .left: model.jump(-10)
                    case .right: model.jump(10)
                    case .up: info.toggle()                 // remote ▲ = stream details
                    case .down: if info.visible { info.visible = false } else { openOptions(); return }
                    @unknown default: break
                    }
                    showControls()
                }

            if let segment = activeSegment, !optionsVisible {
                skipButton(segment)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(.trailing, px(80))
                    .padding(.bottom, controlsVisible ? px(230) : px(90))
                    .environment(\.layoutDirection, .leftToRight)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }

            if optionsVisible {
                optionsPanel
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            // Topmost layer so the ⓘ button receives clicks (empty areas pass clicks through).
            // The ⓘ button follows `controlsVisible`: it fades out with the
            // control bar on the same 4 s auto-hide timer (`showControls`)
            // and comes back with it — never a fixed button on the picture.
            StreamInfoCorner(model: info, controlsVisible: controlsVisible)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .environment(\.layoutDirection, .leftToRight)   // top-right corner
        }
        .background(Color.black)
        .onPlayPause { model.togglePlay(); showControls() }
        .onExitCommand { handleBack() }
        .onAppear {
            focused = true
            showControls()
            info.reader = model.infoReader
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-debugInfo") { info.visible = true }
            if let page = UserDefaults.standard.string(forKey: "debugOptions") {
                Task { try? await Task.sleep(for: .seconds(3)); openOptions()
                    if page == "subs" { show(.subtitles) } else if page == "fonts" { show(.fonts) } }
            }
            #endif
        }
        .macRemoteKeys { key in
            switch key {
            case .left: model.jump(-10)
            case .right: model.jump(10)
            case .up: model.jump(60)
            case .down: model.jump(-60)
            case .playPause: model.togglePlay()
            case .exit: handleBack(); return
            case .info: info.toggle()
            case .options:
                if optionsVisible { handleBack() } else { openOptions() }
                return
            }
            showControls()
        }
        #if os(macOS)
        .onContinuousHover { phase in
            if case .active = phase { showControls() }
        }
        #endif
        .animation(.easeOut(duration: Theme.motionStandard), value: controlsVisible)
        .animation(.easeOut(duration: Theme.motionStandard), value: optionsVisible)
        .animation(.easeOut(duration: Theme.motionStandard), value: activeSegment?.start)
        .onChange(of: activeSegment?.start) { _, start in
            // Auto-skip, when the user turned it on: intro / recap /
            // preview only. Credits never auto-skip — the manual button
            // (or "next episode") stays in the user's hands.
            guard autoSkipSegments,
                  let segment = activeSegment,
                  segment.kind != .credits,
                  let start, !autoSkippedStarts.contains(start) else { return }
            autoSkippedStarts.insert(start)
            skip(segment)
        }
        .onChange(of: model.reachedEnd) { _, ended in
            guard ended else { return }
            // End of an episode: straight on to the next one (same copy); end of a film: close.
            model.stop()
            close()
            if model.hasNextEpisode {
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(700))
                    model.playNextEpisode()
                }
            }
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: px(16)) {
            Spacer()
            Text(model.title)
                .font(Theme.display(48))
                .foregroundStyle(Theme.cream)
                .lineLimit(1)
            HStack(spacing: px(20)) {
                Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                if model.duration > 0 {
                    Text(timeText(model.time)).monospacedDigit()
                    ProgressBar(value: min(1, model.time / model.duration))
                    Text(timeText(model.duration)).monospacedDigit()
                } else {
                    Sticker(text: "LIVE  مباشر", palette: .red, angle: 0)
                    Spacer()
                }
            }
            .font(.system(size: px(26), weight: .semibold))
            .foregroundStyle(.white)
            if let ends = EndClock.line(time: model.time, duration: model.duration) {
                Label(ends, systemImage: "clock")
                    .font(.system(size: px(22), weight: .semibold))
                    .foregroundStyle(Theme.cream)
                    .environment(\.layoutDirection, .rightToLeft)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            Text(Self.hint)
                .font(.system(size: px(20)))
                .foregroundStyle(.white.opacity(0.7))
        }
        .padding(px(60))
        .background(LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .center, endPoint: .bottom))
        .environment(\.layoutDirection, .leftToRight)
        .allowsHitTesting(false)
    }

    private static var hint: String {
        #if os(macOS)
        "المسافة تشغيل/إيقاف  ·  ← → ١٠ ثوانٍ  ·  ↑ ↓ دقيقة  ·  S الترجمة والصوت  ·  i تفاصيل البث  ·  Esc خروج"
        #else
        "⏯ تشغيل/إيقاف  ·  ◀︎ ▶︎ ١٠ ثوانٍ  ·  ▲ تفاصيل البث  ·  ▼ حجم الترجمة والصوت"
        #endif
    }

    /// ▼ on the remote: subtitles (on/off, source, size, font), audio track, jump back.
    @ViewBuilder
    private var optionsPanel: some View {
        Group {
            switch optionsPage {
            case .main: mainOptions
            case .subtitles: listOptions(title: "الترجمة", rows: subtitleRows)
            case .fonts: listOptions(title: "شكل الترجمة", rows: fontRows)
            }
        }
        .padding(px(30))
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: px(28)))
        .padding(.bottom, px(60))
        .focusSection()
        .environment(\.layoutDirection, .rightToLeft)
    }

    private var currentSubtitleTitle: String {
        guard let id = model.currentSubtitleId else { return "متوقفة" }
        return model.subtitleChoices.first { $0.id == id }?.title ?? "تعمل"
    }

    private var mainOptions: some View {
        HStack(spacing: px(18)) {
            optionButton("الترجمة: \(currentSubtitleTitle)", "captions.bubble.fill", id: "subs") { show(.subtitles) }
            optionButton("الترجمة أصغر", "textformat.size.smaller", id: "smaller") { subtitleScale = max(0.4, subtitleScale - 0.1) }
            VStack(spacing: px(6)) {
                Text("حجم الترجمة").font(.system(size: px(18)))
                Text("\(Int((subtitleScale * 100).rounded()))٪").font(.system(size: px(30), weight: .bold)).monospacedDigit()
            }
            .foregroundStyle(.white)
            .frame(minWidth: px(140))
            optionButton("الترجمة أكبر", "textformat.size.larger", id: "larger") { subtitleScale = min(1.6, subtitleScale + 0.1) }
            optionButton("شكل الترجمة", "textformat", id: "font") { show(.fonts) }
            optionButton(model.audioName.map { "الصوت: \($0)" } ?? "مسار الصوت", "speaker.wave.2.fill", id: "audio") {
                if let name = model.nextAudioTrack() { model.renderer.flash("🔊 \(name)", seconds: 3) }
            }
            optionButton("رجوع دقيقة", "gobackward.60", id: "back60") { model.jump(-60) }
        }
    }

    private struct Row: Identifiable { let id: String; let title: String; let detail: String; let selected: Bool; let action: () -> Void }

    private var subtitleRows: [Row] {
        [Row(id: "off", title: "إيقاف الترجمة", detail: "", selected: model.currentSubtitleId == nil) {
            model.selectSubtitle(nil)
        }] + model.subtitleChoices.map { choice in
            Row(id: choice.id, title: choice.title, detail: choice.detail, selected: model.currentSubtitleId == choice.id) {
                model.selectSubtitle(choice.id)
            }
        }
    }

    /// Font, weight, colour and edge — one list, each choice applies immediately.
    private var fontRows: [Row] {
        SubtitleFont.allCases.map { f in
            Row(id: f.rawValue, title: f.label, detail: "الخط", selected: fontRaw == f.rawValue) { fontRaw = f.rawValue }
        } + SubtitleWeight.allCases.map { w in
            Row(id: "w-" + w.rawValue, title: w.label, detail: "السماكة", selected: weightRaw == w.rawValue) { weightRaw = w.rawValue }
        } + SubtitleColor.allCases.map { c in
            Row(id: "c-" + c.rawValue, title: c.label, detail: "اللون", selected: colorRaw == c.rawValue) { colorRaw = c.rawValue }
        } + SubtitleEdge.allCases.map { e in
            Row(id: "e-" + e.rawValue, title: e.label, detail: "حواف الكتابة", selected: edgeRaw == e.rawValue) { edgeRaw = e.rawValue }
        } + [Row(id: "reset", title: "مثل Strand (الافتراضي)", detail: "SF Arabic · ٨٠٪ · عادي · أصفر · إطار", selected: false) {
            fontRaw = SubtitleFont.system.rawValue; weightRaw = SubtitleWeight.regular.rawValue
            colorRaw = SubtitleColor.yellow.rawValue; edgeRaw = SubtitleEdge.bordered.rawValue; subtitleScale = 0.8
        }]
    }

    private func listOptions(title: String, rows: [Row]) -> some View {
        VStack(alignment: .leading, spacing: px(12)) {
            Text(title).font(.system(size: px(26), weight: .bold)).foregroundStyle(.white)
            ScrollView {
                VStack(alignment: .leading, spacing: px(10)) {
                    ForEach(rows) { row in
                        Button {
                            row.action()
                            if optionsPage == .subtitles { show(.main) }
                        } label: {
                            PlayerListRow(title: row.title, detail: row.detail, selected: row.selected)
                        }
                        #if os(tvOS)
                        .buttonStyle(.plain)
                        #endif
                        .focused($optionFocus, equals: "row-\(row.id)")
                    }
                }
                .padding(px(8))
            }
            .frame(width: px(900))
            .frame(maxHeight: px(520))
            .scrollClipDisabled()
        }
    }

    private func optionButton(_ title: String, _ icon: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { PlayerOptionTile(title: title, icon: icon) }
            #if os(tvOS)
            .buttonStyle(.plain)
            #endif
            .focused($optionFocus, equals: id)
    }

    private func show(_ page: OptionsPage) {
        optionsPage = page
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            switch page {
            case .main: optionFocus = "subs"
            case .subtitles: optionFocus = "row-" + (model.currentSubtitleId ?? "off")
            case .fonts: optionFocus = "row-" + fontRaw
            }
        }
    }

    private var activeSegment: MediaSegments.Segment? {
        model.segments?.active(at: model.time, duration: model.duration)
    }

    private func skipTitle(_ segment: MediaSegments.Segment) -> String {
        switch segment.kind {
        case .intro: return "تخطي المقدمة"
        case .recap: return "تخطي الملخص"
        case .preview: return "تخطي العرض"
        case .credits: return model.hasNextEpisode ? "الحلقة التالية" : "تخطي النهاية"
        }
    }

    private func skipButton(_ segment: MediaSegments.Segment) -> some View {
        HStack(spacing: px(12)) {
            Image(systemName: segment.kind == .credits && model.hasNextEpisode ? "forward.end.fill" : "forward.fill")
            Text(skipTitle(segment))
            Text("· اضغط").opacity(0.6)
        }
        .font(.system(size: px(26), weight: .bold))
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, px(28)).padding(.vertical, px(16))
        .background(.white, in: Capsule())
        .shadow(color: .black.opacity(0.5), radius: 16, y: 6)
        .allowsHitTesting(false)
    }

    /// Skips the intro / recap, or at the credits jumps to the next episode (or the end of the film).
    private func skip(_ segment: MediaSegments.Segment) {
        if segment.kind == .credits {
            if model.hasNextEpisode {
                model.stop()
                close()
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(700))
                    model.playNextEpisode()
                }
            } else {
                model.stop()
                close()
            }
            return
        }
        let target = segment.end ?? model.duration
        model.seek(to: target + 0.5)
        model.renderer.flash("⏭ \(skipTitle(segment))", seconds: 2)
    }

    private func openOptions() {
        hideTask?.cancel()
        controlsVisible = false
        focused = false
        optionsVisible = true
        show(.main)
    }

    /// Back: first press hides what's on screen (or asks to confirm), a second press leaves the film.
    private func handleBack() {
        if optionsVisible {
            if optionsPage != .main { show(.main); return }
            optionsVisible = false
            optionFocus = nil
            focused = true
            return
        }
        if info.visible { info.visible = false; return }
        if controlsVisible && !exitArmed {
            hideTask?.cancel()
            controlsVisible = false
            return
        }
        if exitArmed { model.stop(); close(); return }
        exitArmed = true
        model.renderer.flash("اضغط رجوع مرة ثانية للخروج", seconds: 3)
        Task {
            try? await Task.sleep(for: .seconds(3))
            exitArmed = false
        }
    }

    private func showControls() {
        controlsVisible = true
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled && model.isPlaying { controlsVisible = false }
        }
    }

    private func timeText(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0:00" }
        let s = Int(seconds)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
                         : String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// Button face in the player's options bar.
private struct PlayerOptionTile: View {
    let title: String
    let icon: String
    @Environment(\.isFocused) private var focused

    var body: some View {
        VStack(spacing: px(8)) {
            Image(systemName: icon).font(.system(size: px(30)))
            Text(title).font(.system(size: px(18), weight: .semibold)).lineLimit(1).fixedSize()
        }
        .frame(minWidth: px(150), minHeight: px(110))
        .padding(.horizontal, px(10))
        .foregroundStyle(focused ? Theme.ink : .white)
        .background(RoundedRectangle(cornerRadius: px(18)).fill(focused ? Color.white : Color.white.opacity(0.12)))
        .scaleEffect(focused ? 1.08 : 1)
        .animation(.easeOut(duration: Theme.motionFast), value: focused)
    }
}

/// One line in the player's subtitle / font lists.
private struct PlayerListRow: View {
    let title: String
    let detail: String
    let selected: Bool
    @Environment(\.isFocused) private var focused

    var body: some View {
        HStack(spacing: px(16)) {
            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                .font(.system(size: px(26)))
                .foregroundStyle(selected ? Theme.red : .white.opacity(0.5))
            VStack(alignment: .leading, spacing: px(2)) {
                Text(title).font(.system(size: px(24), weight: .semibold)).lineLimit(1)
                if !detail.isEmpty { Text(detail).font(.system(size: px(17))).opacity(0.7).lineLimit(1) }
            }
            Spacer()
        }
        .padding(.horizontal, px(20)).padding(.vertical, px(14))
        .foregroundStyle(focused ? Theme.ink : .white)
        .background(RoundedRectangle(cornerRadius: px(14)).fill(focused ? Color.white : Color.white.opacity(0.08)))
        .scaleEffect(focused ? 1.03 : 1)
        .animation(.easeOut(duration: Theme.motionFast), value: focused)
    }
}
