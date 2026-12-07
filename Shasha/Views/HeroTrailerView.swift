import SwiftUI
import AVFoundation

/// A silent, looping trailer behind the Hero (Phase 4).
///
/// The player is muted, never shows controls, never takes focus, and
/// never keeps the display awake — it is a moving backdrop, not a
/// video screen. When the trailer ends it seeks to zero and plays
/// again; when the view goes away the player is paused. If the URL
/// fails to load, the layer simply stays empty and the Hero keeps
/// showing its Ken Burns still underneath (the caller layers this
/// view over the backdrop image path, never instead of it — see
/// `HomeHeroSection`).
struct HeroTrailerView: View {
    let url: URL

    var body: some View {
        TrailerPlayer(url: url)
            .allowsHitTesting(false)
    }
}

#if os(tvOS)
import UIKit

private final class TrailerPlayerUIView: UIView {
    override static var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

private struct TrailerPlayer: UIViewRepresentable {
    let url: URL

    final class Coordinator {
        var player: AVPlayer?
        var observer: NSObjectProtocol?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> TrailerPlayerUIView {
        let view = TrailerPlayerUIView()
        let player = AVPlayer(url: url)
        player.isMuted = true
        player.actionAtItemEnd = .none
        player.preventsDisplaySleepDuringVideoPlayback = false
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspectFill
        context.coordinator.player = player
        context.coordinator.observer = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: player.currentItem, queue: .main) { [weak player] _ in
                player?.seek(to: .zero)
                player?.play()
            }
        player.play()
        return view
    }

    func updateUIView(_ view: TrailerPlayerUIView, context: Context) {}

    static func dismantleUIView(_ view: TrailerPlayerUIView, coordinator: Coordinator) {
        if let observer = coordinator.observer { NotificationCenter.default.removeObserver(observer) }
        coordinator.player?.pause()
        coordinator.player = nil
    }
}
#elseif os(macOS)
import AppKit

private struct TrailerPlayer: NSViewRepresentable {
    let url: URL

    final class Coordinator {
        var player: AVPlayer?
        var observer: NSObjectProtocol?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        let layer = AVPlayerLayer()
        layer.videoGravity = .resizeAspectFill
        view.layer = layer
        let player = AVPlayer(url: url)
        player.isMuted = true
        player.actionAtItemEnd = .none
        player.preventsDisplaySleepDuringVideoPlayback = false
        layer.player = player
        context.coordinator.player = player
        context.coordinator.observer = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: player.currentItem, queue: .main) { [weak player] _ in
                player?.seek(to: .zero)
                player?.play()
            }
        player.play()
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}

    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        if let observer = coordinator.observer { NotificationCenter.default.removeObserver(observer) }
        coordinator.player?.pause()
        coordinator.player = nil
    }
}
#endif
