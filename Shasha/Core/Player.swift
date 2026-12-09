import AVKit
import SwiftUI
#if os(tvOS)
import UIKit
#else
import AppKit
#endif

enum PlaybackSettings {
    /// Matches the TV to the video (4K / HDR / Dolby Vision / frame rate) when the
    /// "Match Content" option is enabled in the Apple TV's Video and Audio settings.
    static var matchContent: Bool {
        UserDefaults.standard.object(forKey: SettingsKey.matchContent) as? Bool ?? true
    }

    /// 0 = original quality (no limit).
    static var maxBitrate: Int {
        let value = UserDefaults.standard.integer(forKey: SettingsKey.maxBitrate)
        return value > 0 ? value : 400_000_000
    }

    static func configureAudioSession() {
        #if os(tvOS)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback)
        // Phase 5 (Atmos passthrough): on, Dolby bitstreams (DD/DD+ with
        // Atmos) reach the receiver untouched; off, the system decodes
        // to multichannel PCM instead. Re-applied at every playback
        // start, so a setting change takes effect without relaunch.
        try? session.setSupportsMultichannelContent(audioPassthrough)
        try? session.setActive(true)
        #endif
    }
}

/// Length of what is playing now, as the player measured it (the server often doesn't send a runtime).
@MainActor
enum NowPlaying {
    static var duration: Double = 0
}

@MainActor
enum Player {
    /// Containers Apple's player handles natively; everything else goes to VLC.
    static func needsVLC(_ url: URL, container: String? = nil) -> Bool {
        let ext = (container ?? url.pathExtension).lowercased()
        return !["", "m3u8", "mp4", "m4v", "mov", "mp3", "m4a", "aac", "wav"].contains(ext)
    }

    static func play(url: URL,
                     title: String?,
                     subtitle: String? = nil,
                     badge: String? = nil,
                     startAt: Double = 0,
                     container: String? = nil,
                     subtitles: SubtitleRequest? = nil,
                     infoBadges: [String] = [],
                     hints: PlaybackHints = PlaybackHints(),
                     onStart: (() -> Void)? = nil,
                     onTick: ((Double, Bool) -> Void)? = nil,
                     onClose: ((Double) -> Void)? = nil,
                     // Phase 5 engine chain: engines already tried for this
                     // title (each is tried at most once), and a forced
                     // engine for a fallback retry. Call sites omit both.
                     attemptedEngines: [PlaybackEngine] = [],
                     forceEngine: PlaybackEngine? = nil,
                     // 2026-12-08: the channel being played, when this is a
                     // channel play — recorded once in "آخر القنوات اللي
                     // شفتها" (VOD and test plays pass nil, so they never
                     // land in the channel history).
                     channel: Channel? = nil) {
        if let channel { RecentChannels.record(channel) }
        NowPlaying.duration = 0
        PlaybackSettings.configureAudioSession()
        // Phase 5: the chain is Apple → KSPlayer (tvOS) → VLC → Apple
        // (only for containers Apple opens). A dead engine never shows
        // a black screen: the next engine is tried with a short message.
        if forceEngine == .vlc || (forceEngine == nil && (needsVLC(url, container: container) || hints.useAppPlayer)) {
            playWithVLC(url: url, title: title ?? "", startAt: startAt,
                        subtitles: subtitles, container: container, knownBadges: infoBadges, hints: hints, onTick: onTick, onClose: onClose,
                        attemptedEngines: attemptedEngines, channel: channel)
            onStart?()
            return
        }

        let item = AVPlayerItem(asset: AVURLAsset(url: url))
        // Phase 5: the picture-quality setting is a real cap now — the
        // server cap (MaxStreamingBitrate) and the player's peak bitrate
        // agree. 0 = no cap (best quality).
        let cap = UserDefaults.standard.integer(forKey: SettingsKey.maxBitrate)
        item.preferredPeakBitRate = cap > 0 ? Double(cap) : 0
        #if os(tvOS)
        var metadata: [AVMetadataItem] = []
        if let title { metadata.append(meta(.commonIdentifierTitle, title)) }
        if let subtitle, !subtitle.isEmpty { metadata.append(meta(.iTunesMetadataTrackSubTitle, subtitle)) }
        item.externalMetadata = metadata
        #endif

        let player = AVPlayer(playerItem: item)
        player.appliesMediaSelectionCriteriaAutomatically = true
        if let lookup = hints.originalLanguage {
            Task { @MainActor [weak item] in
                guard let lang = await lookup(), let item,
                      let group = try? await item.asset.loadMediaSelectionGroup(for: .audible),
                      let option = group.options.first(where: {
                          AudioLanguage.matches($0.extendedLanguageTag, lang)
                              || AudioLanguage.matches($0.locale?.identifier, lang)
                              || AudioLanguage.matches($0.displayName, lang) }) else { return }
                item.select(option, in: group)
            }
        }
        if startAt > 5 {
            player.seek(to: CMTime(seconds: startAt, preferredTimescale: 600),
                        toleranceBefore: .zero, toleranceAfter: CMTime(seconds: 1, preferredTimescale: 600))
        }

        var observers: [Any] = []
        if let onTick {
            observers.append(player.addPeriodicTimeObserver(
                forInterval: CMTime(seconds: 10, preferredTimescale: 1), queue: .main
            ) { [weak player] time in
                if let d = player?.currentItem?.duration.seconds, d.isFinite, d > 0 { NowPlaying.duration = d }
                onTick(time.seconds, (player?.rate ?? 0) == 0)
            })
        }
        var renderer: SubtitleRenderer?
        if let subtitles {
            let r = SubtitleRenderer()
            observers.append(ArabicSubtitles.attach(to: player, item: item, request: subtitles, renderer: r))
            renderer = r
        }

        let info = StreamInfoModel()
        let infoName = [title, subtitle].compactMap { $0 }.joined(separator: " ")
        info.reader = { [weak item] in
            guard let item else { return StreamInfo() }
            return await StreamInfoReader.fromAVPlayer(item, name: infoName, extraBadges: infoBadges,
                                                       method: hints.playbackMethod)
        }

        // If Apple's player rejects the stream (e.g. HEVC in MPEG-TS), reopen it in VLC automatically.
        let vlcFallback: @MainActor () -> Void = {
            playWithVLC(url: url, title: title ?? "", startAt: startAt, subtitles: subtitles,
                        container: container, knownBadges: infoBadges, hints: hints, onTick: onTick, onClose: onClose,
                        attemptedEngines: attemptedEngines + [.apple], channel: channel)
        }

        #if os(tvOS)
        let controller = ShashaPlayerController()
        controller.statusObservation = item.observe(\.status, options: [.new]) { [weak controller] item, _ in
            guard item.status == .failed else { return }
            DispatchQueue.main.async {
                guard let controller, !controller.didFallback else { return }
                controller.didFallback = true
                controller.onClose = nil
                controller.dismiss(animated: false) { vlcFallback() }
            }
        }
        controller.player = player
        controller.onClose = onClose
        controller.badgeText = badge
        controller.observers = observers
        controller.subtitleRenderer = renderer
        controller.streamInfo = info
        presentWhenReady(controller) {
            player.play()
            onStart?()
        }
        #else
        let window = MacPlayerWindow.open(player: player, title: [title, subtitle].compactMap { $0 }.joined(separator: " — "),
                                          badge: badge, observers: observers, renderer: renderer,
                                          info: info, onClose: onClose)
        window.statusObservation = item.observe(\.status, options: [.new]) { [weak window] item, _ in
            guard item.status == .failed else { return }
            DispatchQueue.main.async { window?.fallback(to: vlcFallback) }
        }
        player.play()
        onStart?()
        #endif
    }

