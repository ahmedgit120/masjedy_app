import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/zakat/zakat_logic.dart';

void main() {
  group('zakat calculator', () {
    test('cash at nisab pays 2.5%', () {
      // Gold 20/g -> nisab 85*20 = 1700; cash 10000 -> 250.
      final r = calculateZakat(
        const ZakatInput(cash: 10000, goldPricePerGram: 20),
      );
      expect(r.nisabValue, 1700);
      expect(r.reachedNisab, isTrue);
      expect(r.zakatDue, 250);
    });

    test('below nisab pays nothing and shows remaining', () {
      final r = calculateZakat(
        const ZakatInput(cash: 1000, goldPricePerGram: 20),
      );
      expect(r.reachedNisab, isFalse);
      expect(r.zakatDue, 0);
      expect(r.remainingToNisab, 700);
    });

    test('exactly at nisab pays', () {
      final r = calculateZakat(
        const ZakatInput(cash: 1700, goldPricePerGram: 20),
      );
      expect(r.reachedNisab, isTrue);
      expect(r.zakatDue, 42.5);
    });

    test('gold, silver, trade add up; debts subtract', () {
      final r = calculateZakat(
        const ZakatInput(
          cash: 1000,
          goldGrams: 100,
          goldPricePerGram: 20, // 2000
          silverGrams: 1000,
          silverPricePerGram: 1, // 1000
          tradeGoods: 3000,
          debts: 2000,
        ),
      );
      expect(r.goldValue, 2000);
      expect(r.silverValue, 1000);
      expect(r.totalAssets, 7000);
      expect(r.netWealth, 5000);
      expect(r.zakatDue, 125);
    });

    test('silver nisab basis is 595 g', () {
      final r = calculateZakat(
        const ZakatInput(
          cash: 600,
          silverPricePerGram: 1,
          basis: NisabBasis.silver,
        ),
      );
      expect(r.nisabValue, 595);
      expect(r.reachedNisab, isTrue);
      expect(r.zakatDue, 15);
    });

    test('debts cannot push net below zero', () {
      final r = calculateZakat(
        const ZakatInput(cash: 100, debts: 5000, goldPricePerGram: 20),
      );
      expect(r.netWealth, 0);
      expect(r.zakatDue, 0);
    });

    test('no gram price means nisab unknown, never due', () {
      final r = calculateZakat(const ZakatInput(cash: 1000000));
      expect(r.nisabValue, 0);
      expect(r.reachedNisab, isFalse);
      expect(r.zakatDue, 0);
    });

    test('negative and invalid inputs are ignored', () {
      final r = calculateZakat(
        const ZakatInput(cash: -5, goldGrams: double.nan, goldPricePerGram: 20),
      );
      expect(r.totalAssets, 0);
      expect(r.zakatDue, 0);
    });

    test('parses Arabic-Indic digits and separators', () {
      expect(parseZakatAmount('١٠٬٠٠٠'), 10000);
      expect(parseZakatAmount('1,500.5'), 1500.5);
      expect(parseZakatAmount(''), 0);
      expect(parseZakatAmount('abc'), 0);
      expect(parseZakatAmount('-50'), 0);
    });

    // Ahmed 2027-01-02: some fields may be null / left empty.
    test('all-null input is a clean zero, never due', () {
      final r = calculateZakat(const ZakatInput());
      expect(r.totalAssets, 0);
      expect(r.netWealth, 0);
      expect(r.nisabValue, 0);
      expect(r.nisabKnown, isFalse);
      expect(r.reachedNisab, isFalse);
      expect(r.zakatDue, 0);
      expect(r.goldIncomplete, isFalse);
      expect(r.silverIncomplete, isFalse);
    });

    test('any subset of fields works, the rest empty', () {
      // Cash + gold price only (for nisab); everything else null.
      final r = calculateZakat(
        const ZakatInput(cash: 10000, goldPricePerGram: 20),
      );
      expect(r.zakatDue, 250);
      // Gold only, no cash/trade/debts/silver.
      final g = calculateZakat(
        const ZakatInput(goldGrams: 100, goldPricePerGram: 20),
      );
      expect(g.netWealth, 2000);
      expect(g.zakatDue, 50);
      // Debts only.
      final d = calculateZakat(const ZakatInput(debts: 500));
      expect(d.netWealth, 0);
      expect(d.zakatDue, 0);
    });

    test('grams without price (or reverse) is flagged incomplete', () {
      final noPrice = calculateZakat(const ZakatInput(goldGrams: 100));
      expect(noPrice.goldValue, 0);
      expect(noPrice.goldIncomplete, isTrue);
      expect(noPrice.zakatDue, 0);
      final noGrams = calculateZakat(
        const ZakatInput(cash: 10000, silverPricePerGram: 1),
      );
      expect(noGrams.silverIncomplete, isTrue);
      // Cash still counts against the gold nisab being unknown here:
      // no gold price entered, so never claimed due.
      expect(noGrams.nisabKnown, isFalse);
      expect(noGrams.zakatDue, 0);
    });

    test('null and junk text parse to zero', () {
      expect(parseZakatAmount(null), 0);
      expect(parseZakatAmount('   '), 0);
      expect(parseZakatAmount('null'), 0);
      expect(parseZakatAmount('NULL'), 0);
      expect(parseZakatAmount('NaN'), 0);
      expect(parseZakatAmount('Infinity'), 0);
      expect(parseZakatAmount('.'), 0);
      expect(parseZakatAmount(','), 0);
      expect(parseZakatAmount('٫'), 0);
      expect(parseZakatAmount('1.2.3'), 1.23);
      expect(parseZakatAmount(' 1 500 '), 1500);
    });

    test('absurd numbers are capped, never infinite', () {
      final r = calculateZakat(
        const ZakatInput(
          cash: 1e308,
          goldGrams: 1e308,
          goldPricePerGram: 1e308,
        ),
      );
      expect(r.totalAssets.isFinite, isTrue);
      expect(r.zakatDue.isFinite, isTrue);
      expect(parseZakatAmount('9' * 400).isFinite, isTrue);
    });
  });
}
