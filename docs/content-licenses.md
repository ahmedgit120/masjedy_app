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