    static func playWithVLC(url: URL, title: String, startAt: Double, subtitles: SubtitleRequest?,
                                    container: String? = nil,
                                    knownBadges: [String] = [],
                                    hints: PlaybackHints = PlaybackHints(),
                                    onTick: ((Double, Bool) -> Void)?, onClose: ((Double) -> Void)?,
                                    attemptedEngines: [PlaybackEngine] = [],
                                    channel: Channel? = nil) {
        #if os(tvOS) && canImport(KSPlayer)
        // Apple TV: every stream Apple's player can't open (MKV files, live MPEG-TS channels, Xtream films)
        // goes to KSPlayer — hardware decoding, real HDR / Dolby Vision base layer, TV frame-rate matching.
        // Phase 5: if KSPlayer itself fails, the chain continues to VLC
        // instead of stopping on a black screen.
        if !attemptedEngines.contains(.ks) {
            let ks = KSPlaybackModel(url: url, title: title, startAt: startAt, subtitles: subtitles,
                                     onTick: onTick, onClose: onClose)
            ks.knownBadges = knownBadges
            ks.hints = hints
            var ksHost: UIViewController?
            var ksFallbackFired = false
            let screen = PlayerScreen(model: ks) { ksHost?.dismiss(animated: true) }
                .environment(\.layoutDirection, .rightToLeft)
                .preferredColorScheme(.dark)
            let controller = UIHostingController(rootView: screen)
            controller.modalPresentationStyle = .fullScreen
            controller.view.backgroundColor = .black
            ksHost = controller
            ks.onEngineError = { [weak ks] in
                guard let ks, !ksFallbackFired, !attemptedEngines.contains(.vlc) else { return }
                ksFallbackFired = true
                ks.stop()
                ksHost?.dismiss(animated: true) {
                    Player.play(url: url, title: title, startAt: startAt, subtitles: subtitles,
                                infoBadges: knownBadges, hints: hints, onTick: onTick, onClose: onClose,
                                attemptedEngines: attemptedEngines + [.ks], forceEngine: .vlc, channel: channel)
                }
            }
            presentWhenReady(controller)
            return
        }
        #endif
        let model = VLCPlaybackModel(url: url, title: title, startAt: startAt, subtitles: subtitles,
                                     onTick: onTick, onClose: onClose)
        model.knownBadges = knownBadges
        model.hints = hints
        #if os(tvOS)
        var host: UIViewController?
        var vlcFallbackFired = false
        // Phase 5: VLC failed too — Apple's player is the last resort,
        // but only for containers it opens. MKV/TS have no Apple fallback:
        // the message says so instead of retrying forever.
        model.onEngineError = { [weak model] in
            guard let model, !vlcFallbackFired else { return }
            vlcFallbackFired = true
            model.stop()
            guard !attemptedEngines.contains(.apple), !needsVLC(url, container: container) else {
                model.renderer.flash("لا يوجد محرك آخر يدعم هذه الصيغة", seconds: 6)
                return
            }
            host?.dismiss(animated: true) {
                Player.play(url: url, title: title, startAt: startAt, subtitles: subtitles,
                            infoBadges: knownBadges, hints: hints, onTick: onTick, onClose: onClose,
                            attemptedEngines: attemptedEngines + [.vlc], forceEngine: .apple, channel: channel)
            }
        }
        let screen = VLCPlayerScreen(model: model) { host?.dismiss(animated: true) }
            .environment(\.layoutDirection, .rightToLeft)
            .preferredColorScheme(.dark)
        let controller = UIHostingController(rootView: screen)
        controller.modalPresentationStyle = .fullScreen
        controller.view.backgroundColor = .black
        host = controller
        presentWhenReady(controller)
        #else
        var macClose: (() -> Void)?
        var vlcFallbackFired = false
        model.onEngineError = { [weak model] in
            guard let model, !vlcFallbackFired else { return }
            vlcFallbackFired = true
            model.stop()
            guard !attemptedEngines.contains(.apple), !needsVLC(url, container: container) else {
                model.renderer.flash("لا يوجد محرك آخر يدعم هذه الصيغة", seconds: 6)
                return
            }
            macClose?()
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(300))
                Player.play(url: url, title: title, startAt: startAt, subtitles: subtitles,
                            infoBadges: knownBadges, hints: hints, onTick: onTick, onClose: onClose,
                            attemptedEngines: attemptedEngines + [.vlc], forceEngine: .apple, channel: channel)
            }
        }
        MacHostWindow.open(title: title) { close in
            macClose = close
            return VLCPlayerScreen(model: model, close: close)
                .environment(\.layoutDirection, .rightToLeft)
                .preferredColorScheme(.dark)
        } onClose: {
            model.stop()
        }
        #endif
    }

    #if os(tvOS)
    private static func meta(_ id: AVMetadataIdentifier, _ value: String) -> AVMetadataItem {
        let item = AVMutableMetadataItem()
        item.identifier = id
        item.value = value as NSString
        item.extendedLanguageTag = "und"
        return item
    }

    /// Presents once any closing sheet/cover has finished leaving the screen
    /// (presenting on a view controller that is being dismissed silently does nothing).
    static func presentWhenReady(_ controller: UIViewController, attempt: Int = 0, completion: (() -> Void)? = nil) {
        guard let top = topViewController() else { return }
        let busy = top.isBeingDismissed || top.isBeingPresented || top.transitionCoordinator != nil
        if busy && attempt < 30 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                presentWhenReady(controller, attempt: attempt + 1, completion: completion)
            }
            return
        }
        top.present(controller, animated: true, completion: completion)
    }

    static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var top = scene?.windows.first(where: \.isKeyWindow)?.rootViewController
            ?? scene?.windows.first?.rootViewController
        while let presented = top?.presentedViewController, !presented.isBeingDismissed { top = presented }
        return top
    }
    #endif
}

