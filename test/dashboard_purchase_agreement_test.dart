import 'package:flutter_test/flutter_test.dart';
import 'package:invoice_generator/models/app_settings_model.dart';
import 'package:invoice_generator/models/invoice_model.dart';
import 'package:invoice_generator/models/purchase_model.dart';
import 'package:invoice_generator/models/withdrawal_model.dart';
import 'package:invoice_generator/viewmodels/dashboard_viewmodel.dart';
import 'package:invoice_generator/viewmodels/purchase_viewmodel.dart';

/// The Dashboard and the Purchase tab show the same Remaining Carat and the
/// same Net Profit from two separate view models. Their doc comments
/// promise they "never disagree"; these tests hold them to it across the
/// year boundary and the carry-forward rules, where they are most likely
/// to drift apart.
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
  }) =>
      InvoiceModel()
        ..invoiceDate = date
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
  }) =>
      PurchaseModel()
        ..buyDate = date
        ..totalCarat = carat
        ..amountPerCarat = perCarat
        ..discount = 0;

  /// Builds both view models over identical data.
  ({DashboardViewModel dash, PurchaseViewModel purch}) pair({
    List<PurchaseModel> purchases = const [],
    List<InvoiceModel> invoices = const [],
    List<WithdrawalModel> withdrawals = const [],
    AppSettingsModel? config,
  }) {
    final cfg = config ?? settings;
    return (
      dash: DashboardViewModel()
        ..seedForTest(
          purchases: purchases,
          invoices: invoices,
          withdrawals: withdrawals,
          settings: cfg,
        ),
      purch: PurchaseViewModel()
        ..seedForTest(
          purchases: purchases,
          invoices: invoices,
          withdrawals: withdrawals,
          settings: cfg,
        ),
    );
  }

  test('Remaining Carat agrees with only this year\'s trading', () {
    final p = pair(
      purchases: [purchase(date: inThisYear, carat: 10)],
      invoices: [invoice(date: inThisYear, carat: 3)],
    );
    expect(p.dash.totalRemainingCarat, 7);
    expect(p.purch.totalRemainingCarat, p.dash.totalRemainingCarat);
  });

  test('Remaining Carat agrees on stock carried across the year end', () {
    final p = pair(
      purchases: [purchase(date: inLastYear, carat: 10)],
      invoices: [invoice(date: inLastYear, carat: 4)],
    );
    expect(p.dash.totalRemainingCarat, 6);
    expect(p.purch.totalRemainingCarat, p.dash.totalRemainingCarat);
  });

  test('Remaining Carat agrees when this year sells prior-year stock', () {
    final p = pair(
      purchases: [purchase(date: inLastYear, carat: 10)],
      invoices: [
        invoice(date: inLastYear, carat: 4),
        invoice(date: inThisYear, carat: 2),
      ],
    );
    expect(p.dash.totalRemainingCarat, 4);
    expect(p.purch.totalRemainingCarat, p.dash.totalRemainingCarat);
  });

  test('Remaining Carat agrees when opening values were typed by hand', () {
    final manual = AppSettingsModel()
      ..yearEndDates = [diwali2024, diwali2025]
      ..manualOpeningCarat = 25
      ..manualOpeningSellCarat = 5;
    final p = pair(
      purchases: [
        purchase(date: inLastYear, carat: 10),
        purchase(date: inThisYear, carat: 2),
      ],
      invoices: [invoice(date: inThisYear, carat: 3)],
      config: manual,
    );
    // 25 − 5 opening + 2 bought − 3 sold = 19, and no automatic figure
    // sneaking in on top.
    expect(p.dash.totalRemainingCarat, 19);
    expect(p.purch.totalRemainingCarat, p.dash.totalRemainingCarat);
  });

  test('buy totals agree, including the cost of carried stock', () {
    final p = pair(
      purchases: [
        purchase(date: inLastYear, carat: 10, perCarat: 800),
        purchase(date: inThisYear, carat: 5, perCarat: 900),
      ],
      invoices: [invoice(date: inLastYear, carat: 4)],
    );
    // 6 ct carried at 800 = 4,800, plus 5 ct bought this year at 900.
    expect(p.dash.totalBuyAmount, closeTo(4800 + 4500, 0.01));
    expect(p.purch.openingTotalAmount, closeTo(p.dash.totalBuyAmount, 0.01));
  });

  test('sell totals agree', () {
    final p = pair(
      invoices: [
        invoice(date: inThisYear, carat: 6, rate: 1000),
        invoice(date: inLastYear, carat: 99, rate: 1000),
      ],
    );
    expect(p.dash.totalSellAmount, closeTo(6000, 0.01));
    expect(p.purch.totalSellAmount, closeTo(p.dash.totalSellAmount, 0.01));
  });

  test('outstanding withdrawals agree and both ignore last year\'s loan',
      () {
    final p = pair(
      withdrawals: [
        WithdrawalModel()
          ..takenDate = inThisYear
          ..amount = 2000,
        WithdrawalModel()
          ..takenDate = inLastYear
          ..amount = 50000,
      ],
    );
    expect(p.dash.outstandingWithdrawals, 2000);
    expect(p.purch.outstandingWithdrawals, p.dash.outstandingWithdrawals);
    expect(p.dash.outstandingWithdrawalsAllTime, 52000);
    expect(p.purch.outstandingWithdrawalsAllTime, 52000);
  });
}
