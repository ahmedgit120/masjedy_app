# سجل المحتوى والتراخيص — Content & License Registry

كل مصدر محتوى أو حزمة جديدة تدخل التطبيق تُسجَّل هنا قبل اعتمادها:
المصدر، الإصدار، الترخيص، الحجم/الأثر، وطريقة التوزيع.
Every content source or new package is recorded here before adoption:
source, version, license, size/impact, distribution method.

## المرحلة 1 — التقويم الهجري ومواقيت الشهر (2026-12-21)

### hijri_core 1.1.0 — تحويل هجري/ميلادي أم القرى
- المصدر: pub.dev/packages/hijri_core (ناشر ariccamarata.com)،
  جدول أم القرى مشتق من بيانات مدينة الملك عبد العزيز للعلوم
  والتقنية (KACST) كما يصرّح README الحزمة.
- الترخيص: MIT (Copyright © 2026 Aric Camarata) — تحقق من ملف
  LICENSE داخل الحزمة المثبتة ومن صفحة الترخيص على pub.dev.
- الاعتماديات: صفر. Pure Dart.
- شرط البوابة المنفَّذ: مطابقة بدايات شهور 1440–1450هـ (محرم،
  رمضان، شوال، ذو الحجة لكل سنة) ضد تواريخ أم القرى المرجعية
  المعروفة، وحدود المدى، في `test/calendar_hijri_test.dart`.
  المدى المعروض في التطبيق مقصور على المدى الرسمي 1356–1500هـ
  (1937-03-13 إلى 2077-11-16م) رغم أن جدول الحزمة يبدأ 1318هـ.
- التوزيع: مضمّنة في التطبيق، حساب محلي كامل بلا شبكة.
- الاستبدال: مغلفة خلف `HijriCalendar`
  (`lib/core/calendar/hijri_calendar.dart`)؛ لا كود آخر يستوردها.

### share_plus 11.1.0 — مشاركة PNG/PDF عبر نظام التشغيل
- المصدر: pub.dev/packages/share_plus (Flutter Community plus_plugins).
- الترخيص: BSD-3-Clause (Copyright 2017 The Flutter project authors)
  — تحقق من ملف LICENSE داخل الحزمة.
- اختيار الإصدار: 11.x لا 12.x لتوافق التولتشين: يتطلب
  Android Gradle Plugin ≥ 8.3، Gradle ≥ 8.4، compileSdk 34،
  Java 17، iOS ≥ 12. (12.x يتطلب AGP ≥ 8.12.1 وGradle ≥ 8.13.)
- الاستخدام: `SharePlus.instance.share` بملفات من الذاكرة
  (`XFile.fromData`) مع `sharePositionOrigin` لـ iOS/iPad.
  بلا صلاحيات تخزين أو صور، وبلا كتابة في تخزين مشترك.

### pdf >=3.11.3 <3.12.0 — توليد PDF محلي
- تثبيت الإصدار: 3.12.0 يسحب image 4.11 غير المتوافقة مع
  archive 4.0.9 المثبتة في المشروع (خطأ تجميع decodeLazy)؛
  3.11.3 يسحب image 4.5.4 المتوافقة. يُرفع التثبيت عند إصلاح
  التوافق upstream وإعادة اختبار توليد PDF.
- المصدر: pub.dev/packages/pdf (DavBfr/dart_pdf).
- الترخيص: Apache-2.0 — تحقق من ملف LICENSE داخل الحزمة.
- الاستخدام: وحده بلا حزمة printing. الـ PDF صفحة A4 تحمل صورة
  PNG المرسومة من ويدجت المشاركة؛ لا نص عربي مباشر في الـ PDF
  (حزمة pdf لا تشكّل العربية بموثوقية)، فالعربي RTL سليم لأنه
  مرسوم أصلًا في الصورة بخط التطبيق.