#if os(tvOS)
/// AVPlayerViewController that reports when the user leaves playback, shows a quality badge
/// and draws Arabic subtitles.
final class ShashaPlayerController: AVPlayerViewController {
    var onClose: ((Double) -> Void)?
    var observers: [Any] = []
    var badgeText: String?
    var statusObservation: NSKeyValueObservation?
    var didFallback = false
    var streamInfo: StreamInfoModel?
    private var infoHostAdded = false
    private var qualityHostAdded = false
    var subtitleRenderer: SubtitleRenderer?

    private var subtitleHostAdded = false

    override func viewDidLoad() {
        super.viewDidLoad()
        appliesPreferredDisplayCriteriaAutomatically = PlaybackSettings.matchContent
        if let streamInfo {
            // "Stream details" in the player's own menu (swipe down on the remote).
            transportBarCustomMenuItems = [
                UIAction(title: "تفاصيل البث", image: UIImage(systemName: "info.circle")) { _ in streamInfo.toggle() },
            ]
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        addSubtitleLayerIfNeeded()
        addInfoLayerIfNeeded()
        addQualityBadgeIfNeeded()
        if let badgeText, !badgeText.isEmpty { showBadge(badgeText) }
    }

    /// Phase 5: the top-left quality badge (what is actually playing),
    /// fed by the same StreamInfoModel as the details panel.
    private func addQualityBadgeIfNeeded() {
        guard !qualityHostAdded, let streamInfo, let overlay = contentOverlayView else { return }
        qualityHostAdded = true
        let host = UIHostingController(rootView: QualityBadgeHost(model: streamInfo))
        host.safeAreaRegions = []
        host.view.backgroundColor = .clear
        host.view.isUserInteractionEnabled = false
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(host)
        overlay.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: overlay.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: overlay.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: overlay.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: overlay.bottomAnchor),
        ])
        host.didMove(toParent: self)
    }

    private func addInfoLayerIfNeeded() {
        guard !infoHostAdded, let streamInfo, let overlay = contentOverlayView else { return }
        infoHostAdded = true
        let host = UIHostingController(rootView: StreamInfoCorner(model: streamInfo)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing))
        host.safeAreaRegions = []
        host.view.backgroundColor = .clear
        host.view.isUserInteractionEnabled = false
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(host)
        overlay.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: overlay.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: overlay.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: overlay.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: overlay.bottomAnchor),
        ])
        host.didMove(toParent: self)
    }

    /// Subtitles sit in the content overlay (above the picture, below the system controls).
    private func addSubtitleLayerIfNeeded() {
        guard !subtitleHostAdded, let subtitleRenderer, let overlay = contentOverlayView else { return }
        subtitleHostAdded = true
        let host = UIHostingController(rootView: SubtitleOverlayView(renderer: subtitleRenderer))
        host.safeAreaRegions = []      // the transport bar must not push subtitles up
        host.view.backgroundColor = .clear
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(host)
        overlay.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: overlay.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: overlay.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: overlay.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: overlay.bottomAnchor),
        ])
        host.didMove(toParent: self)
    }

    private func showBadge(_ text: String) {
        guard let overlay = contentOverlayView else { return }
        let label = PaddedLabel()
        label.text = text
        label.font = .systemFont(ofSize: 28, weight: .semibold)
        label.textColor = .white
        label.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        label.layer.cornerRadius = 14
        label.layer.masksToBounds = true
        label.alpha = 0
        label.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(label)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: overlay.safeAreaLayoutGuide.topAnchor, constant: 20),
            label.trailingAnchor.constraint(equalTo: overlay.safeAreaLayoutGuide.trailingAnchor, constant: -20),
        ])
        UIView.animate(withDuration: 0.4) { label.alpha = 1 }
        UIView.animate(withDuration: 0.6, delay: 5, options: []) { label.alpha = 0 } completion: { _ in
            label.removeFromSuperview()
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard isBeingDismissed || presentingViewController == nil else { return }
        let seconds = player?.currentTime().seconds ?? 0
        for observer in observers { player?.removeTimeObserver(observer) }
        observers = []
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        onClose?(seconds.isFinite ? seconds : 0)
        onClose = nil
    }
}

