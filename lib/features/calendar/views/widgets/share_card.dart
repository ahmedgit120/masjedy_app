import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/calendar/share_export.dart';

/// Share image keeps the approved dark navy/gold design regardless
/// of the in-app theme.
class _ShareColor {
  static const primaryColor1 = Color(0xFFD4AF52);
  static const onSurface = Color(0xFFE4E0D6);
  static const onSurfaceVariant = Color(0xFFC0BAA8);
  static const badgeGold = Color(0xFFDFC87C);
  static const surfaceDim = Color(0xFF0B1528);
  static const surfaceContainer = Color(0xFF162040);
  static const outlineVariant = Color(0xFF3A3D4A);
  static const textSecondary = Color(0xFF9AA4B8);
  static const onPrimary = Color(0xFF3C2F00);
}

/// Plain-string content for a share image. Built by the calendar
/// screen from already-localised labels; contains no coordinates and,
/// when the user hides it, no place name either.
class ShareCardData {
  final String title;
  final List<String> subtitleLines;
  final String? locationLine;

  /// Calculation-method line, kept as its OWN field because method
  /// names reveal the country (Egyptian General Authority, Algeria,
  /// Diyanet Turkiye...). Hiding the place must hide this too —
  /// structurally, never by filtering subtitle text.
  final String? methodLine;
  final List<String>? headerRow;
  final List<List<String>> rows;
  final int? highlightRow;

  /// Row indexes that fall on a Friday; drawn with a gold wash and
  /// frame so the shared image/PDF matches the in-app month table.
  final Set<int> fridayRows;
  final List<String> footerLines;
  final bool isMonth;

  const ShareCardData({
    required this.title,
    this.subtitleLines = const [],
    this.locationLine,
    this.methodLine,
    this.headerRow,
    required this.rows,
    this.highlightRow,
    this.fridayRows = const {},
    this.footerLines = const [],
    this.isMonth = false,
  });

  /// True when the card carries anything that identifies the place:
  /// a place name OR a calculation method. The hide switch must be
  /// offered whenever this is true — including GPS month shares,
  /// which have no place name but do have a method.
  bool get hasIdentifyingInfo => locationLine != null || methodLine != null;

  /// Place name AND method removed. Subtitles (dates, Umm al-Qura)
  /// and footer stay; the timezone never enters share data at all.
  ShareCardData withoutLocation() => ShareCardData(
    title: title,
    subtitleLines: subtitleLines,
    headerRow: headerRow,
    rows: rows,
    highlightRow: highlightRow,
    fridayRows: fridayRows,
    footerLines: footerLines,
    isMonth: isMonth,
  );
}

/// Dedicated share widget: what is captured to PNG (and embedded in
/// the PDF) is exactly this card, so Arabic RTL shaping and the app
/// font are rendered by Flutter itself.
class ShareCard extends StatelessWidget {
  final ShareCardData data;
  final bool arabic;

  const ShareCard({super.key, required this.data, required this.arabic});

