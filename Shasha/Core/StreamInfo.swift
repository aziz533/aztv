import AVFoundation
import Foundation
import SwiftUI
#if os(tvOS)
import TVVLCKit
#else
import VLCKit
#endif

/// What is actually playing: picture, sound and connection details (like Infuse's info panel).
struct StreamInfo: Equatable {
    var badges: [String] = []
    var video: [Row] = []
    var audio: [Row] = []
    var network: [Row] = []
    /// The decoder's own report (Phase 5) — feeds the top-left badge.
    /// nil until the first successful read.
    var quality: PlaybackQuality?

    struct Row: Equatable, Hashable {
        let label: String
        let value: String
    }
}

enum StreamInfoReader {
    // MARK: Shared helpers

    static func resolutionLabel(width: Int, height: Int) -> String? {
        guard width > 0, height > 0 else { return nil }
        if width >= 3800 || height >= 2100 { return "4K UHD" }
        if width >= 2500 || height >= 1400 { return "QHD 1440p" }
        if width >= 1900 || height >= 1060 { return "Full HD 1080p" }
        if height >= 700 || width >= 1260 { return "HD 720p" }
        return "SD \(height)p"
    }

    /// HDR type from the channel/file name, used when the decoder does not expose it.
    static func hdrFromName(_ name: String) -> String? {
        let n = name.uppercased()
        if n.contains("DOLBY VISION") || n.range(of: #"\bDV\b|\bDOVI\b"#, options: .regularExpression) != nil { return "Dolby Vision" }
        if n.contains("HDR10+") || n.contains("HDR10PLUS") { return "HDR10+" }
        if n.contains("HLG") { return "HLG" }
        if n.contains("HDR") { return "HDR10" }
        return nil
    }

    static func audioCodecName(_ code: String) -> String {
        switch code.lowercased().trimmingCharacters(in: .whitespaces) {
        case "mp4a", "aac": return "AAC"
        case "a52", "ac-3", "ac3": return "Dolby Digital (AC-3)"
        case "eac3", "ec-3": return "Dolby Digital Plus (E-AC-3)"
        case "mpga", "mp3", ".mp3": return "MPEG Audio"
        case "dts": return "DTS"
        case "opus": return "Opus"
        case "flac": return "FLAC"
        case "alac": return "Apple Lossless"
        case "lpcm", "araw": return "PCM"
        default: return code.uppercased()
        }
    }

    static func videoCodecName(_ code: String) -> String {
        switch code.lowercased().trimmingCharacters(in: .whitespaces) {
        case "hevc", "hvc1", "hev1", "h265": return "HEVC (H.265)"
        case "dvh1", "dvhe": return "HEVC Dolby Vision"
        case "h264", "avc1", "avc3": return "H.264 (AVC)"
        case "av01", "av1": return "AV1"
        case "mpgv", "mp2v": return "MPEG-2"
        case "vp09", "vp9": return "VP9"
        default: return code.uppercased()
        }
    }

    static func channelsLabel(_ channels: Int) -> String {
        switch channels {
        case 1: return "Mono"
        case 2: return "Stereo 2.0"
        case 6: return "5.1"
        case 8: return "7.1"
        default: return "\(channels) قنوات"
        }
    }

    private static func fourCC(_ value: UInt32, littleEndian: Bool) -> String {
        let bytes = littleEndian
            ? [value & 0xff, (value >> 8) & 0xff, (value >> 16) & 0xff, (value >> 24) & 0xff]
            : [(value >> 24) & 0xff, (value >> 16) & 0xff, (value >> 8) & 0xff, value & 0xff]
        return String(bytes.compactMap { UnicodeScalar(UInt8($0)) }.map(Character.init))
    }

    // MARK: VLC

    static func fromVLC(_ player: VLCMediaPlayer, name: String, known: [String] = []) -> StreamInfo {
        var info = StreamInfo()
        let tracks = (player.media?.tracksInformation as? [[String: Any]]) ?? []
        let videoTrack = tracks.first { ($0[VLCMediaTracksInformationType] as? String) == VLCMediaTracksInformationTypeVideo }
        let audioTrack = tracks.first { ($0[VLCMediaTracksInformationType] as? String) == VLCMediaTracksInformationTypeAudio }

        // Picture
        var width = (videoTrack?[VLCMediaTracksInformationVideoWidth] as? NSNumber)?.intValue ?? 0
        var height = (videoTrack?[VLCMediaTracksInformationVideoHeight] as? NSNumber)?.intValue ?? 0
        if width == 0 || height == 0 {
            width = Int(player.videoSize.width); height = Int(player.videoSize.height)
        }
        let codecCode = (videoTrack?[VLCMediaTracksInformationCodec] as? NSNumber).map { fourCC($0.uint32Value, littleEndian: true) } ?? ""
        let profile = (videoTrack?[VLCMediaTracksInformationCodecProfile] as? NSNumber)?.intValue ?? 0
        let isHEVC = ["hevc", "hvc1", "hev1"].contains(codecCode.lowercased())
        let tenBit = isHEVC && profile == 2      // HEVC Main 10

        if let res = resolutionLabel(width: width, height: height) {
            info.badges.append(res.components(separatedBy: " ").first ?? res)
            info.video.append(.init(label: "الدقة", value: "\(res) — \(width)×\(height)"))
        }
        // HDR type: from the server's own metadata when known, else from the channel name.
        let serverHDR = known.filter { ["Dolby Vision", "HDR10+", "HDR10", "HLG"].contains($0) }
        let hdr = hdrFromName(name)
        if !serverHDR.isEmpty {
            info.badges.append(contentsOf: serverHDR)
            info.video.append(.init(label: "النطاق الديناميكي", value: serverHDR.joined(separator: " + ")))
        } else if let hdr {
            info.badges.append(hdr)
            info.video.append(.init(label: "النطاق الديناميكي", value: "\(hdr) (حسب اسم القناة)"))
        } else if tenBit {
            info.video.append(.init(label: "النطاق الديناميكي", value: "10-bit — قد يكون HDR"))
        } else if width > 0 {
            info.video.append(.init(label: "النطاق الديناميكي", value: "SDR"))
        }
        if !codecCode.isEmpty {
            info.badges.append(isHEVC ? "HEVC" : videoCodecName(codecCode).components(separatedBy: " ").first ?? codecCode)
            info.video.append(.init(label: "الترميز", value: videoCodecName(codecCode) + (tenBit ? " · Main 10" : "")))
        }
        if tenBit { info.badges.append("10-bit") }
        if let num = (videoTrack?[VLCMediaTracksInformationFrameRate] as? NSNumber)?.doubleValue,
           let den = (videoTrack?[VLCMediaTracksInformationFrameRateDenominator] as? NSNumber)?.doubleValue,
           num > 0, den > 0 {
            let fps = num / den
            info.video.append(.init(label: "معدل الإطارات", value: String(format: fps.truncatingRemainder(dividingBy: 1) < 0.01 ? "%.0f fps" : "%.2f fps", fps)))
            if fps > 30.5 { info.badges.append("\(Int(fps.rounded()))fps") }
        }

        // Sound
        if let audioTrack {
            let code = (audioTrack[VLCMediaTracksInformationCodec] as? NSNumber).map { fourCC($0.uint32Value, littleEndian: true) } ?? ""
            let channels = (audioTrack[VLCMediaTracksInformationAudioChannelsNumber] as? NSNumber)?.intValue ?? 0
            let rate = (audioTrack[VLCMediaTracksInformationAudioRate] as? NSNumber)?.intValue ?? 0
            if !code.isEmpty { info.audio.append(.init(label: "الصيغة", value: audioCodecName(code))) }
            if channels > 0 {
                info.audio.append(.init(label: "القنوات", value: channelsLabel(channels)))
                if channels >= 6 { info.badges.append(channels >= 8 ? "7.1" : "5.1") }
            }
            if rate > 0 { info.audio.append(.init(label: "التردد", value: "\(rate / 1000) kHz")) }
            if ["eac3", "ec-3"].contains(code.lowercased()) { info.badges.append("Dolby Digital+") }
            else if code.lowercased() == "a52" { info.badges.append("Dolby Digital") }
        }
        let audioCount = max(0, ((player.audioTrackNames as? [Any])?.count ?? 1) - 1)
        if audioCount > 1 { info.audio.append(.init(label: "مسارات الصوت", value: "\(audioCount)")) }

        // Connection (VLC reports bytes per millisecond → ×8 = Mbit/s)
        if let media = player.media {
            let mbps = Double(media.inputBitrate) * 8
            if mbps > 0.01 { info.network.append(.init(label: "سرعة البث", value: String(format: "%.1f Mbps", mbps))) }
        }
        info.network.append(.init(label: "المشغّل", value: "VLC"))
        // Phase 5: the same numbers, as one quality record for the badge.
        var q = PlaybackQuality(engine: .vlc)
        q.width = width; q.height = height
        q.hdr = serverHDR.first ?? hdr ?? (tenBit ? nil : (width > 0 ? "SDR" : nil))
        if let num = (videoTrack?[VLCMediaTracksInformationFrameRate] as? NSNumber)?.doubleValue,
           let den = (videoTrack?[VLCMediaTracksInformationFrameRateDenominator] as? NSNumber)?.doubleValue,
           num > 0, den > 0 { q.frameRate = num / den }
        q.videoCodec = codecCode.isEmpty ? nil : videoCodecName(codecCode)
        if let audioTrack {
            let code = (audioTrack[VLCMediaTracksInformationCodec] as? NSNumber).map { fourCC($0.uint32Value, littleEndian: true) } ?? ""
            q.audioCodec = code.isEmpty ? nil : audioCodecName(code)
            q.audioChannels = (audioTrack[VLCMediaTracksInformationAudioChannelsNumber] as? NSNumber)?.intValue
            q.atmos = known.contains("Dolby Atmos")
        }
        if let media = player.media {
            let mbps = Double(media.inputBitrate) * 8
            if mbps > 0.01 { q.bitrateMbps = mbps }
        }
        // VLC draws in SDR and decodes audio itself: no bitstream passthrough here.
        q.passthrough = false
        info.quality = q
        return info
    }

    /// Mixed playback: picture details from one channel, sound details from the other.
    static func dual(video v: StreamInfo, audio a: StreamInfo, videoName: String, audioName: String, engine: String) -> StreamInfo {
        var info = StreamInfo()
        info.badges = v.badges.filter { !["5.1", "7.1", "Dolby Digital", "Dolby Digital+"].contains($0) }
            + a.badges.filter { ["5.1", "7.1", "Dolby Digital", "Dolby Digital+"].contains($0) }
        info.video = [.init(label: "قناة الصورة", value: videoName)] + v.video
        info.audio = [.init(label: "قناة الصوت", value: audioName)] + a.audio
        let vRate = v.network.first { $0.label == "سرعة البث" }?.value
        let aRate = a.network.first { $0.label == "سرعة البث" }?.value
        if let vRate { info.network.append(.init(label: "بث الصورة", value: vRate)) }
        if let aRate { info.network.append(.init(label: "بث الصوت", value: aRate)) }
        info.network += v.network.filter { $0.label == "التلفاز" }
        info.network.append(.init(label: "المشغّل", value: "\(engine) × 2"))
        return info
    }

    // MARK: Apple player

    @MainActor
    static func fromAVPlayer(_ item: AVPlayerItem, name: String, extraBadges: [String],
                             method: String? = nil) async -> StreamInfo {
        var info = StreamInfo()
        var width = Int(item.presentationSize.width), height = Int(item.presentationSize.height)
        var codec = "", transfer: String?, bits: Int?, fps: Float = 0
        var audioCode = "", channels = 0, rate = 0.0
        // Phase 5 (Atmos): true only when the decoder's channel layout is
        // an object-based Atmos layout — a 5.1/7.1 bed alone is not Atmos.
        var atmosFromLayout = false

        for track in item.tracks {
            guard let asset = track.assetTrack,
                  let descriptions = try? await asset.load(.formatDescriptions) else { continue }
            for d in descriptions {
                let sub = CMFormatDescriptionGetMediaSubType(d)
                switch CMFormatDescriptionGetMediaType(d) {
                case kCMMediaType_Video:
                    codec = fourCC(sub, littleEndian: false)
                    let dims = CMVideoFormatDescriptionGetDimensions(d)
                    if dims.width > 0 { width = Int(dims.width); height = Int(dims.height) }
                    transfer = CMFormatDescriptionGetExtension(d, extensionKey: kCMFormatDescriptionExtension_TransferFunction) as? String
                    bits = (CMFormatDescriptionGetExtension(d, extensionKey: kCMFormatDescriptionExtension_BitsPerComponent) as? NSNumber)?.intValue
                    fps = (try? await asset.load(.nominalFrameRate)) ?? 0
                case kCMMediaType_Audio:
                    audioCode = fourCC(sub, littleEndian: false)
                    if let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(d)?.pointee {
                        channels = Int(asbd.mChannelsPerFrame); rate = asbd.mSampleRate
                    }
                    var layoutSize = 0
                    if let layout = CMAudioFormatDescriptionGetChannelLayout(d, sizeOut: &layoutSize),
                       AtmosDetector.isAtmosLayoutTag(layout.pointee.mChannelLayoutTag) {
                        atmosFromLayout = true
                    }
                default: break
                }
            }
        }

        if let res = resolutionLabel(width: width, height: height) {
            info.badges.append(res.components(separatedBy: " ").first ?? res)
            info.video.append(.init(label: "الدقة", value: "\(res) — \(width)×\(height)"))
        }
        let isDV = ["dvh1", "dvhe"].contains(codec)
        var hdr: String?
        if isDV { hdr = "Dolby Vision" }
        else if transfer == (kCMFormatDescriptionTransferFunction_SMPTE_ST_2084_PQ as String) { hdr = "HDR10" }
        else if transfer == (kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG as String) { hdr = "HLG" }
        else if let fromName = hdrFromName(name) { hdr = fromName }
        info.video.append(.init(label: "النطاق الديناميكي", value: hdr ?? "SDR"))
        if let hdr { info.badges.append(hdr) }
        if !codec.isEmpty {
            info.video.append(.init(label: "الترميز", value: videoCodecName(codec) + (bits.map { " · \($0)-bit" } ?? "")))
            if ["hvc1", "hev1", "dvh1", "dvhe"].contains(codec) { info.badges.append("HEVC") }
        }
        if fps > 0 {
            info.video.append(.init(label: "معدل الإطارات", value: String(format: "%.0f fps", fps)))
            if fps > 30.5 { info.badges.append("\(Int(fps.rounded()))fps") }
        }
        if !audioCode.isEmpty { info.audio.append(.init(label: "الصيغة", value: audioCodecName(audioCode))) }
        if channels > 0 {
            info.audio.append(.init(label: "القنوات", value: channelsLabel(channels)))
            if channels >= 6 { info.badges.append(channels >= 8 ? "7.1" : "5.1") }
        }
        if rate > 0 { info.audio.append(.init(label: "التردد", value: "\(Int(rate / 1000)) kHz")) }

        if let event = item.accessLog()?.events.last {
            if event.indicatedBitrate > 0 {
                info.network.append(.init(label: "جودة البث", value: String(format: "%.1f Mbps", event.indicatedBitrate / 1_000_000)))
            }
            if event.observedBitrate > 0 {
                info.network.append(.init(label: "سرعة الاتصال", value: String(format: "%.1f Mbps", event.observedBitrate / 1_000_000)))
            }
        }
        // Phase 5 (Atmos passthrough): the receiver gets the bitstream
        // untouched only when the setting is on and the track is a Dolby
        // bitstream; otherwise the system decodes to PCM.
        if channels >= 6 {
            let bitstream = ["a52", "ac-3", "ac3", "eac3", "ec-3"].contains(audioCode.lowercased())
            info.network.append(.init(label: "تمرير الصوت",
                                      value: PlaybackSettings.audioPassthrough && bitstream
                                      ? "مفعّل — Bitstream إلى جهاز الصوت"
                                      : "متوقف — يُفك الترميز إلى PCM"))
        }
        info.network.append(.init(label: "المشغّل", value: "Apple"))
        // Server-side knowledge (e.g. Jellyfin: direct play, Atmos) complements what the decoder reports.
        for badge in extraBadges where !info.badges.contains(badge) { info.badges.append(badge) }
        // Phase 5: the same numbers, as one quality record for the badge.
        var q = PlaybackQuality(engine: .apple)
        q.width = width > 0 ? width : nil; q.height = height > 0 ? height : nil
        q.hdr = hdr
        q.frameRate = fps > 0 ? Double(fps) : nil
        q.videoCodec = codec.isEmpty ? nil : videoCodecName(codec)
        q.audioCodec = audioCode.isEmpty ? nil : audioCodecName(audioCode)
        q.audioChannels = channels > 0 ? channels : nil
        // Atmos: decoder layout first, server badges second. A plain
        // E-AC-3/TrueHD bed without either signal is not labelled Atmos.
        q.atmos = atmosFromLayout || extraBadges.contains("Dolby Atmos")
        if let event = item.accessLog()?.events.last, event.indicatedBitrate > 0 {
            q.bitrateMbps = event.indicatedBitrate / 1_000_000
        }
        q.method = method
        // Bitstream to the receiver when passthrough is on and the track
        // is a Dolby bitstream; otherwise the system decodes to PCM.
        q.passthrough = PlaybackSettings.audioPassthrough
            && ["a52", "ac-3", "ac3", "eac3", "ec-3"].contains(audioCode.lowercased())
        info.quality = q
        return info
    }
}

// MARK: - Panel

/// Live "are the player controls showing?" state for the AppKit host
/// (Mac AVPlayer window), which cannot pass a fresh Bool into the
/// SwiftUI hierarchy on every change the way the SwiftUI players do.
/// SwiftUI call sites pass `controlsVisible` instead; both feed the
/// same `buttonVisible` in `StreamInfoCorner`. Main thread only by
/// convention (all readers/writers are main-thread UI code) — and
/// deliberately NOT `@MainActor`, because the AppKit window that owns
/// it is not MainActor-isolated either.
@Observable
final class StreamInfoControlsState {
    var visible = true
}

@Observable
@MainActor
final class StreamInfoModel {
    var visible = false
    var info: StreamInfo?
    @ObservationIgnored var reader: (() async -> StreamInfo)?

