import SwiftUI


/// AZ TV look, Phase 3: the same editorial poster spirit (red / cobalt /
/// yellow / cream on ink black, heavy condensed type, paper grain, tilted
/// sticker labels) — cleaned up, with a calmer spacing system and three
/// themes that only change colour and grain, never layout or type.
///
/// The colours are computed from the selected `AppTheme` (see
/// Components.swift), so every screen follows a theme change live. The
/// Editorial theme keeps the exact Phase 1 values, so a user who never
/// touches the theme picker sees nothing change.
enum Theme {
    /// The theme in force right now (Editorial by default).
    static var set: AppTheme { AppTheme.current }

    // MARK: - Palette (resolved from the active theme)

    static var red: Color {
        switch set {
        case .editorial, .cinema: return Color(red: 0.90, green: 0.20, blue: 0.16)
        case .midnight: return Color(red: 0.85, green: 0.25, blue: 0.22)
        }
    }
    static var cobalt: Color {
        switch set {
        case .editorial: return Color(red: 0.16, green: 0.26, blue: 0.86)
        case .cinema: return Color(red: 0.25, green: 0.35, blue: 0.85)
        case .midnight: return Color(red: 0.20, green: 0.38, blue: 0.95)
        }
    }
    static var yellow: Color {
        switch set {
        case .editorial, .cinema: return Color(red: 0.96, green: 0.76, blue: 0.10)
        case .midnight: return Color(red: 0.45, green: 0.75, blue: 1.0)
        }
    }
    static var cream: Color {
        switch set {
        case .editorial: return Color(red: 0.95, green: 0.92, blue: 0.86)
        case .cinema: return .white
        case .midnight: return Color(red: 0.92, green: 0.94, blue: 1.0)
        }
    }
    static var ink: Color {
        switch set {
        case .editorial: return Color(red: 0.06, green: 0.06, blue: 0.07)
        case .cinema: return .black
        case .midnight: return Color(red: 0.05, green: 0.07, blue: 0.16)
        }
    }
    static var paper: Color {
        switch set {
        case .editorial: return Color(red: 0.13, green: 0.12, blue: 0.12)
        case .cinema: return Color(red: 0.09, green: 0.09, blue: 0.09)
        case .midnight: return Color(red: 0.10, green: 0.13, blue: 0.26)
        }
    }

    /// Surface for cards and panels (a step above the background).
    static var surface: Color { paper }
    /// Secondary text: warm grey in Editorial, neutral grey in Cinema.
    static var secondaryText: Color {
        switch set {
        case .editorial: return Color(red: 0.66, green: 0.66, blue: 0.70)
        case .cinema: return Color(white: 0.65)
        case .midnight: return Color(red: 0.62, green: 0.68, blue: 0.85)
        }
    }
    /// The one accent used for focus rings, progress and the Play button's
    /// halo: the theme's yellow (sky blue in Midnight).
    static var accent: Color { yellow }
    /// Paper grain strength for this theme (Cinema has none).
    static var grainOpacity: Double {
        switch set {
        case .editorial: return 0.08
        case .cinema: return 0.0
        case .midnight: return 0.05
        }
    }

    /// Heavy condensed display face for titles.
    static func display(_ size: CGFloat) -> Font {
        .system(size: px(size), weight: .black).width(.compressed)
    }
}

struct Palette: Hashable {
    let background: Color
    let band: Color
    let ink: Color

    // Computed (not `let`): the theme can change at runtime, and these
    // must follow it instead of freezing at their first-use values.
    static var red: Palette { Palette(background: Theme.red, band: Theme.ink, ink: Theme.cream) }
    static var cobalt: Palette { Palette(background: Theme.cobalt, band: Theme.cream, ink: Theme.ink) }
    static var yellow: Palette { Palette(background: Theme.yellow, band: Theme.cobalt, ink: Theme.cream) }
    static var cream: Palette { Palette(background: Theme.cream, band: Theme.red, ink: Theme.cream) }

    static var all: [Palette] { [.red, .cobalt, .yellow, .cream] }

    /// Stable colour per title, so a film keeps its colour between launches.
    static func `for`(_ key: String) -> Palette {
        let sum = key.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0x7fffffff }
        return all[sum % all.count]
    }

    /// Text colour readable on the main background.
    var onBackground: Color { self == .cream || self == .yellow ? Theme.ink : Theme.cream }
}

/// Printed-paper grain, generated once and tiled.
struct GrainOverlay: View {
    var opacity: Double = 0.10

    private static let tile: CGImage = {
        let size = 160
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        var seed: UInt32 = 0x9E3779B9
        for i in 0..<(size * size) {
            seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5
            let v = UInt8(truncatingIfNeeded: seed)
            pixels[i * 4] = v; pixels[i * 4 + 1] = v; pixels[i * 4 + 2] = v; pixels[i * 4 + 3] = 255
        }
        let provider = CGDataProvider(data: Data(pixels) as CFData)!
        let cg = CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size * 4,
                         space: CGColorSpaceCreateDeviceRGB(),
                         bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                         provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        return cg
    }()

