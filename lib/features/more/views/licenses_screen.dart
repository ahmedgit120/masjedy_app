import 'package:easy_localization/easy_localization.dart';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mosques_app/core/widgets/bottom_clearance.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/core/constants/app_style.dart';
import 'package:mosques_app/features/adhkar/models/adhkar_models.dart';
import 'package:mosques_app/features/seasonal/kahf_repository.dart';
import 'package:mosques_app/core/services/adhan_sound_settings.dart';
import 'package:mosques_app/features/more/views/widgets/settings_hero.dart';

/// Verbatim ODbL produced-work attribution for the bundled
/// time-zone boundary data (timezone_finder 1.0.2, Timezone
/// Boundary Builder 2026f, OpenStreetMap-derived). This is the
/// exact "Required attribution" text from the package's
/// LICENSE-DATA, including the Timezone Boundary Builder URL in
/// parentheses — do not shorten it: the tappable links below are
/// a convenience, not a substitute for the required text.
const String kTimezoneBoundaryAttribution =
    'Time zone boundary data © OpenStreetMap contributors, available '
    'under the Open Database License (ODbL). Boundaries built by '
    'Timezone Boundary Builder '
    '(https://github.com/evansiroky/timezone-boundary-builder).';

/// Opens an external license/source link. Returns false — never
/// throws — when the link cannot be launched (no browser, the
/// platform refuses, or the launcher itself errors), so the UI
/// can show visible feedback instead of silently doing nothing.
/// [canLaunch]/[launch] are injectable for tests; production
/// uses url_launcher.
Future<bool> openLicenseLink(
  String url, {
  Future<bool> Function(Uri uri)? canLaunch,
  Future<bool> Function(Uri uri)? launch,
}) async {
  try {
    final uri = Uri.parse(url);
    final can = canLaunch ?? canLaunchUrl;
    final open =
        launch ??
        ((Uri u) => launchUrl(u, mode: LaunchMode.externalApplication));
    if (!await can(uri)) return false;
    return await open(uri);
  } catch (_) {
    return false;
  }
}

/// MP3Quran attribution shown visibly in التصاريح (not only in
/// code comments): recitations come straight from MP3Quran
/// under its published rights statement.
const String kMp3QuranAttribution =
    'Recitations provided by MP3Quran (https://www.mp3quran.net), '
    'streamed/downloaded directly from MP3Quran servers under its '
    'published rights statement: https://www.mp3quran.net/eng/privacy '
    'Recordings remain the property of their reciters/rights holders '
    'and are removed on a rights-holder request.';

/// Amiri Quran font attribution (SIL OFL 1.1), shown visibly in
/// التصاريح; full licence text ships in assets/fonts/AmiriQuran-OFL.txt.
const String kAmiriQuranAttribution =
    'Amiri Quran font, Copyright 2010-2022 The Amiri Quran Project '
    'Authors (https://github.com/aliftype/amiri). Licensed under the '
    'SIL Open Font License, Version 1.1: https://openfontlicense.org/';

bool _licensesRegistered = false;

