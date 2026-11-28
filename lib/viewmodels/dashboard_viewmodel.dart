import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/invoice_model.dart';
import '../models/purchase_model.dart';
import '../models/withdrawal_model.dart';
import '../models/expense_model.dart';
import '../models/app_settings_model.dart';
import '../models/carry_forward.dart';
import '../models/closing_position.dart';
import '../models/financial_year.dart';
import '../models/user_profile_model.dart';
import '../services/invoice_storage_service.dart';
import '../services/purchase_storage_service.dart';
import '../services/withdrawal_storage_service.dart';
import '../services/expense_storage_service.dart';
import '../services/settings_service.dart';
import '../services/auth_service.dart';
import '../services/user_service.dart';
import '../services/year_close_service.dart';

class DashboardViewModel extends ChangeNotifier {
  // Built on first use rather than at construction. Both reach for
  // FirebaseAuth.instance in their field initialisers, which would
  // otherwise make this view model impossible to construct without a live
  // Firebase app — including in tests. Runtime behaviour is unchanged:
  // the first touch still happens inside loadInvoices().
  late final AuthService _authService = AuthService();
  late final UserService _userService = UserService();
  List<InvoiceModel> _invoices = [];
  List<PurchaseModel> _purchases = [];
  List<WithdrawalModel> _withdrawals = [];
  List<ExpenseModel> _expenses = [];
  AppSettingsModel _settings = AppSettingsModel();
  UserProfileModel? _userProfile;
  bool _isLoading = false;
  bool _hasLoadedOnce = false;
  String? _errorMessage;

  List<InvoiceModel> get invoices => _invoices;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  UserProfileModel? get userProfile => _userProfile;

  /// Loads state directly, bypassing Firebase, so the financial-year
  /// scoping of every figure below can be exercised in tests.
  ///
  /// [loadInvoices] is the only other way to populate this view model and
  /// it needs a signed-in user and a live database, which would make the
  /// year-boundary rules untestable.
  @visibleForTesting
  void seedForTest({
    List<InvoiceModel> invoices = const [],
    List<PurchaseModel> purchases = const [],
    List<WithdrawalModel> withdrawals = const [],
    List<ExpenseModel> expenses = const [],
    AppSettingsModel? settings,
  }) {
    _invoices = List.of(invoices);
    _purchases = List.of(purchases);
    _withdrawals = List.of(withdrawals);
    _expenses = List.of(expenses);
    if (settings != null) _settings = settings;
    _hasLoadedOnce = true;
  }

  /// Number of sell entries this financial year, in both cash and bill
  /// mode. "For Other" records are excluded, matching every other figure
  /// on this screen.
  ///
  /// This used to count every invoice ever recorded, so the tile kept
  /// climbing across year ends while the money tiles beside it reset.
  int get totalSells => _invoicesInCurrentYear.length;

  /// Number of purchase entries this financial year. Was also an all-time
  /// count — see [totalSells].
  int get totalPurchases => _purchasesInCurrentYear.length;

  /// Unsold stock carried into this year from everything before it.
  CarryForward get carriedForward => CarryForward.compute(
        purchases: _purchases,
        invoices: _invoices,
        year: currentYear,
      );

  /// Net carats opening this year.
  ///
  /// Prefers the hand-entered Opening Carat / Opening Carats figures when
  /// the user has set either of them. Those were the only way to carry
  /// stock across a year end before this, so a user who already typed last
  /// year's closing stock keeps exactly the numbers they had — adding the
  /// automatic figure on top would count the same diamonds twice. With
  /// both left at zero the carry-forward is computed from the records.
  double get openingCaratNet {
    final manualIn = _settings.manualOpeningCarat;
    final manualOut = _settings.manualOpeningSellCarat;
    if (manualIn != 0 || manualOut != 0) return manualIn - manualOut;
    return carriedForward.carat;
  }

  /// What the opening stock cost. Same manual-override rule as
  /// [openingCaratNet].
  double get openingBuyAmount {
    if (_settings.manualOpeningAmount != 0) {
      return _settings.manualOpeningAmount;
    }
    if (_settings.manualOpeningCarat != 0 ||
        _settings.manualOpeningSellCarat != 0) {
      // Carats were set by hand but no amount was — honour that rather
      // than mixing a typed carat figure with a computed cost.
      return 0;
    }
    // The valuation the previous year closed at, falling back to cost only
    // for years shut before snapshots existed. Opening at cost would book
    // the same unrealised gain a second time — see
    // AppSettingsModel.openingStockValueFor.
    return _settings.openingStockValueFor(currentYear) ??
        carriedForward.amount;
  }

