# Remaining gaps — decisions needed from Ahmed (2026-12-23)

Prepared, **not published**. Ahmed's staged-approval rule still applies:
"continue" is not explicit approval to publish GitHub Release / Zenodo.

## 1. ODbL boundary data — ready to publish, awaiting explicit word
- ZIP: `masjedy-tz-boundary-data_1.0.0-1_tzbb-2026f_tzf-1.0.2_ovr-1.zip`
  7,775,203 bytes, SHA-256
  `92cc3a7fc4442228ec3f3453e91a611c819429edd343a305a546faaeea86c32d`
  (re-verified locally 2026-12-23).
- GitHub: proposed tag `data-tzbb-2026f-v1`, ZIP as Release Asset only
  (not in Git history), notes prepared in stage-2 preview doc.
- Zenodo: manual Dataset **draft saved, not published**, no DOI reserved,
  no GitHub integration.
- Needed: explicit "publish GitHub Release" and/or "publish Zenodo"
  (each separately), plus lawyer-vs-risk-acceptance on legal sufficiency.
- After publishing: add the public URL/DOI to About → Open Source
  Licenses and store listing; keep available during distribution + 3 years.

## 2. Privacy policy wording — Ahmed's decision, not edited
Current text says location is "never sent" and data is "encrypted".
Reality: rounded coordinates (~100 m) are sent to Aladhan (verification),
Overpass/OpenStreetMap (mosques), Wikimedia Commons (photos) and reverse
geocoding; local storage is not app-encrypted. Options:
A) Approve accurate replacement text (recommended before store release).
B) Keep current text knowing store/trust risk.
No edit made without Ahmed's explicit approval of exact wording.

## 3. Done in this round (no decision needed)
- Light theme: real cream/white palette, selectable and persisted,
  dark remains default and unchanged; share image keeps approved dark design.
- Wikimedia attribution: reverted per Ahmed (2026-12-23) to hidden as
  before — 98% transparent non-tappable info icon on details hero, no
  credit text on list/favorites/details, no popup. Attribution data kept
  in model; licenses stay in Settings -> About. NOTE: CC BY/CC BY-SA
  legally require visible attribution; hidden credit is Ahmed's explicit
  decision and a production/legal risk to revisit before release.

## 4. Still blocked on resources, not code
- Physical Android/iPhone device tests (notifications, GPS, background,
  adhan sound, TalkBack/VoiceOver).
- Installable iOS build: paid Apple Developer ($99/yr) or SideStore route;
  real Bundle ID (currently `com.example.mosquesApp`); iOS widget target
  linking needs Mac/Xcode verification; 5 iOS mp3 binaries absent from
  GitHub (text-snapshot limit).
- Recitations: written licence confirmation (e.g. MP3Quran) before enabling.
- Rotate old Google Places / Supabase keys if those projects are live;
  deletion script for 58 dead repo files needs Ahmed's credentials.
