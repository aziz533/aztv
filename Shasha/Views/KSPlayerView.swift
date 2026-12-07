#if canImport(KSPlayer)
import SwiftUI
import Combine
import AVKit
import KSPlayer

/// Apple TV player built on KSPlayer: FFmpeg reads any file (MKV, TS …), Apple's hardware decodes it,
/// and the picture goes out in its real dynamic range (HDR10 / HLG / Dolby Vision base layer) with the
/// TV switched to the file's frame rate and range — like the big streaming apps.
@Observable
@MainActor
final class KSPlaybackModel: NSObject, PlayerModel, KSPlayerLayerDelegate {
    let title: String
    let renderer = SubtitleRenderer()
    private(set) var time: Double = 0
    private(set) var duration: Double = 0
    private(set) var isPlaying = false
    private(set) var buffering = true
    private(set) var outputNote: String?
    private(set) var audioName: String?
    private(set) var currentSubtitleId: String?
    private(set) var segments: MediaSegments?
    private(set) var reachedEnd = false
    var hasNextEpisode: Bool { hints.playNext != nil }
    func playNextEpisode() { hints.playNext?() }
    func seek(to seconds: Double) { layer.seek(time: max(0, seconds), autoPlay: true) }
    @ObservationIgnored private var serverTracks: [SubtitleTrack] = []
    @ObservationIgnored private var bestServer: Int?
    @ObservationIgnored private var serverStageDone = false