    var body: some View {
        Image(decorative: Self.tile, scale: 1)
            .resizable(resizingMode: .tile)
            .blendMode(.overlay)
            .opacity(opacity)
            .allowsHitTesting(false)
    }
}

/// App-wide backdrop: the theme's ink with two soft glows and grain.
/// Editorial: red top-right + cobalt bottom-left. Cinema: a single faint
/// white glow, no grain. Midnight: a stronger cobalt glow.
struct AppBackground: View {
    var body: some View {
        ZStack {
            Theme.ink
            switch Theme.set {
            case .editorial:
                RadialGradient(colors: [Theme.red.opacity(0.18), .clear], center: .topTrailing,
                               startRadius: 0, endRadius: 1100)
                RadialGradient(colors: [Theme.cobalt.opacity(0.14), .clear], center: .bottomLeading,
                               startRadius: 0, endRadius: 1000)
            case .cinema:
                RadialGradient(colors: [.white.opacity(0.06), .clear], center: .top,
                               startRadius: 0, endRadius: 1200)
            case .midnight:
                RadialGradient(colors: [Theme.cobalt.opacity(0.30), .clear], center: .topTrailing,
                               startRadius: 0, endRadius: 1100)
                RadialGradient(colors: [Theme.yellow.opacity(0.10), .clear], center: .bottomLeading,
                               startRadius: 0, endRadius: 1000)
            }
            if Theme.grainOpacity > 0 {
                GrainOverlay(opacity: Theme.grainOpacity)
            }
        }
        .ignoresSafeArea()
    }
}

/// Tilted label, like a sticker slapped on a poster.
struct Sticker: View {
    let text: String
    var palette: Palette = .yellow
    var angle: Double = -4

    var body: some View {
        Text(text)
            .font(Theme.display(24))
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(palette.background)
            .foregroundStyle(palette.onBackground)
            .rotationEffect(.degrees(angle))
    }
}

/// Section heading: red bar + condensed bold type.
struct SectionTitle: View {
    let text: String
    var size: CGFloat = 40

    var body: some View {
        HStack(spacing: 14) {
            Rectangle()
                .fill(Theme.red)
                .frame(width: size * 0.22, height: size * 0.9)
            Text(text)
                .font(Theme.display(size))
                .foregroundStyle(Theme.cream)
                .lineLimit(1)
        }
    }
}

/// "AZ TV" wordmark, Phase 3 redesign.
///
/// The old mark was two flat blocks ("AZ" on red, "TV" on yellow, tilted).
/// The new mark keeps the same two blocks and the same tilt — the identity
/// is still recognisable at a glance — but cleans them up: the red block is
/// a rounded tile with a soft gradient and a small play triangle cut into
/// its corner, the yellow "TV" pill overlaps it and carries a thin ink
/// outline, and a hairline cream rule runs underneath to anchor the mark
/// on dark backgrounds. Same colours, same spirit, calmer geometry.
///
/// NOTE: this is the in-app wordmark only (SwiftUI text). The App Icon
/// images in `Assets.xcassets/AppIcon.appiconset` and the Top Shelf images
/// are PNG files and were NOT changed — they need a designer to export new
/// PNGs from this mark and drop them into Xcode (see SHASHA-CHANGES.md).
struct AZLogo: View {
    var height: CGFloat = 60

    var body: some View {
        VStack(alignment: .leading, spacing: height * 0.10) {
            HStack(spacing: height * 0.10, alignment: .bottom) {
                ZStack(alignment: .bottomTrailing) {
                    Text("AZ")
                        .font(Theme.display(height))
                        .foregroundStyle(Theme.cream)
                        .padding(.horizontal, height * 0.16)
                        .padding(.vertical, height * 0.02)
                        .background(
                            LinearGradient(colors: [Theme.red, Theme.red.opacity(0.75)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: height * 0.20))
                    // Play triangle tucked into the tile's corner.
                    Image(systemName: "play.fill")
                        .font(.system(size: height * 0.22, weight: .bold))
                        .foregroundStyle(Theme.yellow)
                        .padding(height * 0.06)
                }
                Text("TV")
                    .font(Theme.display(height * 0.62))
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, height * 0.12)
                    .padding(.vertical, height * 0.02)
                    .background(Theme.yellow, in: RoundedRectangle(cornerRadius: height * 0.14))
                    .overlay(RoundedRectangle(cornerRadius: height * 0.14)
                        .stroke(Theme.ink.opacity(0.35), lineWidth: 1.5))
                    .rotationEffect(.degrees(-6))
            }
            Rectangle()
                .fill(Theme.cream.opacity(0.85))
                .frame(width: height * 1.9, height: max(2, height * 0.045))
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}
