import 'package:flutter/foundation.dart';
import '../models/purchase_model.dart';
import '../models/expense_model.dart';
import '../models/withdrawal_model.dart';
import '../models/invoice_model.dart';
import '../models/app_settings_model.dart';
import '../models/carry_forward.dart';
import '../models/closing_position.dart';
import '../models/closing_stock.dart';
import '../models/financial_year.dart';
import '../models/stock_valuation_item.dart';
import '../models/ledger_entry.dart';
export '../models/ledger_entry.dart';
import '../services/purchase_storage_service.dart';
import '../services/expense_storage_service.dart';
import '../services/withdrawal_storage_service.dart';
import '../services/invoice_storage_service.dart';
import '../services/settings_service.dart';
import '../services/year_close_service.dart';
import '../services/import/import_event_bus.dart';

class PurchaseViewModel extends ChangeNotifier {
  List<PurchaseModel> _purchases = [];
  List<ExpenseModel> _expenses = [];
  List<WithdrawalModel> _withdrawals = [];
  List<InvoiceModel> _invoices = [];
  AppSettingsModel _settings = AppSettingsModel();
  bool _isLoading = false;
  bool _isSyncing = false;
  bool _hasLoadedOnce = false;
  String? _errorMessage;
  String _searchQuery = '';

  PurchaseViewModel() {
    ImportEventBus.instance.addListener(_onImported);
  }

  void _onImported() {
    // Reload after either kind of import — invoice imports also affect
    // the carats-sold / profit totals computed from invoices on this VM.
    loadPurchases();
  }

  @override
  void dispose() {
    ImportEventBus.instance.removeListener(_onImported);
    super.dispose();
  }

  /// Purchases for the year being viewed, narrowed by any search.
  ///
  /// The list used to show every lot ever bought while the totals above it
  /// covered one financial year, so the two never agreed after a year end.
  List<PurchaseModel> get purchases {
    final year = selectedYear;
    final inYear =
        _purchases.where((p) => year.contains(p.buyDate)).toList();
    if (_searchQuery.isEmpty) return inYear;
    final q = _searchQuery.toLowerCase();
    return inYear
        .where((p) =>
            p.sellerName.toLowerCase().contains(q) ||
            p.brokerName.toLowerCase().contains(q) ||
            p.size.toLowerCase().contains(q))
        .toList();
  }

  /// Roj mel entries for the year being viewed.
  List<ExpenseModel> get expenses {
    final year = selectedYear;
    return List.unmodifiable(
        _expenses.where((e) => year.contains(e.expenseDate)));
  }

  /// Loads state directly, bypassing Firebase, so the financial-year and
  /// carry-forward rules can be checked against DashboardViewModel — the
  /// two screens show the same figures and must not drift apart.
  @visibleForTesting
  void seedForTest({
    List<PurchaseModel> purchases = const [],
    List<InvoiceModel> invoices = const [],
    List<WithdrawalModel> withdrawals = const [],
    List<ExpenseModel> expenses = const [],
    AppSettingsModel? settings,
  }) {
    _purchases = List.of(purchases);
    _invoices = List.of(invoices);
    _withdrawals = List.of(withdrawals);
    _expenses = List.of(expenses);
    if (settings != null) _settings = settings;
    _hasLoadedOnce = true;
  }

  bool get isLoading => _isLoading;
  bool get isSyncing => _isSyncing;
  String? get errorMessage => _errorMessage;
  bool get isEmpty => purchases.isEmpty;

  AppSettingsModel get settings => _settings;
  /// The most recent year-end close, or null if the books have never been
  /// closed. Reads from the full schedule, not the legacy single field,
  /// so the badge keeps showing the real date after a close is recorded.
  DateTime? get yearEndDate => _settings.yearEndSchedule.lastClose;

  /// Every close on record, for the Financial Years screen.
  FinancialYearSchedule get yearEndSchedule => _settings.yearEndSchedule;

  DateTime? get currentYearStart => _settings.currentYearStart();
  // The Opening cards hold a single global carry-forward figure that
  // describes the year currently open. Looking back at a closed year must
  // not stamp today's number onto it, so they read as zero there and the
  // automatic carry-forward is used instead.
  double get manualOpeningCarat =>
      isViewingCurrentYear ? _settings.manualOpeningCarat : 0.0;
  double get manualOpeningAmount =>
      isViewingCurrentYear ? _settings.manualOpeningAmount : 0.0;

