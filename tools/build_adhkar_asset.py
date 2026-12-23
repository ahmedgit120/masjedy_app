#!/usr/bin/env python3
"""Build the bundled adhkar asset from the OpenDua bulk catalogue.

Source (downloaded once at build time, never fetched at runtime):
  https://opendua.org/v0.0.5/catalogue.json   (dataset v0.0.5)
  API/docs: https://opendua.org/developers , https://api.opendua.org/v2

Usage: python3 tools/build_adhkar_asset.py /path/to/catalogue.json

The transform keeps every chapter (132) and entry (267) with its
Arabic text, transliteration, English translation, repetition
counts, variations and tags. It drops only: recording URLs (no
audio is bundled), the duplicated top-level `duas` list, and empty
`references` arrays. Arabic chapter/tag titles below are Masjedy's
own editorial translations of the dataset's English titles (the
dataset ships English titles only); the religious texts themselves
are reproduced unchanged. See docs/content-licenses.md.
"""
import json
import pathlib
import sys

ATTRIBUTION = (
    "OpenDua dataset v0.0.5 (https://opendua.org), by Ihsan Labs at "
    "the Human Development Fund. Based on Hisn al-Muslim by Sa'id ibn "
    "Ali ibn Wahf al-Qahtani. OpenDua editorial text, dataset "
    "structure and the recitation by Muhammad Jumah are licensed "
    "CC BY 4.0. OpenDua makes no ownership claim over the underlying "
    "religious texts."
)