- بيانات وصفية (مصححة بعد مراجعة أمنية، تحقق من مخرجات الحزمة):
  Title عام "Masjedy" فقط، وAuthor/Creator/Subject/Keywords محذوفة
  تمامًا (null لا سلاسل فارغة). حزمة pdf تكتب دائمًا
  Producer = رابط مكتبتها (https://github.com/DavBfr/dart_pdf)
  وCreationDate بالطابع الزمني UTC الحالي؛ لذلك تُمسح أرقام التاريخ في
  الكود (`_scrubCreationDate`) بقيمة ثابتة 1970 بنفس طول البايتات
  حتى لا تنكسر إزاحات xref. لا مكان/إحداثيات/اسم مدينة في أي
  بيان وصفي.

### path_provider 2.1.6 — أصبحت مباشرة (كانت متعدية أصلًا)
- المصدر: pub.dev/packages/path_provider (Flutter team).
- الترخيص: BSD-3-Clause — تحقق من LICENSE داخل الحزمة.
- سبب الترقية لمباشرة: تنظيف ملفات مشاركة share_plus يحتاج
  `getTemporaryDirectory` و`getApplicationCacheDirectory` لحذف
  نسخ `<temp>/<UUID>/masjedy-*.png|pdf` و`cache/share_plus`
  عند الإقلاع/قبل المشاركة التالية/حذف بياناتي. لم تدخل أي
  حزمة جديدة بهذه الترقية (كانت في الشجرة أصلًا).

### الاعتماديات المتعدية الجديدة في المرحلة 1 (إصدارات pubspec.lock)
تحقق من ملف LICENSE داخل كل حزمة مثبتة:
- عبر share_plus: ‏cross_file 0.3.5+5 (BSD-3-Clause)،
  file 7.0.1 (BSD-3-Clause)، mime 2.1.0 (BSD-3-Clause)،
  share_plus_platform_interface 6.1.0 (BSD-3-Clause)،
  uuid 4.7.0 (MIT).
- عبر pdf: ‏archive 4.0.9 (MIT + LICENSE-other لأجزاء zlib)،
  barcode 2.2.9 (Apache-2.0)، bidi 2.0.13 (MIT)،
  crypto 3.0.8 (BSD-3-Clause)، image 4.5.4 (MIT + LICENSE-other)،
  path_parsing 1.1.0 (MIT)، qr 3.0.3 (BSD-3-Clause، عبر barcode)،
  vector_math 2.2.0 (BSD-3-Clause)، xml 6.6.1 (MIT)،
  petitparser 7.0.2 (MIT، عبر xml)، posix 6.5.4 (MIT، عبر archive).
- كلها مكتبات حرة بلا مفاتيح/فوترة؛ تُعرض تراخيصها داخل التطبيق
  من «المزيد ← تراخيص المصادر المفتوحة» (`showLicensePage`).

### خط IBM Plex Sans Arabic (موجود أصلًا في المشروع)
- يُستخدم كما هو في ويدجت المشاركة؛ لا google_fonts ولا أي خط
  شبكي. ترخيص الخط الأصلي (SIL OFL 1.1 لعائلة IBM Plex) كما هو
  موثق عند مصدره؛ لم يتغير أي ملف خط في هذه المرحلة.

## قيود صريحة
- لا محتوى شرعي جديد في هذه المرحلة (لا أذكار/آيات/تفسير).
- أسماء الشهور الهجرية والميلادية تسميات تقويمية قياسية.
- مشاركة الشهر/اليوم صورة داخل PDF: النص غير قابل للبحث/النسخ
  في الـ PDF (قيد مقصود مقابل سلامة العربية)، وحجم الملف أكبر
  من PDF نصي.

## timezone_finder 1.0.2 — حدود المناطق الزمنية (feature/timezone-finder)
- المصدر: pub.dev/packages/timezone_finder (ناشر g.watch /
  g.Watch Software Sàrl)، مثبّتة بدقة `timezone_finder: 1.0.2`
  بلا caret؛ أي رفع إصدار = تغيير بيانات يمر بمراجعة كاملة.
  بصمة الأرشيف في pubspec.lock:
  `76fa39187f5c45a3fcc78f4ac31640b21a72ac9868deda05e9c80d4afd7e4198`.
- الكود: MIT (© 2026 g.Watch Software Sàrl). البيانات المضمّنة:
  حدود Timezone Boundary Builder إصدار 2026f مشتقة من
  OpenStreetMap، مرخّصة ODbL v1.0. الإسناد الظاهر داخل التطبيق
  (المزيد/حول التطبيق ← تراخيص المصادر المفتوحة ← مصادر البيانات):
  "Time zone boundary data © OpenStreetMap contributors, available
  under the Open Database License (ODbL). Boundaries built by
  Timezone Boundary Builder
  (https://github.com/evansiroky/timezone-boundary-builder)."
  — حرفيًا كما يطلب LICENSE-DATA بما فيه رابط TZBB بين قوسين
  داخل النص الظاهر نفسه (أُضيف 2026-12-22؛ كان محذوفًا من النص
  الظاهر رغم وجود الزر وLicenseRegistry) — مع روابط
  OSM/ODbL/TZBB القابلة للنقر، ومسجّل أيضًا
  في LicenseRegistry (LICENSE-DATA لا يُجمع تلقائيًا).
- التوزيع: مضمّنة ومترجمة داخل التطبيق، بحث محلي كامل بلا شبكة
  ولا مفاتيح ولا صلاحيات. لا يُعلن ملف `boundaries.bin` الخاص
  بالويب كأصل موبايل، ولا يُستورد `browser.dart`.
- الأثر الحجمي التقديري (وكيل AOT، لا قياس APK/IPA حقيقي بعد):
  تثبيت +~1.8MB، تنزيل +~2.4–2.6MB، ذاكرة +6–9MB.
- الاعتماديات القسرية المصاحبة: `timezone: 0.11.2` مثبّتة بدقة
  (tzdb 2026e)، `flutter_local_notifications: ^21.0.0`، وSDK
  `^3.10.0`. المغلف الوحيد: `lib/core/utils/timezone_resolver.dart`.
- سياسة التحديث: لا تحديث بيانات وقت التشغيل؛ تحديث الحدود فقط
  عبر رفع اعتماد + إصدار تطبيق، مع فحص إصدارات TZBB/finder عند
  كل إصدار، وإعادة تشغيل مجموعة الدقة (511 حالة) قبل الاعتماد.
- التجاوزات اليدوية فوق بيانات ODbL (شفافية): التطبيق يضيف
  overrides مرسومة يدويًا تنحرف عمدًا عن حدود مجموعة البيانات في
  أماكن محددة — 9 صناديق مستوطنات بالضفة الغربية، مضلع خط الهدنة
  للضفة الغربية، وصندوق Benzu (Ceuta) — وكلها ظاهرة في
  `lib/core/utils/timezone_resolver.dart` وموثقة ومختبَرة، لا
  مخفية. سؤال قانوني مفتوح قبل الإنتاج (لا حسم هنا): هل يخلق
  دمج هذه التجاوزات مع بيانات حدود ODbL قاعدة بيانات مشتقة
  يفرض عليها share-alike في ODbL العرضَ تحت ODbL، أم هي عمل
  منفصل/جماعي؟ وما الذي يجب أن يرافق مشاركة Produced Work
  (مخرجات مثل مواقيت مصدَّرة) — الفهم الشائع أن Produced Work
  لا يخضع لـshare-alike لكنه يتطلب إشعار إسناد، ولا يُفترض هنا
  أن المشاركة بلا أي إسناد مسموحة. الخيار الآمن المقترح لقرار
  Ahmed: عرض التجاوزات نفسها تحت ODbL v1.0 بجانب الإسناد
  القائم. يبقى هذا بوابة صريحة قبل الإنتاج.

## المرحلة 2 — الأذكار الشاملة (OpenDua v0.0.5)

### OpenDua dataset v0.0.5 — حصن المسلم (132 بابًا، 267 ذكرًا)
- المصدر: https://opendua.org/developers ، واجهة
  https://api.opendua.org/v2 (حد 60 طلبًا/دقيقة). التنزيل تم مرة
  واحدة وقت البناء من الحزمة الكاملة الرسمية
  https://opendua.org/v0.0.5/catalogue.json (729KB) بدل 267 طلبًا،
  ثم حُوّلت بـ `tools/build_adhkar_asset.py` إلى الأصل المضمّن
  `assets/data/adhkar_opendua_v0.0.5.json` (317,748 بايت،
  SHA-256: `95cf070222215de22b01b9ed2c28530efd9b395e17b6d287e56217016b211bad`).
  لا أي طلب شبكي وقت التشغيل؛ الأذكار تعمل دون اتصال تمامًا
  (قيد: لا خادم، كل شيء على الجهاز).
- الترخيص: CC BY 4.0. الإسناد الحرفي المطلوب، ظاهر في تذييل
  شاشات الأذكار وفي «المزيد ← حول التطبيق ← تراخيص المصادر
  المفتوحة» ومسجّل في LicenseRegistry:

  "OpenDua dataset v0.0.5 (https://opendua.org), by Ihsan Labs at the Human Development Fund. Based on Hisn al-Muslim by Sa'id ibn Ali ibn Wahf al-Qahtani. OpenDua editorial text, dataset structure and the recitation by Muhammad Jumah are licensed CC BY 4.0. OpenDua makes no ownership claim over the underlying religious texts."

- ما حُذف في التحويل فقط: روابط التسجيلات الصوتية (لا صوت
  مضمّن في هذه المرحلة؛ الإسناد أعلاه يبقى حرفيًا كما هو)،
  وقائمة `duas` المكررة، ومصفوفات `references` الفارغة.
  النصوص العربية بالتشكيل والنطق اللاتيني والترجمة الإنجليزية
  وأعداد التكرار والصيغ (صباح/مساء وغيرها) والتصنيفات كما هي
  دون تغيير.
- عناوين الأبواب والتصنيفات العربية: ترجمة تحريرية من مسجدي
  لعناوين مجموعة البيانات الإنجليزية (المجموعة لا توفر عناوين
  عربية)؛ ليست من OpenDua وتحتاج مراجعة Ahmed قبل الإنتاج.
- التوزيع: مضمّنة في التطبيق. التحديث فقط بإصدار تطبيق جديد
  بعد مراجعة إصدار البيانات واختبارات السلامة
  (`test/adhkar_test.dart`: 132/267، الإسناد، لا روابط صوت/API).
- المفضلة وإعدادات العرض محلية في SharedPreferences وتُحذف مع
  «حذف بياناتي».

### Noto Sans Italic — خط النطق اللاتيني للأذكار (2026-12-23)
- Subset من Noto Sans Italic (26,296 بايت) مضمّن base64 في
  `lib/core/theme/transliteration_font.dart` ومُعاد تسميته
  Masjedy Translit كنسخة معدّلة، Copyright 2015 Google LLC،
  بترخيص SIL Open Font License 1.1.
- السبب: حروف النطق اللاتيني الموسع (ṭ ḥ ḍ ṣ ẓ ʿ ʾ ā ī ū) غير
  موجودة في IBM Plex Sans Arabic وكانت تظهر مربعات (tofu)؛
  Noto Sans يغطي كل حروف النطق في بيانات OpenDua.

## المرحلة 3 — رمضان والجمعة وسورة الكهف (2026-12-23)

### Tanzil Quran Text (Uthmani, Version 1.1) — سورة الكهف فقط
- المصدر: التنزيل الرسمي من https://tanzil.net/download/ بخياراته
  الافتراضية (علامات الوقف، علامات السجدة، الألف الخنجرية، التطويل)
  ونوع النص Uthmani وصيغة txt-2:
  `https://tanzil.net/pub/download/index.php?quranType=uthmani&outType=txt-2&marks=true&sajdah=true&alef=true&tatweel=true&agree=true`
  نُزّل مرة واحدة وقت البناء (1,396,087 بايت، SHA-256:
  `6933e133dd56db778c801bf738848454e43648105a151e8d84d86a7cae39ec5f`)،
  ولا أي طلب شبكي وقت التشغيل؛ القراءة دون اتصال تمامًا.
  صفحة الترخيص الرسمية: https://tanzil.net/docs/Text_License
- الترخيص: Creative Commons Attribution 3.0 بشروط تنزيل: نسخ حرفية
  فقط، تغيير النص غير مسموح، إظهار المصدر (Tanzil Project) مع رابط
  إلى tanzil.net، وإبقاء إشعار حقوق النشر في كل نسخة/ملف يحمل جزءًا
  جوهريًا من النص.
- الأصل المضمّن `assets/data/kahf_tanzil_uthmani_v1.1.txt`
  (28,632 بايت، SHA-256:
  `baec01bc2010f50f4b26d07e2bf667d0ed9fb4b78393aef2060c57adb3bcb150`)
  بُني بـ `tools/build_kahf_asset.py`: أسطر الآيات الـ110 بصيغة
  `18|<آية>|<نص>` وكتلة حقوق النشر الختامية منسوخة حرفيًا بايتًا
  ببايت من التنزيل. العملية الوحيدة هي اختيار سورة واحدة؛ لا حذف
  (البسملة في أول الآية 1 باقية كما ينشرها تنزيل)، لا تطبيع، لا
  إعادة صياغة. أرقام الآيات في الواجهة عناصر عرض بجانب النص، لا
  تُدخل فيه أبدًا.
- الإسناد الظاهر: تذييل قارئ الكهف (الإشعار الحرفي كاملًا + رابط
  tanzil.net + CC BY 3.0)، وبطاقة في «المزيد ← حول التطبيق ←
  تراخيص المصادر المفتوحة»، ومسجّل في LicenseRegistry.
- سلامة النص مختبَرة (`test/seasonal_test.dart`): 110 آيات بالترتيب،
  بصمة SHA-256 مثبتة (أي تعديل على النص يكسر الاختبار)، كتلة
  الحقوق موجودة في الأصل، والمحلّل يرفض الأصول المبتورة/المعاد
  ترتيبها.
- ملحوظة خط: النص يُعرض بخط التطبيق IBM Plex Sans Arabic الحالي؛
  لم يُضف خط مصحف متخصص في هذه المرحلة (قرار لاحق لـ Ahmed إن أراد
  خطًا عثمانيًا مخصصًا بترخيص حر موثّق).

### أذكار رمضان والجمعة — إعادة استخدام OpenDua (لا محتوى جديد)
- رمضان: أبواب حصن المسلم 67 (رؤية الهلال)، 68 (الإفطار)، 73، 74، 75
  من أصل OpenDua v0.0.5 المضمّن أصلًا (CC BY 4.0، الإسناد أعلاه).
- الجمعة: أبواب 107 (فضل الصلاة على النبي ﷺ)، 12، 13، 15 من الأصل
  نفسه. لا توجد أبواب جمعة/رمضان أخرى في مجموعة البيانات.
- قائمة سنن الجمعة: عناوين تحريرية قصيرة من مسجدي فقط، بلا أي نص
  شرعي مقتبس؛ تُحفظ محليًا لكل جمعة في SharedPreferences وتُحذف مع
  «حذف بياناتي».
- الإفطار/الإمساك: من حساب الصلاة المحلي القائم (نفس المحرك
  والإعدادات والمنطقة الزمنية وسياق الموقع المقيّد بالصلاحية كالتقويم)؛
  الإمساك معروض بوقت الفجر نفسه دون طرح دقائق مخترعة.
