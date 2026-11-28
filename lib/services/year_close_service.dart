import 'package:flutter/foundation.dart';

import '../models/app_settings_model.dart';
import '../models/closing_position.dart';
import '../models/closing_stock.dart';
import '../models/expense_model.dart';
import '../models/invoice_model.dart';
import '../models/purchase_model.dart';
import 'expense_storage_service.dart';
import 'invoice_storage_service.dart';
import 'purchase_storage_service.dart';

/// Captures what cannot be recalculated later, at the moment a financial
/// year is closed.
///
/// Both the Purchase tab and the Sell tab offer the year-end control, and
/// a close from either must record the same thing. The Sell tab only
/// holds invoices, so the records needed for the position are read here
/// rather than depending on whichever screen the user happened to use.
class YearCloseService {
  /// Fills in a missing snapshot for the most recent close, but only when
  /// it can be proved correct.
  ///
  /// A year closed by an older build has no stock or position recorded,
  /// and those figures cannot be reconstructed for an arbitrary past
  /// date. There is one case where they can: if nothing has been traded
  /// or paid since the close, then today's figures *are* the figures as
  /// at the close. Backfilling then is exact, not an estimate.
  ///
  /// Returns updated settings, or null when nothing can safely be filled
  /// in — in which case the year keeps reading "not recorded" rather than
  /// showing a number that was guessed.
  static AppSettingsModel? backfillIfSafe({
    required AppSettingsModel settings,
    required List<InvoiceModel> invoices,
    required List<PurchaseModel> purchases,
    required List<ExpenseModel> expenses,
  }) {
    final lastClose = settings.yearEndSchedule.lastClose;
    if (lastClose == null) return null;

    final key = ClosingStock.keyFor(lastClose);
    final needsStock = !settings.closingStockByYearEnd.containsKey(key);
    final needsPosition = !settings.closingPositionByYearEnd.containsKey(key);
    if (!needsStock && !needsPosition) return null;

    bool after(DateTime d) =>
        DateTime(d.year, d.month, d.day).isAfter(lastClose);

    // Stock only moves when something is bought or sold.
    final tradedSince = invoices.any((i) => after(i.invoiceDate)) ||
        purchases.any((p) => after(p.buyDate));
    // The position also moves when cash changes hands.
    final cashMovedSince = expenses.any((e) => after(e.expenseDate));

    final stocks = Map<String, ClosingStock>.of(settings.closingStockByYearEnd);
    final positions =
        Map<String, ClosingPosition>.of(settings.closingPositionByYearEnd);

    var changed = false;
    if (needsStock && !tradedSince) {
      stocks[key] = settings.liveStockValuation;
      changed = true;
    }
    if (needsPosition && !tradedSince && !cashMovedSince) {
      positions[key] = ClosingPosition.compute(
        invoices: invoices,
        purchases: purchases,
        expenses: expenses,
      );
      changed = true;
    }
    if (!changed) return null;

    return settings.copyWith(
      closingStockByYearEnd: stocks,
      closingPositionByYearEnd: positions,
    );
  }

  /// Net Position as it stands right now.
  ///
  /// Returns null if the records cannot be read. A close must never be
  /// blocked by a failed snapshot — the year boundary is the important
  /// part, and a missing position reads as "not recorded" rather than as
  /// a wrong figure.
  static Future<ClosingPosition?> capturePosition() async {
    try {
      final results = await Future.wait([
        InvoiceStorageService.getAllInvoices(),
        PurchaseStorageService.getAllPurchases(),
        ExpenseStorageService.getAllExpenses(),
      ]);
      return ClosingPosition.compute(
        invoices: results[0] as List<InvoiceModel>,
        purchases: results[1] as List<PurchaseModel>,
        expenses: results[2] as List<ExpenseModel>,
      );
    } catch (e) {
      debugPrint('[YearClose] position snapshot failed: $e');
      return null;
    }
  }
}
