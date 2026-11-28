import 'package:flutter/foundation.dart';
import '../models/invoice_model.dart';
import '../models/app_settings_model.dart';
import '../models/closing_position.dart';
import '../models/closing_stock.dart';
import '../models/financial_year.dart';
import '../services/invoice_storage_service.dart';
import '../services/settings_service.dart';
import '../services/year_close_service.dart';
import '../services/auth_service.dart';
import '../services/import/import_event_bus.dart';
import 'invoice_form_viewmodel.dart';

class InvoiceListViewModel extends ChangeNotifier {
  // Built on first use rather than at construction: AuthService reaches
  // for FirebaseAuth.instance in its field initialiser, which would make
  // this view model impossible to construct without a live Firebase app.
  // Runtime behaviour is unchanged.
  late final AuthService _authService = AuthService();

  List<InvoiceModel> _invoices = [];
  List<InvoiceModel> _filteredInvoices = [];
  AppSettingsModel _settings = AppSettingsModel();
  bool _isLoading = false;
  bool _hasLoadedOnce = false;
  String? _errorMessage;
  String _searchQuery = '';
  DateTime? _startDate;
  DateTime? _endDate;

  InvoiceListViewModel() {
    ImportEventBus.instance.addListener(_onImported);
  }

  void _onImported() {
    loadInvoices();
  }

  @override
  void dispose() {
    ImportEventBus.instance.removeListener(_onImported);
    super.dispose();
  }

  /// Invoices for the year being viewed, after search and date filters.
  ///
  /// This used to fall back to every invoice ever recorded whenever the
  /// filtered list came out empty, which meant a search with no matches
  /// silently showed the entire history instead of nothing.
  List<InvoiceModel> get invoices => _filteredInvoices;

  /// Loads state directly, bypassing Firebase, so the year selector and
  /// the header totals can be exercised in tests.
  @visibleForTesting
  void seedForTest({
    List<InvoiceModel> invoices = const [],
    AppSettingsModel? settings,
  }) {
    _invoices = List.of(invoices);
    if (settings != null) _settings = settings;
    _selectedYear = null;
    _hasLoadedOnce = true;
    _applyFilters();
  }

  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  bool get isEmpty => invoices.isEmpty;
  String get searchQuery => _searchQuery;
  DateTime? get startDate => _startDate;
  DateTime? get endDate => _endDate;

  AppSettingsModel get settings => _settings;
  /// The most recent year-end close — see PurchaseViewModel.yearEndDate.
  DateTime? get yearEndDate => _settings.yearEndSchedule.lastClose;

  /// Every close on record, for the Financial Years screen.
  FinancialYearSchedule get yearEndSchedule => _settings.yearEndSchedule;

  DateTime? get currentYearStart => _settings.currentYearStart();
  // The Opening cards hold a single global carry-forward figure that
  // describes the year currently open. Looking back at a closed year must
  // not stamp today's number onto it, so they read as zero there.
  double get manualOpeningSellCarat =>
      isViewingCurrentYear ? _settings.manualOpeningSellCarat : 0.0;
  double get manualOpeningSellAmount =>
      isViewingCurrentYear ? _settings.manualOpeningSellAmount : 0.0;

  /// The financial year in progress.
  FinancialYear get currentYear => _settings.currentFinancialYear();

  /// The year the screen is showing. Defaults to the open year, so the tab
  /// opens on current trading and matches the Dashboard; the user can
  /// switch to any earlier year from the year selector.
  FinancialYear? _selectedYear;

  FinancialYear get selectedYear {
    final chosen = _selectedYear;
    // A year can stop existing when a close is undone. Fall back rather
    // than stranding the screen on a window nothing belongs to any more.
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
    _applyFilters();
    notifyListeners();
  }

  /// Invoices that contribute to the header totals — "For Other" records
  /// are excluded, and the window is bounded at both ends so an invoice
  /// dated outside the year is never counted in it.
  ///
  /// Follows [selectedYear], so the totals above the list always describe
  /// the same year the list is showing.
  List<InvoiceModel> get _invoicesInCurrentYear {
    final year = selectedYear;
    return _invoices
        .where((inv) => !inv.isForOther && year.contains(inv.invoiceDate))
        .toList();
  }

  double get openingSellCarat =>
      manualOpeningSellCarat +
      _invoicesInCurrentYear.fold(0.0, (sum, inv) => sum + inv.totalCarat);

  double get openingSellAmount =>
      manualOpeningSellAmount +
      _invoicesInCurrentYear.fold(0.0, (sum, inv) => sum + inv.grandTotal);

  double get totalPaidCarat =>
      _invoicesInCurrentYear.fold(0.0, (sum, inv) => sum + inv.totalPaidCarat);

