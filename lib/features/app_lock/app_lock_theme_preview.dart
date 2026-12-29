import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// Preview of a lock-screen theme, drawn like Ahmed's reference
/// images (2026-12-26: "make it look like what I sent"): deep-teal
/// gradient, Masjedy header, big prayer name, time left, a rich
/// body per theme (du'a, tasbih circle, today's prayers, mosque
/// lines, horizon silhouette, classic progress) plus the three
/// approved designs (Mihrab, Midnight, Andalus).
///
/// This ONE widget is both the picker preview ([compact]) and the
/// actual rich lock screen inside Masjedy on BOTH platforms
/// (Ahmed, 2026-12-27: the actual screen must match the preview).
/// Over a locked app, Android shows the Midnight shield overlay
/// and iOS Apple's template shield (logo/title/subtitle/
/// Enter/Close only — no theme artwork is possible there);
/// «دخول / Enter» then opens Masjedy on this exact design.
/// Emergency open is plain red TEXT with an on-press handler,
/// not a button like the two above it (Ahmed, 2026-12-26),
/// clear at the bottom with spacing, on EVERY theme.
///
/// The tasbih theme counts 3 of each dhikr only (Ahmed).
class AppLockThemePreview extends StatelessWidget {
  const AppLockThemePreview({
    super.key,
    required this.theme,
    this.prayer = 'asr',
    this.remaining = '12:34',
    // Real display times from the caller. Empty means unknown
    // ('--:--' is shown) — never invent sample times on the real
    // lock screen (QA-C10). Only the compact picker thumbnail
    // falls back to sample times, where it is clearly a preview.
    this.prayerTimes = const {},
    this.progress,
    this.compact = false,
    this.onPrayed,
    this.onRemindLater,
    this.onEmergency,
  });

  final String theme;
  final String prayer;
  final String remaining;
  final Map<String, String> prayerTimes;

  /// Elapsed fraction of the lock window (0..1) for progress
  /// bars/rings. Null in picker previews.
  final double? progress;
  final bool compact;

  static const _sampleTimes = {
    'fajr': '05:15',
    'dhuhr': '11:48',
    'asr': '14:38',
    'maghrib': '16:56',
    'isha': '18:19',
  };

  Map<String, String> get _times =>
      prayerTimes.isNotEmpty || !compact ? prayerTimes : _sampleTimes;

  String _timeOf(String name) => _times[name] ?? '--:--';

  /// The prayer after the locking one (wraps Isha -> Fajr).
  /// Previously hard-coded to Maghrib (QA-C10).
  String get _nextPrayer {
    const order = ['fajr', 'dhuhr', 'asr', 'maghrib', 'isha'];
    final index = order.indexOf(prayer);
    return order[(index + 1) % order.length];
  }

  double get _progressValue =>
      (progress ?? (compact ? .18 : 0)).clamp(0.0, 1.0);

  /// Optional actions so this same design is the actual in-app
  /// lock screen (the FivePrayer model: the rich screen lives
  /// inside the app; iOS's shield over other apps is Apple's
  /// restricted version of it). Null in picker previews.
  final VoidCallback? onPrayed;
  final VoidCallback? onRemindLater;
  final VoidCallback? onEmergency;

  static const _tealTop = Color(0xFF0E3540);
  static const _tealBottom = Color(0xFF06181F);
  static const _accent = Color(0xFF15917B);
  static const _mint = Color(0xFF8FE3D4);
  static const _gold = Color(0xFFD9A441);
  static const _red = Color(0xFFE05252);
  static const _cream = Color(0xFFF7EFD8);
  static const _ink = Color(0xFF123A4A);

  bool get _andalus => theme == 'andalus';
  Color get _fg => _andalus ? _ink : Colors.white;
  Color get _muted => _andalus ? _ink.withValues(alpha: .65) : _mint;

