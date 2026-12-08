import AVFoundation
import Foundation
import SwiftUI

// MARK: - Phase 5: "أفضل مشغّل داخلي"
//
// One place for everything about *what is actually playing*: the real
// resolution / HDR / frame rate / codecs / bitrate the decoder reports,
// the playback engine in use, and whether Jellyfin served the original
// file or a transcode. Values the engine cannot report are nil and are
// shown as "غير معروف" — never guessed from the title or the server.

/// The three playback engines, in the order AZ TV tries them.
enum PlaybackEngine: String, CaseIterable {
    case apple = "Apple"
    case ks = "KSPlayer"
    case vlc = "VLC"

    /// Which containers each engine is known to open. Used only to decide
    /// whether a fallback to another engine is even worth trying — a
    /// format no engine opens is reported, not retried forever.
    static func canOpen(container: String) -> [PlaybackEngine] {
        switch container.lowercased() {
        case "", "m3u8", "mp4", "m4v", "mov", "mp3", "m4a", "aac", "wav":
            return [.apple, .ks, .vlc]
        case "mkv", "avi", "ts", "m2ts", "flv", "webm", "vob":
            return [.ks, .vlc]
        default:
            return [.ks, .vlc]
        }
    }

    /// Formats no engine in this app opens at all (documented, not hidden):
    /// RealMedia (.rm/.rmvb), Windows Media (.wmv/.asf — VLC on tvOS
    /// cannot demux them reliably), and AV1 in an MKV on Apple TV 4K
    /// 1st/2nd gen (no hardware AV1; software decode is too slow for 4K).
    /// Jellyfin can transcode these on the server — that is the only path.
    static let unsupportedFormats = ["rm", "rmvb", "wmv", "asf"]
}

/// What is actually playing, read from the decoder — not from labels.
struct PlaybackQuality: Equatable {
    var engine: PlaybackEngine = .apple
    var width: Int?
    var height: Int?
    /// "Dolby Vision" / "HDR10" / "HDR10+" / "HLG" / "SDR" / nil (unknown).
    var hdr: String?
    var frameRate: Double?
    var videoCodec: String?
    var audioCodec: String?
    var audioChannels: Int?
    var atmos: Bool = false
    /// Megabits per second, when the engine reports it.
    var bitrateMbps: Double?
    /// "تشغيل مباشر" / "إعادة تغليف" / "تحويل من السيرفر" / nil (live IPTV: no server method).
    var method: String?
    /// True when the audio reaches the receiver untouched (bitstream).
    var passthrough: Bool = false

    var resolutionChip: String {
        guard let w = width, let h = height, w > 0, h > 0 else { return "غير معروف" }
        if w >= 3800 || h >= 2100 { return "4K UHD" }
        if w >= 2500 || h >= 1400 { return "1440p" }
        if w >= 1900 || h >= 1060 { return "1080p" }
        if h >= 700 || w >= 1260 { return "720p" }
        return "SD \(h)p"
    }

    var fpsChip: String? {
        guard let fps = frameRate, fps > 0 else { return nil }
        return fps.truncatingRemainder(dividingBy: 1) < 0.01
            ? String(format: "%.0f fps", fps) : String(format: "%.2f fps", fps)
    }

    /// Chips for the top-left badge, in display order. Missing values
    /// become "غير معروف" only for the two things the user asked to see
    /// always (resolution, HDR); the rest are simply omitted when unknown.
    var chips: [String] {
        var out: [String] = [resolutionChip]
        out.append(hdr ?? "HDR: غير معروف")
        if let fps = fpsChip { out.append(fps) }
        if let codec = videoCodec, !codec.isEmpty { out.append(codec) }
        if atmos { out.append("Dolby Atmos") }
        else if let audio = audioCodec, !audio.isEmpty {
            out.append(audio + (audioChannels.map { " \($0 == 6 ? "5.1" : $0 == 8 ? "7.1" : "\($0)ch")" } ?? ""))
        }
        if let mbps = bitrateMbps, mbps > 0 { out.append(String(format: "%.1f Mbps", mbps)) }
        if let method, !method.isEmpty { out.append(method) }
        return out
    }
}