# Arabic chapter titles, in dataset chapter order 1..132.
CHAPTER_TITLES_AR = [
    "أذكار الاستيقاظ من النوم",
    "دعاء لبس الثوب",
    "دعاء لبس الثوب الجديد",
    "الدعاء لمن لبس ثوبًا جديدًا",
    "ما يقول إذا وضع ثوبه",
    "دعاء دخول الخلاء",
    "دعاء الخروج من الخلاء",
    "الذكر قبل الوضوء",
    "الذكر بعد الفراغ من الوضوء",
    "الذكر عند الخروج من المنزل",
    "الذكر عند دخول المنزل",
    "دعاء الذهاب إلى المسجد",
    "دعاء دخول المسجد",
    "دعاء الخروج من المسجد",
    "أذكار الأذان",
    "دعاء الاستفتاح",
    "دعاء الركوع",
    "دعاء الرفع من الركوع",
    "دعاء السجود",
    "دعاء الجلسة بين السجدتين",
    "دعاء سجود التلاوة",
    "التشهد",
    "الصلاة على النبي ﷺ بعد التشهد",
    "الدعاء بعد التشهد الأخير قبل السلام",
    "الأذكار بعد السلام من الصلاة",
    "دعاء صلاة الاستخارة",
    "أذكار الصباح والمساء",
    "أذكار النوم",
    "الدعاء إذا تقلّب ليلًا",
    "دعاء الفزع في النوم ومن بُلي بالوحشة",
    "ما يفعل من رأى الرؤيا أو الحلم",
    "دعاء قنوت الوتر",
    "الذكر عقب السلام من الوتر",
    "دعاء الهم والحزن",
    "دعاء الكرب",
    "دعاء لقاء العدو وذي السلطان",
    "دعاء من خاف ظلم السلطان",
    "الدعاء على العدو",
    "ما يقول من خاف قومًا",
    "دعاء من أصابه وسوسة في الإيمان",
    "دعاء قضاء الدين",
    "دعاء الوسوسة في الصلاة والقراءة",
    "دعاء من استصعب عليه أمر",
    "ما يقول ويفعل من أذنب ذنبًا",
    "دعاء طرد الشيطان ووساوسه",
    "الدعاء حينما يقع ما لا يرضاه أو غُلب على أمره",
    "تهنئة المولود له وجوابه",
    "ما يُعوَّذ به الأولاد",
    "الدعاء للمريض في عيادته",
    "فضل عيادة المريض",
    "دعاء المريض الذي يئس من حياته",
    "تلقين المحتضر",
    "دعاء من أصيب بمصيبة",
    "الدعاء عند إغماض الميت",
    "الدعاء للميت في الصلاة عليه",
    "الدعاء للفرط في الصلاة عليه",
    "دعاء التعزية",
    "الدعاء عند إدخال الميت القبر",
    "الدعاء بعد دفن الميت",
    "دعاء زيارة القبور",
    "دعاء الريح",
    "دعاء الرعد",
    "من أدعية الاستسقاء",
    "الدعاء إذا نزل المطر",
    "الذكر بعد نزول المطر",
    "من أدعية الاستصحاء",
    "دعاء رؤية الهلال",
    "الدعاء عند إفطار الصائم",
    "الدعاء قبل الطعام",
    "الدعاء عند الفراغ من الطعام",
    "دعاء الضيف لصاحب الطعام",
    "الدعاء لمن سقاه أو إذا أراد ذلك",
    "الدعاء إذا أفطر عند أهل بيت",
    "دعاء الصائم إذا حضر الطعام ولم يفطر",
    "ما يقول الصائم إذا سابّه أحد",
    "الدعاء عند رؤية باكورة الثمر",
    "دعاء العطاس",
    "ما يقال للكافر إذا عطس فحمد الله",
    "الدعاء للمتزوج",
    "دعاء المتزوج وشراء الدابة",
    "الدعاء قبل إتيان الزوجة",
    "دعاء الغضب",
    "دعاء من رأى مبتلى",
    "ما يقول في المجلس",
    "كفارة المجلس",
    "الدعاء لمن قال: غفر الله لك",
    "الدعاء لمن صنع إليك معروفًا",
    "ما يعصم الله به من الدجال",
    "الدعاء لمن قال: إني أحبك في الله",
    "الدعاء لمن عرض عليك ماله",
    "الدعاء لمن أقرض عند القضاء",
    "دعاء الخوف من الشرك",
    "الدعاء لمن قال: بارك الله فيك",
    "دعاء كراهية الطيرة",
    "دعاء ركوب الدابة",
    "دعاء السفر",
    "دعاء دخول القرية أو البلدة",
    "دعاء دخول السوق",
    "الدعاء إذا تعس المركوب",
    "دعاء المسافر للمقيم",
    "دعاء المقيم للمسافر",
    "التكبير والتسبيح في سير السفر",
    "دعاء المسافر إذا أسحر",
    "الدعاء إذا نزل منزلًا في سفر أو غيره",
    "ذكر الرجوع من السفر",
    "ما يقول من أتاه أمر يسره أو يكرهه",
    "فضل الصلاة على النبي ﷺ",
    "إفشاء السلام",
    "كيف يرد السلام على الكافر إذا سلّم",
    "الدعاء عند سماع صياح الديك ونهيق الحمار",
    "دعاء نباح الكلاب بالليل",
    "الدعاء لمن سببته",
    "ما يقول المسلم إذا مدح المسلم",
    "ما يقول المسلم إذا زُكّي",
    "كيف يلبّي المحرم في الحج أو العمرة",
    "التكبير إذا أتى الركن الأسود",
    "الدعاء بين الركن اليماني والحجر الأسود",
    "دعاء الوقوف على الصفا والمروة",
    "الدعاء يوم عرفة",
    "الذكر عند المشعر الحرام",
    "التكبير عند رمي الجمار مع كل حصاة",
    "دعاء التعجب والأمر السار",
    "ما يفعل من أتاه أمر يسره",
    "ما يقول من أحسّ وجعًا في جسده",
    "دعاء من خشي أن يصيب شيئًا بعينه",
    "ما يقال عند الفزع",
    "ما يقول عند الذبح أو النحر",
    "ما يقول لردّ كيد مردة الشياطين",
    "الاستغفار والتوبة",
    "فضل التسبيح والتحميد والتهليل والتكبير",
    "كيف كان النبي ﷺ يسبّح",
    "من أنواع الخير والآداب الجامعة",
]

TAG_TITLES_AR = {
    "morning-and-evening": "الصباح والمساء",
    "sleep-and-waking": "النوم والاستيقاظ",
    "prayer-and-the-masjid": "الصلاة والمسجد",
    "wudu-and-purification": "الوضوء والطهارة",
    "food-and-drink": "الطعام والشراب",
    "fasting": "الصيام",
    "home-and-family": "البيت والأسرة",
    "travel": "السفر",
    "hajj-and-umrah": "الحج والعمرة",
    "weather-and-nature": "الطقس والطبيعة",
    "distress-and-anxiety": "الكرب والهم",
    "illness-and-healing": "المرض والشفاء",
    "protection-and-refuge": "الحفظ والاستعاذة",
    "forgiveness-and-repentance": "المغفرة والتوبة",
    "provision-and-debt": "الرزق والدين",
    "knowledge-and-guidance": "العلم والهداية",
    "gatherings-and-greetings": "المجالس والسلام",
    "death-and-the-deceased": "الموت والميت",
    "dhikr-and-praise": "الذكر والحمد",
}