final class PaddedLabel: UILabel {
    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.insetBy(dx: 18, dy: 10))
    }
    override var intrinsicContentSize: CGSize {
        let s = super.intrinsicContentSize
        return CGSize(width: s.width + 36, height: s.height + 20)
    }
}
#else
/// Mac playback window: native AVPlayerView controls, full screen, quality badge, Arabic subtitles.
final class MacPlayerWindow: NSObject, NSWindowDelegate {
    private static var open: Set<MacPlayerWindow> = []

    private let window: NSWindow
    private let player: AVPlayer
    private var observers: [Any]
    private var onClose: ((Double) -> Void)?

    var statusObservation: NSKeyValueObservation?
    private var didFallback = false

    /// ⓘ corner visibility: AVPlayerView's floating controls expose no
    /// visibility state, so mouse activity stands in for them — the
    /// button shows on mouse movement (when the floating controls
    /// appear) and hides 4 s after the last movement, the same delay
    /// as the VLC player's auto-hide. It stays while the details panel
    /// itself is open, so the panel can still be closed.
    private let info: StreamInfoModel?
    private var cornerState = StreamInfoControlsState()
    private var cornerMouseMonitor: Any?
    private var cornerTimer: Timer?
    private var lastCornerActivity = Date.distantPast

    @discardableResult
    static func open(player: AVPlayer, title: String, badge: String?, observers: [Any],
                     renderer: SubtitleRenderer?, info: StreamInfoModel? = nil,
                     onClose: ((Double) -> Void)?) -> MacPlayerWindow {
        let instance = MacPlayerWindow(player: player, title: title, badge: badge, observers: observers,
                                       renderer: renderer, info: info, onClose: onClose)
        open.insert(instance)
        return instance
    }

    /// Closes this window without reporting a stop, then runs the VLC replacement.
    @MainActor
    func fallback(to action: @MainActor () -> Void) {
        guard !didFallback else { return }
        didFallback = true
        onClose = nil
        window.close()
        action()
    }

    private init(player: AVPlayer, title: String, badge: String?, observers: [Any],
                 renderer: SubtitleRenderer?, info: StreamInfoModel?, onClose: ((Double) -> Void)?) {
        self.player = player
        self.observers = observers
        self.onClose = onClose
        self.info = info
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 720),
                          styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        super.init()

        let view = AVPlayerView()
        view.player = player
        view.controlsStyle = .floating
        view.showsFullScreenToggleButton = true
        view.allowsPictureInPicturePlayback = true

