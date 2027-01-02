/// Verbatim OpenDua attribution (dataset v0.0.5, CC BY 4.0).
/// Shown in the adhkar footer, on the licenses screen (reached
/// only from About) and recorded in docs/content-licenses.md.
/// Do not shorten or paraphrase it.
const String kOpenDuaAttribution =
    "OpenDua dataset v0.0.5 (https://opendua.org), by Ihsan Labs at "
    "the Human Development Fund. Based on Hisn al-Muslim by Sa'id ibn "
    "Ali ibn Wahf al-Qahtani. OpenDua editorial text, dataset "
    "structure and the recitation by Muhammad Jumah are licensed "
    "CC BY 4.0. OpenDua makes no ownership claim over the underlying "
    "religious texts.";

const String kAdhkarAssetPath = 'assets/data/adhkar_opendua_v0.0.5.json';

/// Chapter 27 in Hisn al-Muslim: morning & evening remembrances.
const String kMorningEveningChapterId = 'chapter-000027';

/// Time-aware morning/evening wording (Ahmed, 2027-01-02):
/// «أصبحنا وأصبح الملك لله» in the morning, «أمسينا وأمسى
/// الملك لله» at night — every morning/evening variation
/// switches automatically by the clock. Morning runs
/// 04:00–16:59 (after Fajr, before the evening adhkar time
/// after Asr); evening otherwise. The manual صباحًا/مساءً
/// chips still override per entry, and explicitly opening
/// Morning/Evening from the adhkar home is always respected.
String adhkarTimeVariationId(DateTime now) =>
    (now.hour >= 4 && now.hour < 17) ? 'morning' : 'evening';

class AdhkarTag {
  const AdhkarTag({
    required this.id,
    required this.titleEn,
    required this.titleAr,
    required this.entryCount,
  });

  final String id;
  final String titleEn;
  final String titleAr;
  final int entryCount;

  String title(bool isAr) => isAr ? titleAr : titleEn;

  factory AdhkarTag.fromJson(Map<String, dynamic> json) => AdhkarTag(
    id: json['id'] as String,
    titleEn: json['titleEn'] as String,
    titleAr: json['titleAr'] as String,
    entryCount: json['entryCount'] as int,
  );
}

class AdhkarChapter {
  const AdhkarChapter({
    required this.id,
    required this.number,
    required this.titleEn,
    required this.titleAr,
    required this.entryCount,
  });

  final String id;
  final int number;
  final String titleEn;
  final String titleAr;
  final int entryCount;

  String title(bool isAr) => isAr ? titleAr : titleEn;

  factory AdhkarChapter.fromJson(Map<String, dynamic> json) => AdhkarChapter(
    id: json['id'] as String,
    number: json['number'] as int,
    titleEn: json['titleEn'] as String,
    titleAr: json['titleAr'] as String,
    entryCount: json['entryCount'] as int,
  );
}

class AdhkarBlock {
  const AdhkarBlock({
    required this.kind,
    this.arabic,
    this.transliteration,
    this.translation,
    this.textEn,
    this.speaker,
    this.times = 1,
  });

  /// recitation | instruction | narration
  final String kind;
  final String? arabic;
  final String? transliteration;
  final String? translation;

  /// English instruction/narration text (non-recitation blocks).
  final String? textEn;
  final String? speaker;
  final int times;

  bool get isRecitation => kind == 'recitation';

  factory AdhkarBlock.fromJson(Map<String, dynamic> json) => AdhkarBlock(
    kind: json['kind'] as String,
    arabic: json['arabic'] as String?,
    transliteration: json['transliteration'] as String?,
    translation: json['translation'] as String?,
    textEn: json['textEn'] as String?,
    speaker: json['speaker'] as String?,
    times: (json['times'] as int?) ?? 1,
  );
}

class AdhkarVariation {
  const AdhkarVariation({
    required this.id,
    required this.blocks,
    this.labelEn,
    this.conditionEn,
  });

  final String id;
  final String? labelEn;
  final String? conditionEn;
  final List<AdhkarBlock> blocks;

  /// Arabic labels for the variation ids the dataset uses;
  /// unknown labels fall back to the dataset's English label.
  String label(bool isAr) {
    if (!isAr) return labelEn ?? id;
    return switch (id) {
      'morning' => 'صباحًا',
      'evening' => 'مساءً',
      'primary' => 'الصيغة الأولى',
      'alternative' => 'صيغة أخرى',
      'before-eating' => 'قبل الأكل',
      'when-forgotten' => 'إذا نسي',
      'food' => 'للطعام',
      'milk' => 'للحليب',
      'outbound' => 'عند الخروج',
      'returning' => 'عند الرجوع',
      'pleased' => 'عند السرور',
      'displeased' => 'عند الكره',
      'religion-life-outcome' => 'صيغة الدين والمعاش والعاقبة',
      'immediate-and-later' => 'صيغة العاجل والآجل',
      _ => labelEn ?? id,
    };
  }

