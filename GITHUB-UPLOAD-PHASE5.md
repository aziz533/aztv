# رفع المرحلة 5 إلى GitHub — تقرير

## النتيجة

- **الفرع:** [phase3-copy](https://github.com/aziz533/aztv/tree/phase3-copy)
- **الـ Commit الجديد:** [ad7dea4f15e37d54d7f9ca509c08b83411af69e6](https://github.com/aziz533/aztv/commit/ad7dea4f15e37d54d7f9ca509c08b83411af69e6)
- **الرسالة:** "AZ TV Phase 5 copy — best internal player: quality badge, frame-rate matching, HDR, Dolby Atmos passthrough (separate copy, main untouched)"
- **الفرع `main` لم يُمسّ**، ولا دمج، ولا Pull Request، ولا Tag، ولا Release. لم يُرفع أي APK ولم يُغيَّر أي إصدار.

## ما رُفع

**144 ملفاً نصياً UTF-8، 2,543,700 بايت** (ضمن حد الأداة 2000 ملف / 16 ميغا)
من `~/workspace/az-tv/copy-v2/` عبر `github push-files`، بقائمة مسارات
NUL في `~/workspace/az-tv/phase5-paths.txt`.

**الملفات الجديدة في المرحلة 5 (2):**
- `Shasha/Core/PlaybackQuality.swift` — جودة ما يُشغَّل فعلاً من فك الترميز، سلسلة المحركات، إعداد جودة الصورة، كشف Atmos، وشارة الجودة.
- `aztv-cross/android/app/src/main/java/com/aztv/player/StreamQuality.java` — منطق الجودة الأصلي في Android: قراءة `Format` الفعلي، شارة الجودة، كشف Atmos، فحص التمرير، اختيار أفضل مسار صوتي، مطابقة معدل الإطارات.

**ملف واحد أُضيف في هذا الدفع لكنه من المرحلة 4:**
- `GITHUB-UPLOAD-PHASE4.md` — كُتب بعد دفع المرحلة 4، فدخل الآن.

**الملفات المعدلة في المرحلة 5:**
- Shasha (9): `Core/Player.swift`، `Core/StreamInfo.swift`، `Core/PlaybackHints.swift`، `Core/Jellyfin.swift`، `Views/KSPlayerView.swift`، `Views/VLCPlayerView.swift`، `Views/SettingsView.swift`، `Views/Components.swift`، `Views/SourcePicker.swift`.
- aztv-cross (9): `Players.java`، `PlayerActivity.java`، `web/js/store.js`، `web/js/nav.js`، `web/js/api.js`، `web/js/player.js`، `web/js/screens.js`، `web/index.html`، `web/css/app.css` (ونسخها المزامنة في `android/app/src/main/assets/web/`).
- `README_PHASE3.md` حُدّث ليذكر أن الفرع يشمل الآن المراحل 3 و 4 و 5، وأن النسخ التجريبية الكاملة هي `AZTV-Mac-phase5-test.zip` و `AZTV-Android-LG-phase5-test.zip`.
- `SHASHA-CHANGES.md` و `AZTV-CROSS-CHANGES.md` بقسمي المرحلة 5 الكاملين، و `README_MAC_TEST.md` و `ANDROID-APK-BUILD.md` كما هما.

## التحقق (حسب إجراء snapshot-push)

- قراءة سجل المزامنة `~/workspace/az-tv/copy-v2.muse-github-snapshot-sync.json` — إدخالان سابقان، وآخر رأس مسجل `03cbff9621bdbf323f9d1aff34e19f4105cc562b`.
- `list_commits` على الفرع (المعامل `sha=phase3-copy`) أكد أن الرأس الحالي هو `03cbff96…` نفسه — لا كاتب آخر، ولا تعارض.
- `get_file_contents` للملفين الجديدين على الفرع قبل الدفع أكد غيابهما (إضافتان نظيفتان، لا كتابة فوق محتوى موجود).
- كل الملفات الـ 144 المختارة فُحصت محلياً: صالحة UTF-8 كلها، ولا روابط رمزية، ولا ملفات محذوفة ضمن الاختيار.
- بعد الدفع: قراءة من الفرع أكدت الـ commit الجديد بالرسالة نفسها، ووجود `PlaybackQuality.swift` و `StreamQuality.java` على الفرع.
- سجل المزامنة حُدّث ذرياً (إدخال ثالث، 144 مساراً، SHA مأخوذ من نتيجة الأداة نفسها `ad7dea4f…`)، ولا ملفات مؤقتة متبقية.

## ما لم يُرفع ولماذا

- **الملفات الثنائية (103 ملفات، ~13.85 ميغا):** 99 PNG (أيقونات، صور Top Shelf، شارات، صور تقييم، أيقونات Android) و 3 MP4 (مقاطع تجريبية) وملف `__pycache__/*.pyc` واحد — أداة `push-files` تقبل نص UTF-8 فقط، فلم تُرفع ولم تُحوَّل إلى Base64. النسخة الكاملة تبقى في ملفات ZIP التجريبية للمرحلة 5.
- **`aztv-cross/android/local.properties`:** ملف مولّد محلياً يحوي مسار SDK على هذا الجهاز — استُثني عمداً.
- **هذا التقرير نفسه (`GITHUB-UPLOAD-PHASE5.md`):** كُتب بعد الدفع، فليس ضمن الـ commit الجديد؛ سيُرفع مع الدفع التالي.
- **ملفات ZIP التجريبية نفسها** ليست في المصدر ولا في الفرع.

## ملاحظة مفتوحة للمنسق (ليست خطأ في الرفع)

- `versionCode` ما زال **7** و `versionName` **1.4.0** في `aztv-cross/android/app/build.gradle` — المرحلة 5 لم ترفعهما. إن كان الـ APK الجديد سيستبدل ملف المرحلة 4 في نفس الإصدار التجريبي ليبقى كود Downloader `3027718` كما هو، فلا بد من رفع `versionCode` إلى 8 (أو أعلى) عند البناء، وإلا قد يرفض التلفزيون تثبيته فوق نسخة المرحلة 4.

## أخطاء واجهتها أثناء العمل

- لا أخطاء: الدفع نجح من أول محاولة، والتحقق اللاحق طابق الـ SHA والرسالة والملفات الجديدة.