  double get manualOpeningExpenseAmount =>
      isViewingCurrentYear ? _settings.manualOpeningExpenseAmount : 0.0;

  /// The live valuation list — what is physically in the safe today.
  /// Only editable on the open year; a closed year reads its snapshot.
  List<StockValuationItem> get stockValuationItems =>
      List.unmodifiable(_settings.stockValuationItems);

  /// Stock snapshot frozen when the viewed year was closed, or null when
  /// that year predates snapshots.
  ClosingStock? get closingStockSnapshot =>
      _settings.closingStockFor(selectedYear);

  /// Whether the viewed year's stock figure is editable. Only the open
  /// year is — a closed year's valuation is a historical record.
  bool get canEditStockValuation => isViewingCurrentYear;

  /// Value of unsold stock for the year being viewed: today's valuation
  /// on the open year, the frozen snapshot on a closed one.
  ///
  /// Showing today's figure against a closed year would restate history
  /// every time the valuation is updated.
  double get stockValuationTotal =>
      closingStockSnapshot?.value ?? 0.0;

  double get stockValuationCarats =>
      closingStockSnapshot?.carats ?? 0.0;

  /// The financial year in progress.
  FinancialYear get currentYear => _settings.currentFinancialYear();

  /// The year the Purchase and Roj mel screens are showing. Defaults to
  /// the open year so the tabs match the Dashboard; the user can switch to
  /// any earlier year from the year selector.
  FinancialYear? _selectedYear;

  FinancialYear get selectedYear {
    final chosen = _selectedYear;
    // A year can stop existing when a close is undone.
    if (chosen == null || !availableYears.contains(chosen)) {
      return currentYear;
    }
    return chosen;
  }

  bool get isViewingCurrentYear => selectedYear == currentYear;

  /// Every year on record, newest first.
  List<FinancialYear> get availableYears => _settings.yearEndSchedule.all();

  void selectYear(FinancialYear year) {
    _selectedYear = year;
    notifyListeners();
  }

  /// Purchases that fall inside the currently active financial year and
  /// participate in financial totals. "For Other" entries are always
  /// excluded — they are kept for records only.
  ///
  /// Bounded at both ends by [FinancialYear.contains]; the previous filter
  /// only checked "not before the start", so a lot dated into next year
  /// was counted in this one.
  List<PurchaseModel> get _purchasesInCurrentYear {
    final year = selectedYear;
    return _purchases
        .where((p) => !p.isForOther && year.contains(p.buyDate))
        .toList();
  }

  List<InvoiceModel> get _sellInvoicesInCurrentYear {
    final year = selectedYear;
    return _invoices
        .where((inv) => !inv.isForOther && year.contains(inv.invoiceDate))
        .toList();
  }

  /// Withdrawals taken during this financial year.
  List<WithdrawalModel> get _withdrawalsInCurrentYear {
    final year = selectedYear;
    return _withdrawals.where((w) => year.contains(w.takenDate)).toList();
  }

  /// Unsold stock carried into this year from everything before it.
  CarryForward get carriedForward => CarryForward.compute(
        purchases: _purchases,
        invoices: _invoices,
        year: selectedYear,
      );

  /// Whether the user carries stock across year ends by hand.
  ///
  /// The Opening cards were the only way to do it before the automatic
  /// carry-forward existed. When either is set, the typed figures are used
  /// unchanged — both in the totals and on the tiles — so an existing
  /// user's screen reads exactly as it did before. Counting the automatic
  /// figure on top would double their stock.
  bool get _usesManualOpening =>
      manualOpeningCarat != 0 || _settings.manualOpeningSellCarat != 0;

  double get openingTotalCarat {
    final bought =
        _purchasesInCurrentYear.fold(0.0, (sum, p) => sum + p.totalCarat);
    return bought +
        (_usesManualOpening ? manualOpeningCarat : carriedForward.carat);
  }

  /// Opening stock value for the year being viewed.
  ///
  /// Prefers the valuation the previous year closed at. Falling back to
  /// what the stock cost would book the same unrealised gain twice — once
  /// when the year closed above cost, again when the stock finally sells.
  /// Cost is only used for years closed before snapshots existed.
  double get openingStockValue =>
      _settings.openingStockValueFor(selectedYear) ?? carriedForward.amount;

  double get openingTotalAmount {
    final bought =
        _purchasesInCurrentYear.fold(0.0, (sum, p) => sum + p.netAmount);
    if (_usesManualOpening || manualOpeningAmount != 0) {
      return bought + manualOpeningAmount;
    }
    return bought + openingStockValue;
  }