        window.title = title.isEmpty ? "AZ TV" : title
        window.titlebarAppearsTransparent = true
        window.backgroundColor = .black
        if let info {
            // Container: player fills it, the ⓘ corner sits on top (only as big as its content).
            // The corner reads `cornerState`: mouse activity shows the ⓘ
            // button with AVPlayerView's floating controls, 4 s of no
            // mouse hides it again (same delay as the VLC player).
            let container = NSView()
            view.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(view)
            let corner = NSHostingView(rootView: StreamInfoCorner(model: info, controlsState: cornerState))
            corner.sizingOptions = [.intrinsicContentSize]
            corner.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(corner)
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                view.topAnchor.constraint(equalTo: container.topAnchor),
                view.bottomAnchor.constraint(equalTo: container.bottomAnchor),
                corner.topAnchor.constraint(equalTo: container.topAnchor, constant: 20),
                corner.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            ])
            window.contentView = container
            installCornerActivityTracking()
        } else {
            window.contentView = view
        }
        window.contentAspectRatio = NSSize(width: 16, height: 9)
        window.collectionBehavior = [.fullScreenPrimary]
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        window.makeKeyAndOrderFront(nil)

        if let renderer, let overlay = view.contentOverlayView {
            let host = NSHostingView(rootView: SubtitleOverlayView(renderer: renderer))
            host.safeAreaRegions = []
            host.frame = overlay.bounds
            host.autoresizingMask = [.width, .height]
            overlay.addSubview(host)
        }

        // Phase 5: the top-left quality badge, fed by the same model as
        // the details corner (it refreshes until the first quality
        // record arrives, even while the panel is closed).
        if let info, let overlay = view.contentOverlayView {
            let badgeHost = NSHostingView(rootView: QualityBadgeHost(model: info))
            badgeHost.frame = overlay.bounds
            badgeHost.autoresizingMask = [.width, .height]
            overlay.addSubview(badgeHost)
        }

        if let badge, !badge.isEmpty, let overlay = view.contentOverlayView {
            let label = NSTextField(labelWithString: badge)
            label.font = .systemFont(ofSize: 15, weight: .semibold)
            label.textColor = .white
            label.wantsLayer = true
            label.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.55).cgColor
            label.layer?.cornerRadius = 8
            label.translatesAutoresizingMaskIntoConstraints = false
            overlay.addSubview(label)
            NSLayoutConstraint.activate([
                label.topAnchor.constraint(equalTo: overlay.topAnchor, constant: 40),
                label.trailingAnchor.constraint(equalTo: overlay.trailingAnchor, constant: -20),
            ])
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.6
                    label.animator().alphaValue = 0
                }
            }
        }
    }

    /// Mouse movement (or a click) counts as "controls showing", like
    /// AVPlayerView's floating controls appearing on mouse activity.
    /// A 1 s timer re-evaluates: visible while the mouse moved in the
    /// last 4 s, or while the details panel itself is open (so the
    /// panel can still be closed after the mouse goes idle).
    private func installCornerActivityTracking() {
        lastCornerActivity = Date()
        cornerMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown, .rightMouseDown]) { [weak self] event in
            Task { @MainActor [weak self] in self?.noteCornerActivity() }
            return event
        }
        cornerTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.refreshCornerVisibility() }
        }
    }

    @MainActor
    private func noteCornerActivity() {
        lastCornerActivity = Date()
        refreshCornerVisibility()
    }

    @MainActor
    private func refreshCornerVisibility() {
        cornerState.visible = Date().timeIntervalSince(lastCornerActivity) < 4 || (info?.visible ?? false)
    }

    func windowWillClose(_ notification: Notification) {
        if let cornerMouseMonitor { NSEvent.removeMonitor(cornerMouseMonitor) }
        cornerMouseMonitor = nil
        cornerTimer?.invalidate()
        cornerTimer = nil
        let seconds = player.currentTime().seconds
        for observer in observers { player.removeTimeObserver(observer) }
        observers = []
        player.pause()
        player.replaceCurrentItem(with: nil)
        onClose?(seconds.isFinite ? seconds : 0)
        onClose = nil
        Self.open.remove(self)
    }
}

/// A plain Mac window hosting a SwiftUI screen (used for the VLC player).
final class MacHostWindow: NSObject, NSWindowDelegate {
    private static var open: Set<MacHostWindow> = []
    private var window: NSWindow!
    private var onClose: (() -> Void)?
    private var keyMonitor: Any?
    private var miniButton: NSButton?
    /// Side mini player: the window shrinks to a small always-on-top video in a screen corner.
    private var savedFrame: NSRect?
    private var pendingMini = false
    private var isMini: Bool { savedFrame != nil }
    /// Shrunk by itself because you switched to another app (comes back when you return).
    private var autoMini = false
    private var wasFullScreen = false
    private var appObservers: [Any] = []

