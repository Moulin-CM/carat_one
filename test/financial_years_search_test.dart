import 'package:flutter_test/flutter_test.dart';
import 'package:invoice_generator/models/app_settings_model.dart';
import 'package:invoice_generator/models/expense_model.dart';
import 'package:invoice_generator/models/invoice_model.dart';
import 'package:invoice_generator/models/purchase_model.dart';
import 'package:invoice_generator/models/withdrawal_model.dart';
import 'package:invoice_generator/viewmodels/financial_years_viewmodel.dart';

/// Search on the Financial Years screens. The rule that matters most:
/// it filters what is *shown* and never what is *deleted*.
void main() {
  final diwali2024 = DateTime(2024, 11, 1);
  final diwali2025 = DateTime(2025, 10, 20);

  final inOpenYear = DateTime(2025, 12, 1);
  final inClosedYear = DateTime(2025, 3, 1);

  InvoiceModel invoice(
    DateTime date, {
    required String id,
    String buyer = '',
    String no = '',
    String broker = '',
    double carat = 10,
    double rate = 1000,
  }) =>
      InvoiceModel()
        ..id = id
        ..invoiceDate = date
        ..buyerName = buyer
        ..invoiceNo = no
        ..brokerName = broker
        ..items = [InvoiceItem()..carat = carat..rate = rate]
        ..cgstRate = 0
        ..sgstRate = 0
        ..igstRate = 0
        ..discountRate = 0
        ..brokerChargeRate = 0;

  PurchaseModel purchase(
    DateTime date, {
    required String id,
    String seller = '',
    String sizeAlpha = '',
    int sizeNumeric = 0,
    double carat = 10,
    double perCarat = 800,
  }) =>
      PurchaseModel()
        ..id = id
        ..buyDate = date
        ..sellerName = seller
        ..sizeAlpha = sizeAlpha
        ..sizeNumeric = sizeNumeric
        ..totalCarat = carat
        ..amountPerCarat = perCarat
        ..discount = 0;

  FinancialYearsViewModel build() => FinancialYearsViewModel()
    ..seedForTest(
      invoices: [
        invoice(inOpenYear,
            id: 'i1', buyer: 'Ramesh Jewellers', no: 'INV-101'),
        invoice(inClosedYear,
            id: 'i2', buyer: 'Suresh Gems', no: 'INV-055', carat: 5),
        invoice(inClosedYear,
            id: 'i3', buyer: 'Ramesh Jewellers', no: 'INV-060', broker: 'Kiran'),
      ],
      purchases: [
        purchase(inOpenYear,
            id: 'p1', seller: 'Mahesh Traders', sizeAlpha: 'EX', sizeNumeric: 3),
        purchase(inClosedYear, id: 'p2', seller: 'Dinesh Diamonds'),
      ],
      expenses: [
        ExpenseModel()
          ..id = 'e1'
          ..personName = 'Tea Stall'
          ..expenseDate = inClosedYear
          ..amount = 250,
      ],
      withdrawals: [
        WithdrawalModel()
          ..id = 'w1'
          ..personName = 'Kiran'
          ..takenDate = inClosedYear
          ..amount = 7000,
      ],
      settings: AppSettingsModel()..yearEndDates = [diwali2024, diwali2025],
    );

  group('finding an entry', () {
    test('no query shows everything', () {
      final vm = build();
      expect(vm.hasQuery, isFalse);
      expect(vm.matchCountIn(vm.openYear), 2); // 1 invoice + 1 purchase
    });

    test('by buyer name, across years', () {
      final vm = build()..setQuery('Ramesh');
      expect(vm.totalMatchCount, 2);
      expect(vm.matchingInvoicesIn(vm.openYear).map((i) => i.id), ['i1']);
      final closed = vm.years[1].year;
      expect(vm.matchingInvoicesIn(closed).map((i) => i.id), ['i3']);
    });

    test('by bill number', () {
      final vm = build()..setQuery('INV-055');
      expect(vm.totalMatchCount, 1);
      expect(vm.matchingInvoicesIn(vm.years[1].year).single.id, 'i2');
    });

    test('by seller name', () {
      final vm = build()..setQuery('dinesh');
      expect(vm.matchingPurchasesIn(vm.years[1].year).single.id, 'p2');
    });

    test('matching is case-insensitive and ignores surrounding spaces', () {
      final vm = build()..setQuery('  rAmEsH  ');
      expect(vm.query, 'ramesh');
      expect(vm.totalMatchCount, 2);
    });

    test('by amount typed as plain digits', () {
      // The bill shows as "₹10,000"; typing the raw number must still find
      // it, which is why amounts are matched without separators.
      final vm = build()..setQuery('10000');
      expect(vm.matchingInvoicesIn(vm.openYear).map((i) => i.id), ['i1']);
    });

    test('by year', () {
      final vm = build()..setQuery('2025');
      expect(vm.totalMatchCount, greaterThan(0));
    });

    test('a Roj mel entry and a withdrawal are searchable too', () {
      final closed = build().years[1].year;
      final byExpense = build()..setQuery('Tea Stall');
      expect(byExpense.matchingExpensesIn(closed).single.id, 'e1');

      final byWithdrawal = build()..setQuery('Kiran');
      // "Kiran" is both a broker on i3 and the withdrawal's person.
      expect(byWithdrawal.matchingWithdrawalsIn(closed).single.id, 'w1');
      expect(byWithdrawal.matchingInvoicesIn(closed).single.id, 'i3');
    });

    test('a query matching nothing returns no matches anywhere', () {
      final vm = build()..setQuery('zzz-no-such-party');
      expect(vm.totalMatchCount, 0);
      expect(vm.matchingInvoicesIn(vm.openYear), isEmpty);
    });

    test('clearing the query restores everything', () {
      final vm = build()..setQuery('Ramesh');
      expect(vm.totalMatchCount, 2);
      vm.clearQuery();
      expect(vm.hasQuery, isFalse);
      expect(vm.matchCountIn(vm.openYear), 2);
    });
  });

  group('search must never narrow a delete', () {
    test('the record count ignores an active search', () {
      // Otherwise the confirmation would under-report what is about to go.
      final vm = build();
      final closed = vm.years[1].year;
      final before = vm.recordCountIn(closed);
      expect(before, 5); // 2 invoices + 1 purchase + 1 expense + 1 withdrawal

      vm.setQuery('Suresh'); // matches exactly one invoice
      expect(vm.matchCountIn(closed), 1);
      expect(vm.recordCountIn(closed), before,
          reason: 'the delete removes the whole year, not the matches');
    });

    test('the ids a delete would collect ignore the search', () {
      final vm = build();
      final closed = vm.years[1].year;
      vm.setQuery('Suresh');

      // These unfiltered getters are what deleteYear() reads.
      expect(vm.invoicesIn(closed).map((i) => i.id).toSet(), {'i2', 'i3'});
      expect(vm.purchasesIn(closed).map((p) => p.id), ['p2']);
      expect(vm.expensesIn(closed).map((e) => e.id), ['e1']);
      expect(vm.withdrawalsIn(closed).map((w) => w.id), ['w1']);
    });

    test('a year full of records is still deletable while searching', () {
      final vm = build();
      final closed = vm.years[1].year;
      vm.setQuery('zzz-matches-nothing');
      expect(vm.matchCountIn(closed), 0);
      expect(vm.canDelete(closed), isTrue,
          reason: 'the year still holds records, the search just hides them');
    });
  });
}
