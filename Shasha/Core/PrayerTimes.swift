import Foundation

/// The city chosen in My Space (weather + prayer times). Default: Riyadh.
struct UserPlace: Codable, Hashable, Identifiable {
    var name: String
    var country: String
    var countryCode: String
    var lat: Double
    var lon: Double
    var tz: String
    var id: String { "\(lat),\(lon)" }

    static let riyadh = UserPlace(name: "الرياض", country: "السعودية", countryCode: "SA", lat: 24.7136, lon: 46.6753, tz: "Asia/Riyadh")
    var timeZone: TimeZone { TimeZone(identifier: tz) ?? .current }
}

enum SpaceProfile {
    /// 2026-12-09: the display name and the city belong to the active
    /// profile (Phase 4 scoping), like its watch history and favourites
    /// — each profile has its own name and city, and its own weather
    /// and prayer times. A device that saved them before this scoping
    /// still has the old shared keys (`space.name` / `space.place`);
    /// the first read moves that value into the current profile's
    /// namespace, so nobody loses what they already entered.
    static var name: String {
        get {
            let key = ProfileData.scopedKey("space.name")
            if let v = UserDefaults.standard.string(forKey: key) { return v }
            if let legacy = UserDefaults.standard.string(forKey: "space.name") {
                UserDefaults.standard.set(legacy, forKey: key)
                return legacy
            }
            return ""
        }
        set { UserDefaults.standard.set(newValue, forKey: ProfileData.scopedKey("space.name")) }
    }
    static var place: UserPlace {
        get {
            let key = ProfileData.scopedKey("space.place")
            if let d = UserDefaults.standard.data(forKey: key),
               let p = try? JSONDecoder().decode(UserPlace.self, from: d) { return p }
            if let d = UserDefaults.standard.data(forKey: "space.place"),
               let p = try? JSONDecoder().decode(UserPlace.self, from: d) {
                UserDefaults.standard.set(d, forKey: key)
                return p
            }
            return .riyadh
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: ProfileData.scopedKey("space.place")) }
    }
}

enum PlaceSearch {
    /// Cities anywhere in the world, names in Arabic (Open-Meteo geocoding, no key).
    static func search(_ text: String) async -> [UserPlace] {
        let q = text.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2, var c = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search") else { return [] }
        c.queryItems = [.init(name: "name", value: q), .init(name: "count", value: "10"), .init(name: "language", value: "ar"), .init(name: "format", value: "json")]
        guard let url = c.url, let (data, _) = try? await URLSession.shared.data(from: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        return ((root["results"] as? [[String: Any]]) ?? []).compactMap { r in
            guard let lat = r["latitude"] as? Double, let lon = r["longitude"] as? Double else { return nil }
            let admin = r["admin1"] as? String
            let name = r["name"] as? String ?? q
            return UserPlace(name: admin.map { $0 == name ? name : "\(name)، \($0)" } ?? name, country: r["country"] as? String ?? "",
                             countryCode: r["country_code"] as? String ?? "", lat: lat, lon: lon, tz: r["timezone"] as? String ?? "UTC")
        }
    }

    static func weather(_ p: UserPlace) async -> Weather? {
        let tz = p.tz.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "auto"
        guard let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(p.lat)&longitude=\(p.lon)&current=temperature_2m,weather_code,apparent_temperature,relative_humidity_2m&daily=temperature_2m_max,temperature_2m_min&timezone=\(tz)&forecast_days=1"),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let c = root["current"] as? [String: Any], let d = root["daily"] as? [String: Any] else { return nil }
        func num(_ v: Any?) -> Double { (v as? Double) ?? (v as? Int).map(Double.init) ?? 0 }
        return Weather(temp: num(c["temperature_2m"]), feels: num(c["apparent_temperature"]),
                       humidity: Int(num(c["relative_humidity_2m"])), code: Int(num(c["weather_code"])),
                       high: (d["temperature_2m_max"] as? [Any])?.first.map(num) ?? 0, low: (d["temperature_2m_min"] as? [Any])?.first.map(num) ?? 0)
    }
}

/// Prayer times from the Aladhan API — no key, no account, real data only.
/// `https://api.aladhan.com/v1/timingsByCity?city=…&country=…&method=…`
/// Method 4 = Umm al-Qura (Saudi cities), method 3 = Muslim World League
/// everywhere else. When the city lookup cannot resolve the (Arabic)
/// city name, the same API is asked again with the city's coordinates
/// (`/v1/timings/{date}?latitude=…&longitude=…&method=…`) — same data,
/// no new source. If both fail (no network), the caller shows an
/// explicit empty state — never a computed guess presented as the real
/// times. The on-device solar computation that used to live here was
/// removed 2026-12-09: one source of truth, per the 2026-12-09 decision.
/// The Hijri date and the Ramadan countdown still come from the system
/// Islamic calendar, never from a hardcoded value.
enum PrayerTimes {
    struct Prayer: Hashable { let name: String; let time: Date }

