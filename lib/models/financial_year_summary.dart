import 'app_settings_model.dart';
import 'carry_forward.dart';
import 'closing_position.dart';
import 'closing_stock.dart';
import 'expense_model.dart';
import 'financial_year.dart';
import 'invoice_model.dart';
import 'purchase_model.dart';
import 'withdrawal_model.dart';

/// Everything one financial year adds up to.
///
/// Computed from the records themselves every time it is read — nothing is
/// snapshotted or written anywhere. A back-dated bill entered next month
/// corrects the year it belongs to automatically, and closing or
/// re-opening a year re-slices the history without touching a single
/// record.
///
/// The rules here deliberately match DashboardViewModel, which reports the
/// open year. `financial_years_summary_test` holds the two to each other
/// so the history screen can never quietly disagree with the Dashboard.
class FinancialYearSummary {
  final FinancialYear year;

  /// Trading activity — these are the figures that start fresh each year.
  final int sellCount;
  final int purchaseCount;
  final double sellAmount;
  final double buyAmount;
  final double businessExpenses;

  /// Money taken out during this year and not yet returned.
  final double withdrawalsOutstanding;

  /// Stock position in carats.
  final double openingCarat;
  final double closingCarat;
  final double boughtCarat;
  final double soldCarat;

  /// Roj mel movement within the year. Not the cash balance, which is a
  /// running total across every year and belongs on the Dashboard.
  final double ledgerCredits;
  final double ledgerDebits;

  /// What the unsold stock was worth when this year closed, frozen at the
  /// close. Null when the year was shut before snapshots existed, or has
  /// never been valued — distinct from zero, which would claim the stock
  /// was worthless rather than unrecorded.
  final ClosingStock? closingStock;

  /// What the stock was worth when the year opened — the previous year's
  /// snapshot. Null for the first year, which had nothing before it.
  final ClosingStock? openingStock;

  /// Where the business stood when this year closed. Null for the open
  /// year, which has not closed, and for years shut before snapshots
  /// existed. Net Position is a running balance, so this records what it
  /// was rather than resetting it.
  final ClosingPosition? closingPosition;

  const FinancialYearSummary({
    required this.year,
    required this.sellCount,
    required this.purchaseCount,
    required this.sellAmount,
    required this.buyAmount,
    required this.businessExpenses,
    required this.withdrawalsOutstanding,
    required this.openingCarat,
    required this.closingCarat,
    required this.boughtCarat,
    required this.soldCarat,
    required this.ledgerCredits,
    required this.ledgerDebits,
    this.closingStock,
    this.openingStock,
    this.closingPosition,
  });

  /// Sell minus buy, where buy includes what the opening stock cost.
  double get salesProfit => sellAmount - buyAmount;

  /// Sales profit less money still out on loan from this year.
  double get netProfit => salesProfit - withdrawalsOutstanding;

  /// Whether anything at all happened in this year. A year with no
  /// activity still appears in the history — the run of years should read
  /// continuously — but can be shown muted.
  bool get isEmpty =>
      sellCount == 0 &&
      purchaseCount == 0 &&
      businessExpenses == 0 &&
      withdrawalsOutstanding == 0 &&
      ledgerCredits == 0 &&
      ledgerDebits == 0;

  static FinancialYearSummary compute({
    required FinancialYear year,
    required List<InvoiceModel> invoices,
    required List<PurchaseModel> purchases,
    required List<ExpenseModel> expenses,
    required List<WithdrawalModel> withdrawals,
    required AppSettingsModel settings,
    DateTime? now,
  }) {
    final inYearInvoices = invoices
        .where((i) => !i.isForOther && year.contains(i.invoiceDate))
        .toList();
    final inYearPurchases = purchases
        .where((p) => !p.isForOther && year.contains(p.buyDate))
        .toList();
    final inYearExpenses =
        expenses.where((e) => year.contains(e.expenseDate)).toList();
    final inYearWithdrawals =
        withdrawals.where((w) => year.contains(w.takenDate)).toList();

    // The hand-entered Opening values are a single global setting, not a
    // per-year record, so they can only describe the year currently open.
    // Applying them to history would stamp today's figure onto a year that
    // closed long ago.
    final isOpenYear = settings.currentFinancialYear(now: now) == year;
    final carried = CarryForward.compute(
      purchases: purchases,
      invoices: invoices,
      year: year,
    );

    double openingCarat;
    double openingAmount;
    if (isOpenYear &&
        (settings.manualOpeningCarat != 0 ||
            settings.manualOpeningSellCarat != 0)) {
      openingCarat =
          settings.manualOpeningCarat - settings.manualOpeningSellCarat;
      openingAmount = settings.manualOpeningAmount;
    } else if (isOpenYear && settings.manualOpeningAmount != 0) {
      openingCarat = carried.carat;
      openingAmount = settings.manualOpeningAmount;
    } else {
      openingCarat = carried.carat;
      // The valuation the previous year closed at, falling back to cost
      // only for years shut before snapshots existed — see
      // AppSettingsModel.openingStockValueFor.
      openingAmount =
          settings.openingStockValueFor(year) ?? carried.amount;
    }

    final boughtCarat =
        inYearPurchases.fold(0.0, (sum, p) => sum + p.totalCarat);
    final soldCarat =
        inYearInvoices.fold(0.0, (sum, i) => sum + i.totalCarat);
    final closing = openingCarat + boughtCarat - soldCarat;

    final sellAmount =
        (isOpenYear ? settings.manualOpeningSellAmount : 0.0) +
            inYearInvoices.fold(0.0, (sum, i) => sum + i.grandTotal);
    final buyAmount =
        openingAmount + inYearPurchases.fold(0.0, (sum, p) => sum + p.netAmount);

    return FinancialYearSummary(
      year: year,
      sellCount: inYearInvoices.length,
      purchaseCount: inYearPurchases.length,
      sellAmount: sellAmount,
      buyAmount: buyAmount,
      businessExpenses: inYearExpenses
          .where((e) => !e.isCredit && e.isBusinessExpense)
          .fold(0.0, (sum, e) => sum + e.amount),
      withdrawalsOutstanding: inYearWithdrawals
          .where((w) => !w.isReturned)
          .fold(0.0, (sum, w) => sum + w.amount),
      openingCarat: openingCarat,
      closingCarat: closing < 0 ? 0 : closing,
      boughtCarat: boughtCarat,
      soldCarat: soldCarat,
      ledgerCredits: inYearExpenses
          .where((e) => e.isCredit)
          .fold(0.0, (sum, e) => sum + e.amount),
      ledgerDebits: inYearExpenses
          .where((e) => !e.isCredit)
          .fold(0.0, (sum, e) => sum + e.amount),
      closingStock: settings.closingStockFor(year),
      openingStock: settings.openingStockFor(year),
      closingPosition: settings.closingPositionFor(year),
    );
  }

  @override
  String toString() =>
      'FinancialYearSummary(${year.label}, sells: $sellCount, '
      'purchases: $purchaseCount, net: $netProfit)';
}
