import 'financial_year.dart';
import 'stock_valuation_item.dart';

class AppSettingsModel {
  // Tax Rates
  double cgstRate = 0.75;
  double sgstRate = 0.75;
  double igstRate = 1.5;

  // Invoice Numbering
  String invoiceNumberPrefix = '';
  int startingInvoiceNumber = 1;
  String invoiceNumberFormat = '{prefix}{number}'; // {prefix}{number} or {number} or custom

  // Default Invoice Terms
  String defaultTerms = '';

  // App Preferences
  bool enableNotifications = true;
  bool autoSaveDraft = true;

  // Financial Year settings.
  //
  // The books close on Diwali, which moves every year, so the year end
  // cannot be a repeating month/day. Instead the user picks each year's
  // closing date and the app records it here. Every entry is the last day
  // of the year it closes; the next year starts the day after.
  //
  // `yearEndDate` is the legacy single-date field. It is still read so no
  // existing user record has to be rewritten, and it is folded into
  // [yearEndDates] as the first close — see [yearEndSchedule].
  DateTime? yearEndDate;

  /// Every year-end the user has closed on, newest or oldest order
  /// irrelevant — [yearEndSchedule] sorts and de-duplicates.
  List<DateTime> yearEndDates = [];

  // Manual carry-forward values that the user can enter by tapping the
  // Opening Carat / Opening Amount cards on the Purchase and Invoice tabs.
  double manualOpeningCarat = 0.0;
  double manualOpeningAmount = 0.0;
  double manualOpeningSellCarat = 0.0;
  double manualOpeningSellAmount = 0.0;

  // Expense Opening values
  double manualOpeningExpenseAmount = 0.0;

  // Stock valuation — user-defined breakdown of the remaining unsold
  // carats into named items with a per-carat rate. Used to show the
  // estimated worth of the current stock on the Purchase summary bar.
  List<StockValuationItem> stockValuationItems = [];

  AppSettingsModel();

  AppSettingsModel.fromJson(Map<String, dynamic> json)
      : cgstRate = (json['cgstRate'] ?? 0.75).toDouble(),
        sgstRate = (json['sgstRate'] ?? 0.75).toDouble(),
        igstRate = (json['igstRate'] ?? 1.5).toDouble(),
        invoiceNumberPrefix = json['invoiceNumberPrefix'] ?? '',
        startingInvoiceNumber = json['startingInvoiceNumber'] ?? 1,
        invoiceNumberFormat = json['invoiceNumberFormat'] ?? '{prefix}{number}',
        defaultTerms = json['defaultTerms'] ?? '',
        enableNotifications = json['enableNotifications'] ?? true,
        autoSaveDraft = json['autoSaveDraft'] ?? true,
        yearEndDate = _parseDate(json['yearEndDate']),
        yearEndDates = _parseDateList(json['yearEndDates']),
        manualOpeningCarat = (json['manualOpeningCarat'] ?? 0.0).toDouble(),
        manualOpeningAmount = (json['manualOpeningAmount'] ?? 0.0).toDouble(),
        manualOpeningSellCarat =
            (json['manualOpeningSellCarat'] ?? 0.0).toDouble(),
        manualOpeningSellAmount =
            (json['manualOpeningSellAmount'] ?? 0.0).toDouble(),
        manualOpeningExpenseAmount =
            (json['manualOpeningExpenseAmount'] ?? 0.0).toDouble(),
        stockValuationItems = _parseStockValuationItems(
            json['stockValuationItems']);