    static let names = ["الفجر", "الشروق", "الظهر", "العصر", "المغرب", "العشاء"]

    /// That day's timings for a city, in the city's timezone. Empty
    /// when the network (or the API) gives nothing — the caller must
    /// say so explicitly, not show a guess.
    static func day(_ date: Date, at place: UserPlace) async -> [Prayer] {
        let method = place.countryCode.uppercased() == "SA" ? 4 : 3
        if let p = await fetchByCity(date, place: place, method: method) { return p }
        return await fetchByCoords(date, place: place, method: method) ?? []
    }

    /// The next of the five prayers (sunrise skipped) in a fetched
    /// list. Nil when the list is empty or the day is over — the caller
    /// fetches tomorrow's list for the wraparound.
    static func next(after now: Date, in prayers: [Prayer]) -> Prayer? {
        prayers.filter { $0.name != "الشروق" }.first { $0.time > now }
    }

    private static func fetchByCity(_ date: Date, place: UserPlace, method: Int) async -> [Prayer]? {
        var c = URLComponents(string: "https://api.aladhan.com/v1/timingsByCity")
        c?.queryItems = [
            .init(name: "city", value: place.name),
            .init(name: "country", value: place.countryCode),
            .init(name: "method", value: "\(method)"),
            .init(name: "date", value: dayString(date, tz: place.timeZone)),
        ]
        guard let url = c?.url else { return nil }
        return await fetch(url, date: date, place: place)
    }

    private static func fetchByCoords(_ date: Date, place: UserPlace, method: Int) async -> [Prayer]? {
        guard let url = URL(string: "https://api.aladhan.com/v1/timings/\(dayString(date, tz: place.timeZone))?latitude=\(place.lat)&longitude=\(place.lon)&method=\(method)") else { return nil }
        return await fetch(url, date: date, place: place)
    }

    private static func fetch(_ url: URL, date: Date, place: UserPlace) async -> [Prayer]? {
        var r = URLRequest(url: url, timeoutInterval: 15)
        r.setValue("AZTV/1.0", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: r),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dataObj = root["data"] as? [String: Any],
              let timings = dataObj["timings"] as? [String: String] else { return nil }
        // The API answers with the day's timings in the city's local
        // time ("05:12"); anything after a space is a zone suffix.
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = place.timeZone
        let comps = cal.dateComponents([.year, .month, .day], from: date)
        func at(_ key: String) -> Date? {
            guard let raw = timings[key]?.split(separator: " ").first,
                  let colon = raw.firstIndex(of: ":"),
                  let h = Int(raw[..<colon]),
                  let m = Int(raw[raw.index(after: colon)...]) else { return nil }
            var c2 = comps; c2.hour = h; c2.minute = m; c2.second = 0
            return cal.date(from: c2)
        }
        let keys = ["Fajr", "Sunrise", "Dhuhr", "Asr", "Maghrib", "Isha"]
        var out: [Prayer] = []
        for (key, name) in zip(keys, names) {
            guard let t = at(key) else { return nil }  // a partial day is no day
            out.append(Prayer(name: name, time: t))
        }
        return out
    }

    private static func dayString(_ date: Date, tz: TimeZone) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = tz
        f.dateFormat = "dd-MM-yyyy"
        return f.string(from: date)
    }
}

/// Days until Ramadan, from the system Islamic (Umm al-Qura) calendar —
/// never a hardcoded date. `daysUntil` counts whole days from today to
/// 1 Ramadan; while Ramadan is running it counts down to 1 Shawwal
/// instead (`daysLeft`).
enum RamadanCountdown {
    private static let hijri = Calendar(identifier: .islamicUmmAlQura)

    static func isRamadan(_ date: Date = Date()) -> Bool {
        hijri.component(.month, from: date) == 9
    }

    /// Whole days from today until 1 Ramadan (0 when today is 1 Ramadan).
    static func daysUntil(_ date: Date = Date()) -> Int? {
        let y = hijri.component(.year, from: date)
        let m = hijri.component(.month, from: date)
        let targetYear = m < 9 ? y : y + 1
        guard let target = hijri.date(from: DateComponents(year: targetYear, month: 9, day: 1)) else { return nil }
        return Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: date),
                                               to: Calendar.current.startOfDay(for: target)).day
    }

    /// Whole days left of Ramadan, counting down to 1 Shawwal. Nil outside Ramadan.
    static func daysLeft(_ date: Date = Date()) -> Int? {
        guard isRamadan(date) else { return nil }
        let y = hijri.component(.year, from: date)
        guard let eid = hijri.date(from: DateComponents(year: y, month: 10, day: 1)) else { return nil }
        return Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: date),
                                               to: Calendar.current.startOfDay(for: eid)).day
    }
}