  /// Carats still on hand this FY = opening − sold, where sold mirrors the
  /// Sell tab so the Purchase header stays internally consistent (opening =
  /// sold + remaining) even when invoices draw from prior-year stock.
  double get totalRemainingCarat {
    final diff = openingTotalCarat - totalSoldCarat;
    return diff < 0 ? 0 : diff;
  }

  /// Total carats sold this FY. Mirrors the Sell tab's Opening Carats —
  /// manual carry-forward plus every in-FY invoice's totalCarat — so the
  /// Purchase and Sell screens agree, including sales drawn from prior-year
  /// stock or the manual opening pool.
  double get totalSoldCarat {
    final sold =
        _sellInvoicesInCurrentYear.fold(0.0, (sum, inv) => sum + inv.totalCarat);
    // With automatic carry-forward the opening figure is already net of
    // prior sales, so adding the hand-entered sold carry-forward here
    // would subtract the same carats twice.
    return _usesManualOpening
        ? _settings.manualOpeningSellCarat + sold
        : sold;
  }

  /// Carats still owed to sellers across all in-FY purchases.
  double get totalPendingPaymentCarat =>
      _purchasesInCurrentYear.fold(0.0, (sum, p) => sum + p.remainingPaymentCarat);

  /// Money still owed to sellers across all in-FY purchases. Each lot is
  /// priced at its own effective purchase rate (post-discount per carat), so
  /// mixed-rate inventory is summed accurately rather than averaged.
  double get totalPendingPaymentAmount => _purchasesInCurrentYear.fold(
        0.0,
        (sum, p) => sum + (p.remainingPaymentCarat * p.effectivePurchaseRate),
      );

  /// Total sell amount in the current year = manual carry-forward + grand
  /// totals of invoices in this year. Matches the Opening Amount tile on
  /// the Invoice tab. "For Other" invoices are excluded.
  double get totalSellAmount =>
      _settings.manualOpeningSellAmount +
      _sellInvoicesInCurrentYear.fold(0.0, (sum, inv) => sum + inv.grandTotal);

  /// Sales Profit = (sell amount + stock valuation) − (buy amount) for the current year.
  /// Including stock valuation (unsold inventory) is essential for an accurate
  /// profit/loss picture at the end of a period.
  double get totalProfitOrLoss =>
      (totalSellAmount + stockValuationTotal) - openingTotalAmount;

  /// Money taken out during this financial year and not yet returned.
  ///
  /// Year-scoped by the date the money went out, matching
  /// DashboardViewModel.outstandingWithdrawals — the two screens show the
  /// same Net Profit and must agree on its inputs. See that getter for why
  /// a prior year's loan is not charged again here.
  double get outstandingWithdrawals => _withdrawalsInCurrentYear
      .where((w) => !w.isReturned)
      .fold(0.0, (sum, w) => sum + w.amount);

  /// Every rupee still out on loan, whenever it was taken — a running
  /// balance, not a yearly figure.
  double get outstandingWithdrawalsAllTime => _withdrawals
      .where((w) => !w.isReturned)
      .fold(0.0, (sum, w) => sum + w.amount);

  /// Net Profit = sales profit − money still out on pre-mature withdrawals.
  /// Expenses are intentionally excluded — they only affect the Expenses
  /// screen's Final Amount and never roll up into business profitability.
  double get netProfitOrLoss => totalProfitOrLoss - outstandingWithdrawals;

  /// Entries shown on the Expenses screen. Sourced exclusively from
  /// user-entered expense records (Credit/Debit toggle). Sale/purchase
  /// payments are tracked on their own screens and do not flow into the
  /// Expense ledger.
  List<LedgerEntry> get ledgerEntries {
    final entries = <LedgerEntry>[];

    for (final e in expenses) {
      entries.add(LedgerEntry(
        id: 'expense_${e.id}',
        kind: LedgerEntryKind.expense,
        title: e.personName.isNotEmpty ? e.personName : 'Expense',
        subtitle: '',
        date: e.expenseDate,
        amount: e.amount,
        settledAmount: e.amount,
        paymentStatus: LedgerPaymentStatus.notApplicable,
        isDebit: !e.isCredit,
        isCashMode: true,
        isBusinessExpense: e.isBusinessExpense,
      ));
    }

    entries.sort((a, b) => b.date.compareTo(a.date));
    return entries;
  }

