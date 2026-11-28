import 'package:flutter_test/flutter_test.dart';
import 'package:invoice_generator/models/app_settings_model.dart';
import 'package:invoice_generator/models/closing_position.dart';
import 'package:invoice_generator/models/closing_stock.dart';
import 'package:invoice_generator/models/expense_model.dart';
import 'package:invoice_generator/models/invoice_model.dart';
import 'package:invoice_generator/models/purchase_model.dart';
import 'package:invoice_generator/models/stock_valuation_item.dart';
import 'package:invoice_generator/services/year_close_service.dart';

/// A year closed by an older build has no snapshot, and the figures as at
/// that date cannot normally be reconstructed. The one exception: if
/// nothing has happened since the close, today's figures *are* the
/// closing figures. These cover that rule — and the cases where guessing
/// would be wrong.
void main() {
  final close = DateTime(2026, 11, 13);
  final beforeClose = DateTime(2026, 6, 1);
  final afterClose = DateTime(2026, 12, 1);

  InvoiceModel invoice(DateTime on, {double carat = 10, double rate = 1000}) =>
      InvoiceModel()
        ..invoiceDate = on
        ..items = [InvoiceItem()..carat = carat..rate = rate]
        ..cgstRate = 0
        ..sgstRate = 0
        ..igstRate = 0
        ..discountRate = 0
        ..brokerChargeRate = 0;

  PurchaseModel purchase(DateTime on) => PurchaseModel()
    ..buyDate = on
    ..totalCarat = 10
    ..amountPerCarat = 800
    ..discount = 0;

  ExpenseModel expense(DateTime on, {double amount = 1000}) => ExpenseModel()
    ..expenseDate = on
    ..amount = amount
    ..isCredit = true;

  /// A year closed the old way: legacy date, no snapshots.
  AppSettingsModel legacyClose() => AppSettingsModel()
    ..yearEndDate = close
    ..stockValuationItems = [
      StockValuationItem(
          itemName: 'lot', carats: 404.18, ratePerCarat: 3359.2),
    ];

  group('it fills in automatically when that is exact', () {
    test('nothing traded or paid since the close', () {
      final result = YearCloseService.backfillIfSafe(
        settings: legacyClose(),
        invoices: [invoice(beforeClose)],
        purchases: [purchase(beforeClose)],
        expenses: [expense(beforeClose)],
      );
      expect(result, isNotNull, reason: 'safe to fill in');
      final key = ClosingStock.keyFor(close);
      expect(result!.closingStockByYearEnd[key]!.carats, 404.18);
      expect(result.closingPositionByYearEnd[key], isNotNull);
    });

    test('the filled-in stock equals today\'s valuation', () {
      final settings = legacyClose();
      final result = YearCloseService.backfillIfSafe(
        settings: settings,
        invoices: const [],
        purchases: const [],
        expenses: const [],
      )!;
      expect(result.closingStockByYearEnd[ClosingStock.keyFor(close)],
          settings.liveStockValuation);
    });

    test('a record exactly on the closing day does not block it', () {
      // The closing day belongs to the year being closed, so it is not
      // activity "since" the close.
      final result = YearCloseService.backfillIfSafe(
        settings: legacyClose(),
        invoices: [invoice(close)],
        purchases: const [],
        expenses: const [],
      );
      expect(result, isNotNull);
    });
  });

  group('it refuses to guess', () {
    test('a sale after the close blocks the stock figure', () {
      // Stock has moved since, so today's valuation is not the closing one.
      final result = YearCloseService.backfillIfSafe(
        settings: legacyClose(),
        invoices: [invoice(afterClose)],
        purchases: const [],
        expenses: const [],
      );
      expect(result, isNull);
    });

    test('a purchase after the close blocks it too', () {
      final result = YearCloseService.backfillIfSafe(
        settings: legacyClose(),
        invoices: const [],
        purchases: [purchase(afterClose)],
        expenses: const [],
      );
      expect(result, isNull);
    });

    test('cash moved since blocks the position but not the stock', () {
      // Buying and selling is what changes stock; a Roj mel entry is not.
      final result = YearCloseService.backfillIfSafe(
        settings: legacyClose(),
        invoices: const [],
        purchases: const [],
        expenses: [expense(afterClose)],
      );
      expect(result, isNotNull);
      final key = ClosingStock.keyFor(close);
      expect(result!.closingStockByYearEnd[key], isNotNull,
          reason: 'stock is unaffected by a cash entry');
      expect(result.closingPositionByYearEnd[key], isNull,
          reason: 'the position has moved and cannot be reconstructed');
    });
  });

  group('it does nothing when there is nothing to do', () {
    test('a year already snapshotted is left alone', () {
      final settings = legacyClose()
        ..closingStockByYearEnd = {
          ClosingStock.keyFor(close):
              const ClosingStock(carats: 1, value: 2),
        }
        ..closingPositionByYearEnd = {
          ClosingStock.keyFor(close): ClosingPosition.zero,
        };
      expect(
        YearCloseService.backfillIfSafe(
          settings: settings,
          invoices: const [],
          purchases: const [],
          expenses: const [],
        ),
        isNull,
        reason: 'no repeated writes on every load',
      );
    });

    test('a business that never closed has nothing to fill', () {
      expect(
        YearCloseService.backfillIfSafe(
          settings: AppSettingsModel(),
          invoices: const [],
          purchases: const [],
          expenses: const [],
        ),
        isNull,
      );
    });
  });
}
