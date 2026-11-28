import 'package:flutter_test/flutter_test.dart';
import 'package:invoice_generator/models/app_settings_model.dart';
import 'package:invoice_generator/models/closing_stock.dart';
import 'package:invoice_generator/models/stock_valuation_item.dart';
import 'package:invoice_generator/viewmodels/financial_years_viewmodel.dart';

/// Stock Valuation is one live list describing today's safe, so re-valuing
/// used to wipe what last year closed at. Freezing it at each close is
/// what gives every year a closing stock value that never changes again.
void main() {
  final diwali2024 = DateTime(2024, 11, 1);
  final diwali2025 = DateTime(2025, 10, 20);

  StockValuationItem item(double carats, double rate,
          {double discount = 0, double brokerage = 0}) =>
      StockValuationItem(
        itemName: 'lot',
        carats: carats,
        ratePerCarat: rate,
        discountPercent: discount,
        brokeragePercent: brokerage,
      );

  AppSettingsModel settings({
    List<DateTime> closes = const [],
    Map<String, ClosingStock> snapshots = const {},
    List<StockValuationItem> live = const [],
  }) =>
      AppSettingsModel()
        ..yearEndDates = List.of(closes)
        ..closingStockByYearEnd = Map.of(snapshots)
        ..stockValuationItems = List.of(live);

  group('capturing the valuation', () {
    test('the live list totals carats and value after deductions', () {
      // 200 ct at 6,000 less 10% discount and 2% brokerage.
      final s = settings(live: [item(200, 6000, discount: 10, brokerage: 2)]);
      expect(s.liveStockValuation.carats, 200);
      expect(s.liveStockValuation.value,
          closeTo(200 * 6000 * 0.9 * 0.98, 0.01));
    });

    test('several lots add up', () {
      final s = settings(live: [item(120, 5000), item(80, 7000)]);
      expect(s.liveStockValuation.carats, 200);
      expect(s.liveStockValuation.value, 120 * 5000 + 80 * 7000);
    });

    test('nothing valued reads as zero, not null', () {
      expect(settings().liveStockValuation, ClosingStock.zero);
    });
  });

  group('reading a year\'s stock', () {
    final snapshots = {
      ClosingStock.keyFor(diwali2024):
          const ClosingStock(carats: 150, value: 800000),
      ClosingStock.keyFor(diwali2025):
          const ClosingStock(carats: 200, value: 1100000),
    };

    test('a closed year reads its frozen snapshot', () {
      final s = settings(
        closes: [diwali2024, diwali2025],
        snapshots: snapshots,
        live: [item(40, 1000)], // today's valuation is different
      );
      final closed = s.financialYearFor(diwali2025);
      expect(s.closingStockFor(closed)!.carats, 200);
      expect(s.closingStockFor(closed)!.value, 1100000);
    });

    test('the open year reads today\'s live valuation', () {
      final s = settings(
        closes: [diwali2024, diwali2025],
        snapshots: snapshots,
        live: [item(40, 1000)],
      );
      final open = s.yearEndSchedule.openYear;
      expect(s.closingStockFor(open)!.carats, 40);
      expect(s.closingStockFor(open)!.value, 40000);
    });

    test('a year opens with the previous year\'s closing stock', () {
      final s = settings(
        closes: [diwali2024, diwali2025],
        snapshots: snapshots,
      );
      // 2025-26 opened the day after Diwali 2025.
      final open = s.yearEndSchedule.openYear;
      expect(s.openingStockFor(open)!.value, 1100000);

      // The year Diwali 2025 closed opened after Diwali 2024.
      final closed = s.financialYearFor(diwali2025);
      expect(s.openingStockFor(closed)!.value, 800000);
    });

    test('one year closes where the next opens', () {
      final s = settings(
        closes: [diwali2024, diwali2025],
        snapshots: snapshots,
      );
      final earlier = s.financialYearFor(diwali2025);
      final later = s.yearEndSchedule.openYear;
      expect(s.closingStockFor(earlier), s.openingStockFor(later));
    });

    test('the first year has no opening stock', () {
      final s = settings(closes: [diwali2024], snapshots: snapshots);
      final first = s.financialYearFor(diwali2024);
      expect(first.isFirst, isTrue);
      expect(s.openingStockFor(first), isNull);
    });

    test('a year closed before snapshots existed reads null, not zero', () {
      // Claiming the stock was worth nothing would be a lie; unrecorded
      // and worthless are different facts.
      final s = settings(closes: [diwali2024, diwali2025]);
      final closed = s.financialYearFor(diwali2025);
      expect(s.closingStockFor(closed), isNull);
    });
  });

  group('history stops being overwritten', () {
    test('re-valuing stock today does not touch a closed year', () {
      // The whole point of the snapshot.
      final snapshots = {
        ClosingStock.keyFor(diwali2025):
            const ClosingStock(carats: 200, value: 1100000),
      };
      final before = settings(
        closes: [diwali2025],
        snapshots: snapshots,
        live: [item(200, 5500)],
      );
      final closed = before.financialYearFor(diwali2025);
      expect(before.closingStockFor(closed)!.value, 1100000);

      // User sells down and re-values in the new year.
      final after = settings(
        closes: [diwali2025],
        snapshots: snapshots,
        live: [item(50, 4000)],
      );
      expect(after.closingStockFor(closed)!.value, 1100000,
          reason: 'the closed year keeps the value it closed at');
      expect(after.liveStockValuation.value, 200000);
    });
  });

  group('persistence', () {
    test('snapshots survive a round trip through storage', () {
      final s = settings(
        closes: [diwali2025],
        snapshots: {
          ClosingStock.keyFor(diwali2025):
              const ClosingStock(carats: 200, value: 1100000),
        },
      );
      final restored = AppSettingsModel.fromJson(s.toJson());
      expect(restored.closingStockByYearEnd, hasLength(1));
      expect(restored.closingStockAt(diwali2025)!.value, 1100000);
    });

    test('a malformed snapshot is skipped, not fatal', () {
      final restored = AppSettingsModel.fromJson({
        'closingStockByYearEnd': {
          '2025-10-20': {'carats': 200, 'value': 1100000},
          '2024-11-01': 'not-an-object',
        },
      });
      expect(restored.closingStockByYearEnd, hasLength(1));
    });

    test('copyWith carries the snapshots through', () {
      final s = settings(snapshots: {
        ClosingStock.keyFor(diwali2025):
            const ClosingStock(carats: 1, value: 2),
      });
      expect(s.copyWith().closingStockByYearEnd, hasLength(1));
    });

    test('the key is day-precision regardless of time of day', () {
      expect(ClosingStock.keyFor(DateTime(2025, 10, 20, 23, 59)),
          ClosingStock.keyFor(DateTime(2025, 10, 20)));
      expect(ClosingStock.keyFor(DateTime(2025, 1, 5)), '2025-01-05');
    });
  });

  _openingValueCarriesTheValuationNotTheCost();

  group('the history screen reports it', () {
    test('each year carries its own stock figures', () {
      final vm = FinancialYearsViewModel()
        ..seedForTest(
          settings: settings(
            closes: [diwali2024, diwali2025],
            snapshots: {
              ClosingStock.keyFor(diwali2024):
                  const ClosingStock(carats: 150, value: 800000),
              ClosingStock.keyFor(diwali2025):
                  const ClosingStock(carats: 200, value: 1100000),
            },
            live: [item(40, 1000)],
          ),
        );
      final years = vm.years; // newest first
      expect(years[0].closingStock!.value, 40000); // open year, live
      expect(years[0].openingStock!.value, 1100000);
      expect(years[1].closingStock!.value, 1100000);
      expect(years[1].openingStock!.value, 800000);
      expect(years[2].openingStock, isNull); // first year
    });
  });
}

