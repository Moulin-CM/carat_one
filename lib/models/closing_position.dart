import 'expense_model.dart';
import 'invoice_model.dart';
import 'purchase_model.dart';

/// Where the business stood when a financial year was closed.
///
/// Net Position is a running balance — unpaid bills and cash in hand do
/// not change because the year turned over — so the Dashboard keeps
/// showing it live. This records what it *was* on each closing day, so a
/// past year can report the position it ended on.
///
/// It has to be frozen rather than recalculated later. Payments made as
/// installments carry a date, but "Mark as Paid" entries and older
/// records do not, so a bill settled last week would look as though it
/// had been settled years ago and any reconstructed history would be
/// wrong.
class ClosingPosition {
  /// Money buyers still owed.
  final double receivable;

  /// Money still owed to sellers.
  final double payable;

  /// Cash in the Roj mel day-book: credits received less debits paid.
  final double cash;

  const ClosingPosition({
    required this.receivable,
    required this.payable,
    required this.cash,
  });

  static const ClosingPosition zero =
      ClosingPosition(receivable: 0, payable: 0, cash: 0);

  /// Receivables plus cash, less what is owed out — the same arithmetic
  /// as DashboardViewModel.netPositionAmount.
  double get netPosition => receivable - payable + cash;

  bool get isZero => receivable == 0 && payable == 0 && cash == 0;

  ClosingPosition.fromJson(Map<String, dynamic> json)
      : receivable = (json['receivable'] ?? 0.0).toDouble(),
        payable = (json['payable'] ?? 0.0).toDouble(),
        cash = (json['cash'] ?? 0.0).toDouble();

  Map<String, dynamic> toJson() =>
      {'receivable': receivable, 'payable': payable, 'cash': cash};

  /// The position as it stands right now, across every year.
  ///
  /// Mirrors DashboardViewModel exactly: "For Other" records are
  /// excluded, each bill is priced at its own rate so mixed-rate
  /// inventory sums accurately, and cash spans all years because the box
  /// does not empty at a year end.
  static ClosingPosition compute({
    required List<InvoiceModel> invoices,
    required List<PurchaseModel> purchases,
    required List<ExpenseModel> expenses,
  }) {
    final receivable = invoices
        .where((i) => !i.isForOther && !i.isFullyPaid)
        .fold(0.0, (sum, i) => sum + (i.remainingCarat * i.averageRate));

    final payable = purchases.where((p) => !p.isForOther && !p.isFullyPaid).fold(
          0.0,
          (sum, p) => sum + (p.remainingPaymentCarat * p.effectivePurchaseRate),
        );

    final cash = expenses.fold(
        0.0, (sum, e) => sum + (e.isCredit ? e.amount : -e.amount));

    return ClosingPosition(
        receivable: receivable, payable: payable, cash: cash);
  }

  @override
  bool operator ==(Object other) =>
      other is ClosingPosition &&
      other.receivable == receivable &&
      other.payable == payable &&
      other.cash == cash;

  @override
  int get hashCode => Object.hash(receivable, payable, cash);

  @override
  String toString() => 'ClosingPosition(net: $netPosition)';
}