    @ObservationIgnored var hints = PlaybackHints()
    @ObservationIgnored var knownBadges: [String] = []
    @ObservationIgnored private(set) var layer: KSPlayerLayer!
    @ObservationIgnored private let options: MatchingOptions
    @ObservationIgnored private let subtitles: SubtitleRequest?
    @ObservationIgnored private var onTick: ((Double, Bool) -> Void)?
    @ObservationIgnored private var onClose: ((Double) -> Void)?
    @ObservationIgnored private var lastTick: Double = 0
    @ObservationIgnored private var resolved = false
    @ObservationIgnored private var partsWatcher: AnyCancellable?
    @ObservationIgnored private var usingEmbeddedSubtitles = false
    /// Phase 5 engine chain: called once when this engine cannot play
    /// the stream at all, so Player can try the next engine (VLC).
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
        KSOptions.firstPlayerType = KSMEPlayer.self
        KSOptions.secondPlayerType = nil
        #if DEBUG
        KSOptions.logLevel = .debug
        #endif
        let options = MatchingOptions()
        options.startPlayTime = startAt > 5 ? startAt : 0
        options.autoSelectEmbedSubtitle = false
        options.registerRemoteControll = false
        options.userAgent = KSPlaybackModel.userAgent
        // Live channels: start fast and keep a small buffer; files: normal buffering.
        if !url.isFileURL, ["ts", "m2ts", ""].contains(url.pathExtension.lowercased()) || url.absoluteString.contains("/live/") {
            options.isLive = true
        }
        self.options = options
        super.init()
        options.onMatched = { [weak self] note in self?.outputNote = note }
        layer = KSPlayerLayer(url: url, options: options, delegate: self)
    }

    func videoView(onActivity: @escaping () -> Void) -> AnyView {
        AnyView(KSVideoHost(layer: layer))
    }

    /// IPTV servers often refuse Apple/browser identities (HTTP 403) but accept VLC's, which AZ TV always used.
    nonisolated static let userAgent = "VLC/3.0.24 LibVLC/3.0.24"

    var infoReader: () async -> StreamInfo {
        { [weak self] in
            var s = self?.streamInfo() ?? StreamInfo()
            s.quality?.method = self?.hints.playbackMethod
            return s
        }
    }

    var subtitleChoices: [SubtitleChoice] {
        var out = SubtitlePick.choices(serverTracks, best: bestServer)
        for info in layer.subtitleModel.subtitleInfos {
            let lang = info.languageCode.flatMap { Locale(identifier: "ar").localizedString(forLanguageCode: $0) }
            out.append(SubtitleChoice(id: "embed-\(info.subtitleID)", title: lang ?? info.name,
                                      detail: lang == nil ? "داخل الملف" : "داخل الملف · \(info.name)"))
        }
        return out
    }

    /// One subtitle source at a time, always drawn by our overlay (KSPlayer's own layer stays hidden).
    func selectSubtitle(_ id: String?) {
        currentSubtitleId = id
        partsWatcher = nil
        usingEmbeddedSubtitles = false
        layer.subtitleModel.selectedSubtitleInfo = nil
        renderer.track = nil
        renderer.setCurrent(nil)
        guard let id else { return }
        if id.hasPrefix("server-"), let i = Int(id.dropFirst(7)), i < serverTracks.count {
            renderer.track = serverTracks[i]
            renderer.update(time: time)
        } else if id.hasPrefix("embed-"),
                  let info = layer.subtitleModel.subtitleInfos.first(where: { "embed-\($0.subtitleID)" == id }) {
            usingEmbeddedSubtitles = true
            layer.subtitleModel.selectedSubtitleInfo = info
            partsWatcher = layer.subtitleModel.$parts.receive(on: DispatchQueue.main).sink { [weak self] parts in
                let text = parts.compactMap { part -> String? in
                    if case let .right(info) = part.render { return info.text.string }
                    return nil
                }.joined(separator: "\n")
                self?.renderer.show(external: text.isEmpty ? nil : text)
            }
        }
    }

    func togglePlay() {
        if layer.state.isPlaying { layer.pause() } else { layer.play() }
    }

    func jump(_ seconds: Int32) {
        let target = max(0, min(duration > 0 ? duration - 1 : .greatestFiniteMagnitude, time + Double(seconds)))
        layer.seek(time: target, autoPlay: true)
    }

    func stop() {
        NowPlayingCenter.shared.end()
        onClose?(time)
        onClose = nil
        layer.stop()
        DisplayMatch.reset()
    }

    func nextAudioTrack() -> String? {
        let tracks = layer.player.tracks(mediaType: .audio)
        guard tracks.count > 1 else { return audioName }
        let i = tracks.firstIndex { $0.isEnabled } ?? -1
        let next = tracks[(i + 1) % tracks.count]
        layer.player.select(track: next)
        audioName = Self.trackName(next)
        return audioName
    }

    // MARK: KSPlayerLayerDelegate

    func player(layer: KSPlayerLayer, state: KSPlayerState) {
        KSDebug.log("single state=\(state) t=\(String(format: "%.1f", time))")
        isPlaying = state.isPlaying
        if time > 0 { NowPlayingCenter.shared.update(title: title, time: time, duration: duration, playing: isPlaying) }
        buffering = state == .preparing || state == .buffering || state == .initialized
        if state == .playedToTheEnd, duration > 60 { reachedEnd = true }
        if state == .readyToPlay, !resolved {
            resolved = true
            resolveTracks()
        }
        if state == .error {
            buffering = false
            renderer.flash("تعذّر تشغيل هذه النسخة — جرّب نسخة أخرى", seconds: 10)
            fireEngineError()
        }
    }

    func player(layer: KSPlayerLayer, currentTime: TimeInterval, totalTime: TimeInterval) {
        if Int(currentTime) % 10 == 0 && Int(currentTime) != Int(time) { KSDebug.log("single t=\(Int(currentTime))") }
        time = currentTime
        if totalTime > 0 { duration = totalTime; NowPlaying.duration = totalTime }
        if !usingEmbeddedSubtitles { renderer.update(time: currentTime) }
        NowPlayingCenter.shared.update(title: title, time: time, duration: duration, playing: isPlaying)
        if time - lastTick >= 10 || time < lastTick {
            lastTick = time
            onTick?(time, !isPlaying)
        }
    }

    func player(layer: KSPlayerLayer, finish error: Error?) {
        KSDebug.log("single finish error=\(String(describing: error))")
        if error != nil {
            renderer.flash("انقطع التشغيل — جرّب نسخة أخرى", seconds: 8)
            fireEngineError()
        }
    }

    func player(layer: KSPlayerLayer, bufferedCount: Int, consumeTime: TimeInterval) {}
    func player(layer: KSPlayerLayer, url: URL) {}
    func playerDidEOF(layer: KSPlayerLayer) {}
    func playerDidReplace(layer: KSPlayerLayer) {}
    func playerDidClear(layer: KSPlayerLayer) {}

    // MARK: Tracks

    private static func trackName(_ track: some MediaPlayerTrack) -> String {
        if let code = track.languageCode, let lang = Locale(identifier: "ar").localizedString(forLanguageCode: code) {
            return track.name.isEmpty ? lang : "\(lang) · \(track.name)"
        }
        return track.name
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
        let best = SubtitlePick.best(serverTracks, duration: max(duration, layer.player.duration))
        bestServer = best
        if wasOff {
            selectSubtitle("server-\(best)")
            renderer.flash("الترجمة العربية: \(SubtitleLabels.name(for: serverTracks[best].url) ?? "من الإنترنت") — ▼ للتغيير", seconds: 6)
        } else {
            renderer.flash("وجدت \(found.count) ترجمة عربية إضافية — ▼ للاختيار", seconds: 4)
        }
    }

    /// Original-language audio, then Arabic subtitles (server file first, else the one inside the file).
    /// Phase 5: the audio pick is scored, not just "first in the
    /// original language" — an Atmos track wins over a plain original-
    /// language track, and the original language / Arabic only break
    /// near-ties (see AudioTrackScore).
    private func resolveTracks() {
        if let loader = hints.segments { Task { @MainActor in segments = await loader() } }
        let audio = layer.player.tracks(mediaType: .audio)
        audioName = audio.first(where: \.isEnabled).map { Self.trackName($0) }
        Task { @MainActor in
            if audio.count > 1 {
                // Scored even when the original language is unknown: the
                // best track (Atmos first) still wins on quality alone.
                let lang = await hints.originalLanguage?()
                let scored = audio.map { track in
                    (track, AudioTrackScore.score(codecText: track.name, channels: 0,
                                                  language: track.languageCode, originalLanguage: lang))
                }
                if let pick = scored.max(by: { $0.1 < $1.1 })?.0, !pick.isEnabled {
                    layer.player.select(track: pick)
                    audioName = Self.trackName(pick)
                    renderer.flash("🔊 الصوت: \(audioName ?? "") — الأفضل جودة", seconds: 4)
                }
            }
            layer.subtitleModel.selectedSubtitleInfo = nil      // nothing drawn twice
            searchOnline()
            // Server files load in the background while we look inside the file.
            async let server = SubtitleLoader.allAvailable(subtitles?.urls ?? [])
            // 1) Arabic track inside the file — the list fills in shortly after "ready", so keep looking a few seconds.
            for _ in 0..<12 {
                if let arabic = layer.subtitleModel.subtitleInfos.first(where: {
                    SubtitleSettings.isArabic($0.languageCode) || SubtitleSettings.isArabic($0.name) }) {
                    serverTracks = await server; serverStageDone = true
                    bestServer = SubtitlePick.best(serverTracks, duration: max(duration, layer.player.duration))
                    if currentSubtitleId == nil || currentSubtitleId?.hasPrefix("server-") == true {
                        selectSubtitle("embed-\(arabic.subtitleID)")
                        renderer.flash("الترجمة العربية: مدمجة في الملف")
                    }
                    return
                }
                if !layer.subtitleModel.subtitleInfos.isEmpty { break }   // tracks known, none Arabic
                try? await Task.sleep(for: .milliseconds(500))
            }
            // 2) A matching Arabic file from your server.
            serverTracks = await server; serverStageDone = true
            if !serverTracks.isEmpty {
                let best = SubtitlePick.best(serverTracks, duration: max(duration, layer.player.duration))
                bestServer = best
                selectSubtitle("server-\(best)")
                renderer.flash(serverTracks.count > 1
                    ? "الترجمة العربية: الأنسب من \(serverTracks.count) ملفات — ▼ للتغيير"
                    : "الترجمة العربية: ملف من السيرفر", seconds: 5)
                return
            }
            if subtitles != nil { renderer.flash(subtitles?.online != nil ? "لا توجد ترجمة عربية في السيرفر — أبحث في الإنترنت…" : "لا توجد ترجمة عربية لهذا الملف", seconds: 6) }
        }
    }

    private func streamInfo() -> StreamInfo {
        KSStreamInfo.read(layer: layer, known: knownBadges, note: outputNote)
    }
}

