import 'package:flutter_test/flutter_test.dart';
import 'package:invoice_generator/models/app_settings_model.dart';
import 'package:invoice_generator/models/carry_forward.dart';
import 'package:invoice_generator/models/invoice_model.dart';
import 'package:invoice_generator/models/purchase_model.dart';
import 'package:invoice_generator/viewmodels/dashboard_viewmodel.dart';

/// Unsold stock used to vanish on 1 April unless the user retyped it into
/// the Opening Carat card. These cover the automatic carry-forward that
/// replaces that, and the guard that stops it double-counting for anyone
/// who already typed those figures in.
void main() {
  // Diwali closes — real dates, deliberately not a fixed month/day.
  final diwali2024 = DateTime(2024, 11, 1);
  final diwali2025 = DateTime(2025, 10, 20);
  final settings = AppSettingsModel()
    ..yearEndDates = [diwali2024, diwali2025];

  // The open year runs from the day after the last close; the year before
  // it is the one Diwali 2025 closed.
  final thisYear = settings.currentFinancialYear();
  final lastYear = settings.financialYearFor(diwali2025);

  // A safely-inside-the-window day for each year.
  final inThisYear = DateTime(2025, 12, 1);
  final inLastYear = DateTime(2025, 3, 1);
  final inTwoYearsAgo = DateTime(2024, 6, 1); // before the 2024 close

  InvoiceModel invoice({
    required DateTime date,
    double carat = 10,
    double rate = 1000,
    bool forOther = false,
  }) =>
      InvoiceModel()
        ..invoiceDate = date
        ..isForOther = forOther
        ..items = [InvoiceItem()..carat = carat..rate = rate]
        ..cgstRate = 0
        ..sgstRate = 0
        ..igstRate = 0
        ..discountRate = 0
        ..brokerChargeRate = 0;

  PurchaseModel purchase({
    required DateTime date,
    double carat = 10,
    double perCarat = 800,
    bool forOther = false,
  }) =>
      PurchaseModel()
        ..buyDate = date
        ..isForOther = forOther
        ..totalCarat = carat
        ..amountPerCarat = perCarat
        ..discount = 0;

  group('CarryForward.compute', () {
    test('unsold stock from last year opens this year', () {
      final cf = CarryForward.compute(
        purchases: [purchase(date: inLastYear, carat: 10, perCarat: 800)],
        invoices: [invoice(date: inLastYear, carat: 4)],
        year: thisYear,
      );
      expect(cf.carat, 6);
      expect(cf.amount, closeTo(6 * 800, 0.01));
    });

    test('stock accumulates across several earlier years', () {
      final cf = CarryForward.compute(
        purchases: [
          purchase(date: inTwoYearsAgo, carat: 10, perCarat: 1000),
          purchase(date: inLastYear, carat: 10, perCarat: 500),
        ],
        invoices: [invoice(date: inLastYear, carat: 5)],
        year: thisYear,
      );
      expect(cf.carat, 15);
      // Valued at the blended rate actually paid: 15,000 / 20 ct = 750.
      expect(cf.amount, closeTo(15 * 750, 0.01));
    });

    test('this year\'s own records are not carried in', () {
      final cf = CarryForward.compute(
        purchases: [purchase(date: inThisYear, carat: 10)],
        invoices: [invoice(date: inThisYear, carat: 2)],
        year: thisYear,
      );
      expect(cf, CarryForward.zero);
    });

    test('everything sold leaves nothing to carry', () {
      final cf = CarryForward.compute(
        purchases: [purchase(date: inLastYear, carat: 10)],
        invoices: [invoice(date: inLastYear, carat: 10)],
        year: thisYear,
      );
      expect(cf.carat, 0);
      expect(cf.amount, 0);
    });

    test('selling more than was recorded reads as nothing carried, '
        'never a negative opening stock', () {
      // Happens when a business starts using the app mid-stream and its
      // earliest purchases were never entered.
      final cf = CarryForward.compute(
        purchases: [purchase(date: inLastYear, carat: 2)],
        invoices: [invoice(date: inLastYear, carat: 9)],
        year: thisYear,
      );
      expect(cf.carat, 0);
      expect(cf.amount, 0);
    });

    test('"For Other" records are ignored on both sides', () {
      final cf = CarryForward.compute(
        purchases: [
          purchase(date: inLastYear, carat: 10, perCarat: 800),
          purchase(date: inLastYear, carat: 99, forOther: true),
        ],
        invoices: [invoice(date: inLastYear, carat: 77, forOther: true)],
        year: thisYear,
      );
      expect(cf.carat, 10);
    });

    test('no earlier records carries nothing', () {
      expect(
        CarryForward.compute(
            purchases: const [], invoices: const [], year: thisYear),
        CarryForward.zero,
      );
    });
  });

  group('dashboard opening stock', () {
    test('carried stock keeps Remaining Carat correct in the new year', () {
      // The headline fix: 6 ct bought last year and still unsold must not
      // disappear just because the year turned over.
      final vm = DashboardViewModel()
        ..seedForTest(
          purchases: [purchase(date: inLastYear, carat: 10, perCarat: 800)],
          invoices: [invoice(date: inLastYear, carat: 4)],
          settings: settings,
        );
      expect(vm.totalRemainingCarat, 6);
    });

    test('carried stock is spent down by this year\'s sales', () {
      final vm = DashboardViewModel()
        ..seedForTest(
          purchases: [purchase(date: inLastYear, carat: 10, perCarat: 800)],
          invoices: [
            invoice(date: inLastYear, carat: 4),
            invoice(date: inThisYear, carat: 2),
          ],
          settings: settings,
        );
      expect(vm.totalRemainingCarat, 4);
    });

    test('opening stock counts as a cost, so selling it is not pure profit',
        () {
      // 6 ct carried in at 800 = 4,800 cost; sold this year for 6,000.
      final vm = DashboardViewModel()
        ..seedForTest(
          purchases: [purchase(date: inLastYear, carat: 10, perCarat: 800)],
          invoices: [
            invoice(date: inLastYear, carat: 4),
            invoice(date: inThisYear, carat: 6, rate: 1000),
          ],
          settings: settings,
        );
      expect(vm.totalBuyAmount, closeTo(4800, 0.01));
      expect(vm.totalSellAmount, closeTo(6000, 0.01));
      expect(vm.totalSalesProfit, closeTo(1200, 0.01));
    });
  });

  group('manual opening values still win', () {
    test('a hand-typed opening carat is not added to the automatic figure',
        () {
      // Someone who already carried stock forward by hand must keep the
      // numbers they had, not suddenly see double the stock.
      final manual = AppSettingsModel()
        ..yearEndDates = [diwali2024, diwali2025]
        ..manualOpeningCarat = 25
        ..manualOpeningSellCarat = 5;
      final vm = DashboardViewModel()
        ..seedForTest(
          purchases: [purchase(date: inLastYear, carat: 10, perCarat: 800)],
          invoices: [invoice(date: inLastYear, carat: 4)],
          settings: manual,
        );
      // 25 − 5 = 20 opening, not 20 + the 6 ct computed carry-forward.
      expect(vm.openingCaratNet, 20);
      expect(vm.totalRemainingCarat, 20);
    });

    test('a hand-typed opening amount is used as-is', () {
      final manual = AppSettingsModel()
        ..yearEndDates = [diwali2024, diwali2025]
        ..manualOpeningAmount = 12345;
      final vm = DashboardViewModel()
        ..seedForTest(
          purchases: [purchase(date: inLastYear, carat: 10, perCarat: 800)],
          settings: manual,
        );
      expect(vm.totalBuyAmount, 12345);
    });

    test('typed carats with no typed amount do not borrow a computed cost',
        () {
      final manual = AppSettingsModel()
        ..yearEndDates = [diwali2024, diwali2025]
        ..manualOpeningCarat = 25;
      final vm = DashboardViewModel()
        ..seedForTest(
          purchases: [purchase(date: inLastYear, carat: 10, perCarat: 800)],
          settings: manual,
        );
      expect(vm.openingBuyAmount, 0);
    });

    test('all-zero manual values fall through to the automatic figure', () {
      final vm = DashboardViewModel()
        ..seedForTest(
          purchases: [purchase(date: inLastYear, carat: 10, perCarat: 800)],
          invoices: [invoice(date: inLastYear, carat: 4)],
          settings: settings,
        );
      expect(vm.openingCaratNet, 6);
      expect(vm.openingBuyAmount, closeTo(4800, 0.01));
    });
  });
}
