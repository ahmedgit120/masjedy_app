#!/usr/bin/env python3
"""Build the bundled full-Mushaf asset from the Tanzil Quran Text.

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

This script therefore copies the downloaded file EXACTLY, byte for
byte (all 6236 verse lines plus the trailing copyright block).
Nothing is stripped, normalized, or reworded; it only validates
structure (114 surahs, sequential verses, copyright block present)
before copying.

Usage: build_mushaf_asset.py <downloaded quran-uthmani.txt> [output]
"""
import hashlib
import shutil
import sys
from collections import Counter

src = sys.argv[1]
out = sys.argv[2] if len(sys.argv) > 2 else "assets/data/quran_tanzil_uthmani_v1.1.txt"

raw = open(src, "rb").read()
print("source bytes:", len(raw), "sha256:", hashlib.sha256(raw).hexdigest())
lines = raw.decode("utf-8").splitlines()

verses = [l for l in lines if l and not l.startswith("#")]
assert len(verses) == 6236, f"expected 6236 verses, got {len(verses)}"
counts = Counter()
for line in verses:
    surah, verse, text = line.split("|", 2)
    counts[int(surah)] += 1
    assert int(verse) == counts[int(surah)] and text.strip(), line[:40]
assert sorted(counts) == list(range(1, 115)), "expected surahs 1..114"
assert any("Tanzil Quran Text (Uthmani, Version 1.1)" in l for l in lines)
assert any("Creative Commons Attribution 3.0" in l for l in lines)

shutil.copyfile(src, out)  # verbatim, byte for byte
data = open(out, "rb").read()
assert data == raw
print("output:", out, "bytes:", len(data),
      "sha256:", hashlib.sha256(data).hexdigest())
