import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'tractor_daily_manager.dart';

/// Device-local queue for tractor work. Records are partitioned by the signed-in
/// account so one account cannot read another account's cached work on this device.
///
/// Sync is deliberately injected: the caller must supply an authenticated,
/// server-authorized upsert. A record remains pending unless that upsert succeeds.
class TractorOfflineRepository {
  TractorOfflineRepository({
    required SharedPreferences preferences,
    required String accountId,
  })  : _preferences = preferences,
        _storageKey = 'tajir_tractor_work_v1_${_safeAccountKey(accountId)}' {
    if (accountId.trim().isEmpty) {
      throw ArgumentError('A signed-in account is required.');
    }
  }

  final SharedPreferences _preferences;
  final String _storageKey;

  static String _safeAccountKey(String accountId) =>
      base64Url.encode(utf8.encode(accountId.trim())).replaceAll('=', '');

  List<TractorDailyEntry> loadAll() {
    final raw = _preferences.getString(_storageKey);
    if (raw == null || raw.isEmpty) return <TractorDailyEntry>[];
    final decoded = jsonDecode(raw);
    if (decoded is! List) {
      throw const FormatException('Saved tractor records are not valid.');
    }
    return decoded
        .whereType<Map>()
        .map((row) => TractorDailyEntry.fromMap(
              Map<String, Object?>.from(row),
            ))
        .toList(growable: false);
  }

  Future<void> save(TractorDailyEntry entry) async {
    entry.validate();
    final records = loadAll().toList();
    final index = records.indexWhere((item) => item.id == entry.id);
    if (index == -1) {
      records.add(entry);
    } else {
      records[index] = entry;
    }
    await _write(records);
  }

  Future<void> _write(List<TractorDailyEntry> records) async {
    final payload = records.map((entry) => entry.toMap()).toList();
    final saved = await _preferences.setString(_storageKey, jsonEncode(payload));
    if (!saved) {
      throw StateError('The device could not save this tractor record.');
    }
  }

  /// Uploads pending records one at a time. The callback must perform an
  /// authenticated, idempotent upsert keyed by record ID and account ID.
  /// Failed uploads remain on-device for the next retry.
  Future<int> syncPending(
    Future<bool> Function(TractorDailyEntry entry) upload,
  ) async {
    final records = loadAll();
    var synced = 0;
    for (final entry in records) {
      try {
        if (await upload(entry)) synced++;
      } catch (_) {
        // Keep this record locally; continue so one failure doesn't block others.
      }
    }
    return synced;
  }

  /// Remove only after the server has confirmed a successful upsert.
  Future<void> acknowledgeSynced(Iterable<String> recordIds) async {
    final ids = recordIds.toSet();
    if (ids.isEmpty) return;
    final remaining = loadAll()
        .where((entry) => !ids.contains(entry.id))
        .toList(growable: false);
    await _write(remaining);
  }
}