  BoxDecoration get _background {
    if (_andalus) return const BoxDecoration(color: _cream);
    if (theme == 'classic' || theme == 'midnight') {
      return const BoxDecoration(color: Colors.black);
    }
    if (theme == 'mihrab') {
      return const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF0A2440), Color(0xFF050F1D)],
        ),
      );
    }
    return const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [_tealTop, _tealBottom],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: compact
          ? const BorderRadius.vertical(top: Radius.circular(15))
          : BorderRadius.zero,
      child: Container(
        decoration: _background,
        // Compact picker thumbnails keep the fixed 390x840 design
        // scaled to fit. The real lock screen must not: a fixed
        // FittedBox silently cancels the user's text size and can
        // push the emergency text off small/landscape screens
        // (QA-C11/C21), so it uses a responsive column with a
        // scrollable body and the actions pinned at the bottom.
        child: compact ? _compactDesign() : _fullDesign(context),
      ),
    );
  }

  Widget _compactDesign() => FittedBox(
    fit: BoxFit.contain,
    child: SizedBox(
      width: 390,
      height: 840,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(28, 48, 28, 32),
        child: DefaultTextStyle(
          style: TextStyle(
            fontFamily: 'IBMPlexSansArabic',
            decoration: TextDecoration.none,
            color: _fg,
          ),
          child: Column(
            children: [
              ..._header(),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  // Fixed design width: progress bars and
                  // Expanded rows need bounded width inside a
                  // scale-down FittedBox.
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: SizedBox(width: 334, child: _body()),
                  ),
                ),
              ),
              ..._actions(),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _fullDesign(BuildContext context) {
    // Short screens (landscape phones) get a compressed header
    // and actions so the pinned emergency text stays on-screen
    // even at 2x text scale (QA-C11); the body scrolls.
    final short = MediaQuery.sizeOf(context).height < 520;
    return SafeArea(
      child: Padding(
        // Same insets as the compact preview design (28/48/28/32)
        // so the actual screen matches the picker preview the
        // user chose, on top of the device safe area
        // (parity fix 2026-12-29: was 24/20, body top-aligned
        // with a void above the actions).
        padding: EdgeInsets.fromLTRB(28, short ? 10 : 48, 28, short ? 8 : 32),
        child: DefaultTextStyle(
          style: TextStyle(
            fontFamily: 'IBMPlexSansArabic',
            decoration: TextDecoration.none,
            color: _fg,
          ),
          child: Column(
            children: [
              ..._header(short: short),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) => SingleChildScrollView(
                    padding: EdgeInsets.symmetric(vertical: short ? 6 : 14),
                    child: ConstrainedBox(
                      // At least the viewport height so the body
                      // sits CENTRED in the free space exactly
                      // like the compact preview's Expanded;
                      // taller content (large text) grows past
                      // it and scrolls instead of clipping.
                      constraints: BoxConstraints(
                        minHeight: (constraints.maxHeight - (short ? 12 : 28))
                            .clamp(0.0, double.infinity),
                      ),
                      child: Center(
                        // Body artwork has a fixed design width;
                        // scale down only when the screen is
                        // narrower.
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: SizedBox(width: 334, child: _body()),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              ..._actions(short: short),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _header({bool short = false}) => [
    Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.mosque_rounded, color: _accent, size: short ? 22 : 30),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            'Masjedy',
            style: TextStyle(
              color: _fg,
              fontSize: short ? 16 : 21,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    ),
    SizedBox(height: short ? 2 : 26),
    if (!short)
      Text(
        'app_lock_time_to_pray'.tr(),
        textAlign: TextAlign.center,
        style: TextStyle(color: _muted, fontSize: 16),
      ),
    const SizedBox(height: 4),
    FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        // Test locks carry the neutral 'test' prayer id; show its
        // localized label, never the raw id (parity fix 2026-12-29).
        prayer == 'test' ? 'app_lock_test_prayer'.tr() : prayer.tr(),
        textAlign: TextAlign.center,
        style: TextStyle(
          color: _fg,
          fontSize: short ? 26 : 56,
          fontWeight: FontWeight.w800,
          height: 1.15,
        ),
      ),
    ),
    FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        'app_lock_unlocks_in'.tr(namedArgs: {'time': remaining}),
        textAlign: TextAlign.center,
        style: TextStyle(color: _muted, fontSize: short ? 13 : 17),
      ),
    ),
  ];

  List<Widget> _actions({bool short = false}) => [
    _button(
      'app_lock_prayed'.tr(),
      theme == 'mihrab'
          ? _gold
          : theme == 'midnight'
          ? Colors.white
          : _accent,
      theme == 'mihrab' || theme == 'midnight' ? Colors.black : Colors.white,
      onTap: onPrayed,
      short: short,
    ),
    SizedBox(height: short ? 8 : 12),
    _button(
      'app_lock_remind_later'.tr(),
      _andalus ? const Color(0xFFE7DCC0) : const Color(0xFF123A42),
      _andalus ? _ink : _mint,
      onTap: onRemindLater,
      short: short,
    ),
    SizedBox(height: short ? 8 : 18),
    // Emergency open on EVERY theme: plain red TEXT with
    // on-press, NOT a button like the two above it (Ahmed,
    // 2026-12-26). No background, no border; padding only
    // widens the tap target. Pinned below the scrollable body
    // so it stays reachable in landscape / large text (QA-C11).
    Semantics(
      button: true,
      label: 'app_lock_emergency'.tr(),
      child: GestureDetector(
        key: const ValueKey('app-lock-emergency-text'),
        behavior: HitTestBehavior.opaque,
        onTap: onEmergency,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 24,
            vertical: short ? 2 : 10,
          ),
          child: Text(
            'app_lock_emergency'.tr(),
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: _red,
              fontSize: 17,
              fontWeight: FontWeight.w800,
              fontFamily: 'IBMPlexSansArabic',
              decoration: TextDecoration.none,
            ),
          ),
        ),
      ),
    ),
  ];

  Widget _body() => switch (theme) {
    'lines' => _linesBody(),
    'horizon' => _horizonBody(),
    'dua' => _duaBody(),
    'tasbih' => _tasbihBody(),
    'today' => _todayBody(),
    'mihrab' => _mihrabBody(),
    'midnight' => _midnightBody(),
    'andalus' => _andalusBody(),
    _ => _classicBody(), // classic + unknown fallback
  };

  Widget _progress({bool thick = false}) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: LinearProgressIndicator(
            value: _progressValue,
            minHeight: thick ? 10 : 5,
            backgroundColor: _andalus
                ? const Color(0xFFE0D3AC)
                : Colors.white.withValues(alpha: .85),
            valueColor: const AlwaysStoppedAnimation(_gold),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              _timeOf(prayer),
              style: TextStyle(color: _muted, fontSize: 14),
            ),
            Text(
              _timeOf(_nextPrayer),
              style: TextStyle(color: _muted, fontSize: 14),
            ),
          ],
        ),
      ],
    );
  }

  Widget _classicBody() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      // Ahmed: no stray cloud/circle — mosque icon.
      const Icon(Icons.mosque_rounded, color: _gold, size: 76),
      const SizedBox(height: 36),
      _progress(thick: true),
    ],
  );

  Widget _linesBody() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      CustomPaint(
        size: const Size(320, 230),
        painter: _MosquePainter(lines: true),
      ),
      const SizedBox(height: 28),
      _progress(),
    ],
  );

  Widget _horizonBody() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      CustomPaint(
        size: const Size(334, 240),
        painter: _MosquePainter(lines: false),
      ),
      const SizedBox(height: 28),
      _progress(),
    ],
  );

  // Fixed width: the body sits in a scale-down FittedBox, which
  // hands children unbounded width — a Row with Expanded
  // dividers would fail layout without this (found by the
  // simplified-flow screenshot test, 2026-12-26).
  Widget _duaBody() => SizedBox(
    width: 334,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            const Expanded(child: Divider(color: _gold)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                'app_lock_dua_today'.tr(),
                style: const TextStyle(color: _gold, fontSize: 16),
              ),
            ),
            const Expanded(child: Divider(color: _gold)),
          ],
        ),
        const SizedBox(height: 26),
        const Text(
          'اللَّهُمَّ أَصْلِحْ لِي دِينِي الَّذِي هُوَ عِصْمَةُ أَمْرِي',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 30, height: 1.7, color: Colors.white),
        ),
        const SizedBox(height: 18),
        const Text(
          "Allahumma aslih li dini-lladhi huwa 'ismatu amri",
          textAlign: TextAlign.center,
          style: TextStyle(color: _gold, fontSize: 15),
        ),
        const SizedBox(height: 12),
        const Text(
          'O Allah, set right for me my religion, which is the '
          'safeguard of my affairs.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white, fontSize: 16, height: 1.5),
        ),
        const SizedBox(height: 14),
        const Text(
          'Sahih Muslim',
          style: TextStyle(color: Color(0xFFB9C6D2), fontSize: 14),
        ),
      ],
    ),
  );

  // Picker thumbnail must not count taps: the tap has to reach
  // the theme card and select the theme (parity fix 2026-12-29).
  Widget _tasbihBody() => _TasbihBody(interactive: !compact);

  Widget _todayBody() {
    const icons = {
      'fajr': Icons.auto_awesome,
      'dhuhr': Icons.wb_sunny,
      'asr': Icons.cloud,
      'maghrib': Icons.wb_twilight,
      'isha': Icons.nightlight_round,
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final name in const ['fajr', 'dhuhr', 'asr', 'maghrib', 'isha'])
          Container(
            margin: const EdgeInsets.symmetric(vertical: 5),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
            decoration: BoxDecoration(
              color: name == prayer
                  ? const Color(0xFF14524A)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(16),
              border: name == prayer
                  ? Border.all(color: _mint.withValues(alpha: .5))
                  : null,
            ),
            child: Row(
              children: [
                Icon(
                  icons[name],
                  color: name == prayer ? _mint : _gold,
                  size: 24,
                ),
                const SizedBox(width: 14),
                // Expanded + ellipsis: at large text scales the
                // name must shrink instead of overflowing the
                // row (QA-C21, caught by widget test at 2x).
                Expanded(
                  child: Text(
                    name.tr(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: name == prayer ? _mint : Colors.white,
                      fontSize: 19,
                      fontWeight: name == prayer
                          ? FontWeight.w800
                          : FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  _timeOf(name),
                  softWrap: false,
                  style: TextStyle(
                    color: name == prayer ? _mint : Colors.white,
                    fontSize: 19,
                    fontWeight: name == prayer
                        ? FontWeight.w800
                        : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _mihrabBody() => SizedBox(
    width: 300,
    height: 330,
    child: CustomPaint(
      painter: _MihrabPainter(),
      child: const Padding(
        padding: EdgeInsets.fromLTRB(38, 74, 38, 30),
        // Scale down rather than overflow the arch at large
        // text scales / wide fonts (QA-C21).
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: SizedBox(
            width: 224,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.dark_mode, color: _gold, size: 34),
                SizedBox(height: 18),
                Text(
                  '﴿ إِنَّ الصَّلَاةَ كَانَتْ عَلَى الْمُؤْمِنِينَ '
                  'كِتَابًا مَّوْقُوتًا ﴾',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 21,
                    height: 1.8,
                  ),
                ),
                SizedBox(height: 10),
                Text(
                  'النساء · 103',
                  style: TextStyle(color: _gold, fontSize: 14),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _midnightBody() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      SizedBox(
        width: 240,
        height: 240,
        child: CustomPaint(
          painter: _RingPainter(progress: _progressValue),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  remaining,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 46,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  'app_lock_until_unlock'.tr(),
                  style: const TextStyle(
                    color: Color(0xFFB9C6D2),
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      const SizedBox(height: 24),
      Text(
        'app_lock_leave_phone'.tr(),
        textAlign: TextAlign.center,
        style: const TextStyle(color: _mint, fontSize: 15),
      ),
      const SizedBox(height: 8),
      const Text(
        '«أرحنا بها يا بلال»',
        style: TextStyle(color: _gold, fontSize: 17),
      ),
    ],
  );

  Widget _andalusBody() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: _gold.withValues(alpha: .55)),
          boxShadow: const [
            BoxShadow(color: Color(0x22000000), blurRadius: 18),
          ],
        ),
        child: Column(
          children: [
            Text(
              'app_lock_dua_today'.tr(),
              style: const TextStyle(color: _gold, fontSize: 15),
            ),
            const SizedBox(height: 14),
            const Text(
              'اللَّهُمَّ أَعِنِّي عَلَى ذِكْرِكَ وَشُكْرِكَ '
              'وَحُسْنِ عِبَادَتِكَ',
              textAlign: TextAlign.center,
              style: TextStyle(color: _ink, fontSize: 24, height: 1.8),
            ),
          ],
        ),
      ),
      const SizedBox(height: 30),
      _progress(),
      const SizedBox(height: 14),
      Text(
        'app_lock_next_prayer'.tr(
          namedArgs: {'prayer': _nextPrayer.tr(), 'time': _timeOf(_nextPrayer)},
        ),
        style: const TextStyle(color: _ink, fontSize: 15),
      ),
    ],
  );

  Widget _button(
    String label,
    Color bg,
    Color fg, {
    VoidCallback? onTap,
    bool short = false,
  }) {
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: double.infinity,
          padding: EdgeInsets.symmetric(vertical: short ? 6 : 16),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: fg,
              fontSize: 17,
              fontWeight: FontWeight.w700,
              fontFamily: 'IBMPlexSansArabic',
            ),
          ),
        ),
      ),
    );
  }
}

/// Mosque artwork: mint line drawing (Lines) or sunset silhouette
/// over water (Horizon), like Ahmed's reference images.
class _MosquePainter extends CustomPainter {
  const _MosquePainter({required this.lines});

  final bool lines;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (!lines) {
      // Sky glow + sun.
      final sky = Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF1A525C), Color(0xFF7FB5A8)],
        ).createShader(Rect.fromLTWH(0, 0, w, h * .78));
      canvas.drawRect(Rect.fromLTWH(0, 0, w, h * .78), sky);
      canvas.drawCircle(
        Offset(w * .30, h * .52),
        34,
        Paint()..color = const Color(0xFFF6D98B),
      );
    }
    final stroke = Paint()
      ..color = lines ? AppLockThemePreview._mint : const Color(0xFF0A222B)
      ..style = lines ? PaintingStyle.stroke : PaintingStyle.fill
      ..strokeWidth = 2.4;
    final base = h * .78;
    final cx = w / 2;
    // Main dome.
    final dome = Path()
      ..moveTo(cx - 58, base)
      ..quadraticBezierTo(cx - 54, base - 86, cx, base - 118)
      ..quadraticBezierTo(cx + 54, base - 86, cx + 58, base)
      ..close();
    canvas.drawPath(dome, stroke);
    // Side domes.
    for (final dx in [-88.0, 88.0]) {
      final side = Path()
        ..moveTo(cx + dx - 30, base)
        ..quadraticBezierTo(cx + dx - 26, base - 48, cx + dx, base - 64)
        ..quadraticBezierTo(cx + dx + 26, base - 48, cx + dx + 30, base)
        ..close();
      canvas.drawPath(side, stroke);
    }
    // Minarets.
    for (final dx in [-128.0, 128.0]) {
      canvas.drawRect(
        Rect.fromLTRB(cx + dx - 7, base - 118, cx + dx + 7, base),
        stroke,
      );
      final cap = Path()
        ..moveTo(cx + dx - 13, base - 118)
        ..lineTo(cx + dx, base - 152)
        ..lineTo(cx + dx + 13, base - 118)
        ..close();
      canvas.drawPath(cap, stroke);
    }
    // Base building + arches.
    canvas.drawRect(Rect.fromLTRB(cx - 150, base, cx + 150, base + 34), stroke);
    if (!lines) {
      final lit = Paint()..color = const Color(0xFFF6D98B);
      for (var i = 0; i < 9; i++) {
        final x = cx - 128 + i * 32.0;
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(x, base + 8, 14, 26),
            topLeft: const Radius.circular(7),
            topRight: const Radius.circular(7),
          ),
          lit,
        );
      }
      // Water.
      canvas.drawRect(
        Rect.fromLTWH(0, base + 34, w, h - base - 34),
        Paint()..color = const Color(0xFF0A2E38),
      );
      final ripple = Paint()
        ..color = AppLockThemePreview._mint.withValues(alpha: .35)
        ..strokeWidth = 2;
      for (var i = 0; i < 5; i++) {
        final y = base + 46 + i * 10.0;
        canvas.drawLine(Offset(w * .18, y), Offset(w * .42, y), ripple);
        canvas.drawLine(Offset(w * .58, y), Offset(w * .84, y), ripple);
      }
    } else {
      final arch = Paint()
        ..color = AppLockThemePreview._mint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;
      for (var i = 0; i < 9; i++) {
        final x = cx - 128 + i * 32.0;
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(x, base + 8, 14, 26),
            topLeft: const Radius.circular(7),
            topRight: const Radius.circular(7),
          ),
          arch,
        );
      }
      // Crescent over the dome.
      canvas.drawCircle(
        Offset(cx, base - 136),
        9,
        Paint()..color = AppLockThemePreview._gold,
      );
      canvas.drawCircle(
        Offset(cx + 5, base - 140),
        8,
        Paint()..color = AppLockThemePreview._tealTop,
      );
    }
  }

  @override
  bool shouldRepaint(_MosquePainter old) => old.lines != lines;
}

