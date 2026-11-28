import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import '../constants/app_translations.dart';
import '../models/app_settings_model.dart';
import '../models/expense_model.dart';
import '../models/financial_year.dart';
import '../models/financial_year_summary.dart';
import '../models/invoice_model.dart';
import '../models/purchase_model.dart';
import '../models/withdrawal_model.dart';
import '../services/expense_storage_service.dart';
import '../services/invoice_storage_service.dart';
import '../services/purchase_storage_service.dart';
import '../services/settings_service.dart';
import '../services/withdrawal_storage_service.dart';

/// Drives the Financial Years screen — every year the business has
/// traded, newest first, each with its own snapshot.
///
/// All years are derived from one load of the records. Nothing is stored
/// per year and nothing is ever removed here: closing a year only changes
/// where the boundaries fall, and the records keep their own dates.
class FinancialYearsViewModel extends ChangeNotifier {
  List<InvoiceModel> _invoices = [];
  List<PurchaseModel> _purchases = [];
  List<ExpenseModel> _expenses = [];
  List<WithdrawalModel> _withdrawals = [];
  AppSettingsModel _settings = AppSettingsModel();

  bool _isLoading = false;
  bool _hasLoadedOnce = false;
  String? _errorMessage;

  bool get isLoading => _isLoading;
  bool get hasLoadedOnce => _hasLoadedOnce;
  String? get errorMessage => _errorMessage;
  AppSettingsModel get settings => _settings;

  /// Every year, newest first. The open year always leads the list, even
  /// before it has its first record.
  List<FinancialYearSummary> get years {
    final schedule = _settings.yearEndSchedule;
    return [
      for (final year in schedule.all())
        FinancialYearSummary.compute(
          year: year,
          invoices: _invoices,
          purchases: _purchases,
          expenses: _expenses,
          withdrawals: _withdrawals,
          settings: _settings,
        ),
    ];
  }

  /// The year currently open for trading.
  FinancialYear get openYear => _settings.yearEndSchedule.openYear;

  /// Whether the books have ever been closed. Until the first close there
  /// is a single open year holding everything, and the screen says so
  /// rather than pretending to be a history.
  bool get hasClosedAYear => _settings.hasClosedAYear;

  /// Invoices belonging to [year], newest first.
  List<InvoiceModel> invoicesIn(FinancialYear year) {
    final list =
        _invoices.where((i) => year.contains(i.invoiceDate)).toList();
    list.sort((a, b) => b.invoiceDate.compareTo(a.invoiceDate));
    return list;
  }

  /// Purchases belonging to [year], newest first.
  List<PurchaseModel> purchasesIn(FinancialYear year) {
    final list = _purchases.where((p) => year.contains(p.buyDate)).toList();
    list.sort((a, b) => b.buyDate.compareTo(a.buyDate));
    return list;
  }

  /// Roj mel entries belonging to [year], newest first.
  List<ExpenseModel> expensesIn(FinancialYear year) {
    final list =
        _expenses.where((e) => year.contains(e.expenseDate)).toList();
    list.sort((a, b) => b.expenseDate.compareTo(a.expenseDate));
    return list;
  }

  /// Withdrawals belonging to [year], newest first.
  List<WithdrawalModel> withdrawalsIn(FinancialYear year) {
    final list =
        _withdrawals.where((w) => year.contains(w.takenDate)).toList();
    list.sort((a, b) => b.takenDate.compareTo(a.takenDate));
    return list;
  }

  /// How many records of any kind [year] holds. Drives the delete
  /// confirmation, which must say exactly what is at stake.
  ///
  /// Deliberately counts every record, ignoring [query] — the delete
  /// removes the whole year, so a search left in the box must never make
  /// the confirmation under-report what is about to go.
  int recordCountIn(FinancialYear year) =>
      invoicesIn(year).length +
      purchasesIn(year).length +
      expensesIn(year).length +
      withdrawalsIn(year).length;

  // ---------------------------------------------------------------------
  // Search
  //
  // Filters what is shown; never what is deleted. The `*In(year)` getters
  // above stay unfiltered precisely because deleteYear() collects ids from
  // them — searching and then deleting must still remove the entire year,
  // not just the rows on screen.
  // ---------------------------------------------------------------------

  String _query = '';

  String get query => _query;
  bool get hasQuery => _query.isNotEmpty;

  void setQuery(String value) {
    final next = value.trim().toLowerCase();
    if (next == _query) return;
    _query = next;
    notifyListeners();
  }

  void clearQuery() => setQuery('');

  /// Matches [haystack] fragments against the query. A record matches when
  /// any one of its fields contains the query.
  bool _matches(List<String?> haystack) {
    if (_query.isEmpty) return true;
    for (final field in haystack) {
      if (field != null && field.toLowerCase().contains(_query)) return true;
    }
    return false;
  }

  /// Amounts are searched as plain digits so typing "12500" finds a bill
  /// shown as "₹12,500" — the separators and symbol would otherwise stop
  /// it matching.
  static String _amount(double value) => value.toStringAsFixed(0);

  /// Dates are searched in a few shapes so "2025", "10/2025" and "20 Oct"
  /// all work without the user guessing the display format.
  static List<String> _dateForms(DateTime d) => [
        DateFormat('dd MMM yyyy').format(d),
        DateFormat('dd/MM/yyyy').format(d),
        DateFormat('MM/yyyy').format(d),
        d.year.toString(),
      ];

  List<InvoiceModel> matchingInvoicesIn(FinancialYear year) =>
      invoicesIn(year)
          .where((i) => _matches([
                i.buyerName,
                i.invoiceNo,
                i.brokerName,
                i.buyerGstNo,
                _amount(i.grandTotal),
                i.totalCarat.toString(),
                ..._dateForms(i.invoiceDate),
              ]))
          .toList();