  static List<StockValuationItem> _parseStockValuationItems(dynamic raw) {
    if (raw is! List) return [];
    return raw
        .whereType<Map>()
        .map((e) => StockValuationItem.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  /// Reads the stored list of year-end closes. Unparseable entries are
  /// skipped rather than failing the whole settings load — a single bad
  /// date must not lock the user out of their books.
  static List<DateTime> _parseDateList(dynamic raw) {
    if (raw is! List) return [];
    final dates = <DateTime>[];
    for (final entry in raw) {
      final parsed = _parseDate(entry);
      if (parsed != null) dates.add(parsed);
    }
    return dates;
  }

  static DateTime? _parseDate(dynamic raw) {
    if (raw == null) return null;
    try {
      if (raw is DateTime) return raw;
      if (raw is int) return DateTime.fromMillisecondsSinceEpoch(raw);
      if (raw is String && raw.isNotEmpty) return DateTime.parse(raw);
    } catch (_) {}
    return null;
  }

  Map<String, dynamic> toJson() => {
        'cgstRate': cgstRate,
        'sgstRate': sgstRate,
        'igstRate': igstRate,
        'invoiceNumberPrefix': invoiceNumberPrefix,
        'startingInvoiceNumber': startingInvoiceNumber,
        'invoiceNumberFormat': invoiceNumberFormat,
        'defaultTerms': defaultTerms,
        'enableNotifications': enableNotifications,
        'autoSaveDraft': autoSaveDraft,
        'yearEndDate': yearEndDate?.toIso8601String(),
        'yearEndDates':
            yearEndDates.map((d) => d.toIso8601String()).toList(),
        'manualOpeningCarat': manualOpeningCarat,
        'manualOpeningAmount': manualOpeningAmount,
        'manualOpeningSellCarat': manualOpeningSellCarat,
        'manualOpeningSellAmount': manualOpeningSellAmount,
        'manualOpeningExpenseAmount': manualOpeningExpenseAmount,
        'stockValuationItems':
            stockValuationItems.map((e) => e.toJson()).toList(),
      };

  AppSettingsModel copyWith({
    double? cgstRate,
    double? sgstRate,
    double? igstRate,
    String? invoiceNumberPrefix,
    int? startingInvoiceNumber,
    String? invoiceNumberFormat,
    String? defaultTerms,
    bool? enableNotifications,
    bool? autoSaveDraft,
    DateTime? yearEndDate,
    bool clearYearEndDate = false,
    List<DateTime>? yearEndDates,
    double? manualOpeningCarat,
    double? manualOpeningAmount,
    double? manualOpeningSellCarat,
    double? manualOpeningSellAmount,
    double? manualOpeningExpenseAmount,
    List<StockValuationItem>? stockValuationItems,
  }) {
    return AppSettingsModel()
      ..cgstRate = cgstRate ?? this.cgstRate
      ..sgstRate = sgstRate ?? this.sgstRate
      ..igstRate = igstRate ?? this.igstRate
      ..invoiceNumberPrefix = invoiceNumberPrefix ?? this.invoiceNumberPrefix
      ..startingInvoiceNumber = startingInvoiceNumber ?? this.startingInvoiceNumber
      ..invoiceNumberFormat = invoiceNumberFormat ?? this.invoiceNumberFormat
      ..defaultTerms = defaultTerms ?? this.defaultTerms
      ..enableNotifications = enableNotifications ?? this.enableNotifications
      ..autoSaveDraft = autoSaveDraft ?? this.autoSaveDraft
      ..yearEndDate =
          clearYearEndDate ? null : (yearEndDate ?? this.yearEndDate)
      ..yearEndDates = yearEndDates ?? List.of(this.yearEndDates)
      ..manualOpeningCarat = manualOpeningCarat ?? this.manualOpeningCarat
      ..manualOpeningAmount = manualOpeningAmount ?? this.manualOpeningAmount
      ..manualOpeningSellCarat =
          manualOpeningSellCarat ?? this.manualOpeningSellCarat
      ..manualOpeningSellAmount =
          manualOpeningSellAmount ?? this.manualOpeningSellAmount
      ..manualOpeningExpenseAmount =
          manualOpeningExpenseAmount ?? this.manualOpeningExpenseAmount
      ..stockValuationItems =
          stockValuationItems ?? List.of(this.stockValuationItems);
  }

  /// Every year-end close, including the legacy single [yearEndDate].
  ///
  /// Older installs stored one recurring date. Folding it in as a close
  /// keeps their first year boundary exactly where it was, without
  /// rewriting any stored record.
  FinancialYearSchedule get yearEndSchedule => FinancialYearSchedule([
        if (yearEndDate != null) yearEndDate!,
        ...yearEndDates,
      ]);

  /// Whether the books have ever been closed. Until the first Diwali close
  /// there is a single open year holding everything, which is accurate —
  /// there is no previous year to separate out yet.
  bool get hasClosedAYear => yearEndSchedule.hasClosed;

  /// The financial year in progress.
  FinancialYear currentFinancialYear({DateTime? now}) =>
      yearEndSchedule.current(now: now);

  /// The financial year that [date] belongs to.
  FinancialYear financialYearFor(DateTime date) =>
      yearEndSchedule.forDate(date);

  /// Beginning of the current financial year, or null when the books have
  /// never been closed and the open year reaches back to the first record.
  DateTime? currentYearStart({DateTime? now}) =>
      currentFinancialYear(now: now).start;
}
