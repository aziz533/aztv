import Foundation

/// Adhkar for My Space — 2026-12-09.
///
/// Only adhkar from the Sunnah with a named, verifiable source. Every
/// entry carries its source line, shown under the dhikr in the UI, so
/// nothing here is an unsourced saying: the first seven are from
/// Sahih al-Bukhari / Sahih Muslim, the eighth from Sunan al-Tirmidhi
/// graded sahih. No dhikr without a source is listed, ever.
struct DhikrEntry: Identifiable, Hashable {
    let text: String
    let virtue: String
    let source: String
    var id: String { text }
}

enum Dhikr {
    static let all: [DhikrEntry] = [
        DhikrEntry(
            text: "سُبْحَانَ اللهِ وَبِحَمْدِهِ",
            virtue: "من قالها مئة مرة في يوم حُطَّت خطاياه وإن كانت مثل زبد البحر",
            source: "صحيح مسلم 2691"),
        DhikrEntry(
            text: "لَا إِلَهَ إِلَّا اللهُ وَحْدَهُ لَا شَرِيكَ لَهُ، لَهُ الْمُلْكُ وَلَهُ الْحَمْدُ وَهُوَ عَلَى كُلِّ شَيْءٍ قَدِيرٌ",
            virtue: "من قالها مئة مرة كانت له عدل عشر رقاب، وكُتبت له مئة حسنة، ومُحيت عنه مئة سيئة",
            source: "صحيح البخاري 3293 وصحيح مسلم 2691"),
        DhikrEntry(
            text: "سُبْحَانَ اللهِ وَالْحَمْدُ لِلَّهِ وَلَا إِلَهَ إِلَّا اللهُ وَاللهُ أَكْبَرُ",
            virtue: "أحبُّ الكلام إلى الله أربع، لا يضرُّك بأيِّهن بدأت",
            source: "صحيح مسلم 2137"),
        DhikrEntry(
            text: "سُبْحَانَ اللهِ وَبِحَمْدِهِ، سُبْحَانَ اللهِ الْعَظِيمِ",
            virtue: "كلمتان خفيفتان على اللسان، ثقيلتان في الميزان، حبيبتان إلى الرحمن",
            source: "صحيح البخاري 6682 وصحيح مسلم 2694"),
        DhikrEntry(
            text: "أَسْتَغْفِرُ اللهَ وَأَتُوبُ إِلَيْهِ",
            virtue: "كان النبي ﷺ يستغفر الله ويتوب إليه في اليوم أكثر من سبعين مرة",
            source: "صحيح البخاري 6307"),
        DhikrEntry(
            text: "اللَّهُمَّ صَلِّ عَلَى مُحَمَّدٍ وَعَلَى آلِ مُحَمَّدٍ",
            virtue: "من صلَّى عليَّ صلاةً صلَّى الله عليه بها عشرًا",
            source: "صحيح مسلم 408"),
        DhikrEntry(
            text: "لَا حَوْلَ وَلَا قُوَّةَ إِلَّا بِاللهِ",
            virtue: "كنزٌ من كنوز الجنة",
            source: "صحيح البخاري 4205 وصحيح مسلم 2704"),
        DhikrEntry(
            text: "سُبْحَانَ اللهِ الْعَظِيمِ وَبِحَمْدِهِ",
            virtue: "من قالها غُرست له نخلةٌ في الجنة",
            source: "سنن الترمذي 3464 — صحيح"),
    ]
}

/// Tasbih / tahmid / istighfar counters on My Space, kept per
/// profile (Phase 4 scoping) so each profile's counts are its own.
enum TasbihStore {
    static let kinds = ["سبحان الله", "الحمد لله", "أستغفر الله"]
    private static let keyBase = "space.tasbih.v1"

    static func counts() -> [String: Int] {
        guard let d = UserDefaults.standard.data(forKey: ProfileData.scopedKey(keyBase)),
              let obj = try? JSONDecoder().decode([String: Int].self, from: d) else { return [:] }
        return obj
    }

    static func set(_ counts: [String: Int]) {
        UserDefaults.standard.set(try? JSONEncoder().encode(counts), forKey: ProfileData.scopedKey(keyBase))
    }
}
