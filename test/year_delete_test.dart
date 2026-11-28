import 'package:flutter_test/flutter_test.dart';
import 'package:invoice_generator/models/app_settings_model.dart';
import 'package:invoice_generator/models/expense_model.dart';
import 'package:invoice_generator/models/invoice_model.dart';
import 'package:invoice_generator/models/purchase_model.dart';
import 'package:invoice_generator/models/withdrawal_model.dart';
import 'package:invoice_generator/viewmodels/financial_years_viewmodel.dart';

/// Deleting a year is the only destructive action in this feature and it
/// cannot be undone, so these cover the guards that decide whether it may
/// run at all — before any storage is touched.
void main() {
  final diwali2024 = DateTime(2024, 11, 1);
  final diwali2025 = DateTime(2025, 10, 20);

  final inOpenYear = DateTime(2025, 12, 1);
  final inClosedYear = DateTime(2025, 3, 1);
  final inFirstYear = DateTime(2024, 6, 1);

  InvoiceModel invoice(DateTime date, String id) => InvoiceModel()
    ..id = id
    ..invoiceDate = date
    ..items = [InvoiceItem()..carat = 10..rate = 1000];

  PurchaseModel purchase(DateTime date, String id) => PurchaseModel()
    ..id = id
    ..buyDate = date
    ..totalCarat = 10
    ..amountPerCarat = 800;

  ExpenseModel expense(DateTime date, String id) => ExpenseModel()
    ..id = id
    ..expenseDate = date
    ..amount = 500;

  WithdrawalModel withdrawal(DateTime date, String id) => WithdrawalModel()
    ..id = id
    ..takenDate = date
    ..amount = 2000;

  FinancialYearsViewModel build({AppSettingsModel? config}) =>
      FinancialYearsViewModel()
        ..seedForTest(
          invoices: [
            invoice(inOpenYear, 'inv-open'),
            invoice(inClosedYear, 'inv-closed'),
            invoice(inFirstYear, 'inv-first'),
          ],
          purchases: [
            purchase(inOpenYear, 'pur-open'),
            purchase(inClosedYear, 'pur-closed'),
          ],
          expenses: [expense(inClosedYear, 'exp-closed')],
          withdrawals: [withdrawal(inClosedYear, 'wit-closed')],
          settings: config ??
              (AppSettingsModel()..yearEndDates = [diwali2024, diwali2025]),
        );

  group('what may be deleted', () {
    test('a closed year with records can be deleted', () {
      final vm = build();
      final closed = vm.years[1].year;
      expect(closed.label, '2024-25');
      expect(vm.canDelete(closed), isTrue);
      expect(vm.blockedReasonFor(closed), isNull);
    });

    test('the open year cannot be deleted', () {
      // It holds live trading data; the Dashboard is reporting on it.
      final vm = build();
      expect(vm.canDelete(vm.openYear), isFalse);
      expect(vm.blockedReasonFor(vm.openYear), contains('open year'));
    });

    test('a year with nothing in it cannot be deleted', () {
      final vm = FinancialYearsViewModel()
        ..seedForTest(
          settings: AppSettingsModel()
            ..yearEndDates = [diwali2024, diwali2025],
        );
      final closed = vm.years[1].year;
      expect(vm.canDelete(closed), isFalse);
      expect(vm.blockedReasonFor(closed), contains('no records'));
    });

    test('a business that never closed cannot delete anything', () {
      // Its single year is the open one, so there is nothing to remove.
      final vm = build(config: AppSettingsModel());
      expect(vm.years, hasLength(1));
      expect(vm.canDelete(vm.years.single.year), isFalse);
    });
  });

  group('the guard holds even if the UI calls through', () {
    test('deleting the open year throws instead of wiping live data', () {
      final vm = build();
      expect(() => vm.deleteYear(vm.openYear), throwsStateError);
    });

    test('deleting an empty year throws', () {
      final vm = FinancialYearsViewModel()
        ..seedForTest(
          settings: AppSettingsModel()
            ..yearEndDates = [diwali2024, diwali2025],
        );
      expect(() => vm.deleteYear(vm.years[1].year), throwsStateError);
    });
  });

  group('what the confirmation is told', () {
    test('the record count covers all four kinds', () {
      final vm = build();
      final closed = vm.years[1].year;
      // 1 invoice + 1 purchase + 1 expense + 1 withdrawal
      expect(vm.recordCountIn(closed), 4);
    });

    test('it counts only the year being deleted', () {
      final vm = build();
      expect(vm.recordCountIn(vm.years[2].year), 1); // first year
      expect(vm.recordCountIn(vm.openYear), 2); // open year
    });

    test('the ids gathered are exactly that year\'s', () {
      final vm = build();
      final closed = vm.years[1].year;
      expect(vm.invoicesIn(closed).map((i) => i.id), ['inv-closed']);
      expect(vm.purchasesIn(closed).map((p) => p.id), ['pur-closed']);
      expect(vm.expensesIn(closed).map((e) => e.id), ['exp-closed']);
      expect(vm.withdrawalsIn(closed).map((w) => w.id), ['wit-closed']);
    });
  });
}
