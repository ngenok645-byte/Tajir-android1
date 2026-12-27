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
        _storageKey = 'tajir_tractor_work_v1_${_safeAccountKey(accountId)}',
        _pendingKey = 'tajir_tractor_pending_v1_${_safeAccountKey(accountId)}' {
    if (accountId.trim().isEmpty) {
      throw ArgumentError('A signed-in account is required.');
    }
  }

  final SharedPreferences _preferences;
  final String _storageKey;
  final String _pendingKey;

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
    await _upsertLocal(entry);
    final pending = _preferences.getStringList(_pendingKey) ?? <String>[];
    if (!pending.contains(entry.id)) {
      pending.add(entry.id);
      await _preferences.setStringList(_pendingKey, pending);
    }
  }

  /// Cache a server-confirmed record for offline viewing without queueing it
  /// for upload again.
  Future<void> cacheSynced(TractorDailyEntry entry) async {
    entry.validate();
    // Never let an older server copy overwrite a locally edited pending record.
    final pending = _preferences.getStringList(_pendingKey) ?? <String>[];
    if (pending.contains(entry.id)) return;
    await _upsertLocal(entry);
  }

  Future<void> _upsertLocal(TractorDailyEntry entry) async {
    final records = loadAll().toList();
    final index = records.indexWhere((item) => item.id == entry.id);
    if (index == -1) {
      records.add(entry);
    } else {
      records[index] = entry;
    }
    await _write(records);
  }

  List<TractorDailyEntry> loadPending() {
    final ids = (_preferences.getStringList(_pendingKey) ?? <String>[]).toSet();
    return loadAll().where((entry) => ids.contains(entry.id)).toList(growable: false);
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
    final records = loadPending();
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

  /// Clear pending markers only after the server confirms a successful upsert.
  /// The synced record itself remains cached for offline viewing.
  Future<void> acknowledgeSynced(Iterable<String> recordIds) async {
    final ids = recordIds.toSet();
    if (ids.isEmpty) return;
    final pending = (_preferences.getStringList(_pendingKey) ?? <String>[])
        .where((id) => !ids.contains(id))
        .toList(growable: false);
    await _preferences.setStringList(_pendingKey, pending);
  }
}
