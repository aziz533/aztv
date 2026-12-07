import Foundation
import AVFoundation
#if os(tvOS)
import AVKit
import UIKit
#endif

/// What we know about a copy before it plays: used to pick the audio track and set the TV mode.
struct PlaybackHints {
    /// Looks up the title's original language (ISO 639-1/2). Audio in that language is chosen.
    var originalLanguage: (@Sendable () async -> String?)?
    /// The copy's audio streams in file order (from the server), to map languages to VLC tracks.
    var audioStreams: [MediaStream] = []
    /// Server's video range, e.g. "DOVIWithHDR10", "HDR10", "HLG", "SDR".
    var videoRange: String?
    var frameRate: Double?
    var width: Int?
    var height: Int?
    /// A film/episode file (not a live channel): played with the HDR-capable engine on Apple TV.
    var isVOD = false
    /// Open in AZ TV's own player (subtitle list, audio track, size) even when Apple's player could play it.
    var useAppPlayer = false
    /// Intro / recap / credits times (loaded when playback starts).
    var segments: (@Sendable () async -> MediaSegments?)?
    /// Opens the next episode (shown as "الحلقة التالية" during the end credits).
    var playNext: (@MainActor () -> Void)?
    /// How Jellyfin served this title ("تشغيل مباشر" / "إعادة تغليف" /
    /// "تحويل من السيرفر"), shown in the quality badge. nil for live IPTV.
    var playbackMethod: String?

    init() {}

    init(source: MediaSource, originalLanguage: (@Sendable () async -> String?)?) {
        let streams = source.mediaStreams ?? []
        let video = streams.first { $0.type == "Video" }
        self.originalLanguage = originalLanguage
        isVOD = true
        audioStreams = streams.filter { $0.type == "Audio" }
        videoRange = video?.videoRangeType ?? video?.videoRange
        frameRate = video?.frameRate
        width = video?.width
        height = video?.height
    }
}

enum AudioLanguage {
    /// Every way a language can appear in a track name: "en", "eng", "English", "الإنجليزية" …
    static func names(for code: String) -> [String] {
        let lower = code.lowercased()
        var out = [lower]
        let locale = Locale.Language(identifier: lower)
        if let two = locale.languageCode?.identifier(.alpha2) { out.append(two) }
        if let three = locale.languageCode?.identifier(.alpha3) { out.append(three) }
        if lower == "zh" { out += ["chi", "zho", "mandarin", "cantonese"] }
        if lower == "fa" { out += ["per", "fas"] }
        for id in ["en", "ar"] {
            if let name = Locale(identifier: id).localizedString(forLanguageCode: lower) { out.append(name.lowercased()) }
        }
        return Array(Set(out))
    }

    static func matches(_ text: String?, _ code: String) -> Bool {
        guard let text = text?.lowercased(), !text.isEmpty else { return false }
        let words = text.split(whereSeparator: { !$0.isLetter }).map(String.init)
        return names(for: code).contains { name in
            name.count <= 3 ? words.contains(name) : text.contains(name)
        }
    }
}

/// Switches the TV to the copy's frame rate (and dynamic range when the picture really is HDR),
/// like "Match Content" in Apple's own apps.
@MainActor
enum DisplayMatch {
    private(set) static var current: String?

    /// - Parameter hdr: "dv", "hdr10", "hlg" or nil for SDR.
    static func apply(frameRate: Double?, width: Int?, height: Int?, hdr: String?) {
        #if os(tvOS)
        // Phase 5: the user's "مطابقة الشاشة" switch gates this too — off
        // means the TV stays in its own mode, whatever the file is.
        guard PlaybackSettings.matchContent else { reset(); return }
        guard let window = keyWindow else { return }
        let manager = window.avDisplayManager
        let fps = Float(frameRate ?? 0)
        guard fps > 1 else { return }
        var extensions: [CFString: Any] = [:]
        var codec = kCMVideoCodecType_HEVC
        switch hdr {
        case "dv":
            codec = kCMVideoCodecType_DolbyVisionHEVC
            fallthrough
        case "hdr10":
            extensions[kCMFormatDescriptionExtension_ColorPrimaries] = kCMFormatDescriptionColorPrimaries_ITU_R_2020
            extensions[kCMFormatDescriptionExtension_TransferFunction] = kCMFormatDescriptionTransferFunction_SMPTE_ST_2084_PQ
            extensions[kCMFormatDescriptionExtension_YCbCrMatrix] = kCMFormatDescriptionYCbCrMatrix_ITU_R_2020
        case "hlg":
            extensions[kCMFormatDescriptionExtension_ColorPrimaries] = kCMFormatDescriptionColorPrimaries_ITU_R_2020
            extensions[kCMFormatDescriptionExtension_TransferFunction] = kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG
            extensions[kCMFormatDescriptionExtension_YCbCrMatrix] = kCMFormatDescriptionYCbCrMatrix_ITU_R_2020
        default:
            extensions[kCMFormatDescriptionExtension_ColorPrimaries] = kCMFormatDescriptionColorPrimaries_ITU_R_709_2
            extensions[kCMFormatDescriptionExtension_TransferFunction] = kCMFormatDescriptionTransferFunction_ITU_R_709_2
            extensions[kCMFormatDescriptionExtension_YCbCrMatrix] = kCMFormatDescriptionYCbCrMatrix_ITU_R_709_2
        }
        var format: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreate(allocator: nil, codecType: codec,
                                       width: Int32(width ?? 3840), height: Int32(height ?? 2160),
                                       extensions: extensions as CFDictionary, formatDescriptionOut: &format)
        guard let format else { return }
        manager.preferredDisplayCriteria = AVDisplayCriteria(refreshRate: fps, formatDescription: format)
        let range = ["dv": "Dolby Vision", "hdr10": "HDR10", "hlg": "HLG"][hdr ?? ""] ?? "SDR"
        current = "\(range) · \(String(format: fps.truncatingRemainder(dividingBy: 1) == 0 ? "%.0f" : "%.3f", fps)) Hz"
        #endif
    }

    /// Whether the user turned on "Match Content" in the Apple TV's settings (needed for any switching).
    static var matchingEnabled: Bool {
        #if os(tvOS)
        keyWindow?.avDisplayManager.isDisplayCriteriaMatchingEnabled ?? false
        #else
        false
        #endif
    }

    static func reset() {
        #if os(tvOS)
        keyWindow?.avDisplayManager.preferredDisplayCriteria = nil
        current = nil
        #endif
    }

    #if os(tvOS)
    private static var keyWindow: UIWindow? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        return scene?.windows.first(where: \.isKeyWindow) ?? scene?.windows.first
    }
    #endif
}