    static func open<Content: View>(title: String, @ViewBuilder content: (@escaping () -> Void) -> Content,
                                    onClose: @escaping () -> Void) {
        let host = MacHostWindow()
        host.onClose = onClose
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 720),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = title.isEmpty ? "AZ TV" : title
        window.titlebarAppearsTransparent = true
        window.backgroundColor = .black
        window.collectionBehavior = [.fullScreenPrimary]
        window.isReleasedWhenClosed = false
        window.delegate = host
        window.contentView = NSHostingView(rootView: content { [weak window] in window?.close() })
        window.center()
        host.window = window
        host.addMiniButton()
        host.installShortcut()
        host.followAppSwitching()
        window.makeKeyAndOrderFront(nil)
        open.insert(host)
        #if DEBUG
        // `-debugMini YES`: switch the mini window on, then off, and log the window frames (test hook).
        if UserDefaults.standard.bool(forKey: "debugMini") {
            func log(_ t: String) {
                let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("mini.log")
                let line = Data((t + "\n").utf8)
                if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(line); try? h.close() } else { try? line.write(to: url) }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                log("before \(window.frame) level=\(window.level.rawValue)")
                host.toggleMini()
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    log("mini \(window.frame) level=\(window.level.rawValue) screen=\(window.screen?.visibleFrame ?? .zero) allSpaces=\(window.collectionBehavior.contains(.canJoinAllSpaces))")
                    host.toggleMini()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { log("restored \(window.frame) level=\(window.level.rawValue)") }
                }
            }
        }
        #endif
    }

    /// Title-bar button (also ⌘⇧M) that sends the player to the side of the screen and back.
    private func addMiniButton() {
        let b = NSButton(image: NSImage(systemSymbolName: "pip.enter", accessibilityDescription: "تصغير على الجنب")!,
                         target: self, action: #selector(toggleMini))
        b.bezelStyle = .texturedRounded
        b.isBordered = false
        b.toolTip = "تصغير الشاشة على الجنب (⌘⇧M)"
        let accessory = NSTitlebarAccessoryViewController()
        accessory.view = NSView(frame: NSRect(x: 0, y: 0, width: 34, height: 26))
        b.frame = NSRect(x: 4, y: 1, width: 26, height: 24)
        accessory.view.addSubview(b)
        accessory.layoutAttribute = .trailing
        window.addTitlebarAccessoryViewController(accessory)
        miniButton = b
    }

    /// Leaving AZ TV for another app: the video keeps playing small in the corner, above everything.
    /// Back in AZ TV (or a click on the small video): full size again, in full screen if it was.
    private func followAppSwitching() {
        let nc = NotificationCenter.default
        appObservers.append(nc.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let window = self.window, window.isVisible, !window.isMiniaturized,
                      !self.isMini, !self.pendingMini else { return }
                // In full screen the video keeps its own Space and is there when you come back.
                // Leaving full screen while another app is active crashes AppKit, so never try it.
                guard !window.styleMask.contains(.fullScreen) else { return }
                self.autoMini = true
                self.wasFullScreen = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                    guard let self, self.autoMini, !NSApp.isActive, !self.isMini, !self.pendingMini,
                          self.window?.isVisible == true else { return }
                    self.toggleMini()
                }
            }
        })
        appObservers.append(nc.addObserver(forName: NowPlayingCenter.openPlayerNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let window = self.window else { return }
                self.autoMini = false
                if self.isMini { self.toggleMini() }
                window.makeKeyAndOrderFront(nil)
            }
        })
        appObservers.append(nc.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.autoMini else { return }
                self.autoMini = false
                let backToFull = self.wasFullScreen
                self.wasFullScreen = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                    guard let self, let window = self.window else { return }
                    if self.pendingMini { self.pendingMini = false }     // still leaving full screen: just stay big
                    if self.isMini { self.toggleMini() }
                    window.makeKeyAndOrderFront(nil)
                    guard backToFull else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                        if !window.styleMask.contains(.fullScreen) { window.toggleFullScreen(nil) }
                    }
                }
            }
        })
    }

    private func installShortcut() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.window else { return event }
            let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if mods == [.command, .shift], event.charactersIgnoringModifiers?.lowercased() == "m" { self.toggleMini(); return nil }
            if self.isMini, event.keyCode == 53 { self.toggleMini(); return nil }   // Esc brings it back
            return event
        }
    }

    @objc func toggleMini() {
        guard let window else { return }
        if isMini {
            window.level = .normal
            window.collectionBehavior = [.fullScreenPrimary]
            window.isMovableByWindowBackground = false
            window.contentAspectRatio = .zero
            window.titleVisibility = .visible
            window.setFrame(savedFrame!, display: true, animate: true)
            savedFrame = nil
            miniButton?.image = NSImage(systemSymbolName: "pip.enter", accessibilityDescription: "تصغير على الجنب")
            miniButton?.toolTip = "تصغير الشاشة على الجنب (⌘⇧M)"
            return
        }
        if window.styleMask.contains(.fullScreen) {
            pendingMini = true          // finish leaving full screen first, then shrink
            window.toggleFullScreen(nil)
            return
        }
        savedFrame = window.frame
        let screen = (window.screen ?? NSScreen.main)!.visibleFrame
        let width = max(360, min(560, screen.width * 0.3)), height = (width * 9 / 16).rounded() + 28
        let frame = NSRect(x: screen.maxX - width - 20, y: screen.minY + 20, width: width, height: height)
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isMovableByWindowBackground = true
        window.titleVisibility = .hidden
        window.contentAspectRatio = NSSize(width: 16, height: 9)
        window.setFrame(frame, display: true, animate: true)
        miniButton?.image = NSImage(systemSymbolName: "pip.exit", accessibilityDescription: "تكبير")
        miniButton?.toolTip = "إرجاع الشاشة (⌘⇧M أو Esc)"
    }

    func windowDidExitFullScreen(_ notification: Notification) {
        guard pendingMini else { return }
        pendingMini = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.toggleMini() }
    }

    func windowWillClose(_ notification: Notification) {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        appObservers.forEach { NotificationCenter.default.removeObserver($0) }
        appObservers = []
        onClose?()
        onClose = nil
        Self.open.remove(self)
    }
}
#endif

/// Keeps Trakt told about one film/episode while it plays: marks it watched once you reach the
/// credits (even if the app is closed there) and saves the position every few minutes, so the
/// other devices can continue from it.
@MainActor
final class TraktScrobbler {
    private let client: JellyfinClient
    private let item: JellyfinItem
    private var ids: (tmdb: Int?, imdb: String?)?
    private var marked = false
    private var lastSave = Date()

    init(client: JellyfinClient, item: JellyfinItem) { self.client = client; self.item = item }

    func target() async -> (tmdb: Int?, imdb: String?) {
        if let ids { return ids }
        let t = await client.traktTarget(for: item)
        ids = t
        return t
    }

    func send(_ action: TraktService.ScrobbleAction, progress: Double) async {
        let show = await target()
        await TraktService.shared.scrobble(action, imdb: item.isEpisode ? nil : item.imdbId,
                                           movieTMDB: item.isEpisode ? nil : show.tmdb,
                                           showTMDB: item.isEpisode ? show.tmdb : nil,
                                           season: item.parentIndexNumber, episode: item.indexNumber,
                                           progress: progress)
    }

    func tick(progress: Double, paused: Bool) {
        guard !marked, progress > 0 else { return }
        if progress >= 90 {
            marked = true
            Task { await send(.stop, progress: progress) }
        } else if !paused, Date().timeIntervalSince(lastSave) >= 240 {
            lastSave = Date()
            Task { await send(.pause, progress: progress); await send(.start, progress: progress) }
        }
    }

    func close(progress: Double) async {
        guard !marked else { return }
        marked = progress >= 80
        await send(.stop, progress: progress)
    }
}

