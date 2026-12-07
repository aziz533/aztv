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
    static var name: String {
        get { UserDefaults.standard.string(forKey: "space.name") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "space.name") }
    }
    static var place: UserPlace {
        get {
            guard let d = UserDefaults.standard.data(forKey: "space.place"), let p = try? JSONDecoder().decode(UserPlace.self, from: d) else { return .riyadh }
            return p
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "space.place") }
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

/// Prayer times computed on the device. Saudi cities use Umm al-Qura (Fajr 18.5°, Isha 90 min after Maghrib,
/// 120 in Ramadan); elsewhere Muslim World League (18° / 17°). Asr: shadow = 1 (Shafi'i, as in Saudi Arabia).
enum PrayerTimes {
    struct Prayer: Hashable { let name: String; let time: Date }

    static func day(_ date: Date, at place: UserPlace) -> [Prayer] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = place.timeZone
        let comps = cal.dateComponents([.year, .month, .day], from: date)
        guard let midnight = cal.date(from: comps) else { return [] }
        let tzHours = Double(place.timeZone.secondsFromGMT(for: midnight.addingTimeInterval(43_200))) / 3600

        // Julian day at local noon.
        let y = Double(comps.year!), m = Double(comps.month!), d = Double(comps.day!)
        var Y = y, M = m
        if M <= 2 { Y -= 1; M += 12 }
        let A = floor(Y / 100), B = 2 - A + floor(A / 4)
        let jd = floor(365.25 * (Y + 4716)) + floor(30.6001 * (M + 1)) + d + B - 1524.5 - place.lon / 360

        func sun(_ jd: Double) -> (decl: Double, eqt: Double) {
            let D = jd - 2451545.0
            let g = fixAngle(357.529 + 0.98560028 * D), q = fixAngle(280.459 + 0.98564736 * D)
            let L = fixAngle(q + 1.915 * sinD(g) + 0.020 * sinD(2 * g))
            let e = 23.439 - 0.00000036 * D
            let RA = atan2D(cosD(e) * sinD(L), cosD(L)) / 15
            return (asinD(sinD(e) * sinD(L)), q / 15 - fixHour(RA))
        }
        let lat = place.lat
        func noon(_ t: Double) -> Double { fixHour(12 - sun(jd + t).eqt) }
        func angleTime(_ angle: Double, _ t: Double, ccw: Bool) -> Double {
            let s = sun(jd + t)
            let v = (-sinD(angle) - sinD(s.decl) * sinD(lat)) / (cosD(s.decl) * cosD(lat))
            let h = acosD(min(1, max(-1, v))) / 15
            return noon(t) + (ccw ? -h : h)
        }
        func asrTime(_ t: Double) -> Double {
            let s = sun(jd + t)
            let angle = -acotD(1 + tanD(abs(lat - s.decl)))
            return angleTime(angle, t, ccw: false)
        }
        let saudi = place.countryCode.uppercased() == "SA"
        let fajrAngle = saudi ? 18.5 : 18.0
        let fajr = angleTime(fajrAngle, 5 / 24, ccw: true)
        let sunrise = angleTime(0.833, 6 / 24, ccw: true)
        let dhuhr = noon(12 / 24)
        let asr = asrTime(13 / 24)
        let maghrib = angleTime(0.833, 18 / 24, ccw: false)
        let ramadan = Calendar(identifier: .islamicUmmAlQura).component(.month, from: date) == 9
        let isha = saudi ? maghrib + (ramadan ? 2 : 1.5) : angleTime(17, 18 / 24, ccw: false)

        func at(_ hours: Double) -> Date {
            let local = hours + tzHours - place.lon / 15
            return midnight.addingTimeInterval((local * 3600).rounded())
        }
        return [Prayer(name: "الفجر", time: at(fajr)), Prayer(name: "الشروق", time: at(sunrise)), Prayer(name: "الظهر", time: at(dhuhr)),
                Prayer(name: "العصر", time: at(asr)), Prayer(name: "المغرب", time: at(maghrib)), Prayer(name: "العشاء", time: at(isha))]
    }

    /// The next of the five prayers (sunrise skipped).
    static func next(after now: Date, at place: UserPlace) -> Prayer? {
        let today = day(now, at: place).filter { $0.name != "الشروق" }
        if let n = today.first(where: { $0.time > now }) { return n }
        return day(now.addingTimeInterval(86_400), at: place).first
    }

    private static func sinD(_ d: Double) -> Double { sin(d * .pi / 180) }
    private static func cosD(_ d: Double) -> Double { cos(d * .pi / 180) }
    private static func tanD(_ d: Double) -> Double { tan(d * .pi / 180) }
    private static func asinD(_ x: Double) -> Double { asin(x) * 180 / .pi }
    private static func acosD(_ x: Double) -> Double { acos(x) * 180 / .pi }
    private static func atan2D(_ y: Double, _ x: Double) -> Double { atan2(y, x) * 180 / .pi }
    private static func acotD(_ x: Double) -> Double { atan(1 / x) * 180 / .pi }
    private static func fixAngle(_ a: Double) -> Double { let r = a.truncatingRemainder(dividingBy: 360); return r < 0 ? r + 360 : r }
    private static func fixHour(_ a: Double) -> Double { let r = a.truncatingRemainder(dividingBy: 24); return r < 0 ? r + 24 : r }
}
