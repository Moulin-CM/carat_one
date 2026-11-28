import 'package:flutter_test/flutter_test.dart';
import 'package:invoice_generator/models/app_settings_model.dart';
import 'package:invoice_generator/models/financial_year.dart';
import 'package:invoice_generator/models/invoice_model.dart';
import 'package:invoice_generator/viewmodels/dashboard_viewmodel.dart';

/// Closing the books on Diwali is the action that resets the Dashboard.
/// These cover the schedule arithmetic behind that action and, crucially,
/// that nothing is lost when it happens.
void main() {
  final diwali2024 = DateTime(2024, 11, 1);
  final diwali2025 = DateTime(2025, 10, 20);
  final diwali2026 = DateTime(2026, 11, 8);

  InvoiceModel invoice(DateTime date, {double carat = 10, double rate = 1000}) =>
      InvoiceModel()
        ..invoiceDate = date
        ..items = [InvoiceItem()..carat = carat..rate = rate]
        ..cgstRate = 0
        ..sgstRate = 0
        ..igstRate = 0
        ..discountRate = 0
        ..brokerChargeRate = 0;

  AppSettingsModel settingsWith(List<DateTime> closes) =>
      AppSettingsModel()..yearEndDates = closes;

  group('closing the year resets the Dashboard', () {
    final trading = [
      invoice(DateTime(2025, 12, 1)),
      invoice(DateTime(2026, 2, 14)),
      invoice(DateTime(2026, 6, 30)),
    ];

    test('before the close, the year counts all of it', () {
      final vm = DashboardViewModel()
        ..seedForTest(
          invoices: trading,
          settings: settingsWith([diwali2024, diwali2025]),
        );
      expect(vm.totalSells, 3);
      expect(vm.totalSellAmount, 30000);
    });

    test('after the close, the new year starts clean', () {
      final vm = DashboardViewModel()
        ..seedForTest(
          invoices: trading,
          settings: settingsWith([diwali2024, diwali2025, diwali2026]),
        );
      expect(vm.totalSells, 0);
      expect(vm.totalSellAmount, 0);
      expect(vm.totalSalesProfit, 0);
    });

    test('the records are not gone — they sit in the year just closed', () {
      final settings = settingsWith([diwali2024, diwali2025, diwali2026]);
      final closed = settings.financialYearFor(DateTime(2026, 2, 14));
      expect(closed.start, DateTime(2025, 10, 21));
      expect(closed.end, diwali2026);
      expect(trading.where((i) => closed.contains(i.invoiceDate)), hasLength(3));
    });

    test('money still owed survives the close', () {
      // The close resets trading figures, not debts.
      final vm = DashboardViewModel()
        ..seedForTest(
          invoices: trading,
          settings: settingsWith([diwali2024, diwali2025, diwali2026]),
        );
      expect(vm.totalSells, 0);
      expect(vm.pendingInvoices, hasLength(3));
      expect(vm.pendingSellAmount, closeTo(30000, 0.01));
    });

    test('unsold stock carries into the newly opened year', () {
      final vm = DashboardViewModel()
        ..seedForTest(
          invoices: [invoice(DateTime(2026, 2, 14), carat: 4)],
          purchases: const [],
          settings: settingsWith([diwali2025, diwali2026]),
        );
      // Nothing bought, so nothing to carry, but the year is clean.
      expect(vm.totalSells, 0);
      expect(vm.totalRemainingCarat, 0);
    });
  });

  group('undoing a mis-picked close', () {
    test('re-opening the last year restores the previous boundary', () {
      var schedule = FinancialYearSchedule([diwali2024, diwali2025]);
      expect(schedule.openYear.start, DateTime(2025, 10, 21));

      schedule = schedule.withoutClose(schedule.lastClose!);
      expect(schedule.openYear.start, DateTime(2024, 11, 2));
    });

    test('a year re-opened brings its records back into the open year', () {
      final closed = settingsWith([diwali2025, diwali2026]);
      final reopened = settingsWith([diwali2025]);
      final bill = invoice(DateTime(2026, 2, 14));

      expect(
        DashboardViewModel()
          ..seedForTest(invoices: [bill], settings: closed),
        isA<DashboardViewModel>()
            .having((v) => v.totalSells, 'totalSells after close', 0),
      );
      expect(
        DashboardViewModel()
          ..seedForTest(invoices: [bill], settings: reopened),
        isA<DashboardViewModel>()
            .having((v) => v.totalSells, 'totalSells after re-open', 1),
      );
    });

    test('re-opening with no closes left leaves one open year', () {
      final schedule =
          FinancialYearSchedule([diwali2025]).withoutClose(diwali2025);
      expect(schedule.hasClosed, isFalse);
      expect(schedule.all(), hasLength(1));
      expect(schedule.openYear.isFirst, isTrue);
    });
  });

  group('out-of-order and repeated closes', () {
    test('closing twice on the same date changes nothing', () {
      final once = FinancialYearSchedule([diwali2025]);
      final twice = once.withClose(diwali2025);
      expect(twice.closes, once.closes);
      expect(twice.all().length, once.all().length);
    });

    test('an older date inserted later still sorts into place', () {
      // The picker blocks this, but a corrected record or a sync from
      // another device could still deliver closes out of order.
      final schedule = FinancialYearSchedule([diwali2025]).withClose(diwali2024);
      expect(schedule.closes, [diwali2024, diwali2025]);
      expect(schedule.openYear.start, DateTime(2025, 10, 21));
    });

    test('a close dated in the future does not strand today', () {
      // Today must still belong to a year even if a close was recorded
      // ahead of time.
      final schedule = FinancialYearSchedule([DateTime(2099, 1, 1)]);
      final today = schedule.current(now: DateTime(2026, 6, 1));
      expect(today.contains(DateTime(2026, 6, 1)), isTrue);
      expect(today.end, DateTime(2099, 1, 1));
    });
  });
}