/// Registers the timezone_finder MIT code licence and the ODbL data
/// notice explicitly: Flutter auto-collects package LICENSE files,
/// but the package's LICENSE-DATA (ODbL) is not collected, so it is
/// added here rather than assumed.
void registerDataLicenses() {
  if (_licensesRegistered) return;
  _licensesRegistered = true;
  LicenseRegistry.addLicense(() async* {
    yield const LicenseEntryWithLineBreaks(
      ['OpenDua dataset v0.0.5 (adhkar)'],
      '$kOpenDuaAttribution\n\n'
      'Licensed under the Creative Commons Attribution 4.0 '
      'International licence (CC BY 4.0): '
      'https://creativecommons.org/licenses/by/4.0/\n'
      'Source: https://opendua.org/developers — the dataset is '
      'bundled in the app and read fully offline; no audio is '
      'bundled. Arabic chapter titles are Masjedy editorial '
      'translations of the dataset English titles.',
    );
    for (final v in kAdhanVoices) {
      yield LicenseEntryWithLineBreaks(
        ['Adhan recording — ${v.nameEn}'],
        '${v.attribution}\n\nLicence: '
        '${v.attribution!.contains('CC BY-SA 4.0')
            ? 'CC BY-SA 4.0 https://creativecommons.org/licenses/by-sa/4.0/'
            : v.attribution!.contains('CC0')
            ? 'CC0 1.0 https://creativecommons.org/publicdomain/zero/1.0/'
            : 'CC BY 3.0 https://creativecommons.org/licenses/by/3.0/'}',
      );
    }
    yield const LicenseEntryWithLineBreaks(
      ['Tanzil Quran Text (Uthmani, Version 1.1) — full Mushaf'],
      '$kTanzilAttribution\n\n'
      'Licensed under the Creative Commons Attribution 3.0 '
      'licence (CC BY 3.0): '
      'https://creativecommons.org/licenses/by/3.0/\n'
      'Source: https://tanzil.net — the full Quran text (114 surahs, '
      '6236 verses, including Surah Al-Kahf) is '
      'bundled verbatim in the app and read fully offline; the '
      'text is not changed in any way.',
    );
    yield const LicenseEntryWithLineBreaks([
      'MP3Quran recitations',
    ], kMp3QuranAttribution);
    yield const LicenseEntryWithLineBreaks([
      'Amiri Quran font',
    ], kAmiriQuranAttribution);
    yield const LicenseEntryWithLineBreaks(
      ['Noto Sans (transliteration font)'],
      'Noto Sans Italic, Copyright 2015 Google LLC. '
      'Licensed under the SIL Open Font License, Version 1.1: '
      'https://openfontlicense.org/ — subset embedded as '
      'Masjedy Translit for '
      'Latin Extended adhkar transliteration characters.',
    );
    yield const LicenseEntryWithLineBreaks(
      ['timezone_finder (boundary data)'],
      '$kTimezoneBoundaryAttribution\n\n'
      'This app contains a Produced Work from a database under the '
      'Open Database License (ODbL) v1.0: '
      'https://opendatacommons.org/licenses/odbl/1-0/\n'
      'OpenStreetMap copyright: https://www.openstreetmap.org/copyright\n'
      'Timezone Boundary Builder: '
      'https://github.com/evansiroky/timezone-boundary-builder\n'
      'Boundary dataset version: 2026f (timezone_finder 1.0.2). '
      'The boundary data remains available under the ODbL; nothing '
      'in this app restricts recipients\' ODbL rights in that data.',
    );
    yield const LicenseEntryWithLineBreaks(
      ['timezone_finder (code)'],
      'MIT License\n\n'
      'Copyright (c) 2026 g.Watch Software Sàrl\n\n'
      'Permission is hereby granted, free of charge, to any person '
      'obtaining a copy of this software and associated documentation '
      'files (the "Software"), to deal in the Software without '
      'restriction, including without limitation the rights to use, '
      'copy, modify, merge, publish, distribute, sublicense, and/or '
      'sell copies of the Software, and to permit persons to whom the '
      'Software is furnished to do so, subject to the following '
      'conditions:\n\n'
      'The above copyright notice and this permission notice shall be '
      'included in all copies or substantial portions of the '
      'Software.\n\n'
      'THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY '
      'KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE '
      'WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE '
      'AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR '
      'COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER '
      'LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR '
      'OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE '
      'SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.\n\n'
      'NOTE ON BUNDLED DATA: This MIT licence covers the source code '
      'of the package only. The bundled time zone boundary index is '
      'licensed separately under the ODbL (see the boundary data '
      'entry).',
    );
  });
}

/// Licenses / data-sources surface reached only from About
/// (Settings -> About -> Open Source Licenses), deliberately
/// kept off the main More list at Ahmed's request (2026-12-22).
/// Shows the ODbL attribution explicitly (not buried in the license
/// list), with tappable source links. The full open-source license
/// page button is commented out below at Ahmed's request.
/// Reachable without location permission or network.
class LicensesScreen extends StatelessWidget {
  const LicensesScreen({super.key, this.linkOpener});

  /// Test seam for link opening; null uses [openLicenseLink]
  /// (url_launcher) in production.
  final Future<bool> Function(String url)? linkOpener;

