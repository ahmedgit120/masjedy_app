#!/usr/bin/env python3
"""Build the bundled Surah Al-Kahf (18) asset from the Tanzil Quran Text.

Source (downloaded once at build time, never fetched at runtime):
  https://tanzil.net/pub/download/index.php?quranType=uthmani&outType=txt-2
      &marks=true&sajdah=true&alef=true&tatweel=true&agree=true
  (Uthmani, Version 1.1; default pause-marks/sajdah/superscript-alef/
  tatweel options, as offered on https://tanzil.net/download/)

License: Creative Commons Attribution 3.0, Tanzil terms of use:
verbatim copies only, CHANGING THE TEXT IS NOT ALLOWED, source
(Tanzil Project) clearly indicated with a link to tanzil.net, and the
copyright notice included in all verbatim copies / files containing a
substantial portion of the text.

This script therefore copies the 110 lines "18|<verse>|<text>" and the
trailing copyright block EXACTLY as downloaded, byte for byte per line.
Nothing is stripped (the basmala at the start of 18:1 stays, exactly as
Tanzil publishes it), normalized, or reworded. Selecting one surah is
the only operation.

Usage: build_kahf_asset.py <downloaded quran-uthmani.txt> [output]
"""
import hashlib
import sys

src = sys.argv[1]
out = sys.argv[2] if len(sys.argv) > 2 else "assets/data/kahf_tanzil_uthmani_v1.1.txt"

raw = open(src, "rb").read()
print("source bytes:", len(raw), "sha256:", hashlib.sha256(raw).hexdigest())
lines = raw.decode("utf-8").splitlines()

verses = [l for l in lines if l.startswith("18|")]
assert len(verses) == 110, f"expected 110 verses, got {len(verses)}"
for i, line in enumerate(verses, 1):
    surah, verse, text = line.split("|", 2)
    assert surah == "18" and int(verse) == i and text.strip(), line[:40]

# The copyright block: everything from the first '#' line to EOF,
# copied verbatim (Tanzil requires it in files containing the text).
start = next(i for i, l in enumerate(lines) if l.startswith("#"))
block = lines[start:]
assert any("Tanzil Quran Text (Uthmani, Version 1.1)" in l for l in block)
assert any("Creative Commons Attribution 3.0" in l for l in block)

content = "\n".join(verses + block) + "\n"
open(out, "w", encoding="utf-8", newline="\n").write(content)
data = content.encode("utf-8")
print("output:", out, "bytes:", len(data),
      "sha256:", hashlib.sha256(data).hexdigest())
