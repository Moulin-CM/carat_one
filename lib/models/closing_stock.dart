/// The stock valuation frozen at the moment a financial year was closed.
///
/// Stock Valuation is a single live list the user re-types as stock moves,
/// so re-valuing today used to overwrite what last year closed at and the
/// old figure was gone for good. Capturing it at each close gives every
/// year a closing stock value that never changes again — and the next
/// year an opening stock value to start from.
///
/// Only the totals are kept, not the individual named items. The items
/// describe what is physically in the safe right now; once a year is shut
/// what matters is what it was worth, and storing a copy of every lot for
/// every year would bloat the settings record for no gain.
class ClosingStock {
  /// Unsold carats on hand when the year closed.
  final double carats;

  /// What those carats were valued at, after each item's discount and
  /// brokerage — the same figure the Stock Valuation tile showed.
  final double value;

  const ClosingStock({required this.carats, required this.value});

  static const ClosingStock zero = ClosingStock(carats: 0, value: 0);

  bool get isZero => carats == 0 && value == 0;

  ClosingStock.fromJson(Map<String, dynamic> json)
      : carats = (json['carats'] ?? 0.0).toDouble(),
        value = (json['value'] ?? 0.0).toDouble();

  Map<String, dynamic> toJson() => {'carats': carats, 'value': value};

  /// Key used to file a snapshot against the close it belongs to. Day
  /// precision, matching how closes themselves are normalised.
  static String keyFor(DateTime close) =>
      '${close.year.toString().padLeft(4, '0')}-'
      '${close.month.toString().padLeft(2, '0')}-'
      '${close.day.toString().padLeft(2, '0')}';

  @override
  bool operator ==(Object other) =>
      other is ClosingStock && other.carats == carats && other.value == value;

  @override
  int get hashCode => Object.hash(carats, value);

  @override
  String toString() => 'ClosingStock($carats ct, $value)';
}
