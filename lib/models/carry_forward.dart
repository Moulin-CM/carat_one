import 'financial_year.dart';
import 'invoice_model.dart';
import 'purchase_model.dart';

/// Stock carried into a financial year from everything that came before it.
///
/// Without this, unsold stock vanished every 1 April: the opening tiles
/// counted only purchases dated inside the new year, so diamonds bought in
/// March and still sitting in the safe in April simply stopped existing
/// unless the user retyped them by hand into the Opening Carat card.
///
/// Computed from the records themselves rather than stored, so it stays
/// correct when a back-dated bill is added later or the year-end date is
/// changed. Nothing is written, nothing is deleted.
class CarryForward {
  /// Unsold carats brought in from earlier years.
  final double carat;

  /// What those carats cost, valued at the average rate actually paid for
  /// stock in earlier years.
  final double amount;

  const CarryForward({required this.carat, required this.amount});

  static const CarryForward zero = CarryForward(carat: 0, amount: 0);

  bool get isZero => carat == 0 && amount == 0;

  /// Opening stock for [year]: everything bought before it opened, less
  /// everything sold before it opened.
  ///
  /// "For Other" records are excluded, as they are from every other
  /// financial figure — they are kept for reference and never affect
  /// stock or money.
  ///
  /// The result is floored at zero. A negative balance would mean more was
  /// sold than bought in the records available, which happens when a
  /// business starts using the app mid-stream and its earliest purchases
  /// were never entered; showing a negative opening stock would be
  /// misleading, so it reads as nothing carried in.
  static CarryForward compute({
    required List<PurchaseModel> purchases,
    required List<InvoiceModel> invoices,
    required FinancialYear year,
  }) {
    // The first year reaches back to the very first record, so there is
    // nothing before it to carry in. This is the normal state until the
    // books are closed for the first time at Diwali.
    final yearStart = year.start;
    if (yearStart == null) return zero;

    var boughtCarat = 0.0;
    var boughtAmount = 0.0;
    for (final p in purchases) {
      if (p.isForOther) continue;
      if (!p.buyDate.isBefore(yearStart)) continue;
      boughtCarat += p.totalCarat;
      boughtAmount += p.netAmount;
    }

    var soldCarat = 0.0;
    for (final inv in invoices) {
      if (inv.isForOther) continue;
      if (!inv.invoiceDate.isBefore(yearStart)) continue;
      soldCarat += inv.totalCarat;
    }

    final remaining = boughtCarat - soldCarat;
    if (remaining <= 0) return zero;

    // Value the carried stock at what prior stock actually cost on
    // average, so the opening amount moves in step with the opening carat
    // instead of being a free-floating number.
    final averageRate = boughtCarat > 0 ? boughtAmount / boughtCarat : 0.0;
    return CarryForward(carat: remaining, amount: remaining * averageRate);
  }

  @override
  String toString() => 'CarryForward(carat: $carat, amount: $amount)';
}
