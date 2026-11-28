import 'package:flutter_test/flutter_test.dart';
import 'package:invoice_generator/models/app_settings_model.dart';
import 'package:invoice_generator/models/expense_model.dart';
import 'package:invoice_generator/models/invoice_model.dart';
import 'package:invoice_generator/models/purchase_model.dart';
import 'package:invoice_generator/viewmodels/invoice_list_viewmodel.dart';
import 'package:invoice_generator/viewmodels/purchase_viewmodel.dart';

/// The Sell, Purchase and Roj mel lists show one financial year at a time,
/// defaulting to the open one so they agree with the Dashboard. Switching
/// years is a view change only — no record is hidden or altered.
void main() {
  final diwali2024 = DateTime(2024, 11, 1);
  final diwali2025 = DateTime(2025, 10, 20);

  final inOpenYear = DateTime(2025, 12, 1);
  final inClosedYear = DateTime(2025, 3, 1);
  final inFirstYear = DateTime(2024, 6, 1);

  AppSettingsModel settings() =>
      AppSettingsModel()..yearEndDates = [diwali2024, diwali2025];

  InvoiceModel invoice(DateTime date, {String buyer = 'Buyer'}) =>
      InvoiceModel()
        ..invoiceDate = date
        ..buyerName = buyer
        ..items = [InvoiceItem()..carat = 10..rate = 1000]
        ..cgstRate = 0
        ..sgstRate = 0
        ..igstRate = 0
        ..discountRate = 0
        ..brokerChargeRate = 0;

  PurchaseModel purchase(DateTime date, {String seller = 'Seller'}) =>
      PurchaseModel()
        ..buyDate = date
        ..sellerName = seller
        ..totalCarat = 10
        ..amountPerCarat = 800
        ..discount = 0;

  ExpenseModel expense(DateTime date, {double amount = 1000}) =>
      ExpenseModel()
        ..expenseDate = date
        ..amount = amount;

  final invoices = [
    invoice(inOpenYear, buyer: 'Open Buyer'),
    invoice(inClosedYear, buyer: 'Old Buyer'),
    invoice(inFirstYear, buyer: 'Oldest Buyer'),
  ];
  final purchases = [
    purchase(inOpenYear, seller: 'Open Seller'),
    purchase(inClosedYear, seller: 'Old Seller'),
  ];

  PurchaseViewModel purchaseVm({AppSettingsModel? config}) =>
      PurchaseViewModel()
        ..seedForTest(
          purchases: purchases,
          invoices: invoices,
          expenses: [
            expense(inOpenYear, amount: 300),
            expense(inClosedYear, amount: 700),
          ],
          settings: config ?? settings(),
        );

  InvoiceListViewModel sellVm({AppSettingsModel? config}) =>
      InvoiceListViewModel()
        ..seedForTest(invoices: invoices, settings: config ?? settings());

  group('lists default to the open year', () {
    test('the Sell list shows only this year', () {
      final vm = sellVm();
      expect(vm.selectedYear, vm.currentYear);
      expect(vm.invoices, hasLength(1));
      expect(vm.invoices.single.buyerName, 'Open Buyer');
    });

    test('the Purchase list shows only this year', () {
      final vm = purchaseVm();
      expect(vm.purchases, hasLength(1));
      expect(vm.purchases.single.sellerName, 'Open Seller');
    });

    test('the Roj mel list shows only this year', () {
      final vm = purchaseVm();
      expect(vm.ledgerEntries, hasLength(1));
      expect(vm.ledgerDebitsPaid, 300);
    });
  });

  group('switching to a closed year', () {
    test('the Sell list shows that year instead', () {
      final vm = sellVm();
      final closed = vm.availableYears.firstWhere((y) => !y.isOpen);
      vm.selectYear(closed);
      expect(vm.invoices, hasLength(1));
      expect(vm.invoices.single.buyerName, 'Old Buyer');
      expect(vm.isViewingCurrentYear, isFalse);
    });

    test('the header totals follow the list, not the open year', () {
      final vm = sellVm();
      final openTotal = vm.openingSellAmount;
      vm.selectYear(vm.availableYears.firstWhere((y) => !y.isOpen));
      expect(vm.openingSellAmount, openTotal,
          reason: 'both years hold one 10,000 bill here');
      expect(vm.invoices.single.buyerName, 'Old Buyer');
    });

    test('the Purchase list and its totals move together', () {
      final vm = purchaseVm();
      vm.selectYear(vm.availableYears.firstWhere((y) => !y.isOpen));
      expect(vm.purchases.single.sellerName, 'Old Seller');
      // Nothing was bought in the first year — only sold — so there is no
      // stock to carry in and the opening is just this year's 10 ct.
      expect(vm.openingTotalCarat, 10);
    });

    test('stock bought in an earlier year carries into the closed year', () {
      final vm = PurchaseViewModel()
        ..seedForTest(
          purchases: [...purchases, purchase(inFirstYear)],
          invoices: const [],
          settings: settings(),
        );
      vm.selectYear(vm.availableYears.firstWhere((y) => !y.isOpen));
      // 10 ct carried from the first year, plus 10 bought in this one.
      expect(vm.openingTotalCarat, 20);
    });

    test('hand-typed opening values do not leak into a closed year', () {
      final manual = settings()
        ..manualOpeningCarat = 500
        ..manualOpeningAmount = 999999;
      final vm = purchaseVm(config: manual);

      // They apply to the open year...
      expect(vm.manualOpeningCarat, 500);
      // ...and not to history.
      vm.selectYear(vm.availableYears.firstWhere((y) => !y.isOpen));
      expect(vm.manualOpeningCarat, 0);
      expect(vm.manualOpeningAmount, 0);
      expect(vm.openingTotalAmount, lessThan(999999));
    });

    test('switching back restores the open year exactly', () {
      final vm = purchaseVm();
      final before = vm.openingTotalCarat;
      vm.selectYear(vm.availableYears.firstWhere((y) => !y.isOpen));
      vm.selectYear(vm.currentYear);
      expect(vm.isViewingCurrentYear, isTrue);
      expect(vm.openingTotalCarat, before);
      expect(vm.purchases.single.sellerName, 'Open Seller');
    });
  });

  group('Roj mel cash balance', () {
    test('available cash spans every year, unlike the entry list', () {
      // The cash box does not empty itself when a year is closed.
      final vm = purchaseVm();
      expect(vm.ledgerEntries, hasLength(1)); // this year only
      expect(vm.ledgerFinalAmount, -1000); // both debits, all time
    });

    test('opening balance plus the year\'s movement equals available', () {
      final vm = purchaseVm();
      expect(
        vm.ledgerOpeningBalance + vm.ledgerCreditsPaid - vm.ledgerDebitsPaid,
        closeTo(vm.ledgerFinalAmount, 0.01),
      );
    });

    test('that reconciliation also holds on a closed year', () {
      final vm = purchaseVm();
      vm.selectYear(vm.availableYears.firstWhere((y) => !y.isOpen));
      expect(
        vm.ledgerOpeningBalance + vm.ledgerCreditsPaid - vm.ledgerDebitsPaid,
        closeTo(-700, 0.01),
      );
    });
  });

  group('robustness', () {
    test('a search with no matches shows nothing, not the whole history', () {
      // The old getter fell back to every invoice ever recorded whenever
      // the filtered list came out empty.
      final vm = sellVm();
      vm.setSearchQuery('zzzz-no-such-buyer');
      expect(vm.invoices, isEmpty);
    });

    test('search stays inside the selected year', () {
      final vm = sellVm();
      vm.setSearchQuery('Old Buyer');
      expect(vm.invoices, isEmpty, reason: 'that buyer is in a closed year');
      vm.selectYear(vm.availableYears.firstWhere((y) => !y.isOpen));
      expect(vm.invoices, hasLength(1));
    });

    test('a year that stops existing falls back to the open year', () {
      // Undoing a close removes a year the screen may still be pointing at.
      final vm = purchaseVm();
      final closed = vm.availableYears.firstWhere((y) => !y.isOpen);
      vm.selectYear(closed);
      expect(vm.isViewingCurrentYear, isFalse);

      vm.seedForTest(
        purchases: purchases,
        invoices: invoices,
        settings: AppSettingsModel()..yearEndDates = [diwali2024],
      );
      expect(vm.isViewingCurrentYear, isTrue);
    });

    test('with no closes there is one year and nothing to switch', () {
      final vm = purchaseVm(config: AppSettingsModel());
      expect(vm.availableYears, hasLength(1));
      expect(vm.purchases, hasLength(purchases.length));
    });
  });
}