def flatten_steps(steps, repeat=1):
    """Flatten dataset steps into display blocks, keeping order."""
    blocks = []
    for step in steps:
        kind = step["type"]
        if kind == "repeat":
            blocks.extend(flatten_steps(step["steps"], step.get("times", 1)))
        elif kind == "recitation":
            for item in step.get("items", []):
                dua = item["dua"]
                block = {
                    "kind": "recitation",
                    "arabic": dua["arabic"],
                    "transliteration": dua["transliteration"],
                    "translation": dua["translation"],
                    "times": item.get("times", repeat),
                }
                if step.get("speaker"):
                    block["speaker"] = step["speaker"]
                blocks.append(block)
        else:  # instruction / narration
            block = {"kind": kind, "textEn": step.get("text", "")}
            if step.get("arabic"):
                block["arabic"] = step["arabic"]
            blocks.append(block)
    return blocks


def main():
    src = pathlib.Path(sys.argv[1])
    data = json.loads(src.read_text(encoding="utf-8"))
    assert data["dataVersion"] == "0.0.5", data["dataVersion"]
    assert len(data["chapters"]) == 132 == len(CHAPTER_TITLES_AR)
    assert len(data["entries"]) == 267

    chapters = []
    for chapter in data["chapters"]:
        chapters.append({
            "id": chapter["id"],
            "number": chapter["number"],
            "titleEn": chapter["title"],
            "titleAr": CHAPTER_TITLES_AR[chapter["number"] - 1],
            "entryCount": chapter["entryCount"],
        })

    entries = []
    for entry in data["entries"]:
        if "variations" in entry:
            variations = []
            for variation in entry["variations"]:
                item = {
                    "id": variation["id"],
                    "blocks": flatten_steps(variation["steps"]),
                }
                if variation.get("label"):
                    item["labelEn"] = variation["label"]
                if variation.get("condition"):
                    item["conditionEn"] = variation["condition"]
                variations.append(item)
        else:
            variations = [{
                "id": "standard",
                "blocks": flatten_steps(entry["steps"]),
            }]
        repeat = max(
            (b.get("times", 1) for v in variations for b in v["blocks"]),
            default=1,
        )
        entries.append({
            "id": entry["id"],
            "chapterId": entry["chapterId"],
            "number": int(entry["sourceReference"]),
            "titleEn": entry["title"],
            "type": entry["type"],
            "tags": entry.get("tags", []),
            "repeat": repeat,
            "variations": variations,
        })

    tags = [{
        "id": tag["id"],
        "titleEn": tag["title"],
        "titleAr": TAG_TITLES_AR[tag["id"]],
        "entryCount": tag["entryCount"],
    } for tag in data["tags"]]

    out = {
        "meta": {
            "dataset": "OpenDua",
            "version": data["dataVersion"],
            "released": data["released"],
            "source": "https://opendua.org/v0.0.5/catalogue.json",
            "developers": "https://opendua.org/developers",
            "license": "CC BY 4.0",
            "attribution": ATTRIBUTION,
            "chapterCount": len(chapters),
            "entryCount": len(entries),
            "note": (
                "Bundled offline; no runtime API calls and no audio. "
                "Arabic chapter/tag titles are Masjedy editorial "
                "translations of the dataset's English titles."
            ),
        },
        "tags": tags,
        "chapters": chapters,
        "entries": entries,
    }
    dest = (pathlib.Path(__file__).resolve().parent.parent
            / "assets" / "data" / "adhkar_opendua_v0.0.5.json")
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_text(
        json.dumps(out, ensure_ascii=False, separators=(",", ":")) + "\n",
        encoding="utf-8",
    )
    print(f"wrote {dest} ({dest.stat().st_size} bytes) "
          f"chapters={len(chapters)} entries={len(entries)} tags={len(tags)}")


if __name__ == "__main__":
    main()