extension JellyfinClient {
    /// Plays one chosen copy from the server directly (MKV → VLC, MP4 → Apple player),
    /// with forced Arabic subtitles, watch progress on the server and Trakt scrobbling.
    /// Apple TV's VLC asks for open-ended byte ranges, which some server links refuse:
    /// route those files through the local relay that fetches bounded pieces.
    @MainActor
    static func vlcReadable(_ url: URL, container: String?, appPlayer: Bool = false) -> URL {
        #if os(tvOS)
        guard Player.needsVLC(url, container: container) || appPlayer, url.host != "127.0.0.1",
              url.pathExtension.lowercased() != "m3u8" else { return url }
        return RangeProxy.shared.wrap(url)
        #else
        return url
        #endif
    }

    @MainActor
    func play(_ item: JellyfinItem, source: MediaSource, resume: Bool, startAt: Double? = nil,
              onFinished: (() -> Void)? = nil, onNext: (@MainActor () -> Void)? = nil) {
        let client = self
        let summary = SourceSummary(source)
        let plan = PlaybackPlan(url: directURL(for: source, itemId: item.id), method: .directPlay,
                                mediaSourceId: source.id, playSessionId: UUID().uuidString,
                                badges: [summary.resolution].compactMap { $0 } + summary.hdr + [summary.codec, summary.audio].compactMap { $0 },
                                arabicSubtitleURLs: arabicSubtitleURLs(item: item, source: source))
        let serverRuntime = Double(item.runTimeTicks ?? 0) / 10_000_000
        let subtitleTitle = item.isEpisode ? [item.seriesName, item.episodeCode].compactMap { $0 }.joined(separator: " ") : item.name
        // The server often has no runtime: use the length the player measured.
        func total() -> Double { NowPlaying.duration > 0 ? NowPlaying.duration : serverRuntime }
        func percent(_ s: Double) -> Double { let t = total(); return t > 0 ? min(100, s / t * 100) : 0 }
        let container = source.container?.split(separator: ",").first.map(String.init)
        var hints = PlaybackHints(source: source, originalLanguage: { await client.originalLanguage(of: item) })
        hints.segments = { await SegmentsService.load(client: client, item: item) }
        hints.playNext = onNext
        hints.playbackMethod = plan.methodLabel
        hints.useAppPlayer = true          // subtitle list + audio track menu for every film/episode
        let scrobbler = TraktScrobbler(client: client, item: item)
        Task { @MainActor in
        // Stopped later on another device (Mac / Apple TV / Strand)? Continue from there.
        if resume, startAt == nil { await client.pullResume([item]) }
        let start = startAt ?? (resume ? item.resumeSeconds : 0)
        // Arabic subtitles the server attaches to the title (often listed on just one copy).
        // Ask for the title's full list too: other copies often carry Arabic files this one could use.
        var seenSub = Set<URL>()
        let serverArabic = (plan.arabicSubtitleURLs + (await client.itemArabicSubtitles(item))).filter { seenSub.insert($0).inserted }
        var subtitleRequest = SubtitleRequest.lookup(title: subtitleTitle, id: item.id, mediaURL: nil, preferred: serverArabic)
        // The internet too: by the film's IMDb id, or the series' with season and episode.
        let imdb = await client.imdbForSubtitles(item, scrobbler: scrobbler)
        SubtitleLog.write("online search id: \(imdb ?? "none — no IMDb id found")")
        if let imdb {
            subtitleRequest.online = OnlineSubtitleQuery(imdb: imdb, season: item.isEpisode ? item.parentIndexNumber : nil,
                                                         episode: item.isEpisode ? item.indexNumber : nil)
        }
        let allSubs = (source.mediaStreams ?? []).filter { $0.type == "Subtitle" }
        SubtitleLog.write("— \(item.name): copy has \(allSubs.count) subtitle tracks [\(allSubs.map { "\($0.language ?? "?")/\($0.displayTitle ?? "?")/text=\($0.isTextSubtitle.map(String.init) ?? "?")/url=\($0.deliveryUrl == nil ? "no" : "yes")" }.joined(separator: ", "))], Arabic links: \(serverArabic.count)")
        Player.play(
            url: Self.vlcReadable(plan.url, container: container, appPlayer: true),
            title: item.name,
            subtitle: item.subtitleLine,
            badge: ([plan.methodLabel] + plan.badges).joined(separator: "  ·  "),
            startAt: start,
            container: container,
            subtitles: subtitleRequest,
            infoBadges: plan.badges,
            hints: hints,
            onStart: {
                Task { await client.report(.start, itemId: item.id, plan: plan, seconds: start, paused: false) }
                Task { @MainActor in
                    let show = await scrobbler.target()
                    WatchProgress.remember(id: item.id, title: item.isEpisode ? (item.seriesName ?? item.name) : item.name,
                                           tmdb: show.tmdb, isSeries: item.isEpisode, season: item.parentIndexNumber,
                                           episode: item.indexNumber, episodeTitle: item.isEpisode ? item.name : nil)
                    await scrobbler.send(.start, progress: serverRuntime > 0 ? start / serverRuntime * 100 : 0)
                }
            },
            onTick: { seconds, paused in
                WatchProgress.save(id: item.id, position: seconds, duration: total())
                Task { await client.report(.progress, itemId: item.id, plan: plan, seconds: seconds, paused: paused) }
                scrobbler.tick(progress: percent(seconds), paused: paused)
            },
            onClose: { seconds in
                let pct = percent(seconds)
                WatchProgress.save(id: item.id, position: seconds, duration: total())
                Task { @MainActor in
                    await client.report(.stopped, itemId: item.id, plan: plan, seconds: seconds, paused: true)
                    // Trakt: under 80 % it's kept as "in progress" (continue watching), above it counts as watched.
                    await scrobbler.close(progress: pct)
                    NotificationCenter.default.post(name: WatchProgress.didChange, object: nil)
                    onFinished?()
                }
            }
        )
        }
    }

