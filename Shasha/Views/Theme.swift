import SwiftUI


/// AZ TV look, Phase 8: one primary colour (red) on calm neutral
/// surfaces, with cream text — the same editorial poster spirit
/// (heavy condensed type, paper grain) but no longer four loud colours
/// at once. Cobalt and yellow still exist as values (other code uses
/// them where they mean something: remote colour buttons, game answer
/// keys, codec/type chips), but the default theme no longer decorates
/// with them. Three themes still only change colour and grain, never
/// layout or type.
///
/// The colours are computed from the selected `AppTheme` (see
/// Components.swift), so every screen follows a theme change live.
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
    /// halo: the theme's red (Phase 8 — was yellow). Yellow survives only
    /// where it means something (remote colour buttons, game answer keys).
    static var accent: Color { red }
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

    // MARK: - Motion (Phase 8): one rhythm for the whole app.
    //
    // Every transition uses one of these three durations instead of a
    // one-off number, so tab switches, sheets and the Hero all move at
    // the same pace. Deliberate exceptions (documented where they live):
    // the 14 s Ken Burns drift in HomeHero, the 1.2 s Ambient crossfade,
    // and the spring bounce on game answers in FootballGames.

    /// Fast: press feedback, badges, small state changes.
    static let motionFast: Double = 0.15
    /// Standard: tab switches, sheets, detail loads, control fades.
    static let motionStandard: Double = 0.25
    /// Slow: Hero rotation, quality-badge fade, scroll-to.
    static let motionSlow: Double = 0.4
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

    /// Calm neutrals for everyday surfaces (Phase 8): dark ink/paper
    /// with cream text. Red is reserved for the one featured tile.
    static var neutral: Palette { Palette(background: Theme.paper, band: Theme.ink, ink: Theme.cream) }
    static var neutralAlt: Palette { Palette(background: Theme.ink, band: Theme.paper, ink: Theme.cream) }
    static var featured: Palette { .red }

    /// Stable surface per title, so a film keeps its surface between
    /// launches. Phase 8: no longer deals out four loud colours — most
    /// titles get a neutral surface and only about one in eight gets
    /// the red featured surface. The loud `.red/.cobalt/.yellow/.cream`
    /// palettes still exist for explicit use (profile avatars, the
    /// "all films" tile, stickers), just not for automatic distribution.
    static func `for`(_ key: String) -> Palette {
        let sum = key.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0x7fffffff }
        if sum % 8 == 0 { return .featured }
        return sum % 2 == 0 ? .neutral : .neutralAlt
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

/// App-wide backdrop: the theme's ink with one soft glow and grain.
/// Editorial: a single faint red glow top-right (Phase 8 — the cobalt
/// bottom-left glow is gone). Cinema: a single faint white glow, no
/// grain. Midnight: a stronger cobalt glow (that theme's own identity).
struct AppBackground: View {
    var body: some View {
        ZStack {
            Theme.ink
            switch Theme.set {
            case .editorial:
                RadialGradient(colors: [Theme.red.opacity(0.16), .clear], center: .topTrailing,
                               startRadius: 0, endRadius: 1100)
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

/// Small label, like a sticker on a poster. Phase 8: straight by
/// default (angle 0) on a calm neutral surface — pass an explicit
/// palette and angle only when a badge really needs to shout (counts
/// and ratings use red).
struct Sticker: View {
    let text: String
    var palette: Palette = .neutral
    var angle: Double = 0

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

/// "AZ TV" wordmark, Phase 8 redesign (the logo redesign Abdulaziz
/// approved; the same mark is used in the app icon).
///
/// One weight, no tilt, no yellow: "AZ" in cream on a single red
/// rounded tile with a small cream play triangle tucked into its
/// corner, and "TV" in plain cream type beside it — no yellow pill,
/// no outline, no tilt, no hairline rule underneath. The old mark
/// (yellow tilted "TV" pill + cream rule, Phase 3) is gone.
///
/// NOTE: this is the in-app wordmark only (SwiftUI text). The App Icon
/// PNGs in `Assets.xcassets/AppIcon.appiconset` were regenerated from
/// this mark in Phase 8 (see SHASHA-CHANGES.md); the Top Shelf images
/// in `App Icon & Top Shelf Image.brandassets` are still the old
/// backdrops and need a designer export to match.
struct AZLogo: View {
    var height: CGFloat = 60

    var body: some View {
        HStack(spacing: height * 0.18, alignment: .center) {
            ZStack(alignment: .bottomTrailing) {
                Text("AZ")
                    .font(Theme.display(height))
                    .foregroundStyle(Theme.cream)
                    .padding(.horizontal, height * 0.16)
                    .padding(.vertical, height * 0.02)
                    .background(
                        Theme.red,
                        in: RoundedRectangle(cornerRadius: height * 0.20))
                // Play triangle tucked into the tile's corner, cream.
                Image(systemName: "play.fill")
                    .font(.system(size: height * 0.22, weight: .bold))
                    .foregroundStyle(Theme.cream)
                    .padding(height * 0.06)
            }
            Text("TV")
                .font(Theme.display(height * 0.62))
                .foregroundStyle(Theme.cream)
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}