// MARK: - Picture quality (a real setting, not a label)

/// "جودة الصورة" — one choice that actually drives the pipeline:
/// the Jellyfin bitrate cap (MaxStreamingBitrate), the AVPlayer peak
/// bitrate, and the SourcePicker ranking (a saver user is not offered
/// a 4K copy first). Stored as the existing `maxBitrate` value so
/// nothing already saved is lost; the raw string key only remembers
/// which of the three the user picked.
enum PictureQuality: String, CaseIterable, Identifiable {
    case best, balanced, saver
    var id: String { rawValue }
    var label: String {
        switch self {
        case .best: return "أفضل جودة — الأصلية بدون أي تحويل"
        case .balanced: return "متوازنة — حتى 20 ميغابت (1080p/4K مضغوط)"
        case .saver: return "توفير بيانات — حتى 8 ميغابت"
        }
    }
    var maxBitrate: Int {
        switch self {
        case .best: return 0
        case .balanced: return 20_000_000
        case .saver: return 8_000_000
        }
    }

    static var current: PictureQuality {
        if let raw = UserDefaults.standard.string(forKey: SettingsKey.pictureQuality),
           let q = PictureQuality(rawValue: raw) { return q }
        // Users who picked a cap with the old picker keep its meaning.
        switch PlaybackSettings.maxBitrate {
        case 0: return .best
        case 1...8_000_000: return .saver
        default: return .balanced
        }
    }

    static func apply(_ q: PictureQuality) {
        UserDefaults.standard.set(q.rawValue, forKey: SettingsKey.pictureQuality)
        UserDefaults.standard.set(q.maxBitrate, forKey: SettingsKey.maxBitrate)
    }
}

extension PlaybackSettings {
    /// Audio passthrough (bitstream) to a receiver / soundbar, tvOS only.
    /// On: Dolby Digital / Plus / Atmos reach the receiver untouched.
    /// Off: the system decodes to multichannel PCM instead.
    static var audioPassthrough: Bool {
        UserDefaults.standard.object(forKey: SettingsKey.audioPassthrough) as? Bool ?? true
    }

    /// The top-left quality badge.
    static var showQualityBadge: Bool {
        UserDefaults.standard.object(forKey: SettingsKey.showQualityBadge) as? Bool ?? true
    }
}

// MARK: - Dolby Atmos detection
//
// Atmos is *not* a codec — it is object metadata carried inside an
// E-AC-3 (JOC) or TrueHD track. Three independent signals, in order of
// trust: the decoder's channel layout (object-based Atmos layouts), the
// server/ffmpeg probe text ("E-AC-3 JOC", "TrueHD Atmos"), and the
// track name. A plain "E-AC-3 5.1" or "TrueHD 7.1" without any of
// these is a channel bed, not Atmos, and is never labelled as such.

enum AtmosDetector {
    /// Server / ffmpeg probe text: profile, codec or display title.
    static func fromText(_ text: String?) -> Bool {
        guard let t = text?.lowercased(), !t.isEmpty else { return false }
        return t.contains("atmos") || t.contains("joc")
    }

    /// CoreAudio channel-layout family for object-based Atmos layouts
    /// (kAudioChannelLayoutTag_Atmos_* = (145 << 16) | n). The decoder
    /// reports this layout only when the track really carries objects.
    static func isAtmosLayoutTag(_ tag: AudioChannelLayoutTag) -> Bool {
        (tag & 0xFFFF0000) == AudioChannelLayoutTag(145 << 16)
    }
}

// MARK: - Best audio track (quality first, then Arabic)

