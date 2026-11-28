import 'package:flutter_test/flutter_test.dart';
import 'package:invoice_generator/models/app_settings_model.dart';
import 'package:invoice_generator/models/financial_year.dart';

/// The books close on Diwali, which moves every year, so years are defined
/// by the closing dates the user picks rather than a repeating month/day.
void main() {
  // Real Diwali dates — deliberately not a fixed month/day.
  final diwali2024 = DateTime(2024, 11, 1);
  final diwali2025 = DateTime(2025, 10, 20);
  final diwali2026 = DateTime(2026, 11, 8);

  String d(DateTime? value) =>
      value == null ? 'open' : value.toIso8601String().substring(0, 10);

  group('a business that has never closed its books', () {
    final schedule = FinancialYearSchedule.empty;

    test('has a single open year holding everything', () {
      expect(schedule.hasClosed, isFalse);
      expect(schedule.all(), hasLength(1));
      final year = schedule.all().single;
      expect(year.isOpen, isTrue);
      expect(year.isFirst, isTrue);
    });

    test('that year contains any date, however old', () {
      final year = schedule.current(now: DateTime(2026, 1, 1));
      expect(year.contains(DateTime(2001, 1, 1)), isTrue);
      expect(year.contains(DateTime(2030, 1, 1)), isTrue);
    });
  });

  group('closing the books', () {
    test('the closing day belongs to the year it closes', () {
      final schedule = FinancialYearSchedule([diwali2025]);
      final closed = schedule.forDate(diwali2025);
      expect(d(closed.end), '2025-10-20');
      expect(closed.contains(diwali2025), isTrue);
    });

    test('the next day opens the new year', () {
      final schedule = FinancialYearSchedule([diwali2025]);
      final next = schedule.forDate(DateTime(2025, 10, 21));
      expect(d(next.start), '2025-10-21');
      expect(next.isOpen, isTrue);
    });

    test('a record timestamped late on the closing day still counts', () {
      final schedule = FinancialYearSchedule([diwali2025]);
      final closed = schedule.forDate(diwali2025);
      expect(closed.contains(DateTime(2025, 10, 20, 23, 59, 59)), isTrue);
      expect(closed.contains(DateTime(2025, 10, 21, 0, 0, 1)), isFalse);
    });

    test('successive Diwali closes carve out consecutive years', () {
      final schedule =
          FinancialYearSchedule([diwali2024, diwali2025, diwali2026]);
      final years = schedule.all(); // newest first
      expect(years, hasLength(4)); // three closed + the open one

      expect(d(years[0].start), '2026-11-09');
      expect(years[0].isOpen, isTrue);

      expect(d(years[1].start), '2025-10-21');
      expect(d(years[1].end), '2026-11-08');

      expect(d(years[2].start), '2024-11-02');
      expect(d(years[2].end), '2025-10-20');

      expect(years[3].isFirst, isTrue);
      expect(d(years[3].end), '2024-11-01');
    });

    test('years leave no gap and never overlap', () {
      final schedule =
          FinancialYearSchedule([diwali2024, diwali2025, diwali2026]);
      final years = schedule.all().reversed.toList(); // oldest first
      for (var i = 0; i < years.length - 1; i++) {
        expect(
          years[i].end!.add(const Duration(days: 1)),
          years[i + 1].start,
          reason: 'year ${years[i].label} must abut ${years[i + 1].label}',
        );
      }
    });

    test('every day lands in exactly one year', () {
      final schedule = FinancialYearSchedule([diwali2024, diwali2025]);
      final years = schedule.all();
      for (final day in [
        DateTime(2023, 6, 1),
        diwali2024,
        DateTime(2024, 11, 2),
        diwali2025,
        DateTime(2025, 10, 21),
        DateTime(2030, 1, 1),
      ]) {
        expect(years.where((y) => y.contains(day)), hasLength(1),
            reason: '${d(day)} must belong to one year only');
      }
    });

    test('a year spanning the new year reads as 2025-26', () {
      final schedule = FinancialYearSchedule([diwali2025, diwali2026]);
      final year = schedule.forDate(DateTime(2026, 3, 1));
      expect(year.label, '2025-26');
    });
  });

  group('schedule hygiene', () {
    test('closes are sorted however they arrive', () {
      final schedule =
          FinancialYearSchedule([diwali2026, diwali2024, diwali2025]);
      expect(schedule.closes.map(d).toList(),
          ['2024-11-01', '2025-10-20', '2026-11-08']);
    });

    test('a duplicate close is ignored, so a double tap is harmless', () {
      final schedule = FinancialYearSchedule([diwali2025])
          .withClose(diwali2025)
          .withClose(DateTime(2025, 10, 20, 18, 30));
      expect(schedule.closes, hasLength(1));
      expect(schedule.all(), hasLength(2));
    });

    test('the time of day is discarded', () {
      final schedule =
          FinancialYearSchedule([DateTime(2025, 10, 20, 21, 45, 13)]);
      expect(d(schedule.closes.single), '2025-10-20');
    });

    test('an absurd stored date is dropped rather than trusted', () {
      final schedule =
          FinancialYearSchedule([diwali2025, DateTime(9999, 1, 1)]);
      expect(schedule.closes, hasLength(1));
    });

    test('a mis-picked close can be undone, re-joining the two years', () {
      final schedule = FinancialYearSchedule([diwali2024, diwali2025]);
      expect(schedule.all(), hasLength(3));
      final fixed = schedule.withoutClose(diwali2025);
      expect(fixed.all(), hasLength(2));
      // The record that sat in the closed year is now in the open one.
      expect(fixed.forDate(DateTime(2025, 6, 1)).isOpen, isTrue);
    });

    test('closing again moves the boundary forward', () {
      var schedule = FinancialYearSchedule([diwali2025]);
      expect(schedule.openYear.start, DateTime(2025, 10, 21));
      schedule = schedule.withClose(diwali2026);
      expect(schedule.openYear.start, DateTime(2026, 11, 9));
    });
  });

  group('settings integration', () {
    test('the legacy single year-end becomes the first close', () {
      // Older installs stored one recurring date; their first boundary
      // must stay exactly where it was.
      final settings = AppSettingsModel()..yearEndDate = DateTime(2025, 3, 31);
      expect(settings.hasClosedAYear, isTrue);
      expect(d(settings.currentYearStart()), '2025-04-01');
    });

    test('legacy and new closes combine into one run of years', () {
      final settings = AppSettingsModel()
        ..yearEndDate = DateTime(2024, 3, 31)
        ..yearEndDates = [diwali2025];
      expect(settings.yearEndSchedule.closes.map(d).toList(),
          ['2024-03-31', '2025-10-20']);
      expect(d(settings.currentYearStart()), '2025-10-21');
    });

    test('a fresh install has no closes and one open year', () {
      final settings = AppSettingsModel();
      expect(settings.hasClosedAYear, isFalse);
      expect(settings.currentYearStart(), isNull);
      expect(settings.currentFinancialYear().contains(DateTime(2001, 5, 5)),
          isTrue);
    });

    test('closes survive a round trip through storage', () {
      final settings = AppSettingsModel()
        ..yearEndDates = [diwali2024, diwali2025];
      final restored = AppSettingsModel.fromJson(settings.toJson());
      expect(restored.yearEndDates.map(d).toList(),
          ['2024-11-01', '2025-10-20']);
      expect(restored.currentFinancialYear(),
          settings.currentFinancialYear());
    });

    test('a corrupt entry in storage does not break the settings load', () {
      final restored = AppSettingsModel.fromJson({
        'yearEndDates': ['2025-10-20', 'not-a-date', null],
      });
      expect(restored.yearEndDates, hasLength(1));
    });

    test('copyWith carries the closes through', () {
      final settings = AppSettingsModel()..yearEndDates = [diwali2025];
      expect(settings.copyWith().yearEndDates, hasLength(1));
      expect(
        settings.copyWith(yearEndDates: [diwali2024, diwali2025])
            .yearEndDates,
        hasLength(2),
      );
    });
  });
}
