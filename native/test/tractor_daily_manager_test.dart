import 'package:flutter_test/flutter_test.dart';
import 'package:tajir_afriqon/tractor_daily_manager.dart';

TractorDailyEntry sampleEntry({
  DateTime? startedAt,
  DateTime? finishedAt,
}) {
  return TractorDailyEntry(
    id: 'work-001',
    workDate: DateTime(2026, 12, 27),
    tractorId: 'tractor-01',
    driverName: 'Driver One',
    clientName: 'Farmer One',
    location: 'Narok',
    serviceType: 'Ploughing',
    acresCompleted: 4,
    startedAt: startedAt ?? DateTime(2026, 12, 27, 8),
    finishedAt: finishedAt ?? DateTime(2026, 12, 27, 12),
    fuelLitres: 16,
    ratePerAcre: 3000,
    fuelCost: 2400,
    otherExpenses: 600,
  );
}

void main() {
  group('TAJIR tractor daily-use calculations', () {
    test('calculates hours, income, costs and net earnings', () {
      final entry = sampleEntry();
      entry.validate();
      expect(entry.hoursWorked, 4);
      expect(entry.serviceIncome, 12000);
      expect(entry.totalIncome, 12000);
      expect(entry.totalExpenses, 3000);
      expect(entry.netEarnings, 9000);
      expect(entry.acresPerHour, 1);
      expect(entry.fuelPerAcre, 4);
      expect(entry.costPerAcre, 750);
    });

    test('supports a job that crosses midnight', () {
      final entry = sampleEntry(
        startedAt: DateTime(2026, 12, 27, 22),
        finishedAt: DateTime(2026, 12, 28, 2),
      );
      expect(entry.hoursWorked, 4);
      expect(() => entry.validate(), returnsNormally);
    });

    test('aggregates daily totals from several jobs', () {
      final first = sampleEntry();
      final second = TractorDailyEntry(
        id: 'work-002',
        workDate: DateTime(2026, 12, 27),
        tractorId: 'tractor-01',
        driverName: 'Driver One',
        clientName: 'Farmer Two',
        location: 'Narok',
        serviceType: 'Harrowing',
        acresCompleted: 2,
        startedAt: DateTime(2026, 12, 27, 13),
        finishedAt: DateTime(2026, 12, 27, 15),
        fuelLitres: 8,
        ratePerAcre: 2500,
        fuelCost: 1200,
      );
      final totals = TractorDailyTotals.fromEntries([first, second]);
      expect(totals.recordCount, 2);
      expect(totals.totalAcres, 6);
      expect(totals.totalHours, 6);
      expect(totals.totalFuelLitres, 24);
      expect(totals.totalIncome, 17000);
      expect(totals.totalExpenses, 4200);
      expect(totals.netEarnings, 12800);
    });

    test('round-trips a record through local map storage', () {
      final original = sampleEntry();
      final restored = TractorDailyEntry.fromMap(original.toMap());
      expect(restored.id, original.id);
      expect(restored.acresCompleted, original.acresCompleted);
      expect(restored.netEarnings, original.netEarnings);
    });

    test('rejects invalid acres and invalid time ranges', () {
      expect(
        () => sampleEntry().copyWithForTest(acres: -1).validate(),
        throwsArgumentError,
      );
      expect(
        () => sampleEntry(
          startedAt: DateTime(2026, 12, 27, 8),
          finishedAt: DateTime(2026, 12, 27, 8),
        ).validate(),
        throwsArgumentError,
      );
    });

    test('exports a spreadsheet-ready CSV with calculated columns', () {
      final csv = tractorEntriesToCsv([sampleEntry()]);
      expect(csv, contains('"Acres per hour"'));
      expect(csv, contains('"9000.00"'));
      expect(csv, contains('"Narok"'));
    });

    test('protects spreadsheet exports from formula injection', () {
      final entry = TractorDailyEntry(
        id: 'work-003',
        workDate: DateTime(2026, 12, 27),
        tractorId: 'tractor-01',
        driverName: 'Driver One',
        clientName: '=IMPORTDATA("bad")',
        location: 'Narok',
        serviceType: 'Ploughing',
        acresCompleted: 1,
        startedAt: DateTime(2026, 12, 27, 8),
        finishedAt: DateTime(2026, 12, 27, 9),
        fuelLitres: 2,
        ratePerAcre: 3000,
      );
      final csv = tractorEntriesToCsv([entry]);
      expect(csv, contains('""\'=IMPORTDATA(""bad"")""'));
    });
  });
}

extension on TractorDailyEntry {
  TractorDailyEntry copyWithForTest({double? acres}) => TractorDailyEntry(
        id: id,
        workDate: workDate,
        tractorId: tractorId,
        driverName: driverName,
        clientName: clientName,
        location: location,
        serviceType: serviceType,
        acresCompleted: acres ?? acresCompleted,
        startedAt: startedAt,
        finishedAt: finishedAt,
        fuelLitres: fuelLitres,
        ratePerAcre: ratePerAcre,
        otherIncome: otherIncome,
        fuelCost: fuelCost,
        otherExpenses: otherExpenses,
        notes: notes,
      );
}
