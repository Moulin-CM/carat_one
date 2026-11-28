import 'package:flutter_test/flutter_test.dart';
import 'package:invoice_generator/models/app_settings_model.dart';
import 'package:invoice_generator/models/expense_model.dart';
import 'package:invoice_generator/models/invoice_model.dart';
import 'package:invoice_generator/models/purchase_model.dart';
import 'package:invoice_generator/models/withdrawal_model.dart';
import 'package:invoice_generator/viewmodels/dashboard_viewmodel.dart';
import 'package:invoice_generator/viewmodels/financial_years_viewmodel.dart';

/// The Financial Years screen reports every year; the Dashboard reports
/// the open one. They are computed by different code, so these tests hold
/// the open year's snapshot to the Dashboard figure-for-figure, and check
/// that closed years keep their own numbers.
void main() {
  final diwali2024 = DateTime(2024, 11, 1);
  final diwali2025 = DateTime(2025, 10, 20);

  InvoiceModel invoice(DateTime date,
          {double carat = 10, double rate = 1000, bool paid = false}) =>
      InvoiceModel()
        ..invoiceDate = date
        ..isManuallyMarkedPaid = paid
        ..items = [InvoiceItem()..carat = carat..rate = rate]
        ..cgstRate = 0
        ..sgstRate = 0
        ..igstRate = 0
        ..discountRate = 0
        ..brokerChargeRate = 0;

  PurchaseModel purchase(DateTime date,
          {double carat = 10, double perCarat = 800}) =>
      PurchaseModel()
        ..buyDate = date
        ..totalCarat = carat
        ..amountPerCarat = perCarat
        ..discount = 0;

  ExpenseModel expense(DateTime date,
          {double amount = 1000,
          bool isCredit = false,
          bool isBusiness = false}) =>
      ExpenseModel()
        ..expenseDate = date
        ..amount = amount
        ..isCredit = isCredit
        ..isBusinessExpense = isBusiness;

  WithdrawalModel withdrawal(DateTime taken,
          {double amount = 5000, bool returned = false}) =>
      WithdrawalModel()
        ..takenDate = taken
        ..amount = amount
        ..isReturned = returned;

  // A business with two closed years and one open.
  final settings = AppSettingsModel()
    ..yearEndDates = [diwali2024, diwali2025];

  final invoices = [
    invoice(DateTime(2024, 5, 1), carat: 3), // first year
    invoice(DateTime(2025, 2, 1), carat: 4), // 2024-25
    invoice(DateTime(2025, 6, 1), carat: 2), // 2024-25
    invoice(DateTime(2026, 1, 1), carat: 5), // open year
  ];
  final purchases = [
    purchase(DateTime(2024, 4, 1), carat: 10), // first year
    purchase(DateTime(2025, 1, 1), carat: 20), // 2024-25
    purchase(DateTime(2026, 2, 1), carat: 6), // open year
  ];
  final expenses = [
    expense(DateTime(2025, 3, 1), amount: 500, isBusiness: true),
    expense(DateTime(2026, 3, 1), amount: 900, isBusiness: true),
    expense(DateTime(2026, 3, 2), amount: 4000, isCredit: true),
  ];
  final withdrawals = [
    withdrawal(DateTime(2025, 5, 1), amount: 7000),
    withdrawal(DateTime(2026, 4, 1), amount: 2000),
  ];

  FinancialYearsViewModel buildYears({AppSettingsModel? config}) =>
      FinancialYearsViewModel()
        ..seedForTest(
          invoices: invoices,
          purchases: purchases,
          expenses: expenses,
          withdrawals: withdrawals,
          settings: config ?? settings,
        );

  DashboardViewModel buildDash({AppSettingsModel? config}) =>
      DashboardViewModel()
        ..seedForTest(
          invoices: invoices,
          purchases: purchases,
          expenses: expenses,
          withdrawals: withdrawals,
          settings: config ?? settings,
        );

  group('every year is listed', () {
    test('two closes produce three years, newest first', () {
      final years = buildYears().years;
      expect(years.map((y) => y.year.label).toList(),
          ['2025-26', '2024-25', 'Up to 2024']);
    });

    test('the open year leads the list even with no records', () {
      final vm = FinancialYearsViewModel()
        ..seedForTest(settings: settings);
      expect(vm.years.first.year.isOpen, isTrue);
      expect(vm.years.first.isEmpty, isTrue);
    });

    test('a business that never closed shows one open year', () {
      final vm = buildYears(config: AppSettingsModel());
      expect(vm.hasClosedAYear, isFalse);
      expect(vm.years, hasLength(1));
      // That single year holds everything ever recorded.
      expect(vm.years.single.sellCount, invoices.length);
    });
  });

  group('the open year matches the Dashboard exactly', () {
    test('counts, amounts and profit all agree', () {
      final open = buildYears().years.first;
      final dash = buildDash();

      expect(open.year.isOpen, isTrue);
      expect(open.sellCount, dash.totalSells);
      expect(open.purchaseCount, dash.totalPurchases);
      expect(open.sellAmount, closeTo(dash.totalSellAmount, 0.01));
      expect(open.buyAmount, closeTo(dash.totalBuyAmount, 0.01));
      expect(open.salesProfit, closeTo(dash.totalSalesProfit, 0.01));
      expect(open.businessExpenses,
          closeTo(dash.businessExpensesTotal, 0.01));
      expect(open.withdrawalsOutstanding,
          closeTo(dash.outstandingWithdrawals, 0.01));
      expect(open.netProfit, closeTo(dash.netProfitOrLoss, 0.01));
      expect(open.closingCarat, closeTo(dash.totalRemainingCarat, 0.01));
    });

    test('they still agree when opening values were typed by hand', () {
      final manual = AppSettingsModel()
        ..yearEndDates = [diwali2024, diwali2025]
        ..manualOpeningCarat = 25
        ..manualOpeningSellCarat = 5
        ..manualOpeningAmount = 19000;
      final open = buildYears(config: manual).years.first;
      final dash = buildDash(config: manual);

      expect(open.openingCarat, closeTo(dash.openingCaratNet, 0.01));
      expect(open.buyAmount, closeTo(dash.totalBuyAmount, 0.01));
      expect(open.closingCarat, closeTo(dash.totalRemainingCarat, 0.01));
    });
  });

  group('closed years keep their own figures', () {
    test('2024-25 reports only what happened in it', () {
      final y = buildYears().years[1];
      expect(y.year.label, '2024-25');
      expect(y.sellCount, 2); // Feb and Jun 2025
      expect(y.purchaseCount, 1); // Jan 2025
      expect(y.sellAmount, closeTo(6000, 0.01)); // (4 + 2) ct at 1000
      expect(y.businessExpenses, 500);
      expect(y.withdrawalsOutstanding, 7000);
    });

    test('its stock opens from the year before and closes into the next',
        () {
      final years = buildYears().years;
      final first = years[2]; // Up to 2024
      final second = years[1]; // 2024-25
      final open = years[0]; // 2025-26

      // 10 bought, 3 sold in the first year.
      expect(first.openingCarat, 0);
      expect(first.closingCarat, 7);

      // Carries 7 in, buys 20, sells 6.
      expect(second.openingCarat, 7);
      expect(second.closingCarat, 21);

      // Carries 21 in, buys 6, sells 5.
      expect(open.openingCarat, 21);
      expect(open.closingCarat, 22);
    });

    test('each year closes where the next one opens', () {
      final years = buildYears().years.reversed.toList(); // oldest first
      for (var i = 0; i < years.length - 1; i++) {
        expect(years[i].closingCarat, closeTo(years[i + 1].openingCarat, 0.01),
            reason: '${years[i].year.label} must hand over to '
                '${years[i + 1].year.label}');
      }
    });

    test('hand-typed opening values never leak into closed years', () {
      // They are a single global setting describing today, not history.
      final manual = AppSettingsModel()
        ..yearEndDates = [diwali2024, diwali2025]
        ..manualOpeningCarat = 999
        ..manualOpeningAmount = 999999;
      final closed = buildYears(config: manual).years[1];
      expect(closed.openingCarat, 7);
      expect(closed.buyAmount, lessThan(999999));
    });
  });

  group('drilling into a year', () {
    test('returns only that year\'s records, newest first', () {
      final vm = buildYears();
      final y2024 = vm.years[1].year;
      final bills = vm.invoicesIn(y2024);
      expect(bills, hasLength(2));
      expect(bills.first.invoiceDate, DateTime(2025, 6, 1));
      expect(bills.last.invoiceDate, DateTime(2025, 2, 1));
    });

    test('record count covers every kind', () {
      final vm = buildYears();
      final y2024 = vm.years[1].year;
      // 2 invoices + 1 purchase + 1 expense + 1 withdrawal
      expect(vm.recordCountIn(y2024), 5);
    });

    test('an empty year reports nothing to show', () {
      final vm = FinancialYearsViewModel()..seedForTest(settings: settings);
      expect(vm.recordCountIn(vm.openYear), 0);
    });
  });
}