  List<PurchaseModel> matchingPurchasesIn(FinancialYear year) =>
      purchasesIn(year)
          .where((p) => _matches([
                p.sellerName,
                p.brokerName,
                p.size,
                _amount(p.netAmount),
                p.totalCarat.toString(),
                ..._dateForms(p.buyDate),
              ]))
          .toList();

  List<ExpenseModel> matchingExpensesIn(FinancialYear year) =>
      expensesIn(year)
          .where((e) => _matches([
                e.personName,
                _amount(e.amount),
                e.isCredit ? 'credit' : 'debit',
                if (e.isBusinessExpense) 'business expense',
                ..._dateForms(e.expenseDate),
              ]))
          .toList();

  List<WithdrawalModel> matchingWithdrawalsIn(FinancialYear year) =>
      withdrawalsIn(year)
          .where((w) => _matches([
                w.personName,
                _amount(w.amount),
                w.isReturned ? 'returned' : 'outstanding',
                ..._dateForms(w.takenDate),
              ]))
          .toList();

  /// How many records in [year] match the current query.
  int matchCountIn(FinancialYear year) =>
      matchingInvoicesIn(year).length +
      matchingPurchasesIn(year).length +
      matchingExpensesIn(year).length +
      matchingWithdrawalsIn(year).length;

  /// Total matches across every year — drives the "no results" message.
  int get totalMatchCount {
    var total = 0;
    for (final year in _settings.yearEndSchedule.all()) {
      total += matchCountIn(year);
    }
    return total;
  }

  /// Why [deleteYear] would refuse, or null when it is allowed.
  ///
  /// Returned as a reason rather than a bare bool so the screen can say
  /// what is wrong instead of just greying a button out.
  String? blockedReasonFor(FinancialYear year) {
    if (year.isOpen) {
      return 'The open year cannot be deleted. Close the books on Diwali first, then the year can be removed.'
          .tr;
    }
    if (recordCountIn(year) == 0) {
      return 'This year has no records to delete.'.tr;
    }
    return null;
  }

  bool canDelete(FinancialYear year) => blockedReasonFor(year) == null;

  /// Permanently removes every record dated inside [year] — sells,
  /// purchases, Roj mel entries and withdrawals — from both the device and
  /// Firebase.
  ///
  /// This is the one destructive action in the financial-year feature, and
  /// it only ever runs because the user explicitly asked for this year.
  /// Nothing here is triggered by closing a year or by time passing.
  ///
  /// The year-end closes are deliberately left alone. Removing them would
  /// re-slice every surrounding year, so an emptied year stays in the list
  /// with zeroes rather than silently merging its neighbours.
  ///
  /// Returns how many records were removed. Throws [StateError] if the
  /// year is not deletable, so a UI bug cannot wipe live trading data.
  Future<int> deleteYear(FinancialYear year) async {
    final blocked = blockedReasonFor(year);
    if (blocked != null) throw StateError(blocked);

    final invoiceIds = invoicesIn(year).map((i) => i.id).toList();
    final purchaseIds = purchasesIn(year).map((p) => p.id).toList();
    final expenseIds = expensesIn(year).map((e) => e.id).toList();
    final withdrawalIds = withdrawalsIn(year).map((w) => w.id).toList();

    _errorMessage = null;
    _isLoading = true;
    notifyListeners();

    var removed = 0;
    try {
      // Sequential rather than concurrent: each service rewrites its own
      // SharedPreferences key off a fresh read, and overlapping reads and
      // writes across stores have no transaction to protect them.
      removed += await InvoiceStorageService.deleteMany(invoiceIds);
      removed += await PurchaseStorageService.deleteMany(purchaseIds);
      removed += await ExpenseStorageService.deleteMany(expenseIds);
      removed += await WithdrawalStorageService.deleteMany(withdrawalIds);
    } catch (e) {
      _errorMessage = e.toString();
      _isLoading = false;
      notifyListeners();
      rethrow;
    }

    // Re-read from storage rather than trusting the in-memory lists, so
    // anything a remote write failed to remove reappears honestly.
    await load();
    return removed;
  }

  Future<void> load() async {
    if (!_hasLoadedOnce) {
      _isLoading = true;
      notifyListeners();
    }
    _errorMessage = null;

    try {
      final results = await Future.wait([
        InvoiceStorageService.getAllInvoices(),
        PurchaseStorageService.getAllPurchases(),
        ExpenseStorageService.getAllExpenses(),
        WithdrawalStorageService.getAllWithdrawals(),
        SettingsService.getSettings(),
      ]);
      _invoices = results[0] as List<InvoiceModel>;
      _purchases = results[1] as List<PurchaseModel>;
      _expenses = results[2] as List<ExpenseModel>;
      _withdrawals = results[3] as List<WithdrawalModel>;
      _settings = results[4] as AppSettingsModel;
    } catch (e) {
      _errorMessage = e.toString();
    } finally {
      _isLoading = false;
      _hasLoadedOnce = true;
      notifyListeners();
    }
  }

  /// Loads state directly, bypassing Firebase, so the per-year figures can
  /// be checked against DashboardViewModel in tests.
  @visibleForTesting
  void seedForTest({
    List<InvoiceModel> invoices = const [],
    List<PurchaseModel> purchases = const [],
    List<ExpenseModel> expenses = const [],
    List<WithdrawalModel> withdrawals = const [],
    AppSettingsModel? settings,
  }) {
    _invoices = List.of(invoices);
    _purchases = List.of(purchases);
    _expenses = List.of(expenses);
    _withdrawals = List.of(withdrawals);
    if (settings != null) _settings = settings;
    _hasLoadedOnce = true;
  }
}
