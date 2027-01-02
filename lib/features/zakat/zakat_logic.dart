/// Zakat on money, gold, silver and trade goods (Ahmed, 2027-01-02).
/// Nisab: 85 g of gold or 595 g of silver; rate 2.5% of net wealth
/// once it reaches nisab. Pure logic, fully unit-tested.
///
/// Null/empty handling (Ahmed, 2027-01-02: "ممكن يبقى في حاجات بـ null"):
/// every field is optional. Null, empty, blank, the literal text
/// "null", invalid or negative values all count as 0 — any subset of
/// fields can be filled and the rest left empty. Gold/silver entered
/// with grams but no price (or the reverse) is flagged incomplete
/// instead of silently counting as 0.
enum NisabBasis { gold, silver }

class ZakatInput {
  const ZakatInput({
    this.cash,
    this.goldGrams,
    this.goldPricePerGram,
    this.silverGrams,
    this.silverPricePerGram,
    this.tradeGoods,
    this.debts,
    this.basis = NisabBasis.gold,
  });
  final double? cash;
  final double? goldGrams;
  final double? goldPricePerGram;
  final double? silverGrams;
  final double? silverPricePerGram;
  final double? tradeGoods;
  final double? debts;
  final NisabBasis basis;
}

class ZakatResult {
  const ZakatResult({
    required this.goldValue,
    required this.silverValue,
    required this.totalAssets,
    required this.netWealth,
    required this.nisabValue,
    required this.reachedNisab,
    required this.zakatDue,
    required this.remainingToNisab,
    this.goldIncomplete = false,
    this.silverIncomplete = false,
  });
  final double goldValue;
  final double silverValue;
  final double totalAssets;
  final double netWealth;
  final double nisabValue;
  final bool reachedNisab;
  final double zakatDue;
  final double remainingToNisab;

  /// Grams entered without a price, or a price without grams: the
  /// metal cannot be valued yet, so the UI asks for the missing half.
  final bool goldIncomplete;
  final bool silverIncomplete;

  /// False when no gram price was entered for the chosen basis, so
  /// nisab itself is unknown and zakat is never claimed due.
  bool get nisabKnown => nisabValue > 0;
}

const double zakatGoldNisabGrams = 85;
const double zakatSilverNisabGrams = 595;
const double zakatRate = 0.025;

/// Far above any real amount; caps absurd pasted numbers so products
/// and formatting can never overflow to infinity.
const double _maxAmount = 1e12;

double _clean(double? v) {
  if (v == null || !v.isFinite || v <= 0) return 0;
  return v > _maxAmount ? _maxAmount : v;
}

ZakatResult calculateZakat(ZakatInput input) {
  final goldGrams = _clean(input.goldGrams);
  final goldPrice = _clean(input.goldPricePerGram);
  final silverGrams = _clean(input.silverGrams);
  final silverPrice = _clean(input.silverPricePerGram);
  final goldValue = goldGrams * goldPrice;
  final silverValue = silverGrams * silverPrice;
  final total =
      _clean(input.cash) + goldValue + silverValue + _clean(input.tradeGoods);
  final net = (total - _clean(input.debts)).clamp(0.0, double.infinity);
  final nisab = input.basis == NisabBasis.gold
      ? zakatGoldNisabGrams * goldPrice
      : zakatSilverNisabGrams * silverPrice;
  // No price entered for the chosen basis -> nisab unknown (0); never
  // claim zakat is due against an unknown nisab.
  final reached = nisab > 0 && net >= nisab;
  return ZakatResult(
    goldValue: goldValue,
    silverValue: silverValue,
    totalAssets: total,
    netWealth: net,
    nisabValue: nisab,
    reachedNisab: reached,
    zakatDue: reached ? net * zakatRate : 0,
    remainingToNisab: nisab > net ? nisab - net : 0,
    goldIncomplete: (goldGrams > 0) != (goldPrice > 0),
    silverIncomplete: (silverGrams > 0) != (silverPrice > 0),
  );
}

/// Parses user input incl. Arabic-Indic digits and thousand separators.
/// Null, empty, blank, "null", lone separators and any non-numeric
/// text all parse to 0, so a field can simply be left empty.
double parseZakatAmount(String? text) {
  if (text == null) return 0;
  var s = text.trim().toLowerCase();
  if (s.isEmpty || s == 'null' || s == 'nan' || s == 'infinity') return 0;
  const arabic = '٠١٢٣٤٥٦٧٨٩';
  for (var i = 0; i < arabic.length; i++) {
    s = s.replaceAll(arabic[i], '$i');
  }
  s = s
      .replaceAll('٫', '.')
      .replaceAll(',', '')
      .replaceAll('٬', '')
      .replaceAll(RegExp(r'\s'), '');
  // Keep only the first decimal point; drop any extra separators.
  final dot = s.indexOf('.');
  if (dot >= 0) {
    s = s.substring(0, dot + 1) + s.substring(dot + 1).replaceAll('.', '');
  }
  return _clean(double.tryParse(s));
}
