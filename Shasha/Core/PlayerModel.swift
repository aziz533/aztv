import SwiftUI

/// What the full-screen player screen needs from a playback engine (VLC or KSPlayer).
@MainActor
protocol PlayerModel: AnyObject, Observable {
    var title: String { get }
    var renderer: SubtitleRenderer { get }
    var time: Double { get }
    var duration: Double { get }
    var isPlaying: Bool { get }
    var buffering: Bool { get }
    /// What the TV is set to while this plays.
    var outputNote: String? { get }
    /// Name of the audio track playing now.
    var audioName: String? { get }
    func togglePlay()
    func jump(_ seconds: Int32)
    func stop()
    /// Switches to the next audio track; returns its name.
    func nextAudioTrack() -> String?
    func videoView(onActivity: @escaping () -> Void) -> AnyView
    var infoReader: () async -> StreamInfo { get }
    /// Subtitles you can pick: server files and tracks inside the file.
    var subtitleChoices: [SubtitleChoice] { get }
    /// nil = subtitles off.
    var currentSubtitleId: String? { get }
    func selectSubtitle(_ id: String?)
    /// Intro / recap / credits of this file, once known.
    var segments: MediaSegments? { get }
    var hasNextEpisode: Bool { get }
    /// The file played to its end (not a live channel).
    var reachedEnd: Bool { get }
    func playNextEpisode()
    func seek(to seconds: Double)
}

struct SubtitleChoice: Identifiable, Hashable {
    let id: String
    let title: String
    let detail: String
}

/// Arabic fonts that ship on Apple TV.
enum SubtitleFont: String, CaseIterable, Identifiable {
    case system, rounded, geeza
    var id: String { rawValue }
    var label: String {
        switch self {
        case .system: return "خط النظام (SF Arabic)"
        case .rounded: return "SF Arabic مستدير"
        case .geeza: return "جيزة (Geeza Pro)"
        }
    }
    func font(size: CGFloat, weight: SubtitleWeight = .regular) -> Font {
        switch self {
        case .system: return .system(size: size, weight: weight.fontWeight)
        case .rounded: return .system(size: size, weight: weight.fontWeight, design: .rounded)
        case .geeza: return .custom(weight == .regular ? "GeezaPro" : "GeezaPro-Bold", size: size)
        }
    }
    static let key = "subtitleFont"
}

/// Subtitle look (defaults match Strand: SF Arabic, 80 %, regular, yellow, bordered, no background).
enum SubtitleWeight: String, CaseIterable, Identifiable {
    case regular, medium, bold
    var id: String { rawValue }
    var label: String { ["regular": "عادي", "medium": "متوسط", "bold": "عريض"][rawValue]! }
    var fontWeight: Font.Weight { self == .regular ? .regular : self == .medium ? .medium : .bold }
    static let key = "subtitleWeight"
}

enum SubtitleColor: String, CaseIterable, Identifiable {
    case yellow, white
    var id: String { rawValue }
    var label: String { self == .yellow ? "أصفر" : "أبيض" }
    var color: Color { self == .yellow ? Color(red: 1.0, green: 0.86, blue: 0.0) : .white }
    static let key = "subtitleColor"
}

enum SubtitleEdge: String, CaseIterable, Identifiable {
    case bordered, shadow, none
    var id: String { rawValue }
    var label: String { ["bordered": "إطار أسود (Bordered)", "shadow": "ظل", "none": "بدون"][rawValue]! }
    static let key = "subtitleEdge"
}

extension View {
    /// Black outline (thin stroke on every side), a soft drop shadow, or nothing.
    @ViewBuilder
    func subtitleEdge(_ edge: SubtitleEdge, size: CGFloat) -> some View {
        switch edge {
        case .bordered:
            let w = max(1.2, size * 0.035)
            self.shadow(color: .black, radius: 0, x: w, y: 0)
                .shadow(color: .black, radius: 0, x: -w, y: 0)
                .shadow(color: .black, radius: 0, x: 0, y: w)
                .shadow(color: .black, radius: 0, x: 0, y: -w)
                .shadow(color: .black, radius: 0, x: w * 0.7, y: w * 0.7)
                .shadow(color: .black, radius: 0, x: -w * 0.7, y: -w * 0.7)
                .shadow(color: .black, radius: 0, x: w * 0.7, y: -w * 0.7)
                .shadow(color: .black, radius: 0, x: -w * 0.7, y: w * 0.7)
        case .shadow:
            self.shadow(color: .black.opacity(0.9), radius: size * 0.12, x: 0, y: size * 0.05)
        case .none:
            self
        }
    }
}

extension SubtitleSettings {
    static let scaleKey = "subtitleScale"
    /// Subtitle size as a percentage of the normal size (adjustable while watching).
    static var scale: Double {
        get { let v = UserDefaults.standard.double(forKey: scaleKey); return v == 0 ? 0.8 : v }
        set { UserDefaults.standard.set(min(1.6, max(0.4, newValue)), forKey: scaleKey) }
    }
}

extension SubtitleRenderer {
    /// Text drawn by the engine itself (e.g. a subtitle track inside the file).
    func show(external text: String?) { setCurrent(text) }
}
