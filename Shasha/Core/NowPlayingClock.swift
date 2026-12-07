import Foundation
import MediaPlayer
#if os(macOS)
import AppKit
#endif

/// "How long is left, and what time will it be when it ends", in the player and outside it.
enum EndClock {
    private static let clock: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ar@numbers=latn")
        f.dateFormat = "h:mm a"
        return f
    }()

    /// "42 د" or "1 س 12 د".
    static func left(_ seconds: Double) -> String {
        let minutes = max(1, Int((seconds / 60).rounded(.up)))
        if minutes < 60 { return "\(minutes) د" }
        return minutes % 60 == 0 ? "\(minutes / 60) س" : "\(minutes / 60) س \(minutes % 60) د"
    }

    /// Wall-clock time the video ends if it plays on from now, e.g. "11:35 م".
    static func ends(after seconds: Double, from now: Date = Date()) -> String {
        clock.string(from: now.addingTimeInterval(max(0, seconds)))
    }

    /// "باقي 42 د · ينتهي 11:35 م" — nil for live channels or before the length is known.
    static func line(time: Double, duration: Double) -> String? {
        guard duration > 60, time.isFinite, time >= 0 else { return nil }
        let rest = max(0, duration - time)
        return "باقي \(left(rest)) · ينتهي \(ends(after: rest))"
    }
}

/// Tells the system what is playing (Control Center / lock screen / the Apple TV's Now Playing),
/// and on the Mac keeps a menu-bar item with the time left and the end time.
@MainActor
final class NowPlayingCenter: NSObject {
    static let shared = NowPlayingCenter()

    private var title = ""
    private var lastPush = Date.distantPast
    private var lastPlaying: Bool?
    private var lastText = ""
    #if os(macOS)
    private var statusItem: NSStatusItem?
    #endif

    /// Call often (every time update is fine): it throttles itself.
    func update(title: String, time: Double, duration: Double, playing: Bool) {
        let changed = title != self.title || playing != lastPlaying
        self.title = title
        if changed || Date().timeIntervalSince(lastPush) >= 10 {
            lastPush = Date()
            lastPlaying = playing
            push(time: time, duration: duration, playing: playing)
        }
        #if os(macOS)
        showInMenuBar(time: time, duration: duration, playing: playing)
        #endif
    }

    func end() {
        title = ""
        lastPlaying = nil
        lastText = ""
        lastPush = .distantPast
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        #if os(macOS)
        MPNowPlayingInfoCenter.default().playbackState = .stopped
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
        statusItem = nil
        #endif
    }

    private func push(time: Double, duration: Double, playing: Bool) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
        ]
        if duration > 60 {
            info[MPMediaItemPropertyPlaybackDuration] = duration
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = max(0, time)
            if let line = EndClock.line(time: time, duration: duration) { info[MPMediaItemPropertyArtist] = line }
        } else {
            info[MPNowPlayingInfoPropertyIsLiveStream] = true
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        #if os(macOS)
        MPNowPlayingInfoCenter.default().playbackState = playing ? .playing : .paused
        #endif
    }

    #if os(macOS)
    private func showInMenuBar(time: Double, duration: Double, playing: Bool) {
        let rest = EndClock.line(time: time, duration: duration).map { $0.replacingOccurrences(of: "باقي ", with: "") }
        let text = (playing ? "" : "⏸ ") + (rest ?? "مباشر")
        guard text != lastText else { return }
        lastText = text
        if statusItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.button?.image = NSImage(systemSymbolName: "play.tv.fill", accessibilityDescription: "AZ TV")
            item.button?.imagePosition = .imageLeading
            item.button?.target = self
            item.button?.action = #selector(openPlayer)
            statusItem = item
        }
        statusItem?.button?.title = " " + text
        statusItem?.button?.toolTip = title
    }

    /// Back to AZ TV and the video (a small corner player comes back full size on its own).
    @objc private func openPlayer() {
        NotificationCenter.default.post(name: Self.openPlayerNotification, object: nil)
        if #available(macOS 14, *) { NSApp.activate() } else { NSApp.activate(ignoringOtherApps: true) }
    }

    static let openPlayerNotification = Notification.Name("AZTV.openPlayer")
    #endif
}
