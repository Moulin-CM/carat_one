import 'package:flutter_test/flutter_test.dart';
import 'package:invoice_generator/models/app_settings_model.dart';
import 'package:invoice_generator/models/closing_position.dart';
import 'package:invoice_generator/models/closing_stock.dart';
import 'package:invoice_generator/models/expense_model.dart';
import 'package:invoice_generator/models/invoice_model.dart';
import 'package:invoice_generator/models/purchase_model.dart';
import 'package:invoice_generator/viewmodels/dashboard_viewmodel.dart';
import 'package:invoice_generator/viewmodels/financial_years_viewmodel.dart';

/// Net Position keeps running on the Dashboard — unpaid bills and cash in
/// hand do not change because the year turned over. What each year closed
/// on is recorded separately, because it cannot be recalculated later.
void main() {
  final close = DateTime(2026, 11, 13);

  InvoiceModel invoice({
    double carat = 10,
    double rate = 1000,
    bool paid = false,
    bool forOther = false,
  }) =>
      InvoiceModel()
        ..invoiceDate = DateTime(2026, 6, 1)
        ..isManuallyMarkedPaid = paid
        ..isForOther = forOther
        ..items = [InvoiceItem()..carat = carat..rate = rate]
        ..cgstRate = 0
        ..sgstRate = 0
        ..igstRate = 0
        ..discountRate = 0
        ..brokerChargeRate = 0;

  PurchaseModel purchase({
    double carat = 10,
    double perCarat = 800,
    bool paid = false,
    bool forOther = false,
  }) =>
      PurchaseModel()
        ..buyDate = DateTime(2026, 6, 1)
        ..isManuallyMarkedPaid = paid
        ..isForOther = forOther
        ..totalCarat = carat
        ..amountPerCarat = perCarat
        ..discount = 0;

  ExpenseModel expense(double amount, {bool isCredit = false}) =>
      ExpenseModel()
        ..expenseDate = DateTime(2026, 6, 1)
        ..amount = amount
        ..isCredit = isCredit;

  group('computing the position', () {
    test('receivables minus payables plus cash', () {
      final p = ClosingPosition.compute(
        invoices: [invoice(carat: 10, rate: 1000)], // 10,000 owed to us
        purchases: [purchase(carat: 5, perCarat: 800)], // 4,000 we owe
        expenses: [expense(10000, isCredit: true), expense(3000)],
      );
      expect(p.receivable, closeTo(10000, 0.01));
      expect(p.payable, closeTo(4000, 0.01));
      expect(p.cash, 7000);
      expect(p.netPosition, closeTo(13000, 0.01));
    });

    test('settled bills drop out of both sides', () {
      final p = ClosingPosition.compute(
        invoices: [invoice(paid: true)],
        purchases: [purchase(paid: true)],
        expenses: const [],
      );
      expect(p.receivable, 0);
      expect(p.payable, 0);
    });

    test('"For Other" records never count', () {
      final p = ClosingPosition.compute(
        invoices: [invoice(forOther: true)],
        purchases: [purchase(forOther: true)],
        expenses: const [],
      );
      expect(p, ClosingPosition.zero);
    });

    test('cash can be negative when debits exceed credits', () {
      final p = ClosingPosition.compute(
        invoices: const [],
        purchases: const [],
        expenses: [expense(500), expense(200)],
      );
      expect(p.cash, -700);
      expect(p.netPosition, -700);
    });

    test('the real figures from the 13 Nov 2026 close', () {
      // Nothing owed either way; position is purely the Roj mel cash.
      const credits = 30220638.0;
      const debits = 29625688.0;
      final p = ClosingPosition.compute(
        invoices: const [],
        purchases: const [],
        expenses: [expense(credits, isCredit: true), expense(debits)],
      );
      expect(p.netPosition, closeTo(594950, 0.01));
    });
  });

  group('it matches the Dashboard', () {
    test('the live figure and a snapshot taken now agree', () {
      // The snapshot must capture exactly what the Dashboard was showing,
      // or history would disagree with the screen it was taken from.
      final invoices = [invoice(carat: 10, rate: 1000)];
      final purchases = [purchase(carat: 5, perCarat: 800)];
      final expenses = [expense(10000, isCredit: true), expense(3000)];

      final dash = DashboardViewModel()
        ..seedForTest(
          invoices: invoices,
          purchases: purchases,
          expenses: expenses,
          settings: AppSettingsModel(),
        );
      final snapshot = ClosingPosition.compute(
        invoices: invoices,
        purchases: purchases,
        expenses: expenses,
      );

      expect(snapshot.receivable, closeTo(dash.pendingSellAmount, 0.01));
      expect(snapshot.payable, closeTo(dash.pendingPurchaseAmount, 0.01));
      expect(snapshot.cash, closeTo(dash.ledgerAvailableAmount, 0.01));
      expect(snapshot.netPosition, closeTo(dash.netPositionAmount, 0.01));
    });
  });

  group('storing it against a year', () {
    AppSettingsModel configured() => AppSettingsModel()
      ..yearEndDates = [close]
      ..closingPositionByYearEnd = {
        ClosingStock.keyFor(close):
            const ClosingPosition(receivable: 0, payable: 0, cash: 594950),
      };

    test('the closed year reports the position it ended on', () {
      final s = configured();
      final closed = s.financialYearFor(close);
      expect(s.closingPositionFor(closed)!.netPosition, 594950);
    });

    test('the open year has no closing position yet', () {
      final s = configured();
      expect(s.closingPositionFor(s.yearEndSchedule.openYear), isNull);
    });

    test('a year closed before snapshots existed reports null', () {
      final s = AppSettingsModel()..yearEndDates = [close];
      expect(s.closingPositionFor(s.financialYearFor(close)), isNull);
    });

    test('it survives a round trip through storage', () {
      final restored = AppSettingsModel.fromJson(configured().toJson());
      final closed = restored.financialYearFor(close);
      expect(restored.closingPositionFor(closed)!.cash, 594950);
    });

    test('a malformed entry is skipped, not fatal', () {
      final restored = AppSettingsModel.fromJson({
        'closingPositionByYearEnd': {
          '2026-11-13': {'receivable': 0, 'payable': 0, 'cash': 594950},
          '2025-10-20': 'not-an-object',
        },
      });
      expect(restored.closingPositionByYearEnd, hasLength(1));
    });

    test('the history screen reports it per year', () {
      final vm = FinancialYearsViewModel()
        ..seedForTest(settings: configured());
      final years = vm.years; // newest first
      expect(years.first.closingPosition, isNull, reason: 'open year');
      expect(years[1].closingPosition!.netPosition, 594950);
    });
  });

  _thisYearsMovement();
  _freshStartArithmetic();

  group('the Dashboard still carries it forward', () {
    test('a snapshot does not zero the live position', () {
      // The cash is still in the box after the year closes.
      final s = AppSettingsModel()
        ..yearEndDates = [close]
        ..closingPositionByYearEnd = {
          ClosingStock.keyFor(close):
              const ClosingPosition(receivable: 0, payable: 0, cash: 594950),
        };
      final dash = DashboardViewModel()
        ..seedForTest(
          expenses: [expense(594950, isCredit: true)],
          settings: s,
        );
      expect(dash.netPositionAmount, 594950,
          reason: 'the live figure keeps counting past the close');
    });
  });
}

