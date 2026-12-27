import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tajir_afriqon/tractor_daily_manager.dart';
import 'package:tajir_afriqon/tractor_offline_repository.dart';

TractorDailyEntry entry(String id) => TractorDailyEntry(
      id: id,
      workDate: DateTime(2026, 12, 27),
      tractorId: 'tractor-1',
      driverName: 'Driver',
      clientName: 'Farmer',
      location: 'Narok',
      serviceType: 'Ploughing',
      acresCompleted: 2,
      startedAt: DateTime(2026, 12, 27, 8),
      finishedAt: DateTime(2026, 12, 27, 10),
      fuelLitres: 8,
      ratePerAcre: 3000,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('saves records locally and replaces by stable ID', () async {
    final prefs = await SharedPreferences.getInstance();
    final repo = TractorOfflineRepository(preferences: prefs, accountId: 'buyer-1');
    await repo.save(entry('job-1'));
    await repo.save(entry('job-1'));
    expect(repo.loadAll().map((e) => e.id), ['job-1']);
  });

  test('caches server records without adding them to the pending queue', () async {
    final prefs = await SharedPreferences.getInstance();
    final repo = TractorOfflineRepository(preferences: prefs, accountId: 'buyer-1');
    await repo.cacheSynced(entry('server-job'));
    expect(repo.loadAll().map((e) => e.id), ['server-job']);
    expect(repo.loadPending(), isEmpty);
  });

  test('server refresh cannot overwrite a pending local record', () async {
    final prefs = await SharedPreferences.getInstance();
    final repo = TractorOfflineRepository(preferences: prefs, accountId: 'buyer-1');
    await repo.save(entry('job-1'));
    final serverCopy = TractorDailyEntry(
      id: 'job-1',
      workDate: DateTime(2026, 12, 27),
      tractorId: 'tractor-1',
      driverName: 'Server driver',
      clientName: 'Farmer',
      location: 'Narok',
      serviceType: 'Ploughing',
      acresCompleted: 9,
      startedAt: DateTime(2026, 12, 27, 8),
      finishedAt: DateTime(2026, 12, 27, 10),
      fuelLitres: 8,
      ratePerAcre: 3000,
    );
    await repo.cacheSynced(serverCopy);
    expect(repo.loadAll().single.acresCompleted, 2);
    expect(repo.loadPending(), hasLength(1));
  });

  test('keeps account records isolated on the same device', () async {
    final prefs = await SharedPreferences.getInstance();
    final first = TractorOfflineRepository(preferences: prefs, accountId: 'buyer-1');
    final second = TractorOfflineRepository(preferences: prefs, accountId: 'driver-1');
    await first.save(entry('job-1'));
    expect(second.loadAll(), isEmpty);
  });

  test('sync failure does not delete local data', () async {
    final prefs = await SharedPreferences.getInstance();
    final repo = TractorOfflineRepository(preferences: prefs, accountId: 'driver-1');
    await repo.save(entry('job-1'));
    final count = await repo.syncPending((_) async => false);
    expect(count, 0);
    expect(repo.loadAll(), hasLength(1));
    expect(repo.loadPending(), hasLength(1));
  });

  test('acknowledged records remain cached but leave the pending queue', () async {
    final prefs = await SharedPreferences.getInstance();
    final repo = TractorOfflineRepository(preferences: prefs, accountId: 'driver-1');
    await repo.save(entry('job-1'));
    await repo.save(entry('job-2'));
    await repo.acknowledgeSynced(['job-1']);
    expect(repo.loadAll().map((e) => e.id), ['job-1', 'job-2']);
    expect(repo.loadPending().map((e) => e.id), ['job-2']);
  });
}
