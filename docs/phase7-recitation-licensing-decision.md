# Phase 7 — Recitation licensing gate & decision brief (2026-12-23)

## Verdict
No reviewed source **clearly** permits optional per-surah
streaming/download inside Masjedy's constraints (no server,
only fully free packages/APIs with no paid keys/billing, no
bundled audio, no scraping) on primary-source evidence.
Recitation therefore ships **disabled**: a card in the Mushaf
reader with disabled Play/Download controls, no audio URLs,
no reciter catalogue, no network/cache code
(`lib/features/mushaf/recitation/recitation_gate.dart`).
Nothing is bundled, streamed, downloaded, or cached.

## Evidence per source (researched 2026-12-23)

### 1. Islamic Network / AlQuran Cloud — NOT clear
- Their own community answers state the terms are **not**
  evidence of explicit authorization, copyright belongs to the
  reciter, and they give no express permission/written
  authorisation for specific use cases; a reciter may ask a
  money-making product to remove recitations.
  https://community.islamic.network/d/307-subject-quran-content-and-audio-licensing-confirmation-nur-spiritual
  https://community.islamic.network/d/390-permission-to-use-four-adhan-recordings-in-a-free-ios-app
  https://aladhan.com/credits-and-terms (last updated 13 Nov 2026)
- Secondary summaries conflict ("free non-commercial
  redistribution / may bundle into commercial product" vs
  "personal/educational only"). Contradiction = not clear.

### 2. EveryAyah — NOT clear
- No site-wide license published; only a timings disclaimer
  (link-back) with a dead license URL; at least one set is
  marked "Recitation license: UNKNOWN". Freely served and
  widely mirrored is not a license.
  https://huggingface.co/datasets/Quran-Auido/maqra
  (survey of everyayah.com terms, 2026-08-25)

### 3. MP3Quran — promising, NOT verified on primary source
- Official API docs (free, no key) explicitly teach playing
  and downloading whole recitations per surah:
  https://docs.mp3quran.net/llms-full.txt
- But the official docs contain **no** copyright/license/
  terms text (searched 2026-12-23). The claim "anyone may
  copy and use its material" comes from a secondary source
  (updated 19 Dec 2026), not from mp3quran itself:
  https://quranapi.com/articles/quran-audio-apis/
- A secondary claim about someone else's copyright statement
  is not a license we can rely on for redistribution/download.

### 4. Quran Foundation (Quran.com) — clear license, breaks constraints
- Developer Terms (last updated 2026-11-20) clearly allow
  user-requested offline recitation downloads kept in private
  app storage with credit to Quran Foundation + reciter, and
  deletion on removal/request:
  https://api-docs.quran.com/legal/developer-terms/
- But: API access is OAuth2 client-credentials intended to be
  called from a server (embedding the secret in the app is
  unsafe), Content Sync re-sync at least every 7 days, a
  public privacy policy incorporating their requirements, and
  no redistribution/rehosting. That conflicts with Masjedy's
  no-server / no-key constraint. Quran.com also states it does
  not own recitation copyright and cannot grant reuse
  permission for recordings themselves:
  https://feedback.quran.com/reciters-request/p/question-about-permission-to-use-quran-recitation-audio-1
- Using direct CDN URLs to dodge the API/account terms would
  be exactly the kind of loophole this gate exists to avoid.

## Options for Ahmed (pick one; nothing proceeds without it)
A. **Ask MP3Quran for written confirmation** (recommended
   first): one email asking whether their recordings may be
   streamed + downloaded per-surah inside a free app, with
   attribution wording. If yes in writing → implement
   download manager + local cache + delete-my-data + player
   in the reader, no server/key needed. Cost: waiting time.
B. **Quran Foundation with a server exception**: approve a
   small backend for OAuth + 7-day Content Sync + their
   privacy-policy requirements. Clearest license, but breaks
   the no-server rule and adds running cost/ops.
C. **Direct reciter/estate permission** for one reciter
   (written license). Cleanest rights, slowest, one voice.
D. **Keep disabled** and move to Phase 8; revisit later.

## If/when enabled (future phase, not done now)
Per-surah optional download to private app storage only,
streaming from the licensed source, reciter + source
attribution on the player, delete-download + delete-my-data
coverage, no bundling in the binary, no export/sharing of
files, removal-on-request path.