  /// Carats still on hand. Mirrors the Purchase tab's Remaining tile:
  /// stock carried in, plus everything bought this year, less everything
  /// sold this year — so the two screens never disagree even when sales
  /// draw on prior-year stock.
  double get totalRemainingCarat {
    final bought =
        _purchasesInCurrentYear.fold(0.0, (sum, p) => sum + p.totalCarat);
    final sold =
        _invoicesInCurrentYear.fold(0.0, (sum, inv) => sum + inv.totalCarat);
    final diff = openingCaratNet + bought - sold;
    return diff < 0 ? 0 : diff;
  }

  /// The financial year this screen reports on.
  ///
  /// Every figure below is scoped to it. Prior years are not deleted or
  /// hidden — they stay readable on the Financial Years screen.
  FinancialYear get currentYear => _settings.currentFinancialYear();

  /// Records are matched with [FinancialYear.contains], which bounds the
  /// window at both ends. The old filter only checked "not before the
  /// start", so a record dated into next year was counted in this one.
  List<PurchaseModel> get _purchasesInCurrentYear {
    final year = currentYear;
    return _purchases
        .where((p) => !p.isForOther && year.contains(p.buyDate))
        .toList();
  }

  List<InvoiceModel> get _invoicesInCurrentYear {
    final year = currentYear;
    return _invoices
        .where((inv) => !inv.isForOther && year.contains(inv.invoiceDate))
        .toList();
  }

  /// Withdrawals taken during this financial year, matched on the date the
  /// money went out.
  List<WithdrawalModel> get _withdrawalsInCurrentYear {
    final year = currentYear;
    return _withdrawals.where((w) => year.contains(w.takenDate)).toList();
  }

  /// Roj mel entries dated inside this financial year.
  List<ExpenseModel> get _expensesInCurrentYear {
    final year = currentYear;
    return _expenses.where((e) => year.contains(e.expenseDate)).toList();
  }

  // ---------------------------------------------------------------------
  // Running balances — deliberately NOT year-scoped.
  //
  // A bill left unpaid in March is still unpaid in April, and cash in the
  // Roj mel box does not empty itself on the 1st. These feed the pending
  // tiles and Net Position, which answer "where do I stand right now",
  // not "what did I trade this year". Only "For Other" records are
  // excluded, as everywhere else.
  // ---------------------------------------------------------------------

  List<InvoiceModel> get _financialInvoices =>
      _invoices.where((inv) => !inv.isForOther).toList();

  List<PurchaseModel> get _financialPurchases =>
      _purchases.where((p) => !p.isForOther).toList();

  double get totalRevenue =>
      _invoicesInCurrentYear.fold(0.0, (sum, invoice) => sum + invoice.grandTotal);

  /// Buy total for this year, including what the opening stock cost.
  ///
  /// Opening stock is a real cost of this year's trading: without it,
  /// selling diamonds carried over from last year would look like pure
  /// profit. Mirrors the Opening Amount shown on the Purchase tab.
  double get totalBuyAmount =>
      openingBuyAmount +
      _purchasesInCurrentYear.fold(0.0, (sum, p) => sum + p.netAmount);

  /// Sell total for the current FY plus any manual carry-forward entered on
  /// the Invoice tab. Mirrors the Opening Amount shown there.
  double get totalSellAmount =>
      _settings.manualOpeningSellAmount +
      _invoicesInCurrentYear.fold(0.0, (sum, inv) => sum + inv.grandTotal);

  /// Sales Profit = Sell − Buy for the current year. Aligned with the
  /// Purchase tab so the Dashboard and Purchase summary never disagree.
  double get totalSalesProfit => totalSellAmount - totalBuyAmount;

  /// Money taken out during this financial year and not yet returned.
  ///
  /// Scoped by the date the money went out. A withdrawal taken in an
  /// earlier year already reduced *that* year's Net Profit, so charging it
  /// again here would penalise the same rupees twice over a business's
  /// lifetime. Use [outstandingWithdrawalsAllTime] for "how much of my
  /// money is out there right now", which is a different question.
  double get outstandingWithdrawals => _withdrawalsInCurrentYear
      .where((w) => !w.isReturned)
      .fold(0.0, (sum, w) => sum + w.amount);

  /// Every rupee still out on loan, whenever it was taken. This is a
  /// running balance, not a yearly figure, so it deliberately does not
  /// reset at year end.
  double get outstandingWithdrawalsAllTime => _withdrawals
      .where((w) => !w.isReturned)
      .fold(0.0, (sum, w) => sum + w.amount);