/// Scores one audio track. Quality dominates (an Atmos track beats an
/// Arabic stereo track); the original language, then Arabic, only break
/// near-ties — that is the order the user asked for.
enum AudioTrackScore {
    /// Codec quality, 0...100. Keywords are matched against the track
    /// name / server codec + profile, because engines expose them
    /// differently (VLC names, KSPlayer names, Jellyfin MediaStreams).
    static func codecScore(_ text: String) -> Int {
        let t = text.lowercased()
        if t.contains("atmos") { return 100 }
        if t.contains("dts:x") || t.contains("dts-x") { return 95 }
        if t.contains("truehd") { return 90 }
        if t.contains("dts-hd") || t.contains("dtshd") || t.contains("dts hd") { return 88 }
        if t.contains("eac3") || t.contains("e-ac-3") || t.contains("dd+") || t.contains("ddplus") { return 70 }
        if t.contains("dts") { return 65 }
        if t.contains("ac3") || t.contains("ac-3") || t.contains("dolby digital") { return 60 }
        if t.contains("flac") { return 50 }
        if t.contains("opus") { return 45 }
        if t.contains("aac") { return 40 }
        if t.contains("mp3") { return 30 }
        if t.contains("pcm") || t.contains("lpcm") { return 55 }
        return 20
    }

    static func score(codecText: String, channels: Int, language: String?,
                      originalLanguage: String?) -> Int {
        var v = codecScore(codecText) + min(16, max(0, channels) * 2)
        if let lang = language, let orig = originalLanguage, !orig.isEmpty,
           AudioLanguage.matches(lang, orig) { v += 8 }
        else if let lang = language, AudioLanguage.matches(lang, "ar") { v += 6 }
        return v
    }
}

// MARK: - Top-left quality badge

/// The badge the user asked for: top-left of the screen, showing what is
/// *actually* playing. It appears when the decoder first reports the
/// format and fades after 8 seconds (the full details stay in the
/// ⓘ "تفاصيل البث" panel). A new quality (new title / new engine after
/// a fallback) shows it again.
struct QualityBadgeView: View {
    let quality: PlaybackQuality
    @State private var visible = false
    @State private var shownFor: String = ""

    private var identity: String {
        quality.chips.joined(separator: "|") + quality.engine.rawValue
    }

    var body: some View {
        HStack(spacing: px(8)) {
            ForEach(Array(quality.chips.enumerated()), id: \.offset) { _, chip in
                Text(chip)
                    .font(.system(size: px(19), weight: .heavy))
                    .foregroundStyle(chip == "4K UHD" ? .white : chip == "Dolby Vision" ? Theme.ink : .white)
                    .padding(.horizontal, px(12)).padding(.vertical, px(6))
                    .background(chip == "4K UHD" ? Theme.red
                                : chip == "Dolby Vision" ? Color(red: 0.62, green: 0.45, blue: 1.0)
                                : Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: px(8)))
            }
            Text(quality.engine.rawValue)
                .font(.system(size: px(17), weight: .semibold))
                .foregroundStyle(.white.opacity(0.75))
        }
        .environment(\.layoutDirection, .leftToRight)
        .opacity(visible ? 1 : 0)
        .animation(.easeOut(duration: Theme.motionSlow), value: visible)
        .onAppear { show() }
        .onChange(of: identity) { _, _ in show() }
    }

    private func show() {
        guard PlaybackSettings.showQualityBadge else { return }
        shownFor = identity
        visible = true
        Task {
            try? await Task.sleep(for: .seconds(8))
            if shownFor == identity { visible = false }
        }
    }
}

/// Host for the badge inside a UIKit/AppKit player overlay: shows the
/// quality the StreamInfoModel has already read, top-left.
struct QualityBadgeHost: View {
    let model: StreamInfoModel

    var body: some View {
        if let q = model.info?.quality {
            QualityBadgeView(quality: q)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.top, px(28)).padding(.leading, px(28))
                .environment(\.layoutDirection, .leftToRight)
                .allowsHitTesting(false)
        }
    }
}
