import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/core/motion/app_motion.dart';
import 'package:mosques_app/features/zakat/zakat_logic.dart';

/// Zakat calculator (Ahmed, 2027-01-02): money, gold, silver and
/// trade goods, nisab (85 g gold / 595 g silver), 2.5%.
/// Simple words only — no technical details for the user.
class ZakatScreen extends StatefulWidget {
  const ZakatScreen({super.key});
  @override
  State<ZakatScreen> createState() => _ZakatScreenState();
}

class _ZakatScreenState extends State<ZakatScreen> {
  final _cash = TextEditingController();
  final _goldGrams = TextEditingController();
  final _goldPrice = TextEditingController();
  final _silverGrams = TextEditingController();
  final _silverPrice = TextEditingController();
  final _trade = TextEditingController();
  final _debts = TextEditingController();
  NisabBasis _basis = NisabBasis.gold;

  List<TextEditingController> get _all => [
    _cash,
    _goldGrams,
    _goldPrice,
    _silverGrams,
    _silverPrice,
    _trade,
    _debts,
  ];
  @override
  void initState() {
    super.initState();
    // Ahmed, 2027-01-02: every open starts completely empty.
    // Nothing is prefilled or restored from a previous visit.
    for (final c in _all) {
      c.addListener(_onChanged);
    }
  }

  void _onChanged() => setState(() {});

  @override
  void dispose() {
    for (final c in _all) {
      c.dispose();
    }
    super.dispose();
  }

  ZakatResult get _result => calculateZakat(
    ZakatInput(
      cash: parseZakatAmount(_cash.text),
      goldGrams: parseZakatAmount(_goldGrams.text),
      goldPricePerGram: parseZakatAmount(_goldPrice.text),
      silverGrams: parseZakatAmount(_silverGrams.text),
      silverPricePerGram: parseZakatAmount(_silverPrice.text),
      tradeGoods: parseZakatAmount(_trade.text),
      debts: parseZakatAmount(_debts.text),
      basis: _basis,
    ),
  );

