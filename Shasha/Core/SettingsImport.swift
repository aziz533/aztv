import Foundation

/// One-time transfer of accounts and settings copied onto the device (e.g. from the Mac app).
/// Looks for `aztv-import.json` in the app container, applies it, then deletes it.
enum SettingsImport {
    private struct Payload: Decodable {
        var secrets: [String: String]
        var strings: [String: String]
        var data: [String: Data]
    }

    static func run() {
        let fm = FileManager.default
        let dirs = [fm.urls(for: .documentDirectory, in: .userDomainMask).first,
                    fm.urls(for: .cachesDirectory, in: .userDomainMask).first,
                    fm.urls(for: .libraryDirectory, in: .userDomainMask).first,
                    URL(fileURLWithPath: NSTemporaryDirectory())].compactMap { $0 }
        for dir in dirs {
            let file = dir.appendingPathComponent("aztv-import.json")
            guard let raw = try? Data(contentsOf: file) else { continue }
            defer { try? fm.removeItem(at: file) }
            guard let payload = try? JSONDecoder().decode(Payload.self, from: raw) else { continue }
            for (key, value) in payload.secrets { Keychain.set(value, for: key) }
            let defaults = UserDefaults.standard
            for (key, value) in payload.strings { defaults.set(value, forKey: key) }
            for (key, value) in payload.data { defaults.set(value, forKey: key) }
            return
        }
    }
}