  /// Debits paid out during the year being viewed.
  double get ledgerDebitsPaid => expenses
      .where((e) => !e.isCredit)
      .fold(0.0, (sum, e) => sum + e.amount);

  /// Credits received during the year being viewed.
  double get ledgerCreditsPaid => expenses
      .where((e) => e.isCredit)
      .fold(0.0, (sum, e) => sum + e.amount);

  /// Cash already in the box when the viewed year opened — every credit
  /// less every debit dated before it.
  ///
  /// Keeps the Roj mel screen adding up: opening + credits − debits =
  /// [ledgerFinalAmount], the way a statement reconciles against its
  /// opening balance.
  double get ledgerOpeningBalance {
    final start = selectedYear.start;
    if (start == null) return 0;
    return _expenses
        .where((e) => e.expenseDate.isBefore(start))
        .fold(0.0, (sum, e) => sum + (e.isCredit ? e.amount : -e.amount));
  }

  /// Cash actually available right now: Credits received minus Debits paid
  /// out, across every year.
  ///
  /// Deliberately not year-scoped — the cash box does not empty itself
  /// when the books are closed, and this is what the spend check below
  /// relies on. Mirrors DashboardViewModel.ledgerAvailableAmount. The
  /// user-entered Opening Amount is shown for reference only and does not
  /// affect the spendable pool.
  double get ledgerFinalAmount => _expenses
      .fold(0.0, (sum, e) => sum + (e.isCredit ? e.amount : -e.amount));

  /// Whether [amount] can be debited right now without overdrawing the
  /// available balance. A zero amount is always allowed (form-level
  /// validation rejects it separately).
  bool canDebit(double amount) =>
      amount <= 0 || amount <= ledgerFinalAmount;

  Future<void> loadPurchases() async {
    // Only show the full skeleton shimmer on the very first load.
    // Subsequent refreshes (e.g. after returning from a form view or
    // pull-to-refresh) update data silently so the shimmer doesn't flash.
    if (!_hasLoadedOnce) {
      _isLoading = true;
      notifyListeners();
    }
    _errorMessage = null;
    try {
      final results = await Future.wait([
        PurchaseStorageService.getAllPurchases(),
        ExpenseStorageService.getAllExpenses(),
        WithdrawalStorageService.getAllWithdrawals(),
        InvoiceStorageService.getAllInvoices(),
        SettingsService.getSettings(),
      ]);
      _purchases = results[0] as List<PurchaseModel>;
      _expenses = results[1] as List<ExpenseModel>;
      _withdrawals = results[2] as List<WithdrawalModel>;
      _invoices = results[3] as List<InvoiceModel>;
      _settings = results[4] as AppSettingsModel;
      _isLoading = false;
      _hasLoadedOnce = true;
      notifyListeners();
    } catch (e) {
      _isLoading = false;
      _hasLoadedOnce = true;
      _errorMessage = e.toString();
      notifyListeners();
    }
  }