    func toggle() { visible.toggle() }

    /// Refreshes every 2 seconds while the panel is open (bitrate changes live).
    /// Phase 5: it also refreshes while the panel is closed until the first
    /// quality record arrives — the top-left badge needs it, and the panel
    /// is not the only consumer any more. After that, closed-panel polling
    /// stops again to save work.
    func run() async {
        while !Task.isCancelled {
            let needsQuality = info?.quality == nil
            if (visible || needsQuality), let reader {
                let fresh = await reader()
                if fresh != info { info = fresh }
            }
            try? await Task.sleep(for: .seconds(visible ? 2 : 0.5))
        }
    }
}

struct StreamInfoPanel: View {
    let model: StreamInfoModel

    var body: some View {
        VStack(alignment: .leading, spacing: px(14)) {
            HStack {
                Label("تفاصيل البث", systemImage: "info.circle.fill")
                    .font(.system(size: px(26), weight: .bold))
                Spacer(minLength: px(20))
            }
            if let info = model.info {
                if !info.badges.isEmpty {
                    FlowBadges(badges: info.badges)
                }
                section("الصورة", "tv", info.video)
                section("الصوت", "speaker.wave.2.fill", info.audio)
                section("الاتصال", "antenna.radiowaves.left.and.right", info.network)
            } else {
                ProgressView()
            }
        }
        .foregroundStyle(.white)
        .padding(px(24))
        .frame(width: px(520), alignment: .leading)
        .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: px(20)))
        .overlay(RoundedRectangle(cornerRadius: px(20)).stroke(.white.opacity(0.12)))
        .environment(\.layoutDirection, .rightToLeft)
    }

    @ViewBuilder
    private func section(_ title: String, _ icon: String, _ rows: [StreamInfo.Row]) -> some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: px(6)) {
                Label(title, systemImage: icon)
                    .font(.system(size: px(20), weight: .semibold))
                    .foregroundStyle(Theme.cream)
                ForEach(rows, id: \.self) { row in
                    HStack(alignment: .firstTextBaseline) {
                        Text(row.label).foregroundStyle(.white.opacity(0.65))
                        Spacer(minLength: px(12))
                        Text(row.value).fontWeight(.medium).multilineTextAlignment(.trailing)
                    }
                    .font(.system(size: px(20)))
                }
            }
        }
    }
}

