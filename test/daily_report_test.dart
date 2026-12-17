import 'package:ah_developer_kiryana_store/db/daily_report_repository.dart';
import 'package:ah_developer_kiryana_store/db/day_book_repository.dart';
import 'package:ah_developer_kiryana_store/db/reports_repository.dart';
import 'package:flutter_test/flutter_test.dart';

DailyReport _report(
        {double sales = 10000,
        double credit = 2500,
        List<TopProductRow> top = const [],
        ReportSpan span = ReportSpan.day,
        DateTime? day,
        ReportData? prev}) =>
    DailyReport(
      prev: prev,
      day: day ?? DateTime(2026, 12, 1),
      span: span,
      report: ReportData(
        totalSales: sales,
        totalProfit: 1800,
        totalPurchases: 6000,
        totalExpenses: 500,
        saleReturns: 0,
        purchaseReturns: 300,
        saleCount: 42,
        pl: buildProfitLoss(sales: sales, cogs: 8200, expenses: 500),
        topProducts: top,
        dailySales: const [],
      ),
      cash: const DayBookSummary(totalSales: 10000, totalPurchases: 6000, totalExpenses: 500, cashIn: 9000, cashOut: 4000),
      creditGiven: credit,
      customerReceived: 1500,
      supplierPaid: 2000,
      purchaseCredit: 2000,
      purchaseCount: 3,
    );