  /// Net Profit = Sales Profit − Outstanding Withdrawals. Expenses are
  /// intentionally excluded — they only affect the Expenses screen itself.
  double get netProfitOrLoss => totalSalesProfit - outstandingWithdrawals;

  /// Value of unsold inventory as manually valued on the Purchase tab.
  /// Mirrors the Purchase header's Stock Valuation tile.
  double get stockValuationTotal => _settings.stockValuationItems
      .fold(0.0, (sum, item) => sum + item.totalValue);

  /// Roj mel debits the user tagged as business expenses. Ordinary day-book
  /// debits are ignored here — only tagged entries hit profitability.
  double get businessExpensesTotal => _expensesInCurrentYear
      .where((e) => !e.isCredit && e.isBusinessExpense)
      .fold(0.0, (sum, e) => sum + e.amount);

  /// Net Profit including unsold stock = Stock Valuation + Net Profit/Loss
  /// − tagged business expenses. A running loss is subtracted from the stock
  /// value, a running profit is added on top, and business expenses come off
  /// the result, so this is the true bottom line once inventory is counted.
  double get netProfitWithStock =>
      stockValuationTotal + netProfitOrLoss - businessExpensesTotal;

  /// Money still receivable from buyers, from invoices of any year.
  /// Each invoice's outstanding amount uses its own average rate, so mixed
  /// invoices sum exactly. Mirrors the [pendingInvoices] filter so the
  /// header total never includes invoices the list already hides.
  ///
  /// This was scoped to the current financial year, which meant a buyer
  /// who still owed money from March silently stopped counting on 1 April
  /// and the dashboard read healthier than the real position.
  double get pendingSellAmount => _financialInvoices
      .where((inv) => !inv.isFullyPaid)
      .fold(0.0, (sum, inv) => sum + (inv.remainingCarat * inv.averageRate));

  /// Money still owed to sellers, from purchase lots of any year. Each lot
  /// is priced at its own effective purchase rate so mixed-rate inventory
  /// sums accurately. Mirrors the [pendingPurchases] filter so the header
  /// total never includes lots the list already hides.
  ///
  /// Carried forward for the same reason as [pendingSellAmount] — a debt
  /// does not clear itself because the year turned over.
  double get pendingPurchaseAmount => _financialPurchases
      .where((p) => !p.isFullyPaid)
      .fold(
        0.0,
        (sum, p) => sum + (p.remainingPaymentCarat * p.effectivePurchaseRate),
      );

  /// Invoices of any year that still have an outstanding receivable from
  /// the buyer, oldest invoice first. Drives the "Pending from Buyers"
  /// detail screen. Uses [InvoiceModel.isFullyPaid] so that Mark-as-Paid
  /// entries and installment-settled entries (within the 0.0001 ct
  /// tolerance) drop out.
  List<InvoiceModel> get pendingInvoices {
    final list = _financialInvoices
        .where((inv) => !inv.isFullyPaid)
        .toList();
    list.sort((a, b) => a.invoiceDate.compareTo(b.invoiceDate));
    return list;
  }

  /// Purchase lots of any year that still owe money to the seller, oldest
  /// lot first. Drives the "Pending to Sellers" detail screen. Uses
  /// [PurchaseModel.isFullyPaid] so that Mark-as-Paid lots and
  /// installment-settled lots (within the 0.0001 ct tolerance) drop out.
  List<PurchaseModel> get pendingPurchases {
    final list = _financialPurchases
        .where((p) => !p.isFullyPaid)
        .toList();
    list.sort((a, b) => a.buyDate.compareTo(b.buyDate));
    return list;
  }

  /// Cash sitting in the Roj mel day-book: Credits received minus Debits
  /// paid out. Mirrors the "Available" tile on the Roj mel screen, so the
  /// two never disagree. The Opening Amount is reference-only and is
  /// deliberately excluded here as well.
  ///
  /// A running balance across every year — the cash box does not empty
  /// itself when the financial year turns over. Do not year-scope this.
  double get ledgerAvailableAmount {
    final credits = _expenses
        .where((e) => e.isCredit)
        .fold(0.0, (sum, e) => sum + e.amount);
    final debits = _expenses
        .where((e) => !e.isCredit)
        .fold(0.0, (sum, e) => sum + e.amount);
    return credits - debits;
  }

  /// Net pending position: Pending from Buyers − Pending to Sellers +
  /// Available. Positive means receivables plus cash on hand cover what is
  /// owed to sellers; negative means more is owed to sellers than is
  /// receivable from buyers and held in the day-book combined.
  ///
  /// All three parts are running balances, so this answers "where do I
  /// stand today" and does not reset at year end. It previously mixed
  /// scopes — in-year receivables and payables against all-time cash —
  /// which made it impossible to reconcile against any single period.
  double get netPositionAmount =>
      pendingSellAmount - pendingPurchaseAmount + ledgerAvailableAmount;