enum KSStreamInfo {
    @MainActor
    static func read(layer: KSPlayerLayer, known: [String], note: String?) -> StreamInfo {
        var info = StreamInfo()
        let video = layer.player.tracks(mediaType: .video).first(where: \.isEnabled)
        let audio = layer.player.tracks(mediaType: .audio).first(where: \.isEnabled)
        let range = layer.options.dynamicRange
        var badges = known
        if let video {
            let size = video.formatDescription.map { CMVideoFormatDescriptionGetDimensions($0) }
            if let size { badges.insert(size.width >= 3800 ? "4K" : size.width >= 1900 ? "1080p" : "\(size.height)p", at: 0) }
            if range != .sdr { badges.append(range.description) }
            info.video = [
                .init(label: "الدقة", value: size.map { "\($0.width)×\($0.height)" } ?? "—"),
                .init(label: "الترميز", value: video.name),
                .init(label: "النطاق", value: range.description),
                .init(label: "الإطارات", value: String(format: "%.3f", video.nominalFrameRate)),
                .init(label: "عمق اللون", value: "\(video.bitDepth) bit"),
            ]
        }
        if let audio {
            info.audio = [.init(label: "الصوت", value: audio.name)]
            if audio.bitRate > 0 { info.audio.append(.init(label: "معدل البت", value: "\(audio.bitRate / 1000) kb/s")) }
        }
        if let note { info.network = [.init(label: "التلفاز", value: note)] }
        info.badges = Array(NSOrderedSet(array: badges)) as? [String] ?? badges
        // Phase 5: the same numbers, as one quality record for the badge.
        // Atmos here comes from the track name ("Atmos"/"JOC") or the
        // server badges — KSPlayer/FFmpeg does not expose a JOC flag.
        // KSPlayer decodes to multichannel PCM: the 7.1 bed survives,
        // the Atmos objects do not reach the receiver as a bitstream.
        var q = PlaybackQuality(engine: .ks)
        if let video {
            if let size = video.formatDescription.map({ CMVideoFormatDescriptionGetDimensions($0) }) {
                q.width = Int(size.width); q.height = Int(size.height)
            }
            q.videoCodec = video.name
            q.frameRate = video.nominalFrameRate > 0 ? Double(video.nominalFrameRate) : nil
            q.hdr = range == .sdr ? "SDR" : range.description
        }
        if let audio {
            // The track name is a language label ("English"), not a codec —
            // do not present it as one. Only the Atmos signal is taken
            // from it; the codec itself is unknown to this reader.
            q.atmos = known.contains("Dolby Atmos")
                || AtmosDetector.fromText(audio.name)
            if audio.bitRate > 0 { q.bitrateMbps = Double(audio.bitRate) / 1_000_000 }
        }
        q.passthrough = false
        info.quality = q
        return info
    }
}

