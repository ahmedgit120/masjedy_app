# Prayer-time accuracy: decisions, evidence, limits

Date: 2026-12-23. This document records the prayer-calculation
decisions implemented after the Reykjavik Asr investigation, the
official-authority comparison, and the prayer-code audit of that
date. It is the honest reference for what is verified, what is a
convention choice, and what remains unverified. Test coverage:
`test/prayer_accuracy_fixes_test.dart`.

## 1. Asr is calculated exactly, locally — and never taken from the API

adhan_dart 2.0.2 computes the Asr shadow angle from the solar
declination at 00:00 UTC. At high latitude in winter that stale
declination moves Asr by minutes (Reykjavik: +4.7 min on
2026-01-15, −4.2 min on 2026-11-15, +0.6 min on 2026-12-23).
`lib/core/services/asr_correction.dart` therefore re-solves Asr
from the shadow definition itself,
`cot(alt(Asr)) = cot(alt(transit)) + k` (k=1 Shafi, 2 Hanafi),
with a Meeus solar position evaluated at the instant, preserving
method + user adjustments. Reykjavik displayed Asr after the fix:
2026-12-23 13:49, 2026-01-15 14:19, 2026-11-15 14:13 (exact
13:48:09 / 14:18:19 / 14:12:11 UTC).

Aladhan's Asr is worse: −7.3 min vs exact at Reykjavik on
2026-01-15, +5.8 min on 2026-11-15, ~1 min even at 30°N. The
silent API swap therefore **never replaces Asr** (foreground
`HomeRepository.apiCorrectionFor`, background
`BackgroundRescheduleService.mergeApiVerifiedDay`, and the home
notification merge all keep the local Asr; Asr is also excluded
from the 10-minute swap bound so a bad API Asr cannot veto a good
correction of the other five prayers).

## 2. Polar and high-latitude days never throw

- Polar day/night keeps the AqrabBalad estimate (nearest latitude
  with sunrise/sunset). The exact-Asr override is skipped there.
- When the estimated/exact Asr lands outside (Dhuhr, Maghrib) —
  polar-winter degeneracy, e.g. Tromsø 44 days in 2026 before the
  fix, or the exact Asr ~1 min after transit falling before the
  adjusted Dhuhr at Kiruna/Rovaniemi — Asr is estimated as the
  **midpoint of Dhuhr→Maghrib** instead of failing the day.
- AqrabBalad boundary discontinuities (Fajr after Sunrise, Isha
  before Maghrib, Maghrib before Dhuhr at |lat| > 48°) are
  repaired by estimation (cap clamp / symmetric sunset) rather
  than throwing.
- Verified: Tromsø, Murmansk, Kiruna, Rovaniemi, Utqiaġvik,
  Longyearbyen, Alert, McMurdo calculate all 365 days of 2026
  with strictly ordered instants (test-pinned). A synthetic scan
  (lat ±60…±85 × 5 longitudes × both madhabs × leap year 2028,
  47,580 days) also passes with zero failures; that scan is a
  harness result, not a shipped test.
- Estimation is still **silent in the UI** — a Tromsø user is not
  told the times are estimated, and AqrabBalad day-to-day jumps
  can exceed an hour at the boundary. Labelling estimated days
  remains open (product decision).
- The OneSeventh high-latitude rule caps Fajr/Isha even in
  midwinter when real twilight exists at 64°N (Reykjavik
  2026-12-21 Fajr 08:32 seventh vs 07:54 actual angle). Both
  adhan_dart and Aladhan do this; changing it is a
  religious-convention decision, not an accuracy fix. Not changed.

## 3. Date-line zones

Where the zone is far ahead of the longitude (Apia +13,
Kiritimati +14, Nukuʻalofa +13, Chatham +13:45, western Chukotka
+12), the solar date is shifted so **Dhuhr's local calendar date
equals the requested date**. Before this, every instant landed
on the following local day: plausible HH:mm strings, but today's
notifications never fired. The Ramadan Isha interval is decided
from the requested date, not the shifted solar date.

## 4. Post-midnight Maghrib

One sequential unwrap (`BackgroundRescheduleService.unwrapDayTimes`)
is shared by the foreground API merge, the background merge, and
the home transition timer. Previously the background merge put a
post-midnight Maghrib (Tromsø June 00:27, Isha 00:32) on the
previous night and that adhan was lost, and the timer never
advanced the highlight that evening.

## 5. Official alignment (2026-12-23 tables)

- **Turkey**: auto madhab is now Shafi/first Asr, matching
  Diyanet's official calendar (Istanbul İkindi 15:26; app
  15:27 ceiled). Auto-Hanafi was +38 min. Hanafi remains a user
  override; the API school parameter follows the same resolution.
  Live Aladhan method 13 school 0 for Istanbul returned
  06:47/08:19/13:08/15:26/17:47/19:14.