  /// The position carried into this year — what last year closed on.
  ///
  /// Null until a year has been closed with this build, because a past
  /// year's receivables cannot be reconstructed (see [ClosingPosition]).
  ClosingPosition? get openingPosition =>
      _settings.openingPositionFor(currentYear);

  /// What this year alone has added to the position — the figure the
  /// Net Position tile reports once a year has been closed.
  ///
  /// A year opens at zero and moves only as the business trades. Settling
  /// an old debt does not move it, which is the behaviour that makes this
  /// trustworthy: collecting ₹2L owed from last year turns a receivable
  /// into cash, so receivables fall by ₹2L and cash rises by ₹2L and the
  /// figure stays put. Only new trading changes it.
  ///
  /// Null when no year has been closed with a snapshot. Treating a
  /// missing opening as zero would report the entire carried-in balance
  /// as this year's gain — on your books that would have read ₹5,94,950
  /// of profit before a single sale.
  double? get netPositionThisYear {
    final opening = openingPosition;
    if (opening == null) return null;
    return netPositionAmount - opening.netPosition;
  }

  /// Whether a baseline exists to measure this year against.
  bool get hasPositionBaseline => openingPosition != null;

  /// The position carried in from the previous year, or zero when there
  /// is none to carry.
  double get openingNetPosition => openingPosition?.netPosition ?? 0;

  double get thisMonthRevenue {
    final now = DateTime.now();
    final firstDayOfMonth = DateTime(now.year, now.month, 1);
    return _invoices
        .where((invoice) => invoice.invoiceDate
            .isAfter(firstDayOfMonth.subtract(const Duration(days: 1))))
        .fold(0.0, (sum, invoice) => sum + invoice.grandTotal);
  }

  int get thisMonthInvoices {
    final now = DateTime.now();
    final firstDayOfMonth = DateTime(now.year, now.month, 1);
    return _invoices
        .where((invoice) => invoice.invoiceDate
            .isAfter(firstDayOfMonth.subtract(const Duration(days: 1))))
        .length;
  }

  List<InvoiceModel> get recentInvoices {
    final sorted = List<InvoiceModel>.from(_invoices);
    sorted.sort((a, b) => b.invoiceDate.compareTo(a.invoiceDate));
    return sorted.take(5).toList();
  }

  Map<String, double> get monthlyRevenue {
    final Map<String, double> monthly = {};
    for (var invoice in _invoices) {
      final monthKey =
          '${invoice.invoiceDate.year}-${invoice.invoiceDate.month.toString().padLeft(2, '0')}';
      monthly[monthKey] = (monthly[monthKey] ?? 0.0) + invoice.grandTotal;
    }
    return monthly;
  }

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
      final uid = _authService.currentUser?.uid;

      // On first load, fetch the user profile alongside invoice data.
      final futures = <Future>[
        InvoiceStorageService.getAllInvoices(),
        PurchaseStorageService.getAllPurchases(),
        WithdrawalStorageService.getAllWithdrawals(),
        SettingsService.getSettings(),
        ExpenseStorageService.getAllExpenses(),
        if (!_hasLoadedOnce && uid != null) _userService.getUserProfile(uid),
      ];

      final results = await Future.wait(futures);
      _invoices = results[0] as List<InvoiceModel>;
      _purchases = results[1] as List<PurchaseModel>;
      _withdrawals = results[2] as List<WithdrawalModel>;
      _settings = results[3] as AppSettingsModel;
      _expenses = results[4] as List<ExpenseModel>;
      if (!_hasLoadedOnce && uid != null) {
        _userProfile = results[5] as UserProfileModel?;
      }

      // A year closed by an older build carries no stock or position
      // snapshot. Fill it in here when it can be proved exact — nothing
      // traded or paid since the close — so the user does not have to
      // re-open and re-close the year by hand. Saved once; the guard
      // inside returns null when there is nothing to do, so this does not
      // write on every load.
      final backfilled = YearCloseService.backfillIfSafe(
        settings: _settings,
        invoices: _invoices,
        purchases: _purchases,
        expenses: _expenses,
      );
      if (backfilled != null) {
        _settings = backfilled;
        // Fire and forget: the figures are already correct in memory and
        // a failed write simply means it is retried on the next load.
        unawaited(SettingsService.saveSettings(backfilled));
      }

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

  Future<void> logout() async {
    try {
      await _authService.signOut();
    } catch (e) {
      _errorMessage = e.toString();
      notifyListeners();
      rethrow;
    }
  }
}