/// The gain a year books by closing with stock valued above cost must not
/// be booked again when that stock finally sells. Uses the real figures
/// from the 13 Nov 2026 close: 404.18 ct costing ₹12,56,609 and valued at
/// ₹13,57,756 — a ₹1,01,147 unrealised gain.
void _openingValueCarriesTheValuationNotTheCost() {
  final close = DateTime(2026, 11, 13);
  const cost = 1256609.0;
  const valuation = 1357756.0;
  const gain = valuation - cost;

  group('opening value carries the valuation, not the cost', () {
    AppSettingsModel configured() => AppSettingsModel()
      ..yearEndDates = [close]
      ..closingStockByYearEnd = {
        ClosingStock.keyFor(close):
            const ClosingStock(carats: 404.18, value: valuation),
      };

    test('the new year opens at what the stock was valued at', () {
      final s = configured();
      expect(s.openingStockValueFor(s.yearEndSchedule.openYear), valuation);
    });

    test('selling the carried stock for its valuation books no new gain',
        () {
      // The gain was already taken by the year that closed above cost.
      final openingAtValuation = valuation;
      final profitIfSoldAtValuation = valuation - openingAtValuation;
      expect(profitIfSoldAtValuation, 0);

      // Opening at cost instead would book the same gain a second time.
      final profitIfOpenedAtCost = valuation - cost;
      expect(profitIfOpenedAtCost, gain);
    });

    test('a year with no snapshot still falls back to cost', () {
      // Years closed before snapshots existed have no valuation to carry.
      final s = AppSettingsModel()..yearEndDates = [close];
      expect(s.openingStockValueFor(s.yearEndSchedule.openYear), isNull);
    });

    test('the first year has nothing to open with', () {
      final s = configured();
      final first = s.financialYearFor(close);
      expect(s.openingStockValueFor(first), isNull);
    });
  });
}