/// Badges wrapped over as many lines as needed.
private struct FlowBadges: View {
    let badges: [String]
    var body: some View {
        let rows = stride(from: 0, to: badges.count, by: 4).map { Array(badges[$0..<min($0 + 4, badges.count)]) }
        VStack(alignment: .leading, spacing: px(8)) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: px(8)) {
                    ForEach(row, id: \.self) { badge in
                        Badge(text: badge, prominent: ["4K", "HDR10", "HDR10+", "HLG", "Dolby Vision"].contains(badge))
                    }
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// Corner overlay: an ⓘ button (Mac) and the details panel under it.
///
/// The ⓘ button is NOT always visible: it follows the player's own
/// controls — `controlsVisible` (VLC player, Dual player) or
/// `controlsState` (Mac AVPlayer window, driven by mouse activity) —
/// so it fades out with the control bar on the same auto-hide timer
/// and comes back with it, with the same fade. It stays visible while
/// the details panel itself is open, so the panel can still be closed.
/// Callers with no controls state keep the default (always visible,
/// as before). The panel itself is untouched.
struct StreamInfoCorner: View {
    let model: StreamInfoModel
    var controlsVisible: Bool = true
    var controlsState: StreamInfoControlsState? = nil
    var showsButton: Bool = {
        #if os(macOS)
        true
        #else
        false
        #endif
    }()

    /// Button shows with the controls — or while its own panel is open.
    private var buttonVisible: Bool { (controlsState?.visible ?? controlsVisible) || model.visible }

    var body: some View {
        VStack(alignment: .trailing, spacing: px(12)) {
            if showsButton {
                Button { model.toggle() } label: {
                    Image(systemName: model.visible ? "xmark.circle.fill" : "info.circle.fill")
                        .font(.system(size: px(48)))
                        .contentShape(Circle().inset(by: -8))      // easier to hit
                        .foregroundStyle(.white.opacity(0.9))
                        .shadow(color: .black.opacity(0.6), radius: 4)
                }
                .buttonStyle(.plain)
                .opacity(buttonVisible ? 1 : 0)
                .allowsHitTesting(buttonVisible)
                .disabled(!buttonVisible)
                .animation(.easeOut(duration: Theme.motionStandard), value: buttonVisible)
                .help("تفاصيل البث (i)")
            }
            if model.visible {
                StreamInfoPanel(model: model)
                    .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .topTrailing)))
            }
        }
        .padding(px(28))
        .environment(\.layoutDirection, .leftToRight)
        .animation(.easeOut(duration: Theme.motionStandard), value: model.visible)
        .task { await model.run() }
    }
}
