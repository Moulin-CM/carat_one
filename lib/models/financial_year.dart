/// One financial year: the window between two year-end closes.
///
/// The business closes its books on Diwali. Diwali follows the lunar
/// calendar, so it lands on a different date every year — 20 October 2025,
/// 8 November 2026, 29 October 2027 — and cannot be derived from a
/// repeating month/day. The user picks each year's closing date, and those
/// picks are what define the years.
///
/// Nothing in the app stores records "inside" a year. Every invoice,
/// purchase, Roj mel entry and withdrawal already carries its own date, so
/// a year is a pure window computed from those dates plus the closes. That
/// means:
///
///   * correcting a mis-picked close re-buckets history instantly and
///     reversibly — no migration, no data rewritten, nothing lost;
///   * the Dashboard can show only the open year (the "reset" at Diwali)
///     while the Financial Years screen still shows every year;
///   * deleting a year is always an explicit user action, never a side
///     effect of closing one.
///
/// [start] and [end] are midnight and inclusive. [start] is null for the
/// very first year, which has no close before it; [end] is null for the
/// year still open.
class FinancialYear {
  final DateTime? start;
  final DateTime? end;

  const FinancialYear({this.start, this.end});

  /// Whether this is the year still in progress — no close recorded yet.
  bool get isOpen => end == null;

  /// Whether this is the first year on record, open-ended at the start.
  bool get isFirst => start == null;

  /// Whether [date] falls inside this year, compared at day precision so a
  /// record timestamped late on the closing day still counts as inside.
  bool contains(DateTime date) {
    final day = DateTime(date.year, date.month, date.day);
    final from = start;
    final to = end;
    if (from != null && day.isBefore(from)) return false;
    if (to != null && day.isAfter(to)) return false;
    return true;
  }

  /// `2025-26` for a year spanning two calendar years, `2025` for one
  /// opening and closing inside the same calendar year.
  ///
  /// The first year, which has no start, is labelled by the year it closes
  /// in. The open year is labelled from its start, assuming it will close
  /// within the next twelve months — true for an annual Diwali close.
  String get label {
    String span(int from, int to) {
      if (from == to) return '$from';
      return '$from-${(to % 100).toString().padLeft(2, '0')}';
    }

    final from = start;
    final to = end;
    if (from != null && to != null) return span(from.year, to.year);
    if (to != null) return 'Up to ${to.year}';
    if (from != null) {
      // Open year: a close falling in the same calendar year as the start
      // would make this a single-year label, but Diwali closes roughly
      // twelve months on, so the span reads across the turn.
      return span(from.year, from.year + 1);
    }
    return 'All time';
  }

  @override
  bool operator ==(Object other) =>
      other is FinancialYear && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => 'FinancialYear($label)';
}

/// The set of year-end closes the user has recorded, and the financial
/// years they carve out.
///
/// Closes are held sorted, de-duplicated and normalised to midnight, so
/// the years derived from them never overlap or leave a gap. A date always
/// belongs to exactly one year.
class FinancialYearSchedule {
  /// Closing dates, ascending. Each is the last day of the year it closes.
  final List<DateTime> closes;

  const FinancialYearSchedule._(this.closes);

  /// Builds a schedule from [closes] in any order, with any time component
  /// and any duplicates.
  factory FinancialYearSchedule(Iterable<DateTime> closes) {
    final seen = <int>{};
    final normalised = <DateTime>[];
    for (final c in closes) {
      final day = DateTime(c.year, c.month, c.day);
      // Guard against a corrupt record carrying an absurd date.
      if (day.year < 1970 || day.year > 2200) continue;
      if (seen.add(day.millisecondsSinceEpoch)) normalised.add(day);
    }
    normalised.sort();
    return FinancialYearSchedule._(List.unmodifiable(normalised));
  }

  /// A business that has never closed a year: one open year holding
  /// everything.
  static const FinancialYearSchedule empty =
      FinancialYearSchedule._(<DateTime>[]);

  bool get hasClosed => closes.isNotEmpty;

  /// The most recent close, or null if the books have never been closed.
  DateTime? get lastClose => closes.isEmpty ? null : closes.last;

  /// The year still open — everything since the last close.
  FinancialYear get openYear {
    final last = lastClose;
    return FinancialYear(
      start: last?.add(const Duration(days: 1)),
      end: null,
    );
  }

  /// The year [date] belongs to.
  FinancialYear forDate(DateTime date) {
    final day = DateTime(date.year, date.month, date.day);
    for (var i = 0; i < closes.length; i++) {
      if (!day.isAfter(closes[i])) {
        return FinancialYear(
          start: i == 0 ? null : closes[i - 1].add(const Duration(days: 1)),
          end: closes[i],
        );
      }
    }
    return openYear;
  }

  /// The year in progress right now.
  ///
  /// This is [openYear] in normal use. It differs only if a close was
  /// recorded with a future date, in which case today still sits inside
  /// the year that close will shut.
  FinancialYear current({DateTime? now}) => forDate(now ?? DateTime.now());

  /// Every year this schedule defines, newest first: one per close, plus
  /// the open year.
  List<FinancialYear> all() {
    final years = <FinancialYear>[];
    for (var i = 0; i < closes.length; i++) {
      years.add(FinancialYear(
        start: i == 0 ? null : closes[i - 1].add(const Duration(days: 1)),
        end: closes[i],
      ));
    }
    years.add(openYear);
    return years.reversed.toList();
  }

  /// This schedule with [date] recorded as a close — the action that ends
  /// a financial year and starts the next.
  ///
  /// Re-adding an existing close is a no-op rather than an error, so a
  /// double tap cannot corrupt the run of years.
  FinancialYearSchedule withClose(DateTime date) =>
      FinancialYearSchedule([...closes, date]);

  /// This schedule with the close on [date] removed, re-joining the year
  /// it closed with the one after it. Used to undo a mis-picked close.
  FinancialYearSchedule withoutClose(DateTime date) {
    final day = DateTime(date.year, date.month, date.day);
    return FinancialYearSchedule(closes.where((c) => c != day));
  }

  @override
  String toString() =>
      'FinancialYearSchedule(${closes.length} closes, open: ${openYear.label})';
}
