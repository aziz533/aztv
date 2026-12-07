# رفع المرحلة 4 إلى GitHub — تقرير

## النتيجة

- **المستودع:** `aziz533/aztv`
- **الفرع:** `phase3-copy` — https://github.com/aziz533/aztv/tree/phase3-copy
- **الـ Commit الجديد:** `03cbff9621bdbf323f9d1aff34e19f4105cc562b`
  — https://github.com/aziz533/aztv/commit/03cbff9621bdbf323f9d1aff34e19f4105cc562b
- **الرسالة:** "AZ TV Phase 4 copy — full profile data separation, M3U EPG, real trailers, Android home row, QR encoder (separate copy, main untouched)"
- **الـ Commit السابق على الفرع:** `1c30a6205135becc39d9819ec74bcc49998273af` (المرحلة 3)
- **الفرع `main` لم يُمسّ:** رأسه ما زال `ee240d4c…` ("Initial commit")، وتأكدت من ذلك بعد الدفع. لا دمج، ولا Pull Request، ولا Tag، ولا Release.

## ما رُفع في هذا الدفع

**141 ملفاً نصياً UTF-8، 2,426,224 بايت** (ضمن حد الأداة: 2000 ملف / 16 ميغا)،
من `~/workspace/az-tv/copy-v2/`، عبر `github push-files` مع قائمة مسارات
مفصولة بـ NUL في `~/workspace/az-tv/phase4-paths.txt`.

### الملفات الجديدة في المرحلة 4 (9 ملفات)

- `Shasha/Core/ProfileData.swift` — نطاق بيانات لكل ملف شخصي
- `Shasha/Core/XMLTV.swift` — جلب وتحليل دليل XMLTV لقوائم M3U
- `Shasha/Views/HeroTrailerView.swift` — تريلر صامت خلف Hero
- `TopShelfExtension/Info.plist` — ملف جاهز لهدف Top Shelf
- `aztv-cross/web/js/qr.js` — مشفّر QR خالص بـ JS
- `aztv-cross/android/app/src/main/assets/web/js/qr.js` — نسخة مزامنة منه
- `aztv-cross/android/app/src/main/java/com/aztv/player/HomeChannels.java` — صف توصيات شاشة Android الرئيسية
- `ANDROID-APK-BUILD.md` — تقرير محاولة بناء APK على Linux (فشلت)
- `GITHUB-UPLOAD-PHASE3.md` — تقرير رفع المرحلة 3

### الملفات المعدّلة (أهمها)

كل ملفات المرحلة 4 المعدلة في `Shasha/` (16 ملفاً: `Profiles.swift`،
`WatchProgress.swift`، `Trakt.swift`، `AppStore.swift`، `M3U.swift`،
`EPG.swift`، `Jellyfin.swift`، `TrailerSource.swift`، `TopShelf.swift`،
`ShashaApp.swift`، `HomeHero.swift`، `HomeViews.swift`، `IPTVViews.swift`،
`Components.swift`، `SettingsView.swift`، `ProfilesUI.swift`) وفي
`aztv-cross/` (8 ملفات JS و `MainActivity.java` و `AndroidManifest.xml`)،
إضافة إلى `SHASHA-CHANGES.md` و `AZTV-CROSS-CHANGES.md` (قسما المرحلة 4)
و `README_MAC_TEST.md` و `README_PHASE3.md` (حُدّث ليذكر أن الفرع يشمل
الآن المرحلتين 3 و 4).

## ما لم يُرفع ولماذا

- **الملفات الثنائية (103 ملفات، ~13.85 ميغا):** 99 صورة PNG و 3 مقاطع MP4
  وملف `__pycache__/*.pyc` واحد — أداة `push_files` تقبل نص UTF-8 فقط،
  فلم تُرفع ولم تُحوَّل إلى Base64. موثقة أيضاً في `README_PHASE3.md`.
  النسخة الكاملة (كود + أصول) تبقى في ملفات ZIP التجريبية
  (`AZTV-Mac-phase4-test.zip` و `AZTV-Android-LG-phase4-test.zip`).
- **`aztv-cross/android/local.properties`:** ملف مولّد محلياً يحوي مسار
  SDK على هذا الجهاز (`sdk.dir=.../build-tools/sdk`) — استُثني عمداً.
- **هذا التقرير نفسه (`GITHUB-UPLOAD-PHASE4.md`):** كُتب بعد الدفع،
  فليس ضمن الـ commit الجديد؛ سيُرفع مع الدفع التالي.

## التحقق

- قبل الدفع: رأس الفرع كان `1c30a620…` مطابقاً لسجل المزامنة — لا كاتب
  آخر لمس الفرع، ولا تعارض.
- الملفات الجديدة الأربعة التي فُحصت (`ProfileData.swift`، و `qr.js`،
  و `ANDROID-APK-BUILD.md`، و `TopShelfExtension/Info.plist`) كانت غير
  موجودة أصلاً على الفرع — إضافات نظيفة.
- كل الملفات المختارة فُحصت محلياً: صالحة UTF-8، بلا روابط رمزية.
- بعد الدفع: قراءة من الفرع أكدت الـ commit الجديد بالرسالة نفسها،
  ووجود `Shasha/Core/ProfileData.swift` و `README_PHASE3.md` المحدّث
  (يبدأ بـ "Phase 3 + 4 copy").
- سجل المزامنة `~/workspace/az-tv/copy-v2.muse-github-snapshot-sync.json`
  حُدّث ذرياً (إدخال ثانٍ، 141 مساراً، SHA مؤكد من نتيجة الأداة نفسها).

## خطأ واجهته أثناء العمل

- **انقطاع أول محاولة دفع:** أمر `push-files` الأول انقطع بسبب إعادة
  تشغيل الخدمة أثناء التنفيذ، ولم تصل نتيجته. قبل أي إعادة محاولة تحققت
  من رأس الفرع فكان ما زال `1c30a620…` — أي أن المحاولة المنقطعة لم تُحدِث
  أي أثر، فأعدت الدفع بأمان ونجح من أول مرة.
- فقد ملف مؤقت في `/tmp` (`phase4-selected.json`) مع إعادة التشغيل نفسها؛
  أعيد بناء قائمة المسارات من ملف الـ manifest الدائم
  (`~/workspace/az-tv/phase4-paths.txt`) قبل تحديث سجل المزامنة.