  static String _fmt(double v) {
    if (!v.isFinite || v <= 0) return '0';
    final fixed = v.toStringAsFixed(v == v.roundToDouble() ? 0 : 2);
    final parts = fixed.split('.');
    final buf = StringBuffer();
    final digits = parts[0];
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) buf.write(',');
      buf.write(digits[i]);
    }
    return parts.length > 1 ? '$buf.${parts[1]}' : buf.toString();
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    final dark = AppColor.isDark;
    return Scaffold(
      backgroundColor: AppColor.surfaceDim,
      appBar: AppBar(
        backgroundColor: AppColor.appBarColor,
        foregroundColor: AppColor.appBarTextColor,
        elevation: 0,
        title: Text(
          'zakat_title'.tr(),
          style: const TextStyle(
            fontFamily: 'IBMPlexSansArabic',
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 28),
        children: [
          StaggeredAppear(child: _hero(r, dark)),
          const SizedBox(height: 14),
          StaggeredAppear(
            index: 1,
            child: _card([
              _field(_cash, 'zakat_cash'.tr(), Icons.payments_rounded),
              _field(_trade, 'zakat_trade'.tr(), Icons.storefront_rounded),
              _field(_debts, 'zakat_debts'.tr(), Icons.receipt_long_rounded),
            ]),
          ),
          const SizedBox(height: 12),
          StaggeredAppear(
            index: 2,
            child: _card([
              _sectionTitle('zakat_gold'.tr(), Icons.circle_rounded),
              Row(
                children: [
                  Expanded(child: _field(_goldGrams, 'zakat_grams'.tr(), null)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _field(_goldPrice, 'zakat_price_gram'.tr(), null),
                  ),
                ],
              ),
              if (r.goldValue > 0)
                _valueLine('zakat_gold_value'.tr(), _fmt(r.goldValue)),
              if (r.goldIncomplete)
                _incompleteHint(
                  parseZakatAmount(_goldGrams.text) > 0
                      ? 'zakat_enter_price'.tr()
                      : 'zakat_enter_grams'.tr(),
                ),
            ]),
          ),
          const SizedBox(height: 12),
          StaggeredAppear(
            index: 3,
            child: _card([
              _sectionTitle('zakat_silver'.tr(), Icons.circle_outlined),
              Row(
                children: [
                  Expanded(
                    child: _field(_silverGrams, 'zakat_grams'.tr(), null),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _field(_silverPrice, 'zakat_price_gram'.tr(), null),
                  ),
                ],
              ),
              if (r.silverValue > 0)
                _valueLine('zakat_silver_value'.tr(), _fmt(r.silverValue)),
              if (r.silverIncomplete)
                _incompleteHint(
                  parseZakatAmount(_silverGrams.text) > 0
                      ? 'zakat_enter_price'.tr()
                      : 'zakat_enter_grams'.tr(),
                ),
            ]),
          ),
          const SizedBox(height: 12),
          StaggeredAppear(
            index: 4,
            child: _card([
              _sectionTitle('zakat_nisab_basis'.tr(), Icons.balance_rounded),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _basisChip(NisabBasis.gold, 'zakat_nisab_gold'.tr()),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _basisChip(
                      NisabBasis.silver,
                      'zakat_nisab_silver'.tr(),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _valueLine('zakat_net'.tr(), _fmt(r.netWealth)),
              _valueLine(
                'zakat_nisab'.tr(),
                r.nisabValue > 0
                    ? _fmt(r.nisabValue)
                    : 'zakat_enter_price'.tr(),
              ),
              Text(
                r.reachedNisab
                    ? 'zakat_reached'.tr()
                    : r.nisabValue > 0 && r.netWealth > 0
                    ? 'zakat_not_reached'.tr(
                        namedArgs: {'amount': _fmt(r.remainingToNisab)},
                      )
                    : 'zakat_hint'.tr(),
                style: TextStyle(
                  fontFamily: 'IBMPlexSansArabic',
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: r.reachedNisab
                      ? AppColor.primaryColor1
                      : AppColor.onSurfaceVariant,
                ),
              ),
            ]),
          ),
          const SizedBox(height: 14),
          Text(
            'zakat_hawl_note'.tr(),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'IBMPlexSansArabic',
              fontSize: 12.5,
              color: AppColor.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _hero(ZakatResult r, bool dark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: dark
              ? const [Color(0xFF2A2410), Color(0xFF17264A), Color(0xFF0E1B38)]
              : const [Color(0xFFE9D29A), Color(0xFFFFFBF2), Color(0xFFF7EED8)],
        ),
        border: Border.all(
          color: AppColor.primaryColor1.withValues(alpha: 0.75),
          width: 1.3,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.28 : 0.08),
            blurRadius: 16,
            offset: const Offset(0, 7),
          ),
        ],
      ),
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  AppColor.primaryColor1.withValues(alpha: 0.34),
                  AppColor.primaryColor1.withValues(alpha: 0.08),
                ],
              ),
              border: Border.all(
                color: AppColor.primaryColor1.withValues(alpha: 0.65),
              ),
            ),
            child: Icon(
              Icons.volunteer_activism_rounded,
              color: AppColor.primaryColor1,
              size: 30,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'zakat_due'.tr(),
            style: TextStyle(
              fontFamily: 'IBMPlexSansArabic',
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppColor.onSurfaceVariant,
            ),
          ),
          Text(
            _fmt(r.zakatDue),
            style: TextStyle(
              fontFamily: 'IBMPlexSansArabic',
              fontSize: 40,
              height: 1.15,
              fontWeight: FontWeight.w800,
              color: AppColor.primaryColor1,
            ),
          ),
          Text(
            'zakat_rate_note'.tr(),
            style: TextStyle(
              fontFamily: 'IBMPlexSansArabic',
              fontSize: 13,
              color: AppColor.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(List<Widget> children) {
    final dark = AppColor.isDark;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: dark
              ? const [Color(0xFF1B2B52), Color(0xFF101E3E)]
              : const [Color(0xFFFFFFFF), Color(0xFFF8F0DC)],
        ),
        border: Border.all(
          color: AppColor.primaryColor1.withValues(alpha: 0.34),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }

  Widget _sectionTitle(String title, IconData icon) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(
      children: [
        Icon(icon, color: AppColor.primaryColor1, size: 20),
        const SizedBox(width: 8),
        Text(
          title,
          style: TextStyle(
            fontFamily: 'IBMPlexSansArabic',
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: AppColor.onSurface,
          ),
        ),
      ],
    ),
  );

  Widget _valueLine(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontFamily: 'IBMPlexSansArabic',
            fontSize: 13.5,
            color: AppColor.onSurfaceVariant,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontFamily: 'IBMPlexSansArabic',
            fontSize: 14.5,
            fontWeight: FontWeight.w800,
            color: AppColor.onSurface,
          ),
        ),
      ],
    ),
  );

  Widget _incompleteHint(String text) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Text(
      text,
      style: TextStyle(
        fontFamily: 'IBMPlexSansArabic',
        fontSize: 13,
        fontWeight: FontWeight.w700,
        color: AppColor.onSurfaceVariant,
      ),
    ),
  );

  Widget _basisChip(NisabBasis basis, String label) {
    final selected = _basis == basis;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => setState(() => _basis = basis),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: selected
                  ? AppColor.primaryColor1
                  : AppColor.surfaceContainerHigh,
              border: Border.all(
                color: AppColor.primaryColor1.withValues(alpha: 0.55),
              ),
            ),
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'IBMPlexSansArabic',
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                color: selected
                    ? (AppColor.isDark ? const Color(0xFF3C2F00) : Colors.white)
                    : AppColor.onSurface,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _field(
    TextEditingController controller,
    String label,
    IconData? icon,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: TextField(
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩.,٫٬]')),
        ],
        style: TextStyle(
          fontFamily: 'IBMPlexSansArabic',
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: AppColor.onSurface,
        ),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: TextStyle(
            fontFamily: 'IBMPlexSansArabic',
            color: AppColor.onSurfaceVariant,
          ),
          prefixIcon: icon == null
              ? null
              : Icon(icon, color: AppColor.primaryColor1, size: 21),
          filled: true,
          fillColor: AppColor.surfaceContainerHigh.withValues(alpha: 0.55),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(
              color: AppColor.primaryColor1.withValues(alpha: 0.35),
            ),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(
              color: AppColor.primaryColor1.withValues(alpha: 0.35),
            ),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: AppColor.primaryColor1, width: 1.4),
          ),
        ),
      ),
    );
  }
}