/// Net Position keeps running, so "how is this year doing?" is answered by
/// comparing today's position against what the year opened with.
void _thisYearsMovement() {
  final close = DateTime(2026, 11, 13);

  ExpenseModel cash(double amount, {bool isCredit = true}) => ExpenseModel()
    ..expenseDate = DateTime(2026, 12, 1)
    ..amount = amount
    ..isCredit = isCredit;

  AppSettingsModel closedWith(double openingCash) => AppSettingsModel()
    ..yearEndDates = [close]
    ..closingPositionByYearEnd = {
      ClosingStock.keyFor(close):
          ClosingPosition(receivable: 0, payable: 0, cash: openingCash),
    };

  group('this year\'s movement', () {
    test('a year that has done nothing yet shows no change', () {
      // Carried in 5,94,950 and nothing has happened since.
      final vm = DashboardViewModel()
        ..seedForTest(
          expenses: [cash(594950)],
          settings: closedWith(594950),
        );
      expect(vm.netPositionAmount, 594950);
      expect(vm.netPositionThisYear, 0);
    });

    test('money earned this year shows as the gain', () {
      final vm = DashboardViewModel()
        ..seedForTest(
          expenses: [cash(594950), cash(50000)],
          settings: closedWith(594950),
        );
      expect(vm.netPositionAmount, 644950);
      expect(vm.netPositionThisYear, 50000);
    });

    test('money spent this year shows as a loss', () {
      final vm = DashboardViewModel()
        ..seedForTest(
          expenses: [cash(594950), cash(20000, isCredit: false)],
          settings: closedWith(594950),
        );
      expect(vm.netPositionThisYear, -20000);
    });

    test('with no opening snapshot the movement is unknown, not zero', () {
      // Reporting the whole carried-in position as this year's gain would
      // be badly wrong, so the figure is withheld instead.
      final vm = DashboardViewModel()
        ..seedForTest(
          expenses: [cash(594950)],
          settings: AppSettingsModel()..yearEndDates = [close],
        );
      expect(vm.netPositionAmount, 594950);
      expect(vm.netPositionThisYear, isNull);
      expect(vm.openingPosition, isNull);
    });

    test('a business that never closed has no movement figure', () {
      final vm = DashboardViewModel()
        ..seedForTest(expenses: [cash(1000)], settings: AppSettingsModel());
      expect(vm.netPositionThisYear, isNull);
    });
  });
}