    /// IMDb id the subtitle sites search by: the server's, else from TMDb (by id, or by name and year).
    @MainActor
    func imdbForSubtitles(_ item: JellyfinItem, scrobbler: TraktScrobbler) async -> String? {
        let kind: VODKind = item.isEpisode ? .series : .movie
        var tmdb = item.tmdbId
        if item.isEpisode {
            let show = await scrobbler.target()
            if let imdb = show.imdb, imdb.hasPrefix("tt") { return imdb }
            tmdb = show.tmdb
        } else if let imdb = item.imdbId, imdb.hasPrefix("tt") {
            return imdb
        }
        if tmdb == nil {
            let name = item.isEpisode ? (item.seriesName ?? item.name) : item.name
            tmdb = await TMDB.shared.search(name, year: item.isEpisode ? nil : item.year.map(String.init), kind: kind)?.id
        }
        guard let tmdb else { return nil }
        return await TMDB.shared.imdbId(tmdb, kind: kind)
    }

    /// Brings in a newer stopping point from Trakt (watched further on another device or in Strand).
    @MainActor
    func pullResume(_ items: [JellyfinItem], show: JellyfinItem? = nil) async {
        let trakt = TraktService.shared
        guard trakt.isLinked, items.contains(where: \.isPlayable) else { return }
        let spots = await trakt.playbackCached()
        guard !spots.isEmpty else { return }
        var showIds: (tmdb: Int?, imdb: String?)? = show.map { ($0.tmdbId, $0.imdbId) }
        for item in items where item.isPlayable {
            if (item.userData?.playbackPositionTicks ?? 0) > 0 { continue }      // the server's own position wins
            func same(_ e: TraktEntry, tmdb: Int?, imdb: String?) -> Bool {
                (e.ids.tmdb != nil && e.ids.tmdb == tmdb) || (e.ids.imdb != nil && e.ids.imdb == imdb)
            }
            let spot: TraktEntry?
            if item.isEpisode {
                if showIds == nil { showIds = await traktTarget(for: item) }
                spot = spots.first { $0.kind == .series && $0.season == item.parentIndexNumber && $0.number == item.indexNumber
                    && same($0, tmdb: showIds?.tmdb, imdb: showIds?.imdb) }
            } else {
                spot = spots.first { $0.kind == .movie && same($0, tmdb: item.tmdbId, imdb: item.imdbId) }
            }
            guard let spot, let progress = spot.progress, let at = spot.pausedAt else { continue }
            if let local = WatchProgress.updated(id: item.id), local >= at { continue }
            var length = WatchProgress.duration(id: item.id) ?? Double(item.runTimeTicks ?? 0) / 10_000_000
            if length <= 0, let tmdb = item.isEpisode ? (showIds?.tmdb ?? spot.ids.tmdb) : (item.tmdbId ?? spot.ids.tmdb) {
                length = await TMDB.shared.runtime(tmdb, kind: item.isEpisode ? .series : .movie,
                                                   season: item.parentIndexNumber, episode: item.indexNumber) ?? 0
            }
            guard length > 0 else { continue }
            WatchProgress.importRemote(id: item.id, position: progress / 100 * length, duration: length, at: at)
        }
    }

    /// Plays a Jellyfin item at the best quality the device supports, with forced Arabic
    /// subtitles, and keeps watch progress in sync.
    @MainActor
    func play(_ item: JellyfinItem, resume: Bool, onFinished: (() -> Void)? = nil) {
        let client = self
        let start = resume ? item.resumeSeconds : 0
        Task { @MainActor in
            let plan = await client.playbackPlan(for: item, maxBitrate: PlaybackSettings.maxBitrate)
            let badge = ([plan.methodLabel] + plan.badges).joined(separator: "  ·  ")
            let subtitleTitle = item.isEpisode
                ? [item.seriesName, item.episodeCode].compactMap { $0 }.joined(separator: " ") : item.name
            Player.play(
                url: Self.vlcReadable(plan.url, container: nil),
                title: item.name,
                subtitle: item.subtitleLine,
                badge: badge,
                startAt: start,
                subtitles: SubtitleRequest.lookup(title: subtitleTitle, id: item.id, mediaURL: nil,
                                                  preferred: plan.arabicSubtitleURLs),
                infoBadges: plan.badges,
                hints: {
                    var h = PlaybackHints()
                    h.originalLanguage = { await client.originalLanguage(of: item) }
                    h.isVOD = true
                    h.playbackMethod = plan.methodLabel
                    h.segments = { await SegmentsService.load(client: client, item: item) }
                    return h
                }(),
                onStart: {
                    Task { await client.report(.start, itemId: item.id, plan: plan, seconds: start, paused: false) }
                },
                onTick: { seconds, paused in
                    Task { await client.report(.progress, itemId: item.id, plan: plan, seconds: seconds, paused: paused) }
                },
                onClose: { seconds in
                    Task {
                        await client.report(.stopped, itemId: item.id, plan: plan, seconds: seconds, paused: true)
                        await MainActor.run { onFinished?() }
                    }
                }
            )
        }
    }
}