- **Malaysia**: true JAKIM preset (Fajr/Isha 18°/18° + ihtiyat
  Fajr+2/Dhuhr+2/Asr+1/Maghrib+1/Isha+1). Kuala Lumpur displays
  06:01/07:13/13:15/16:38/19:12/20:27 vs JAKIM e-Solat WLY01
  06:02/07:13/13:15/16:38/19:12/20:27 — within 1 min everywhere
  (was Fajr −11 min under the Singapore preset). Aladhan method
  17 is Fajr 20° and does **not** reproduce e-Solat, so the API
  check uses custom method 99 with `methodSettings=18,0,18`
  (Maghrib 0, not null — Aladhan returns Maghrib≈midnight for
  `18,null,18` when a latitudeAdjustmentMethod is sent) plus
  tune `0,2,-1,3,2,2,0,2,0`. Verified live 2026-12-23: the
  tuned API returns exactly the local display. Singapore and
  Brunei keep the Singapore preset (Brunei's own table unverified).
- **Indonesia**: Kemenag ihtiyat (+2 prayer starts, Sunrise −2,
  total Dhuhr +3 incl. stock +1). Jakarta displays
  04:14/05:34/11:55/15:21/18:09/19:25, exactly the
  Kemenag-sourced table. Aladhan method 20 + tune
  `0,2,-3,3,2,3,0,3,0` verified live to return the same.
- Elsewhere on 2026-12-23 the app was within ~1 min of official
  or attributed tables (Cairo, Makkah, Kuwait, Dubai, Casablanca,
  Karachi); Cairo Dhuhr +2 (preset +1 plus ceil) is a known,
  deliberately unchanged gap.

## 6. Rounding

Prayer starts are ceiled to the minute (display and notification
agree). **Sunrise is floored**: it is the end of Fajr, so a ceiled
Sunrise would claim Fajr is still in time up to 59 s after
sunrise. Applied in home, month table, share, and notification
instants. When polar Fajr/Sunrise instants are seconds apart, the
displayed Sunrise is never shown before the displayed Fajr.
API times arrive minute-truncated (nearest), so online/offline
can still differ by a minute; the tune table aligns the known
methods, and Asr never swaps.

## 7. Elevation: sea level, by decision

All times are calculated at **sea level**. GPS altitude is not
read, not sent to the API, and not persisted (the model field is
a legacy always-0). Rationale: official city timetables generally
ignore elevation or bake it into adjustments; GPS altitude is
ellipsoidal and noisy (±10–30 m), absent for manual cities, and
threading it through cache/background/month consistently is a
large change for a convention most authorities do not use.
Magnitude if it were honoured: sunrise earlier / Maghrib later by
≈0.12·√h(m) minutes at the equator (~2 min at 300 m, ~5 min at
1,800 m, ~7 min at 3,640 m). Users in high cities who follow a
local elevated timetable can use per-prayer adjustments. This is
a documented limitation, not an oversight.

## 8. Method mapping: what "automatic" means

Automatic = the country's default preset in
`PrayerMethodMapper._countryMethod`. It is **not** claimed to be
the official method everywhere, and the settings UI no longer
says "official". Verification status:

- Verified against the authority directly (2026-12-23): TR
  (Diyanet), MY (JAKIM e-Solat), SA (Umm al-Qura site).
- Verified against attributed republications: EG, KW, AE, MA, ID.
- Named-authority preset, not table-verified: QA, JO, PK/IN/BD/
  AF/LK/NP (Karachi), SG, DZ, TN, IR, RU, PT, FR, US/CA (ISNA).
- Regional defaults, unverified: YE→Umm al-Qura (also inherits
  Ramadan Isha +120), BH/OM→Gulf Region, PS→Jordan (Maghrib +5),
  BN→Singapore, Central Asia (UZ/KZ/KG/TJ/TM) and MM→Karachi,
  GB/IE→Moonsighting Committee (a product choice; no national
  official method exists).
- Deliberately MWL (18°/17°), pinned in
  `intentionalMwlCountries`: IQ, SY, LB, LY, SD, MR, ML, NE, NG,
  SN, SO, DJ, ET, AZ, MV, TH, PH, AU, DE, NL, ES, SE, NO, DK, FI,
  GR, CY, GE, CN, MN, UA, IS, NZ, ZA, KE, TZ, GH, CM, CI, BF,
  BA, AL, XK, MK, ME, RS, BG. For IQ/AZ (Shia-majority) Jafari is
  a manual override; imposing it country-wide would mis-serve
  large Sunni populations. The Balkans stay MWL because the
  Turkiye preset's ihtiyat adjustments are Turkey's own.
- Auto madhab: Hanafi for PK/IN/BD/AF/NP/MM/CN/MN/UA/RU/SY/JO/LB/
  UZ/KZ/KG/TJ/TM/AL/XK/BA/RS/ME/MK/BG; Shafi elsewhere, including
  TR (official calendar, §5), AZ/IQ (Shia-majority), PS. Country
  auto cannot serve within-country minorities; the override and
  the resolved method name are the mitigation.
- Aladhan `tune` alignment is verified live for jakim and
  indonesian, and previously for dubai/morocco/portugal/
  moonsightingCommittee and the Dhuhr+1 presets. It is
  **unverified** for jordan, algerian, tunisia, france,
  gulfRegion, qatar, kuwait, russia, tehran, jafari, ummAlQura,
  turkiye: if Aladhan's offsets differ from the local preset,
  the swap can move those users by the preset adjustment when
  online. The 10-minute bound and never-swap-Asr limit the risk.

## 9. Still unverified / open

- Real-device behaviour (notifications, GPS, background) for all
  of the above; everything here is host flutter-test evidence.
- Seasonal behaviour of the JAKIM/Kemenag ihtiyat presets beyond
  2026-12-23 (one official date each; KL/Jakarta only, not other
  zones/cities of MY/ID).
- Ramadan variants (Umm al-Qura +120 boundary, Morocco clock)
  were not re-exercised by these fixes; the interval is decided
  from the Umm al-Qura table date, ignoring the user's Hijri
  offset and any moon-sighting announcement, and the 10-minute
  API bound cannot rescue a ±30 min boundary disagreement.
- Estimated-day labelling in UI (§2), OneSeventh winter capping
  (§2), elevation (§7), and the unverified mappings/tunes (§8)
  are product/convention decisions for Ahmed, not silent changes.
- Bundled tzdata is pinned (`timezone: 0.11.2`); future DST
  decrees need an app update.

## 10. Kuwait/Egypt/Gulf Ramadan audit (2026-12-23, Ahmed priority)

Ramadan 1447 published tables vs local calculation
(`test/gulf_egypt_ramadan_test.dart`, 18 tests): KW Awqaf
e-portal, EG Dar al-Ifta/Survey imsakiya, QA Qatar Calendar
House, BH published Manama table, OM Ministry of Endowments
Muscat table, SA Umm al-Qura. Fajr/Maghrib within 1 min on
every sampled date (1/mid/last Ramadan); Maghrib never before
the table. Fixes: QA 18.2° + Maghrib/Isha +2 (was iftar 2 min
early); BH own preset Umm al-Qura 18.5°/90 + Maghrib/Isha +2
(was Gulf 19.5°, Fajr ~5 min early; Ramadan Isha +90 not
Saudi +120); OM own preset 18°/18° + Dhuhr/Asr/Maghrib +5
(was Gulf 19.5°/90, Fajr ~6 and Maghrib 5 min early).
Egypt DST 2026 pinned: spring Fri 2026-04-24 00:00 +02→+03,
fall Thu 2026-10-29 24:00 +03→+02; Cairo wall-clock shifts
exactly 1 h across both; Gulf zones have no DST. Honest
limit: some tables are attributed republications, not the
authority's own readable page; ceil display can put Fajr
1 min after the table (imsak-safe direction).

## 11. Qatar/Bahrain primary-source resolution (2026-12-23)

Ahmed ordered the most accurate official times and fixing the
Qatar/Bahrain conflicts. Primary sources resolved both, and
the previous secondary-table presets were wrong for Bahrain:

- **Bahrain is 18°/18°, never Maghrib+90.** Ministry of
  Justice, Islamic Affairs and Waqf statement (2021-07-31,
  islam.gov.bh) adopted the Zubarah/Bahrain methodology for
  the 1443 AH calendar: Isha when the sun is 18° below the
  horizon, explicitly replacing the old conventional +90.
  BNA's official daily table 2026-12-23
  (04:58/06:21/11:38/14:32/16:52/18:13, Isha = Maghrib+81)
  and 2026-12-22 confirm it; Ramadan Isha is ~Maghrib+75
  near the equinox. The national table is unified from two
  reference points — Fajr/Sunrise far east (Dilmunia
  26.27/50.68), the rest far west (Salman City 26.22/50.44)
  — so imsak is never late and iftar never early anywhere
  in the kingdom; the app now reproduces exactly that for
  BH, with Fajr-1/Asr-1/Isha-2 rounding alignment. Previous
  preset (18.5°/+90, Maghrib+2) put Dec Isha 11 min late
  and Ramadan Maghrib 3 min late vs the official rebuild
  (2026-02-19: Fajr 04:52, Maghrib 17:34, Isha 18:49).
  Aladhan now uses custom 18/18 with an aligning tune.
- **Qatar is 18°/+90 with published-table ihtiyat.** QNA's
  official Doha infographic 2026-12-23
  (04:53/06:16/11:34/14:31/16:52/18:22) and the Ramadan
  1447 table (2026-02-18 04:49/17:32, 2026-03-19
  04:22/17:47) are both reproduced by Fajr-2/Dhuhr+1/
  Maghrib+2/Isha+2 under ceil display. MOI's portal
  (04:55/16:51 that day) is a generic calculator at
  different coordinates, not the Awqaf/Calendar House
  mosque table, and was rejected as the reference.
- Honest limit: Bahrain Ramadan 1447 daily BNA posts were
  not retrievable from the archive; those two dates are
  rebuilt from the official methodology and cross-checked
  against 18°/18° secondary tables, ±1 min. No real-device
  test.