/// Options that switch the TV to the file's frame rate and dynamic range when the video starts.
final class MatchingOptions: KSOptions, @unchecked Sendable {
    @MainActor var onMatched: ((String) -> Void)?

    @MainActor
    override func updateVideo(refreshRate: Float, isDovi: Bool, formatDescription: CMFormatDescription) {
        super.updateVideo(refreshRate: refreshRate, isDovi: isDovi, formatDescription: formatDescription)
        // Phase 5: the user's "مطابقة الشاشة" switch gates this too — off
        // means the TV stays in its own mode, whatever the file is.
        // (Before Phase 5, KSPlayer switched the TV even when the user
        // had turned matching off in Settings.)
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        guard PlaybackSettings.matchContent,
              let window = scene?.windows.first(where: \.isKeyWindow) ?? scene?.windows.first else {
            if let window = scene?.windows.first(where: \.isKeyWindow) ?? scene?.windows.first {
                window.avDisplayManager.preferredDisplayCriteria = nil
            }
            onMatched?("مطابقة الشاشة متوقفة من الإعدادات")
            return
        }
        window.avDisplayManager.preferredDisplayCriteria = AVDisplayCriteria(refreshRate: refreshRate,
                                                                             formatDescription: formatDescription)
        let transfer = CMFormatDescriptionGetExtension(formatDescription,
                                                       extensionKey: kCMFormatDescriptionExtension_TransferFunction) as? String
        let range: String
        if isDovi || CMFormatDescriptionGetMediaSubType(formatDescription) == kCMVideoCodecType_DolbyVisionHEVC {
            range = "Dolby Vision"
        } else if transfer == (kCMFormatDescriptionTransferFunction_SMPTE_ST_2084_PQ as String) {
            range = "HDR10"
        } else if transfer == (kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG as String) {
            range = "HLG"
        } else {
            range = "SDR"
        }
        let fps = refreshRate.truncatingRemainder(dividingBy: 1) == 0
            ? String(format: "%.0f", refreshRate) : String(format: "%.3f", refreshRate)
        var note = "التلفاز: \(range) · \(fps) Hz"
        let scene2 = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        if scene2?.windows.first?.avDisplayManager.isDisplayCriteriaMatchingEnabled == false {
            note += " — فعّل «مطابقة المحتوى» من إعدادات Apple TV"
        }
        onMatched?(note)
    }
}

/// For the sound-only channel in two-channel mode: never touches the TV's display mode.
final class SilentDisplayOptions: KSOptions, @unchecked Sendable {
    @MainActor
    override func updateVideo(refreshRate: Float, isDovi: Bool, formatDescription: CMFormatDescription) {}
}

/// One channel of the two-channel mode, played by KSPlayer.
@MainActor
final class KSDualStream: NSObject, DualStream, KSPlayerLayerDelegate {
    let layer: KSPlayerLayer
    private let options: KSOptions
    private var note: String?
    private let drivesDisplay: Bool
    private let url: URL
    private var retries = 0
    private var isStopped = false

