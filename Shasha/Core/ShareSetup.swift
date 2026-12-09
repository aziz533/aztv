import SwiftUI
import CoreImage
import CoreImage.CIFilterBuiltins

/// Share your setup with another device — or a friend — as a short code
/// (Phase 3, from Strand's Share Setup and Nuvio's QR sign-in).
///
/// What travels in the code: playlist names + server addresses + Xtream
/// usernames, the home-row layout, and the appearance choices (theme,
/// Hero style, dim, posters). What NEVER travels: passwords, tokens,
/// TMDb/Trakt keys, or the Jellyfin session. The receiving device still
/// types its own passwords — the code only saves re-typing the setup.
///
/// Honest limit: this is a code you paste (or show as a QR for a phone
/// camera to copy), not a live pairing flow — there is no companion web
/// endpoint in this app, so a phone cannot log the TV in by scanning.
/// The QR of a Jellyfin server address (in Settings) genuinely opens that
/// server in the phone's browser, which is the useful half of QR sign-in
/// we can do without a server of our own.
@MainActor
enum ShareSetup {
    struct Payload: Codable {
        var version: Int = 1
        var playlists: [SharedPlaylist] = []
        var layout: [HomeRowConfig] = []
        var theme: String?
        var heroStyle: String?
        var heroDim: Double?
        var posterStyle: String?
    }
    struct SharedPlaylist: Codable {
        var name: String
        var url: String
        var xtreamUser: String?
    }

    static func exportCode(store: AppStore) -> String {
        var payload = Payload()
        payload.playlists = store.playlists.map {
            SharedPlaylist(name: $0.name, url: $0.url.absoluteString, xtreamUser: $0.xtreamUser)
        }
        payload.layout = HomeLayout.load()
        let defaults = UserDefaults.standard
        payload.theme = defaults.string(forKey: SettingsKey.appTheme)
        payload.heroStyle = defaults.string(forKey: SettingsKey.heroStyle)
        payload.heroDim = defaults.object(forKey: SettingsKey.heroDim) as? Double
        payload.posterStyle = defaults.string(forKey: SettingsKey.posterStyle)
        guard let data = try? JSONEncoder().encode(payload) else { return "" }
        return data.base64EncodedString()
    }

    /// Applies a code made by `exportCode`. Returns a short report:
    /// how many playlists were added, and how many were already there.
    /// Passwords are never in the code, so an imported Xtream account
    /// appears in Settings asking for its password before it can play.
    static func importCode(_ code: String, store: AppStore) -> String? {
        let text = code.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "\n", with: "")
        guard let data = Data(base64Encoded: text),
              let payload = try? JSONDecoder().decode(Payload.self, from: data),
              payload.version == 1 else { return nil }
        var added = 0, skipped = 0
        for item in payload.playlists {
            guard let url = URL(string: item.url) else { continue }
            if store.playlists.contains(where: { $0.url == url && $0.xtreamUser == item.xtreamUser }) {
                skipped += 1
                continue
            }
            if let user = item.xtreamUser {
                // Password unknown (never in the code): the account is
                // created without one, so Settings shows it as needing
                // a password — it cannot play until then.
                let playlist = Playlist(name: item.name, url: url, xtreamUser: user)
                store.importSharedPlaylist(playlist)
            } else {
                store.addPlaylist(name: item.name, url: url)
            }
            added += 1
        }
        if !payload.layout.isEmpty { HomeLayout.save(payload.layout) }
        let defaults = UserDefaults.standard
        if let theme = payload.theme { defaults.set(theme, forKey: SettingsKey.appTheme) }
        if let style = payload.heroStyle { defaults.set(style, forKey: SettingsKey.heroStyle) }
        if let dim = payload.heroDim { defaults.set(dim, forKey: SettingsKey.heroDim) }
        if let poster = payload.posterStyle { defaults.set(poster, forKey: SettingsKey.posterStyle) }
        return "تم الاستيراد: \(added) قائمة جديدة" + (skipped > 0 ? "، \(skipped) موجودة مسبقاً" : "") +
            (payload.playlists.contains { $0.xtreamUser != nil } ? " — أدخل كلمات مرور Xtream من الإعدادات قبل التشغيل." : ".")
    }
}

/// A QR code as a SwiftUI image (CoreImage, no dependency). Used for the
/// share code and for a Jellyfin server address.
struct QRImage: View {
    let text: String
    var size: CGFloat = 320

    private var cgImage: CGImage? {
        guard let data = text.data(using: .utf8) else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = data
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        return CIContext().createCGImage(scaled, from: scaled.extent)
    }

    var body: some View {
        Group {
            if let cgImage {
                Image(decorative: cgImage, scale: 1)
                    .resizable()
                    .interpolation(.none)
                    .frame(width: size, height: size)
                    .padding(16)
                    .background(.white, in: RoundedRectangle(cornerRadius: 16))
            } else {
                Text("تعذّر إنشاء الرمز").foregroundStyle(.secondary)
            }
        }
    }
}