/// A new year must start at zero and move only on new trading. The case
/// that decides whether the arithmetic is sound: settling a debt carried
/// in from last year must NOT register as this year's gain — it only
/// turns a receivable into cash.
void _freshStartArithmetic() {
  final close = DateTime(2026, 11, 13);

  InvoiceModel bill({
    required double carat,
    required double rate,
    bool paid = false,
    DateTime? on,
  }) =>
      InvoiceModel()
        ..invoiceDate = on ?? DateTime(2026, 12, 1)
        ..isManuallyMarkedPaid = paid
        ..items = [InvoiceItem()..carat = carat..rate = rate]
        ..cgstRate = 0
        ..sgstRate = 0
        ..igstRate = 0
        ..discountRate = 0
        ..brokerChargeRate = 0;

  ExpenseModel cash(double amount, {bool isCredit = true}) => ExpenseModel()
    ..expenseDate = DateTime(2026, 12, 1)
    ..amount = amount
    ..isCredit = isCredit;

  AppSettingsModel openedAt(ClosingPosition opening) => AppSettingsModel()
    ..yearEndDates = [close]
    ..closingPositionByYearEnd = {ClosingStock.keyFor(close): opening};

  group('a fresh start begins at zero', () {
    test('everything settled at close, nothing traded since', () {
      // All payments received, all payments paid: only cash carried in.
      final vm = DashboardViewModel()
        ..seedForTest(
          expenses: [cash(594950)],
          settings: openedAt(
              const ClosingPosition(receivable: 0, payable: 0, cash: 594950)),
        );
      expect(vm.netPositionThisYear, 0, reason: 'fresh start reads zero');
      expect(vm.netPositionAmount, 594950,
          reason: 'the cash is still really there');
      expect(vm.openingNetPosition, 594950);
    });

    test('a sale on credit moves the year forward', () {
      final vm = DashboardViewModel()
        ..seedForTest(
          invoices: [bill(carat: 10, rate: 10000)], // 1,00,000 receivable
          expenses: [cash(594950)],
          settings: openedAt(
              const ClosingPosition(receivable: 0, payable: 0, cash: 594950)),
        );
      expect(vm.netPositionThisYear, closeTo(100000, 0.01));
    });

    test('collecting that sale does not move it again', () {
      // Receivable becomes cash. The position is unchanged — this is the
      // double-count the naive "year-scoped cash" approach would hit.
      final vm = DashboardViewModel()
        ..seedForTest(
          invoices: [bill(carat: 10, rate: 10000, paid: true)],
          expenses: [cash(594950), cash(100000)],
          settings: openedAt(
              const ClosingPosition(receivable: 0, payable: 0, cash: 594950)),
        );
      expect(vm.netPositionThisYear, closeTo(100000, 0.01),
          reason: 'still 1,00,000 — collecting is not a second gain');
    });
  });

  group('debts carried in do not distort the year', () {
    test('last year closed owing and owed; nothing traded since', () {
      final vm = DashboardViewModel()
        ..seedForTest(
          // The same unpaid bill that was outstanding at the close.
          invoices: [bill(carat: 20, rate: 10000, on: DateTime(2026, 6, 1))],
          expenses: [cash(500000)],
          settings: openedAt(const ClosingPosition(
              receivable: 200000, payable: 0, cash: 500000)),
        );
      expect(vm.netPositionThisYear, closeTo(0, 0.01),
          reason: 'carrying a debt in is not this year\'s doing');
    });

    test('collecting a debt carried in from last year changes nothing', () {
      final vm = DashboardViewModel()
        ..seedForTest(
          invoices: [
            bill(carat: 20, rate: 10000, on: DateTime(2026, 6, 1), paid: true)
          ],
          // The 2,00,000 has landed in the box.
          expenses: [cash(500000), cash(200000)],
          settings: openedAt(const ClosingPosition(
              receivable: 200000, payable: 0, cash: 500000)),
        );
      expect(vm.netPositionThisYear, closeTo(0, 0.01));
      expect(vm.netPositionAmount, closeTo(700000, 0.01),
          reason: 'the total is unchanged — a receivable became cash');
    });
  });

  group('without a baseline it does not fake a zero', () {
    test('no closed year means the running total is shown instead', () {
      final vm = DashboardViewModel()
        ..seedForTest(
          expenses: [cash(594950)],
          settings: AppSettingsModel(),
        );
      expect(vm.netPositionThisYear, isNull);
      expect(vm.hasPositionBaseline, isFalse);
      expect(vm.netPositionAmount, 594950);
    });
  });
}