    init(url: URL, drivesDisplay: Bool) {
        self.url = url
        KSOptions.firstPlayerType = KSMEPlayer.self
        KSOptions.secondPlayerType = nil
        let options: KSOptions = drivesDisplay ? MatchingOptions() : SilentDisplayOptions()
        options.isLive = true
        options.isAutoPlay = true
        options.registerRemoteControll = false
        options.userAgent = KSPlaybackModel.userAgent
        self.options = options
        self.drivesDisplay = drivesDisplay
        layer = KSPlayerLayer(url: url, options: options, delegate: nil)
        super.init()
        layer.delegate = self
        (options as? MatchingOptions)?.onMatched = { [weak self] in self?.note = $0 }
        if !drivesDisplay { layer.player.isMuted = false }
    }

    var engineName: String { "KSPlayer" }
    func play() { layer.play() }
    func pause() { layer.pause() }
    func stop() {
        isStopped = true
        layer.stop()
        if drivesDisplay { DisplayMatch.reset() }
    }
    func setMuted(_ muted: Bool) { layer.player.isMuted = muted }
    func setVolume(_ volume: Float) { layer.player.playbackVolume = volume }
    private var pictureOn = true
    func setPictureEnabled(_ on: Bool) {
        guard on != pictureOn else { return }
        pictureOn = on
        KSDebug.log("dual(audio) picture \(on ? "on" : "off")")
        for var track in layer.player.tracks(mediaType: .video) { track.isEnabled = on }
    }
    func makeView(onReady: @escaping () -> Void) -> AnyView {
        AnyView(KSVideoHost(layer: layer).onAppear { onReady() })
    }
    func info(name: String) -> StreamInfo { KSStreamInfo.read(layer: layer, known: [], note: note) }

    /// The frame on screen now, read straight from its luma plane (no full-size image is made).
    func grabThumbnail() async -> [Float]? {
        guard layer.player.isPlaying else { return nil }
        if let me = layer.player as? KSMEPlayer, let pb = me.videoOutput.pixelBuffer?.cvPixelBuffer,
           let t = AutoSync.thumbnail(pixelBuffer: pb) {
            return t
        }
        guard let image = await layer.player.thumbnailImageAtCurrentTime() else { return nil }
        return AutoSync.thumbnail(image: image)
    }

    private var lastLogged: TimeInterval = -10
    func player(layer: KSPlayerLayer, state: KSPlayerState) {
        KSDebug.log("dual(\(drivesDisplay ? "video" : "audio")) state=\(state)")
        if state == .readyToPlay || state == .bufferFinished { retries = 0 }
        // A channel that fails to open (busy connection, server hiccup) is tried again a few times.
        if state == .error, !isStopped, retries < 8 {
            retries += 1
            let delay = min(Double(retries) * 1.5, 5)
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(delay))
                guard let self, !self.isStopped else { return }
                KSDebug.log("dual(\(self.drivesDisplay ? "video" : "audio")) retry \(self.retries)")
                self.layer.set(url: self.url, options: self.options)
                self.layer.play()
            }
        }
    }
    func player(layer: KSPlayerLayer, currentTime: TimeInterval, totalTime: TimeInterval) {
        if currentTime - lastLogged >= 5 {
            lastLogged = currentTime
            KSDebug.log("dual(\(drivesDisplay ? "video" : "audio")) t=\(Int(currentTime))")
        }
    }
    func player(layer: KSPlayerLayer, finish error: Error?) {
        KSDebug.log("dual(\(drivesDisplay ? "video" : "audio")) finish error=\(String(describing: error))")
    }
    func player(layer: KSPlayerLayer, bufferedCount: Int, consumeTime: TimeInterval) {}
    func player(layer: KSPlayerLayer, url: URL) {}
    func playerDidEOF(layer: KSPlayerLayer) {}
    func playerDidReplace(layer: KSPlayerLayer) {}
    func playerDidClear(layer: KSPlayerLayer) {}
}

enum KSDebug {
    static func log(_ text: String) {
        #if DEBUG
        let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("ks.log")
        let line = Data("\(Date().formatted(.dateTime.hour().minute().second())) \(text)\n".utf8)
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(line); try? h.close() } else { try? line.write(to: url) }
        #endif
    }
}

private struct KSVideoHost: UIViewRepresentable {
    let layer: KSPlayerLayer
    func makeUIView(context: Context) -> UIView {
        let view = layer.makeUIView()
        view.backgroundColor = .black
        layer.subtitleView.isHidden = true          // our overlay draws subtitles (no double text)
        return view
    }
    func updateUIView(_ view: UIView, context: Context) {
        layer.updateUIView(view)
        layer.subtitleView.isHidden = true
    }
}
#endif