  @override
  Widget build(BuildContext context) {
    if (data.isMonth) return _monthCard();
    final width = 380.0;
    return Directionality(
      textDirection: arabic ? ui.TextDirection.rtl : ui.TextDirection.ltr,
      child: Container(
        width: width,
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
        decoration: BoxDecoration(
          color: _ShareColor.surfaceDim,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: _ShareColor.primaryColor1.withValues(alpha: 0.45),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'app_title'.tr(),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'IBMPlexSansArabic',
                color: _ShareColor.primaryColor1,
                fontSize: 26,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              data.title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'IBMPlexSansArabic',
                color: _ShareColor.onSurface,
                fontSize: 19,
                fontWeight: FontWeight.w700,
                height: 1.35,
              ),
            ),
            for (final line in data.subtitleLines) ...[
              const SizedBox(height: 2),
              Text(
                line,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: 'IBMPlexSansArabic',
                  color: _ShareColor.onSurfaceVariant,
                  fontSize: 14,
                  height: 1.35,
                ),
              ),
            ],
            if (data.locationLine != null) ...[
              const SizedBox(height: 2),
              Text(
                data.locationLine!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: 'IBMPlexSansArabic',
                  color: _ShareColor.badgeGold,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (data.methodLine != null) ...[
              const SizedBox(height: 2),
              Text(
                data.methodLine!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: 'IBMPlexSansArabic',
                  color: _ShareColor.onSurfaceVariant,
                  fontSize: 13,
                  height: 1.35,
                ),
              ),
            ],
            if (data.rows.isNotEmpty) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: _ShareColor.surfaceContainer,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  children: [
                    if (data.headerRow != null)
                      _row(data.headerRow!, header: true),
                    for (var i = 0; i < data.rows.length; i++)
                      _row(
                        data.rows[i],
                        highlighted: i == data.highlightRow,
                        dayCard: !data.isMonth,
                      ),
                  ],
                ),
              ),
            ],
            if (data.footerLines.isNotEmpty) _footer(fontSize: 12.5),
          ],
        ),
      ),
    );
  }

  /// Elegant single-line sign-off under a thin gold rule.
  Widget _footer({required double fontSize}) {
    return Column(
      children: [
        const SizedBox(height: 14),
        Container(
          height: 1,
          margin: const EdgeInsets.symmetric(horizontal: 36),
          color: _ShareColor.primaryColor1.withValues(alpha: 0.45),
        ),
        const SizedBox(height: 10),
        for (final line in data.footerLines)
          Text(
            line,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'IBMPlexSansArabic',
              color: _ShareColor.primaryColor1,
              fontSize: fontSize,
              fontWeight: FontWeight.w600,
              height: 1.4,
            ),
          ),
      ],
    );
  }

  /// Month card at exact A4 portrait ratio (595x842 logical points)
  /// so the shared image is a full-page poster and the PDF embeds it
  /// edge to edge: the table stretches to fill the page, rows share
  /// the remaining height equally, and type stays large and legible.
  Widget _monthCard() {
    return Directionality(
      textDirection: arabic ? ui.TextDirection.rtl : ui.TextDirection.ltr,
      child: Container(
        width: 595,
        height: 842,
        color: _ShareColor.surfaceDim,
        padding: const EdgeInsets.all(20),
        child: Container(
          padding: const EdgeInsets.fromLTRB(24, 26, 24, 20),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: _ShareColor.primaryColor1.withValues(alpha: 0.5),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'app_title'.tr(),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: 'IBMPlexSansArabic',
                  color: _ShareColor.primaryColor1,
                  fontSize: 32,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                data.title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: 'IBMPlexSansArabic',
                  color: _ShareColor.onSurface,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  height: 1.35,
                ),
              ),
              for (final line in data.subtitleLines) ...[
                const SizedBox(height: 3),
                Text(
                  line,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: 'IBMPlexSansArabic',
                    color: _ShareColor.onSurfaceVariant,
                    fontSize: 14.5,
                    height: 1.35,
                  ),
                ),
              ],
              if (data.locationLine != null) ...[
                const SizedBox(height: 3),
                Text(
                  data.locationLine!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: 'IBMPlexSansArabic',
                    color: _ShareColor.badgeGold,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              if (data.methodLine != null) ...[
                const SizedBox(height: 3),
                Text(
                  data.methodLine!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: 'IBMPlexSansArabic',
                    color: _ShareColor.onSurfaceVariant,
                    fontSize: 14,
                    height: 1.35,
                  ),
                ),
              ],
              const SizedBox(height: 18),
              Expanded(
                child: Container(
                  // Generous balanced inner margins so the last
                  // column (Isha in RTL) sits well clear of the
                  // left edge in the shared image and PDF.
                  padding: const EdgeInsets.symmetric(horizontal: 26),
                  decoration: BoxDecoration(
                    color: _ShareColor.surfaceContainer,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    children: [
                      if (data.headerRow != null)
                        _row(data.headerRow!, header: true, fontSize: 16),
                      for (var i = 0; i < data.rows.length; i++)
                        Expanded(
                          child: _row(
                            data.rows[i],
                            // No today marker in shared output:
                            // only Fridays are distinguished.
                            friday: data.fridayRows.contains(i),
                            // 13 (not 14): at 14 the line box filled
                            // the whole row height, leaving the
                            // descender tail of «م» on the Friday
                            // frame's bottom rule; 13 leaves clear
                            // air above and below the glyphs.
                            fontSize: 13,
                            fillHeight: true,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (data.footerLines.isNotEmpty) _footer(fontSize: 15),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(
    List<String> cells, {
    bool header = false,
    bool highlighted = false,
    bool friday = false,
    bool dayCard = false,
    double? fontSize,
    bool fillHeight = false,
  }) {
    final isTable = !dayCard;
    // Friday: gold wash + a CLOSED gold frame (top/bottom rules, a
    // leading stripe, and an end rule on the last column's side —
    // Isha in RTL — so the row never looks open at that edge),
    // matching the in-app month table. Today keeps the stronger
    // wash so a Friday that is also today shows both cues.
    final fridayRule = BorderSide(
      color: _ShareColor.primaryColor1.withValues(alpha: 0.75),
      width: 1.1,
    );
    return Container(
      key: friday ? const ValueKey('share-friday-row') : null,
      decoration: BoxDecoration(
        color: highlighted
            ? _ShareColor.primaryColor1.withValues(alpha: friday ? 0.22 : 0.16)
            : friday
            ? _ShareColor.primaryColor1.withValues(alpha: 0.13)
            : Colors.transparent,
        borderRadius: highlighted && !friday ? BorderRadius.circular(8) : null,
        border: !isTable
            ? null
            : friday
            ? BorderDirectional(
                start: BorderSide(
                  color: _ShareColor.primaryColor1.withValues(alpha: 0.9),
                  width: 3.5,
                ),
                // Close the frame on the last column's side (Isha
                // in RTL) — Ahmed: «اقفل الصف».
                end: fridayRule,
                top: fridayRule,
                bottom: fridayRule,
              )
            : Border(
                bottom: BorderSide(
                  color: header
                      ? _ShareColor.primaryColor1.withValues(alpha: 0.55)
                      : _ShareColor.outlineVariant.withValues(alpha: 0.42),
                  width: header ? 1.2 : 0.7,
                ),
              ),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < cells.length; i++)
              Expanded(
                // Month table: the day column carries weekday +
                // number («الخميس 1»), so it gets extra flex;
                // FittedBox still scales down rather than clipping.
                flex: dayCard ? (i == 0 ? 2 : 1) : (i == 0 ? 17 : 10),
                child: Container(
                  // Month rows: nudge the text up a touch — the
                  // Arabic glyphs sit low in their line box, so a
                  // dead-centre box left the tail of «م» touching
                  // the Friday frame's bottom rule.
                  alignment: dayCard && i == 0
                      ? AlignmentDirectional.centerStart
                      : fillHeight
                      ? const Alignment(0, -0.45)
                      : Alignment.center,
                  padding: EdgeInsets.symmetric(
                    horizontal: isTable ? (i == 0 ? 6 : 3) : 0,
                    vertical: fillHeight
                        ? 0
                        : (dayCard ? 7 : (header ? 10 : 5.5)),
                  ),
                  decoration: isTable && i > 0
                      ? BoxDecoration(
                          border: BorderDirectional(
                            start: BorderSide(
                              color: _ShareColor.outlineVariant.withValues(
                                alpha: header ? 0.55 : 0.38,
                              ),
                              width: 0.7,
                            ),
                          ),
                        )
                      : null,
                  // Scale down rather than clip: every column
                  // stays whole at any card width. Month rows are
                  // also lifted 2pt: this font's Arabic glyphs sit
                  // low in the line box, so without the lift the
                  // tail of «م» rests on the Friday frame's bottom
                  // rule even when the box itself is centred.
                  child: Transform.translate(
                    offset: fillHeight ? const Offset(0, -2) : Offset.zero,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        cells[i],
                        softWrap: false,
                        textAlign: dayCard && i == 0
                            ? TextAlign.start
                            : TextAlign.center,
                        // Forced strut with a full Arabic line box:
                        // the glyphs (including the descender tail
                        // of «م») sit vertically centred inside the
                        // row instead of hanging below a tight 1.05
                        // line box and crossing the Friday frame's
                        // bottom rule. FittedBox scales down a hair
                        // if the line box exceeds the row height.
                        strutStyle: fillHeight
                            ? StrutStyle(
                                fontFamily: 'IBMPlexSansArabic',
                                fontSize: fontSize ?? 12.5,
                                height: 1.35,
                                forceStrutHeight: true,
                              )
                            : null,
                        style: TextStyle(
                          fontFamily: 'IBMPlexSansArabic',
                          height: fillHeight ? 1.35 : null,
                          fontSize: fontSize ?? (dayCard ? 16 : 12.5),
                          fontWeight:
                              header ||
                                  highlighted ||
                                  friday ||
                                  (dayCard && i == 1)
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: header || (friday && i == 0)
                              ? _ShareColor.primaryColor1
                              : _ShareColor.onSurface,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Persisted share-location choice. The safe default is HIDDEN: a
/// first-time user never broadcasts their place name by accident,
/// and whatever they choose is remembered for the next share.
/// Cleared by delete-my-data (SharedPreferences wipe).
class ShareLocationPreference {
  ShareLocationPreference._();

  static const prefsKey = 'share_hide_location';

  static Future<bool> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(prefsKey) ?? true;
    } catch (_) {
      return true;
    }
  }

  static Future<void> save(bool hide) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(prefsKey, hide);
  }
}

/// Preview-before-share dialog: shows exactly what will be sent, lets
/// the user hide the place name, then shares PNG or PDF offline.
Future<void> showSharePreview(
  BuildContext context, {
  required ShareCardData data,
  required bool arabic,
  required String pngName,
  required String pdfName,
}) {
  return showDialog<void>(
    context: context,
    // Darker, fully opaque sheet: the preview must read as a solid
    // card over a dimmed screen, never translucent.
    barrierColor: Colors.black.withValues(alpha: 0.78),
    builder: (_) => _SharePreviewDialog(
      data: data,
      arabic: arabic,
      pngName: pngName,
      pdfName: pdfName,
    ),
  );
}

class _SharePreviewDialog extends StatefulWidget {
  final ShareCardData data;
  final bool arabic;
  final String pngName;
  final String pdfName;

  const _SharePreviewDialog({
    required this.data,
    required this.arabic,
    required this.pngName,
    required this.pdfName,
  });

  @override
  State<_SharePreviewDialog> createState() => _SharePreviewDialogState();
}

class _SharePreviewDialogState extends State<_SharePreviewDialog> {
  final _boundaryKey = GlobalKey();
  // Safe default until the remembered choice loads: hidden.
  bool _hideLocation = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    ShareLocationPreference.load().then((hide) {
      if (mounted && !_busy) setState(() => _hideLocation = hide);
    });
  }

  Future<void> _share({required bool pdf, required BuildContext btn}) async {
    if (_busy) return;
    final origin = ShareExport.originOf(btn);
    setState(() => _busy = true);
    try {
      final png = await ShareExport.capturePng(_boundaryKey);
      if (pdf) {
        final bytes = await ShareExport.buildPdfFromPng(png);
        await ShareExport.sharePdf(
          bytes,
          fileName: widget.pdfName,
          sharePositionOrigin: origin,
        );
      } else {
        await ShareExport.sharePng(
          png,
          fileName: widget.pngName,
          sharePositionOrigin: origin,
        );
      }
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('share_failed'.tr())));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _hideLocation ? widget.data.withoutLocation() : widget.data;
    final maxPreviewHeight = MediaQuery.sizeOf(context).height * 0.52;
    return AlertDialog(
      backgroundColor: _ShareColor.surfaceDim,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      title: Text(
        'share_preview'.tr(),
        style: const TextStyle(
          fontFamily: 'IBMPlexSansArabic',
          color: _ShareColor.onSurface,
          fontWeight: FontWeight.w700,
        ),
      ),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxPreviewHeight),
                child: FittedBox(
                  fit: BoxFit.contain,
                  child: RepaintBoundary(
                    key: _boundaryKey,
                    child: ShareCard(data: data, arabic: widget.arabic),
                  ),
                ),
              ),
              if (widget.data.hasIdentifyingInfo)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    'hide_location_and_method_in_share'.tr(),
                    style: const TextStyle(
                      fontFamily: 'IBMPlexSansArabic',
                      color: _ShareColor.onSurface,
                      fontSize: 14,
                    ),
                  ),
                  value: _hideLocation,
                  // Thumb must contrast the gold track, not match it.
                  activeThumbColor: _ShareColor.onPrimary,
                  activeTrackColor: _ShareColor.primaryColor1,
                  // Locked while a share is in flight: the captured
                  // image must match what the preview showed.
                  onChanged: _busy
                      ? null
                      : (v) {
                          setState(() => _hideLocation = v);
                          ShareLocationPreference.save(v);
                        },
                ),
              // Honest limit of hiding the name: the times themselves
              // narrow down the area. Shown whether or not the name
              // is currently hidden, so the choice is informed.
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  'share_location_privacy_note'.tr(),
                  style: const TextStyle(
                    fontFamily: 'IBMPlexSansArabic',
                    color: _ShareColor.textSecondary,
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      actions: [
        Row(
          children: [
            TextButton(
              onPressed: _busy ? null : () => Navigator.of(context).pop(),
              child: Text('cancel'.tr()),
            ),
            const Spacer(),
            Builder(
              builder: (btn) => OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: _ShareColor.primaryColor1,
                  side: const BorderSide(color: _ShareColor.primaryColor1),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                onPressed: _busy ? null : () => _share(pdf: true, btn: btn),
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                label: const Text('PDF'),
              ),
            ),
            const SizedBox(width: 8),
            Builder(
              builder: (btn) => ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _ShareColor.primaryColor1,
                  foregroundColor: _ShareColor.onPrimary,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                onPressed: _busy ? null : () => _share(pdf: false, btn: btn),
                icon: const Icon(Icons.image_outlined, size: 18),
                label: Text('share_as_image'.tr()),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