/// Tasbih circle with 3 beads (lock tasbih is 3 only).
class _TasbihPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 14;
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = AppLockThemePreview._mint.withValues(alpha: .45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    for (var i = 0; i < 3; i++) {
      final angle = -math.pi / 2 + i * 2 * math.pi / 3;
      canvas.drawCircle(
        center + Offset(math.cos(angle) * radius, math.sin(angle) * radius),
        13,
        Paint()..color = const Color(0xFF3E6B74),
      );
    }
  }

  @override
  bool shouldRepaint(_TasbihPainter old) => false;
}

/// Gold mihrab arch for the Mihrab theme.
class _MihrabPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final arch = Path()
      ..moveTo(14, h)
      ..lineTo(14, h * .38)
      ..quadraticBezierTo(14, h * .10, w / 2, 8)
      ..quadraticBezierTo(w - 14, h * .10, w - 14, h * .38)
      ..lineTo(w - 14, h);
    canvas.drawPath(
      arch,
      Paint()
        ..color = AppLockThemePreview._gold
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
    final inner = Path()
      ..moveTo(30, h)
      ..lineTo(30, h * .40)
      ..quadraticBezierTo(30, h * .16, w / 2, 26)
      ..quadraticBezierTo(w - 30, h * .16, w - 30, h * .40)
      ..lineTo(w - 30, h);
    canvas.drawPath(
      inner,
      Paint()
        ..color = AppLockThemePreview._gold.withValues(alpha: .45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
  }

  @override
  bool shouldRepaint(_MihrabPainter old) => false;
}

/// Countdown ring for the Midnight theme.
class _RingPainter extends CustomPainter {
  const _RingPainter({this.progress = .18});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 12;
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = Colors.white.withValues(alpha: .14)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7,
    );
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      math.pi * 2 * progress.clamp(0.0, 1.0),
      false,
      Paint()
        ..color = AppLockThemePreview._gold
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.progress != progress;
}