  Future<void> _open(BuildContext context, String url) async {
    final opened = await (linkOpener ?? openLicenseLink)(url);
    if (opened || !context.mounted) return;
    // Visible feedback: a dead tap on an attribution link must
    // not look like the link does not exist.
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('open_link_error'.tr())));
  }

  /// Quiet attribution card (التصاريح only, never prominent in
  /// the main UI): title, plain note, verbatim attribution in
  /// small text, source links.
  Widget _attributionCard(
    BuildContext context, {
    required String title,
    required String note,
    required String body,
    required List<(String, String)> links,
  }) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(16.w),
      decoration: BoxDecoration(
        color: AppColor.surfaceContainer,
        borderRadius: BorderRadius.circular(20.r),
        border: Border.all(
          color: AppColor.primaryColor1.withValues(alpha: 0.22),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: AppStyle.semiBold18),
          SizedBox(height: 8.h),
          Text(note, style: AppStyle.regular14.copyWith(height: 1.6)),
          SizedBox(height: 8.h),
          Text(
            body,
            textDirection: ui.TextDirection.ltr,
            style: AppStyle.regular14.copyWith(height: 1.6),
          ),
          SizedBox(height: 8.h),
          Wrap(
            spacing: 8.w,
            children: [
              for (final (label, url) in links)
                TextButton(
                  onPressed: () => _open(context, url),
                  child: Text(label),
                ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    registerDataLicenses();
    return Scaffold(
      backgroundColor: AppColor.surfaceDim,
      appBar: AppBar(
        title: Text('licenses_permits'.tr(), style: AppStyle.semiBold18),
        backgroundColor: AppColor.surfaceDim,
        elevation: 0,
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back_ios_new,
            color: AppColor.primaryColor1,
            size: 20.sp,
          ),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20.w,
          20.w,
          20.w,
          scrollBottomPadding(context, extra: 20),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SettingsHero(
              icon: Icons.description_outlined,
              title: 'licenses_permits'.tr(),
              subtitle: 'data_sources'.tr(),
            ),
            SizedBox(height: 16.h),
            Container(
              width: double.infinity,
              padding: EdgeInsets.all(16.w),
              decoration: BoxDecoration(
                color: AppColor.surfaceContainer,
                borderRadius: BorderRadius.circular(20.r),
                border: Border.all(
                  color: AppColor.primaryColor1.withValues(alpha: 0.22),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'timezone_boundary_data'.tr(),
                    style: AppStyle.semiBold18,
                  ),
                  SizedBox(height: 8.h),
                  // Verbatim attribution, always in its original
                  // wording, in both UI languages.
                  const Text(
                    kTimezoneBoundaryAttribution,
                    textDirection: ui.TextDirection.ltr,
                    style: TextStyle(
                      fontFamily: 'IBMPlexSansArabic',
                      height: 1.6,
                    ),
                  ),
                  SizedBox(height: 8.h),
                  Text(
                    'timezone_boundary_data_note'.tr(),
                    style: AppStyle.regular14.copyWith(height: 1.6),
                  ),
                  SizedBox(height: 8.h),
                  Wrap(
                    spacing: 8.w,
                    children: [
                      TextButton(
                        onPressed: () => _open(
                          context,
                          'https://www.openstreetmap.org/copyright',
                        ),
                        child: const Text('OpenStreetMap'),
                      ),
                      TextButton(
                        onPressed: () => _open(
                          context,
                          'https://opendatacommons.org/licenses/odbl/1-0/',
                        ),
                        child: const Text('ODbL'),
                      ),
                      TextButton(
                        onPressed: () => _open(
                          context,
                          'https://github.com/evansiroky/timezone-boundary-builder',
                        ),
                        child: const Text('Timezone Boundary Builder'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            SizedBox(height: 16.h),
            Container(
              width: double.infinity,
              padding: EdgeInsets.all(16.w),
              decoration: BoxDecoration(
                color: AppColor.surfaceContainer,
                borderRadius: BorderRadius.circular(20.r),
                border: Border.all(
                  color: AppColor.primaryColor1.withValues(alpha: 0.22),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('adhkar_opendua_data'.tr(), style: AppStyle.semiBold18),
                  SizedBox(height: 8.h),
                  // Verbatim attribution, always in its original
                  // wording, in both UI languages.
                  const Text(
                    kOpenDuaAttribution,
                    textDirection: ui.TextDirection.ltr,
                    style: TextStyle(
                      fontFamily: 'IBMPlexSansArabic',
                      height: 1.6,
                    ),
                  ),
                  SizedBox(height: 8.h),
                  Text(
                    'adhkar_opendua_note'.tr(),
                    style: AppStyle.regular14.copyWith(height: 1.6),
                  ),
                  SizedBox(height: 8.h),
                  Wrap(
                    spacing: 8.w,
                    children: [
                      TextButton(
                        onPressed: () =>
                            _open(context, 'https://opendua.org/developers'),
                        child: const Text('OpenDua'),
                      ),
                      TextButton(
                        onPressed: () => _open(
                          context,
                          'https://creativecommons.org/licenses/by/4.0/',
                        ),
                        child: const Text('CC BY 4.0'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            SizedBox(height: 16.h),
            Container(
              width: double.infinity,
              padding: EdgeInsets.all(16.w),
              decoration: BoxDecoration(
                color: AppColor.surfaceContainer,
                borderRadius: BorderRadius.circular(20.r),
                border: Border.all(
                  color: AppColor.primaryColor1.withValues(alpha: 0.22),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('kahf_tanzil_data'.tr(), style: AppStyle.semiBold18),
                  SizedBox(height: 8.h),
                  // Verbatim Tanzil notice, original wording in
                  // both UI languages.
                  const Text(
                    kTanzilAttribution,
                    textDirection: ui.TextDirection.ltr,
                    style: TextStyle(
                      fontFamily: 'IBMPlexSansArabic',
                      height: 1.6,
                    ),
                  ),
                  SizedBox(height: 8.h),
                  Text(
                    'kahf_tanzil_note'.tr(),
                    style: AppStyle.regular14.copyWith(height: 1.6),
                  ),
                  SizedBox(height: 8.h),
                  Wrap(
                    spacing: 8.w,
                    children: [
                      TextButton(
                        onPressed: () => _open(context, 'https://tanzil.net'),
                        child: const Text('Tanzil'),
                      ),
                      TextButton(
                        onPressed: () => _open(
                          context,
                          'https://creativecommons.org/licenses/by/3.0/',
                        ),
                        child: const Text('CC BY 3.0'),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            SizedBox(height: 16.h),
            _attributionCard(
              context,
              title: 'adhan_recordings_data'.tr(),
              note: 'adhan_recordings_note'.tr(),
              body: [
                for (final v in kAdhanVoices) '${v.nameEn}: ${v.attribution}',
              ].join('\n\n'),
              links: const [
                ('Wikimedia Commons', 'https://commons.wikimedia.org'),
                ('CC BY 3.0', 'https://creativecommons.org/licenses/by/3.0/'),
                (
                  'CC BY-SA 4.0',
                  'https://creativecommons.org/licenses/by-sa/4.0/',
                ),
                (
                  'CC0 1.0',
                  'https://creativecommons.org/publicdomain/zero/1.0/',
                ),
              ],
            ),
            SizedBox(height: 16.h),
            _attributionCard(
              context,
              title: 'mp3quran_data'.tr(),
              note: 'mp3quran_note'.tr(),
              body: kMp3QuranAttribution,
              links: const [
                ('MP3Quran', 'https://www.mp3quran.net'),
                ('MP3Quran rights', 'https://www.mp3quran.net/eng/privacy'),
              ],
            ),
            SizedBox(height: 16.h),
            _attributionCard(
              context,
              title: 'amiri_font_data'.tr(),
              note: 'amiri_font_note'.tr(),
              body: kAmiriQuranAttribution,
              links: const [
                ('Amiri Quran', 'https://github.com/aliftype/amiri'),
                ('SIL OFL 1.1', 'https://openfontlicense.org/'),
              ],
            ),
            // Commented out at Ahmed's request (2026-12-22): the
            // "open source licenses" button that opened Flutter's
            // showLicensePage. Kept as a comment, not deleted, so
            // it can be restored by uncommenting this block.
            // SizedBox(height: 16.h),
            // SizedBox(
            // width: double.infinity,
            // child: OutlinedButton.icon(
            // style: OutlinedButton.styleFrom(
            // foregroundColor: AppColor.primaryColor1,
            // side: const BorderSide(color: AppColor.primaryColor1),
            // padding: EdgeInsets.symmetric(vertical: 14.h),
            // ),
            // onPressed: () => showLicensePage(
            // context: context,
            // applicationName: 'app_title'.tr(),
            // ),
            // icon: const Icon(Icons.description_outlined),
            // label: Text(
            // 'open_source_licenses'.tr(),
            // style: const TextStyle(fontFamily: 'IBMPlexSansArabic'),
            // ),
            // ),
            // ),
          ],
        ),
      ),
    );
  }
}
