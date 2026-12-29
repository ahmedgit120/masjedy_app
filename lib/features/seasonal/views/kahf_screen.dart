import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:mosques_app/core/widgets/bottom_clearance.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_style.dart';
import '../kahf_repository.dart';
import 'seasonal_widgets.dart';

/// Surah Al-Kahf reader: 110 verses, Tanzil Uthmani v1.1 verbatim
/// (CC BY 3.0), fully offline. Verse numbers are UI chrome beside
/// the text, never inserted into it. Last-read verse and font
/// scale persist on-device only.
class KahfScreen extends StatefulWidget {
  const KahfScreen({
    super.key,
    this.verses,
    this.repository,
    this.initialLastVerse,
  });

  /// Test seams.
  final List<KahfVerse>? verses;
  final KahfRepository? repository;
  final int? initialLastVerse;

  @override
  State<KahfScreen> createState() => _KahfScreenState();
}

class _KahfScreenState extends State<KahfScreen> {
  List<KahfVerse>? _verses;
  bool _failed = false;
  int? _lastVerse;
  double _fontScale = 1.0;
  final _scrollController = ScrollController();
  final _verseKeys = <int, GlobalKey>{};

  @override
  void initState() {
    super.initState();
    _verses = widget.verses;
    if (_verses == null) {
      (widget.repository ?? KahfRepository())
          .load()
          .then((v) {
            if (mounted) setState(() => _verses = v);
          })
          .catchError((_) {
            if (mounted) setState(() => _failed = true);
          });
    }
    _lastVerse = widget.initialLastVerse;
    if (_lastVerse == null) {
      KahfPreferences.loadLastVerse().then((v) {
        if (mounted) setState(() => _lastVerse = v);
      });
    }
    KahfPreferences.loadFontScale().then((s) {
      if (mounted) setState(() => _fontScale = s);
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _setFontScale(double scale) {
    final clamped = scale.clamp(0.8, 1.6);
    setState(() => _fontScale = clamped);
    KahfPreferences.saveFontScale(clamped);
  }

  void _markRead(int verse) {
    setState(() => _lastVerse = verse);
    KahfPreferences.saveLastVerse(verse);
  }

  void _scrollToLast() {
    final ctx = _verseKeys[_lastVerse]?.currentContext;
    // All verse cards are built eagerly (see _body), so this
    // context exists even for verse 110; with a lazy builder the
    // continue button silently did nothing for far verses.
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 400),
        alignment: 0.05,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return SeasonalScaffold(
      title: 'kahf'.tr(),
      actions: [
        IconButton(
          tooltip: 'kahf_font_smaller'.tr(),
          icon: Icon(Icons.text_decrease, color: AppColor.primaryColor1),
          onPressed: () => _setFontScale(_fontScale - 0.1),
        ),
        IconButton(
          tooltip: 'kahf_font_larger'.tr(),
          icon: Icon(Icons.text_increase, color: AppColor.primaryColor1),
          onPressed: () => _setFontScale(_fontScale + 0.1),
        ),
      ],
      body: _body(),
    );
  }

  Widget _body() {
    if (_failed) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(24.w),
          child: Text(
            'kahf_load_error'.tr(),
            textAlign: TextAlign.center,
            style: AppStyle.regular16,
          ),
        ),
      );
    }
    final verses = _verses;
    if (verses == null) {
      return Center(
        child: CircularProgressIndicator(color: AppColor.primaryColor1),
      );
    }
    // SingleChildScrollView + Column, not ListView(.builder):
    // a ListView only builds near-viewport children, so a far
    // verse's key has no context and "continue from verse N"
    // silently did nothing. 110 short cards are cheap to build
    // eagerly, and every verse key then exists for scrolling.
    return SingleChildScrollView(
      controller: _scrollController,
      padding: EdgeInsets.fromLTRB(
        16.w,
        12.h,
        16.w,
        scrollBottomPadding(context),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(),
          for (final verse in verses) _verseCard(verse),
          _attribution(),
        ],
      ),
    );
  }

  Widget _header() {
    return Padding(
      padding: EdgeInsets.only(bottom: 12.h),
      child: SeasonalCard(
        highlighted: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('kahf'.tr(), style: AppStyle.bold20),
            SizedBox(height: 4.h),
            Text('kahf_subtitle'.tr(), style: AppStyle.regular14),
            if (_lastVerse != null && _lastVerse! > 1) ...[
              SizedBox(height: 10.h),
              OutlinedButton.icon(
                onPressed: _scrollToLast,
                icon: const Icon(Icons.bookmark_outline),
                label: Text(
                  'kahf_continue'.tr(namedArgs: {'number': '$_lastVerse'}),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColor.primaryColor1,
                  side: BorderSide(color: AppColor.primaryColor1),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _verseCard(KahfVerse verse) {
    final key = _verseKeys.putIfAbsent(verse.number, GlobalKey.new);
    final isLast = verse.number == _lastVerse;
    return Padding(
      key: key,
      padding: EdgeInsets.only(bottom: 10.h),
      child: SeasonalCard(
        highlighted: isLast,
        child: InkWell(
          // Tap marks the verse as last-read (bookmark), so the
          // reader can resume next Friday.
          onTap: () => _markRead(verse.number),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 10.w,
                      vertical: 4.h,
                    ),
                    decoration: BoxDecoration(
                      color: AppColor.primaryContainer.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(999.r),
                    ),
                    child: Text(
                      '${verse.number}',
                      style: AppStyle.semiBold14.copyWith(
                        color: AppColor.badgeGold,
                      ),
                    ),
                  ),
                  if (isLast) ...[
                    SizedBox(width: 8.w),
                    Icon(
                      Icons.bookmark,
                      size: 16.sp,
                      color: AppColor.primaryColor1,
                    ),
                  ],
                ],
              ),
              SizedBox(height: 10.h),
              // Verbatim Tanzil text, RTL, never edited in code.
              Text(
                verse.text,
                textDirection: ui.TextDirection.rtl,
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontFamily: 'IBMPlexSansArabic',
                  fontSize: 22.sp * _fontScale,
                  height: 2.0,
                  color: AppColor.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _attribution() {
    return Padding(
      padding: EdgeInsets.only(top: 8.h),
      child: SeasonalCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('kahf_source'.tr(), style: AppStyle.semiBold16),
            SizedBox(height: 8.h),
            Text(
              kTanzilAttribution,
              textDirection: ui.TextDirection.ltr,
              style: TextStyle(
                fontFamily: 'IBMPlexSansArabic',
                fontSize: 13,
                height: 1.6,
                color: AppColor.onSurfaceVariant,
              ),
            ),
            SizedBox(height: 8.h),
            Wrap(
              spacing: 8.w,
              children: [
                TextButton(
                  onPressed: () => launchUrl(
                    Uri.parse('https://tanzil.net'),
                    mode: LaunchMode.externalApplication,
                  ),
                  child: const Text('tanzil.net'),
                ),
                TextButton(
                  onPressed: () => launchUrl(
                    Uri.parse('https://creativecommons.org/licenses/by/3.0/'),
                    mode: LaunchMode.externalApplication,
                  ),
                  child: const Text('CC BY 3.0'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