/// Interactive tasbih (x3 per dhikr, Ahmed) — same look as the
/// preview, now tappable on the real lock screen too.
class _TasbihBody extends StatefulWidget {
  const _TasbihBody({this.interactive = true});

  final bool interactive;
  @override
  State<_TasbihBody> createState() => _TasbihBodyState();
}

class _TasbihBodyState extends State<_TasbihBody> {
  static const _adhkar = [
    ('أَسْتَغْفِرُ الله', 'Astaghfirullah'),
    ('سُبْحَانَ الله', 'SubhanAllah'),
    ('الْحَمْدُ لِلَّه', 'Alhamdulillah'),
    ('اللهُ أَكْبَر', 'Allahu Akbar'),
  ];
  int _index = 0;
  int _count = 0;
  @override
  Widget build(BuildContext context) {
    final dhikr = _adhkar[_index % _adhkar.length];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          dhikr.$1,
          style: const TextStyle(fontSize: 34, color: Colors.white),
        ),
        const SizedBox(height: 6),
        Text(
          dhikr.$2,
          style: const TextStyle(
            color: AppLockThemePreview._gold,
            fontSize: 16,
          ),
        ),
        const SizedBox(height: 26),
        GestureDetector(
          key: const ValueKey('app-lock-tasbih-circle'),
          onTap: !widget.interactive
              ? null
              : () => setState(() {
                  _count++;
                  if (_count >= 3) {
                    _count = 0;
                    _index = (_index + 1) % _adhkar.length;
                  }
                }),
          child: SizedBox(
            width: 190,
            height: 190,
            child: CustomPaint(
              painter: _TasbihPainter(),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '$_count',
                      style: const TextStyle(
                        fontSize: 64,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        height: 1,
                      ),
                    ),
                    const Text(
                      '/ 3',
                      style: TextStyle(color: Color(0xFFB9C6D2), fontSize: 18),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          'app_lock_tasbih_three'.tr(),
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: AppLockThemePreview._mint,
            fontSize: 14,
            height: 1.6,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'app_lock_tap_count'.tr(),
          style: const TextStyle(color: Colors.white, fontSize: 16),
        ),
      ],
    );
  }
}
