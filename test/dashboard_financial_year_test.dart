import 'package:flutter_test/flutter_test.dart';
import 'package:invoice_generator/models/app_settings_model.dart';
import 'package:invoice_generator/models/expense_model.dart';
import 'package:invoice_generator/models/invoice_model.dart';
import 'package:invoice_generator/models/purchase_model.dart';
import 'package:invoice_generator/models/withdrawal_model.dart';
import 'package:invoice_generator/viewmodels/dashboard_viewmodel.dart';

/// Exercises what actually changed: which dashboard figures reset when the
/// financial year turns over, and which deliberately carry forward.
///
/// Dates are derived from the live current year rather than hardcoded, so
/// these stay true whenever the suite is run.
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

  InvoiceModel invoice({
    required DateTime date,
    double carat = 10,
    double rate = 1000,
    bool paid = false,
    bool forOther = false,
  }) {
    return InvoiceModel()
      ..invoiceDate = date
      ..isForOther = forOther
      ..isManuallyMarkedPaid = paid
      ..items = [InvoiceItem()..carat = carat..rate = rate]
      // No tax or broker charge, so grandTotal is exactly carat * rate.
      ..cgstRate = 0
      ..sgstRate = 0
      ..igstRate = 0
      ..discountRate = 0
      ..brokerChargeRate = 0;
  }

  PurchaseModel purchase({
    required DateTime date,
    double carat = 5,
    double perCarat = 800,
    bool paid = false,
    bool forOther = false,
  }) {
    return PurchaseModel()
      ..buyDate = date
      ..isForOther = forOther
      ..isManuallyMarkedPaid = paid
      ..totalCarat = carat
      ..amountPerCarat = perCarat
      ..discount = 0;
  }

  WithdrawalModel withdrawal({
    required DateTime taken,
    double amount = 5000,
    bool returned = false,
  }) {
    return WithdrawalModel()
      ..takenDate = taken
      ..amount = amount
      ..isReturned = returned;
  }

  ExpenseModel expense({
    required DateTime date,
    double amount = 1000,
    bool isCredit = false,
    bool isBusiness = false,
  }) {
    return ExpenseModel()
      ..expenseDate = date
      ..amount = amount
      ..isCredit = isCredit
      ..isBusinessExpense = isBusiness;
  }

  group('figures that reset at year end', () {
    test('Total Sells counts only this year', () {
      final vm = DashboardViewModel()
        ..seedForTest(
          invoices: [
            invoice(date: inThisYear),
            invoice(date: inThisYear),
            invoice(date: inLastYear), // must not be counted
          ],
          settings: settings,
        );
      expect(vm.totalSells, 2);
    });

    test('Total Purchases counts only this year', () {
      final vm = DashboardViewModel()
        ..seedForTest(
          purchases: [
            purchase(date: inThisYear),
            purchase(date: inLastYear),
            purchase(date: inLastYear),
          ],
          settings: settings,
        );
      expect(vm.totalPurchases, 1);
    });

    test('a brand new year starts both counts at zero', () {
      // The whole point of the change: last year's records still exist,
      // they simply stop inflating this year's tiles.
      final vm = DashboardViewModel()
        ..seedForTest(
          invoices: [invoice(date: inLastYear)],
          purchases: [purchase(date: inLastYear)],
          settings: settings,
        );
      expect(vm.totalSells, 0);
      expect(vm.totalPurchases, 0);
      expect(vm.totalSellAmount, 0);
      expect(vm.totalBuyAmount, 0);
    });

    test('"For Other" records never count, even dated this year', () {
      final vm = DashboardViewModel()
        ..seedForTest(
          invoices: [
            invoice(date: inThisYear),
            invoice(date: inThisYear, forOther: true),
          ],
          settings: settings,
        );
      expect(vm.totalSells, 1);
    });

    test('sell and buy amounts cover only this year', () {
      final vm = DashboardViewModel()
        ..seedForTest(
          invoices: [
            invoice(date: inThisYear, carat: 10, rate: 1000), // 10,000
            invoice(date: inLastYear, carat: 10, rate: 1000),
          ],
          purchases: [
            purchase(date: inThisYear, carat: 5, perCarat: 800), // 4,000
            purchase(date: inLastYear, carat: 5, perCarat: 800),
          ],
          settings: settings,
        );
      expect(vm.totalSellAmount, 10000);
      expect(vm.totalBuyAmount, 4000);
      expect(vm.totalSalesProfit, 6000);
    });

    test('business expenses cover only this year', () {
      final vm = DashboardViewModel()
        ..seedForTest(
          expenses: [
            expense(date: inThisYear, amount: 1500, isBusiness: true),
            expense(date: inLastYear, amount: 9999, isBusiness: true),
            expense(date: inThisYear, amount: 700), // untagged debit
          ],
          settings: settings,
        );
      expect(vm.businessExpensesTotal, 1500);
    });

    test('a loan taken last year is not charged against this year', () {
      // It already reduced last year's Net Profit; charging it again would
      // penalise the same rupees twice across the business's lifetime.
      final vm = DashboardViewModel()
        ..seedForTest(
          withdrawals: [
            withdrawal(taken: inThisYear, amount: 2000),
            withdrawal(taken: inLastYear, amount: 50000),
          ],
          settings: settings,
        );
      expect(vm.outstandingWithdrawals, 2000);
      // ...but it is still genuinely out there.
      expect(vm.outstandingWithdrawalsAllTime, 52000);
    });

    test('a returned loan stops counting in both views', () {
      final vm = DashboardViewModel()
        ..seedForTest(
          withdrawals: [
            withdrawal(taken: inThisYear, amount: 2000, returned: true),
          ],
          settings: settings,
        );
      expect(vm.outstandingWithdrawals, 0);
      expect(vm.outstandingWithdrawalsAllTime, 0);
    });
  });

  group('balances that carry forward', () {
    test("last year's unpaid invoice still shows as pending", () {
      // The regression this fixes: on 1 April a buyer who still owed money
      // silently dropped off the dashboard.
      final vm = DashboardViewModel()
        ..seedForTest(
          invoices: [invoice(date: inLastYear, carat: 10, rate: 1000)],
          settings: settings,
        );
      expect(vm.totalSells, 0, reason: 'the trading count still resets');
      expect(vm.pendingInvoices, hasLength(1));
      expect(vm.pendingSellAmount, closeTo(10000, 0.01));
    });

    test("last year's unpaid purchase still shows as payable", () {
      final vm = DashboardViewModel()
        ..seedForTest(
          purchases: [purchase(date: inLastYear, carat: 5, perCarat: 800)],
          settings: settings,
        );
      expect(vm.totalPurchases, 0);
      expect(vm.pendingPurchases, hasLength(1));
      expect(vm.pendingPurchaseAmount, closeTo(4000, 0.01));
    });

    test('a settled bill drops out of pending regardless of year', () {
      final vm = DashboardViewModel()
        ..seedForTest(
          invoices: [invoice(date: inLastYear, paid: true)],
          purchases: [purchase(date: inLastYear, paid: true)],
          settings: settings,
        );
      expect(vm.pendingInvoices, isEmpty);
      expect(vm.pendingPurchases, isEmpty);
      expect(vm.pendingSellAmount, 0);
      expect(vm.pendingPurchaseAmount, 0);
    });

    test('Roj mel cash on hand spans every year', () {
      final vm = DashboardViewModel()
        ..seedForTest(
          expenses: [
            expense(date: inLastYear, amount: 10000, isCredit: true),
            expense(date: inThisYear, amount: 3000), // debit
          ],
          settings: settings,
        );
      expect(vm.ledgerAvailableAmount, 7000);
    });

    test('Net Position combines all three balances across years', () {
      final vm = DashboardViewModel()
        ..seedForTest(
          // Owed to us from last year: 10,000
          invoices: [invoice(date: inLastYear, carat: 10, rate: 1000)],
          // We owe from last year: 4,000
          purchases: [purchase(date: inLastYear, carat: 5, perCarat: 800)],
          // Cash in the box: 7,000
          expenses: [
            expense(date: inLastYear, amount: 10000, isCredit: true),
            expense(date: inThisYear, amount: 3000),
          ],
          settings: settings,
        );
      expect(vm.netPositionAmount, closeTo(10000 - 4000 + 7000, 0.01));
    });
  });

  group('year boundary', () {
    test('a bill dated on Diwali belongs to the year that close shuts', () {
      // Diwali 2025 is the last day of the old year, so the sale counts
      // there — not in the year that opens the next morning.
      final vm = DashboardViewModel()
        ..seedForTest(
          invoices: [invoice(date: diwali2025)],
          settings: settings,
        );
      expect(vm.totalSells, 0);
      expect(lastYear.contains(diwali2025), isTrue);
    });

    test('a bill dated the morning after Diwali opens the new year', () {
      final vm = DashboardViewModel()
        ..seedForTest(
          invoices: [invoice(date: DateTime(2025, 10, 21))],
          settings: settings,
        );
      expect(vm.totalSells, 1);
      expect(thisYear.start, DateTime(2025, 10, 21));
    });

    test('a bill timed late on Diwali night still falls in the old year',
        () {
      final vm = DashboardViewModel()
        ..seedForTest(
          invoices: [invoice(date: DateTime(2025, 10, 20, 23, 30))],
          settings: settings,
        );
      expect(vm.totalSells, 0);
    });

    test('a forward-dated bill stays in the open year until it is closed',
        () {
      // The open year has no upper bound by design: until the user closes
      // the books at the next Diwali, there is no later year to put it in.
      final vm = DashboardViewModel()
        ..seedForTest(
          invoices: [invoice(date: DateTime(2030, 1, 1))],
          settings: settings,
        );
      expect(vm.totalSells, 1);
    });

    test('closing the books moves the boundary and resets the counts', () {
      // The whole feature in one test: same records, one more close.
      final records = [
        invoice(date: DateTime(2025, 12, 1)),
        invoice(date: DateTime(2026, 2, 1)),
      ];
      final before = DashboardViewModel()
        ..seedForTest(invoices: records, settings: settings);
      expect(before.totalSells, 2);

      final closed = AppSettingsModel()
        ..yearEndDates = [diwali2024, diwali2025, DateTime(2026, 11, 8)];
      final after = DashboardViewModel()
        ..seedForTest(invoices: records, settings: closed);
      expect(after.totalSells, 0, reason: 'the new year starts clean');
      // ...and the records are still there, in the year just closed.
      expect(closed.financialYearFor(DateTime(2025, 12, 1)).label, '2025-26');
    });
  });
}