  factory AdhkarVariation.fromJson(Map<String, dynamic> json) =>
      AdhkarVariation(
        id: json['id'] as String,
        labelEn: json['labelEn'] as String?,
        conditionEn: json['conditionEn'] as String?,
        blocks: (json['blocks'] as List)
            .map((b) => AdhkarBlock.fromJson(b as Map<String, dynamic>))
            .toList(),
      );
}

class AdhkarEntry {
  const AdhkarEntry({
    required this.id,
    required this.chapterId,
    required this.number,
    required this.titleEn,
    required this.type,
    required this.tags,
    required this.repeat,
    required this.variations,
  });

  final String id;
  final String chapterId;

  /// Hisn al-Muslim entry number (dataset sourceReference).
  final int number;
  final String titleEn;

  /// invocation | instruction | narration
  final String type;
  final List<String> tags;

  /// Highest repetition count among the entry's blocks (1 = once).
  final int repeat;
  final List<AdhkarVariation> variations;

  bool get isInvocation => type == 'invocation';

  /// First Arabic text, for list previews.
  String get previewArabic {
    for (final variation in variations) {
      for (final block in variation.blocks) {
        final arabic = block.arabic;
        if (arabic != null && arabic.isNotEmpty) return arabic;
      }
    }
    return '';
  }

  bool get hasMorningEvening =>
      variations.any((v) => v.id == 'morning') &&
      variations.any((v) => v.id == 'evening');

  /// Default variation: explicit preference first, then the
  /// time-aware morning/evening wording, then the first.
  AdhkarVariation defaultVariation(String? preferredId, DateTime now) {
    if (preferredId != null) return variationById(preferredId);
    if (hasMorningEvening) {
      return variationById(adhkarTimeVariationId(now));
    }
    return variations.first;
  }

  AdhkarVariation variationById(String? id) {
    for (final variation in variations) {
      if (variation.id == id) return variation;
    }
    return variations.first;
  }

  factory AdhkarEntry.fromJson(Map<String, dynamic> json) => AdhkarEntry(
    id: json['id'] as String,
    chapterId: json['chapterId'] as String,
    number: json['number'] as int,
    titleEn: json['titleEn'] as String,
    type: json['type'] as String,
    tags: (json['tags'] as List).cast<String>(),
    repeat: json['repeat'] as int,
    variations: (json['variations'] as List)
        .map((v) => AdhkarVariation.fromJson(v as Map<String, dynamic>))
        .toList(),
  );
}

class AdhkarDataset {
  const AdhkarDataset({
    required this.version,
    required this.attribution,
    required this.tags,
    required this.chapters,
    required this.entries,
  });

  final String version;
  final String attribution;
  final List<AdhkarTag> tags;
  final List<AdhkarChapter> chapters;
  final List<AdhkarEntry> entries;

  AdhkarChapter chapterById(String id) =>
      chapters.firstWhere((c) => c.id == id);

  List<AdhkarEntry> entriesOfChapter(String chapterId) =>
      entries.where((e) => e.chapterId == chapterId).toList();

  List<AdhkarEntry> entriesWithTag(String tagId) =>
      entries.where((e) => e.tags.contains(tagId)).toList();

  factory AdhkarDataset.fromJson(Map<String, dynamic> json) {
    final meta = json['meta'] as Map<String, dynamic>;
    return AdhkarDataset(
      version: meta['version'] as String,
      attribution: meta['attribution'] as String,
      tags: (json['tags'] as List)
          .map((t) => AdhkarTag.fromJson(t as Map<String, dynamic>))
          .toList(),
      chapters: (json['chapters'] as List)
          .map((c) => AdhkarChapter.fromJson(c as Map<String, dynamic>))
          .toList(),
      entries: (json['entries'] as List)
          .map((e) => AdhkarEntry.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

/// Repetition counter for one entry: counts up to [target], then
/// stays complete (further taps do nothing) until reset.
class AdhkarCounter {
  AdhkarCounter(this.target) : assert(target >= 1);

  final int target;
  int count = 0;

  bool get isComplete => count >= target;
  int get remaining => target - count;

  /// Returns true when this tap completed the count.
  bool increment() {
    if (isComplete) return false;
    count++;
    return isComplete;
  }

  void reset() => count = 0;
}