  /// Recalculates the distribution of sales across purchase lots.
  /// This is useful when data becomes inconsistent (e.g. invoices added
  /// before purchases).
  Future<void> syncInventory() async {
    _isSyncing = true;
    notifyListeners();

    try {
      // 1. Load fresh data
      final purchases = await PurchaseStorageService.getAllPurchases();
      final invoices = await InvoiceStorageService.getAllInvoices();

      // 2. Reset sold fields for all purchases
      for (var p in purchases) {
        p.cashSoldCarat = 0.0;
        p.billSoldCarat = 0.0;
        p.cashSoldAmount = 0.0;
        p.billSoldAmount = 0.0;
      }

      // 3. Sort invoices by date to ensure FIFO consistency
      invoices.sort((a, b) => a.invoiceDate.compareTo(b.invoiceDate));
      // Sort purchases by added date as per distribution logic
      purchases.sort((a, b) => a.addedDate.compareTo(b.addedDate));

      // 4. Re-distribute each invoice
      for (var inv in invoices) {
        if (inv.isForOther) continue;

        double remainingToDeduct = inv.totalCarat;
        double totalAmount = inv.totalAmount;
        bool isCash = inv.isCashSell;

        for (var p in purchases) {
          if (remainingToDeduct <= 0) break;
          if (p.remainingCarat <= 0) continue;

          double deduct = remainingToDeduct > p.remainingCarat
              ? p.remainingCarat
              : remainingToDeduct;
          double portionAmount = (deduct / inv.totalCarat) * totalAmount;

          if (isCash) {
            p.cashSoldCarat += deduct;
            p.cashSoldAmount += portionAmount;
          } else {
            p.billSoldCarat += deduct;
            p.billSoldAmount += portionAmount;
          }
          remainingToDeduct -= deduct;
        }
      }

      // 5. Save all updated purchases
      for (var p in purchases) {
        await PurchaseStorageService.savePurchase(p);
      }

      await loadPurchases();
    } catch (e) {
      _errorMessage = "Sync Error: $e";
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  void setSearchQuery(String q) {
    _searchQuery = q.toLowerCase();
    notifyListeners();
  }

  Future<bool> deletePurchase(String id) async {
    try {
      await PurchaseStorageService.deletePurchase(id);
      await loadPurchases();
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<void> deleteExpense(String id) async {
    try {
      await ExpenseStorageService.deleteExpense(id);
      await loadPurchases();
    } catch (e) {
      _errorMessage = e.toString();
      notifyListeners();
    }
  }

  /// Closes the financial year on [date] — the Diwali the user picked.
  ///
  /// The year up to and including [date] is sealed and a fresh one opens
  /// the next morning, which is what resets the Dashboard. Nothing is
  /// deleted: every record keeps its own date and stays readable under the
  /// year it belongs to.
  ///
  /// Passing null removes the most recent close, re-opening the year that
  /// was sealed — the way to undo a date picked by mistake.
  Future<void> setYearEndDate(DateTime? date) async {
    final schedule = _settings.yearEndSchedule;
    if (date == null) {
      final last = schedule.lastClose;
      if (last == null) return;
      await _applySchedule(schedule.withoutClose(last));
      return;
    }
    // Freeze what the stock is worth right now against the year being
    // shut. The live valuation list keeps describing today's safe and
    // will be re-typed as stock moves, so without this the closing value
    // is lost the first time it is updated in the new year.
    await _applySchedule(
      schedule.withClose(date),
      snapshotStockAt: date,
    );
  }

  /// Removes the close on [date], re-joining the year it sealed with the
  /// one after it.
  Future<void> reopenYearEndedOn(DateTime date) =>
      _applySchedule(_settings.yearEndSchedule.withoutClose(date));

  /// Persists [schedule] as the full set of closes.
  ///
  /// The legacy single `yearEndDate` is folded into the list and cleared,
  /// so a close recorded under the old scheme is never counted twice once
  /// it also appears in [AppSettingsModel.yearEndDates].
  Future<void> _applySchedule(
    FinancialYearSchedule schedule, {
    DateTime? snapshotStockAt,
  }) async {
    final snapshots =
        Map<String, ClosingStock>.of(_settings.closingStockByYearEnd);
    final positions =
        Map<String, ClosingPosition>.of(_settings.closingPositionByYearEnd);
    if (snapshotStockAt != null) {
      final key = ClosingStock.keyFor(snapshotStockAt);
      snapshots[key] = _settings.liveStockValuation;
      // Receivables and payables cannot be reconstructed for a past date,
      // so the position is frozen here too. A failed read leaves it
      // unrecorded rather than blocking the close.
      final position = await YearCloseService.capturePosition();
      if (position != null) positions[key] = position;
    }
    _settings = _settings.copyWith(
      yearEndDates: List.of(schedule.closes),
      clearYearEndDate: true,
      closingStockByYearEnd: snapshots,
      closingPositionByYearEnd: positions,
    );
    await SettingsService.saveSettings(_settings);
    notifyListeners();
  }

  Future<void> setManualOpeningCarat(double value) async {
    _settings = _settings.copyWith(manualOpeningCarat: value);
    await SettingsService.saveSettings(_settings);
    notifyListeners();
  }

  Future<void> setManualOpeningAmount(double value) async {
    _settings = _settings.copyWith(manualOpeningAmount: value);
    await SettingsService.saveSettings(_settings);
    notifyListeners();
  }

  Future<void> setManualOpeningExpenseAmount(double value) async {
    _settings = _settings.copyWith(manualOpeningExpenseAmount: value);
    await SettingsService.saveSettings(_settings);
    notifyListeners();
  }

  Future<void> setStockValuationItems(List<StockValuationItem> items) async {
    _settings = _settings.copyWith(stockValuationItems: List.of(items));
    await SettingsService.saveSettings(_settings);
    notifyListeners();
  }

}