  double get outstandingSellCarat {
    final diff = openingSellCarat - totalPaidCarat;
    return diff < 0 ? 0 : diff;
  }

  double get totalUnreceivedAmount => _invoicesInCurrentYear.fold(
        0.0,
        (sum, inv) => sum + (inv.remainingCarat * inv.averageRate),
      );

  Future<void> loadInvoices() async {
    // Only show the full skeleton shimmer on the very first load.
    // Subsequent refreshes (e.g. after returning from InvoiceFormView or
    // pull-to-refresh) update data silently so the shimmer doesn't flash.
    if (!_hasLoadedOnce) {
      _isLoading = true;
      notifyListeners();
    }
    _errorMessage = null;

    try {
      // _getUser() inside InvoiceStorageService waits for auth automatically
      final results = await Future.wait([
        InvoiceStorageService.getAllInvoices(),
        SettingsService.getSettings(),
      ]);
      _invoices = results[0] as List<InvoiceModel>;
      _settings = results[1] as AppSettingsModel;
      _applyFilters();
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

  void setSearchQuery(String query) {
    _searchQuery = query.toLowerCase();
    _applyFilters();
    notifyListeners();
  }

  void setDateRange(DateTime? start, DateTime? end) {
    _startDate = start;
    _endDate = end;
    _applyFilters();
    notifyListeners();
  }

  void clearFilters() {
    _searchQuery = '';
    _startDate = null;
    _endDate = null;
    _applyFilters();
    notifyListeners();
  }

  void _applyFilters() {
    // Year first: the list shows one financial year at a time, and search
    // or a date range narrows within it.
    final year = selectedYear;
    _filteredInvoices =
        _invoices.where((inv) => year.contains(inv.invoiceDate)).toList();

    if (_searchQuery.isNotEmpty) {
      _filteredInvoices = _filteredInvoices.where((invoice) {
        return invoice.buyerName.toLowerCase().contains(_searchQuery) ||
            invoice.invoiceNo.toLowerCase().contains(_searchQuery) ||
            invoice.buyerEmail.toLowerCase().contains(_searchQuery);
      }).toList();
    }

    if (_startDate != null || _endDate != null) {
      _filteredInvoices = _filteredInvoices.where((invoice) {
        final invoiceDate = DateTime(invoice.invoiceDate.year,
            invoice.invoiceDate.month, invoice.invoiceDate.day);
        if (_startDate != null && _endDate != null) {
          final start =
          DateTime(_startDate!.year, _startDate!.month, _startDate!.day);
          final end =
          DateTime(_endDate!.year, _endDate!.month, _endDate!.day);
          return invoiceDate
              .isAfter(start.subtract(const Duration(days: 1))) &&
              invoiceDate.isBefore(end.add(const Duration(days: 1)));
        } else if (_startDate != null) {
          final start =
          DateTime(_startDate!.year, _startDate!.month, _startDate!.day);
          return invoiceDate.isAfter(start.subtract(const Duration(days: 1)));
        } else if (_endDate != null) {
          final end =
          DateTime(_endDate!.year, _endDate!.month, _endDate!.day);
          return invoiceDate.isBefore(end.add(const Duration(days: 1)));
        }
        return true;
      }).toList();
    }
  }

  Future<bool> deleteInvoice(String invoiceId) async {
    try {
      await InvoiceFormViewModel.restoreInventoryOnDelete(invoiceId);
      await InvoiceStorageService.deleteInvoice(invoiceId);
      await loadInvoices();
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      notifyListeners();
      return false;
    }
  }

  /// Closes the financial year on [date] — the Diwali the user picked.
  ///
  /// Mirrors PurchaseViewModel.setYearEndDate: the two tabs offer the same
  /// control and must record a close the same way. The year up to and
  /// including [date] is sealed, a fresh one opens the next morning, and
  /// no record is deleted.
  ///
  /// Passing null removes the most recent close, undoing a mis-picked date.
  Future<void> setYearEndDate(DateTime? date) async {
    final schedule = _settings.yearEndSchedule;
    if (date == null) {
      final last = schedule.lastClose;
      if (last == null) return;
      await _applySchedule(schedule.withoutClose(last));
      return;
    }
    // Freeze the stock valuation against the year being shut — see
    // PurchaseViewModel.setYearEndDate.
    await _applySchedule(schedule.withClose(date), snapshotStockAt: date);
  }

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

  Future<void> setManualOpeningSellCarat(double value) async {
    _settings = _settings.copyWith(manualOpeningSellCarat: value);
    await SettingsService.saveSettings(_settings);
    notifyListeners();
  }

  Future<void> setManualOpeningSellAmount(double value) async {
    _settings = _settings.copyWith(manualOpeningSellAmount: value);
    await SettingsService.saveSettings(_settings);
    notifyListeners();
  }
}