void main() {
  test('cash at sale = sale - udhaar (kabhi manfi nahi)', () {
    expect(_report().cashAtSale, 7500);
    expect(_report(sales: 1000, credit: 1500).cashAtSale, 0);
  });

  test('WhatsApp text: dukaan, tareekh, sab hisse, munafa', () {
    final t = dailyReportText(_report(top: const [TopProductRow('Sugar', 12), TopProductRow('Ghee', 2.5)]),
        shopName: 'IBTISAAM Kiryana Store');
    expect(t, startsWith('*IBTISAAM Kiryana Store*'));
    expect(t, contains('01 Dec 2026'));
    expect(t, contains('Rs 10,000'));
    expect(t, contains('(42 '));
    expect(t, isNot(contains('Gross'))); // saada: gross / % / sale par cash nahi
    expect(t, contains('Rs 2,500')); // udhaar
    expect(t, contains('Rs 1,500')); // wasooli
    expect(t, contains('Rs 300')); // purchase return dikhti hai
    expect(t, contains('Rs 4,500')); // cash out + kharcha
    expect(t, contains('Rs 1,300')); // net profit = 10000-8200-500
    expect(t, contains('1. Sugar — 12'));
    expect(t, contains('2. Ghee — 2.50'));
  });

  test('dukaan ka naam khali => Hanna Mart', () {
    expect(dailyReportText(_report()), startsWith('*Hanna Mart*'));
  });

  group('hafta / mahina', () {
    test('hafta Peer se Itwaar tak (end shamil nahi)', () {
      // 3 Dec 2026 = Thursday
      final (s, e) = spanBounds(ReportSpan.week, DateTime(2026, 12, 3, 15, 30));
      expect(s, DateTime(2026, 11, 30)); // Monday
      expect(e, DateTime(2026, 12, 7));
      // Itwaar usi hafte mein
      expect(spanBounds(ReportSpan.week, DateTime(2026, 12, 6)).$1, DateTime(2026, 11, 30));
      // Peer khud
      expect(spanBounds(ReportSpan.week, DateTime(2026, 11, 30)).$1, DateTime(2026, 11, 30));
    });

    test('mahina 1 tareekh se agle mahine ki 1 tak; December => January', () {
      final (s, e) = spanBounds(ReportSpan.month, DateTime(2026, 12, 19));
      expect(s, DateTime(2026, 12, 1));
      expect(e, DateTime(2027, 1, 1));
      final (fs, fe) = spanBounds(ReportSpan.month, DateTime(2028, 2, 10));
      expect(fs, DateTime(2028, 2, 1));
      expect(fe, DateTime(2028, 3, 1));
    });

    test('din', () {
      final (s, e) = spanBounds(ReportSpan.day, DateTime(2026, 12, 31, 23, 59));
      expect(s, DateTime(2026, 12, 31));
      expect(e, DateTime(2027, 1, 1));
    });

    test('pichla / agla arsa', () {
      expect(shiftSpan(ReportSpan.day, DateTime(2026, 12, 1), -1), DateTime(2026, 11, 30));
      expect(shiftSpan(ReportSpan.week, DateTime(2026, 12, 3), -1), DateTime(2026, 11, 23));
      expect(shiftSpan(ReportSpan.week, DateTime(2026, 12, 3), 1), DateTime(2026, 12, 7));
      expect(shiftSpan(ReportSpan.month, DateTime(2026, 1, 31), -1), DateTime(2025, 12, 1));
      expect(shiftSpan(ReportSpan.month, DateTime(2026, 12, 15), 1), DateTime(2027, 1, 1));
    });

    test('labels', () {
      expect(reportSpanLabel(ReportSpan.week, DateTime(2026, 12, 3)), '30 Nov – 06 Dec 2026');
      expect(reportSpanLabel(ReportSpan.week, DateTime(2026, 12, 30)), '28 Dec 2026 – 03 Jan 2027');
      expect(reportSpanLabel(ReportSpan.month, DateTime(2026, 12, 3)), 'December 2026');
    });

    test('WhatsApp text mein hafta / mahina ka unwan', () {
      final w = dailyReportText(_report(span: ReportSpan.week, day: DateTime(2026, 11, 30)));
      expect(w, contains('Weekly Report — 30 Nov – 06 Dec 2026'));
      final m = dailyReportText(_report(span: ReportSpan.month, day: DateTime(2026, 12, 1)));
      expect(m, contains('Monthly Report — December 2026'));
      expect(dailyReportText(_report()), contains('Daily Report — 01 Dec 2026'));
    });
  });

  group('pichle arse se muqabla', () {
    ReportData rd(double sales, double expenses) => ReportData(
          totalSales: sales,
          totalProfit: 0,
          totalPurchases: 0,
          totalExpenses: expenses,
          saleReturns: 0,
          purchaseReturns: 0,
          saleCount: 1,
          pl: buildProfitLoss(sales: sales, cogs: sales * 0.8, expenses: expenses),
          topProducts: const [],
          dailySales: const [],
        );

    test('pctChange', () {
      expect(pctChange(112, 100), closeTo(12, 0.001));
      expect(pctChange(50, 100), closeTo(-50, 0.001));
      expect(pctChange(100, 0), isNull);
      expect(pctChange(-50, -100), closeTo(50, 0.001)); // nuqsan kam hua = behtar
      expect(changeText(12.4), '+12%');
      expect(changeText(-4.6), '-5%');
      expect(changeText(0.2), '0%');
    });

    test('muqabla hisaab hota hai lekin SAADA report mein % nahi', () {
      final d = _report(sales: 10000, prev: rd(8000, 500), span: ReportSpan.month, day: DateTime(2026, 12, 1));
      expect(d.saleChange, closeTo(25, 0.001));
      expect(d.expenseChange, closeTo(0, 0.001));
      final t = dailyReportText(d);
      expect(t, isNot(contains('VS LAST MONTH')));
      expect(t, isNot(contains('%')));
    });

    test('pichla na ho to muqabla nahi', () {
      final d = _report();
      expect(d.saleChange, isNull);
      expect(dailyReportText(d), isNot(contains('VS ')));
    });
  });

  test('dailyReportLines: saada lines, khaas wali motay, wapsi sirf jab ho', () {
    final lines = dailyReportLines(_report());
    expect(lines.first.$1, 'Sale');
    expect(lines.first.$3, isTrue);
    expect(lines.map((l) => l.$1), containsAllInOrder(['Sale', 'Credit given', 'Collection', 'Purchase', 'Expenses', 'Cash left', 'Profit']));
    expect(lines.where((l) => l.$3).map((l) => l.$1), ['Sale', 'Cash left', 'Profit']);
  });
}
