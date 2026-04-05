// lib/data/services/sync_registration_service.dart
//
// CRUD for SyncRegistration records in SharedPreferences.
// Key pattern: sync_regs_<receiverDeviceId>  →  JSON array of SyncRegistration

import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uncloud_app/domain/entities/sync_registration.dart';

class SyncRegistrationService {
  static const String _prefix = 'sync_regs_';

  // ── Read ──────────────────────────────────────────────────────────────────

  static Future<List<SyncRegistration>> loadForReceiver(
      String receiverDeviceId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_prefix$receiverDeviceId');
    if (raw == null) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((e) =>
              SyncRegistration.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// Returns all registrations grouped by receiverDeviceId.
  static Future<Map<String, List<SyncRegistration>>> loadAll() async {
    final prefs = await SharedPreferences.getInstance();
    final result = <String, List<SyncRegistration>>{};
    for (final key in prefs.getKeys()) {
      if (!key.startsWith(_prefix)) continue;
      final receiverId = key.substring(_prefix.length);
      result[receiverId] = await loadForReceiver(receiverId);
    }
    return result;
  }

  // ── Write ─────────────────────────────────────────────────────────────────

  static Future<void> save(SyncRegistration reg) async {
    final list = await loadForReceiver(reg.receiverDeviceId);
    final idx = list.indexWhere((r) => r.id == reg.id);
    if (idx >= 0) {
      list[idx] = reg;
    } else {
      list.add(reg);
    }
    await _persist(reg.receiverDeviceId, list);
  }

  static Future<void> updateStatus(
    String receiverDeviceId,
    String id,
    SyncStatus status, {
    String? lastError,
    String? lastSyncAt,
    int? pendingCount,
  }) async {
    final list = await loadForReceiver(receiverDeviceId);
    final idx = list.indexWhere((r) => r.id == id);
    if (idx < 0) return;
    list[idx] = list[idx].copyWith(
      status: status,
      lastError: status == SyncStatus.upToDate ? null : lastError,
      lastSyncAt: lastSyncAt,
      pendingCount: pendingCount,
    );
    await _persist(receiverDeviceId, list);
  }

  static Future<void> delete(String receiverDeviceId, String id) async {
    final list = await loadForReceiver(receiverDeviceId);
    list.removeWhere((r) => r.id == id);
    await _persist(receiverDeviceId, list);
  }

  // ── Status helpers ────────────────────────────────────────────────────────

  /// Overall badge status for a receiver:
  ///   - null       → no registrations
  ///   - syncing    → at least one is syncing
  ///   - failed     → at least one failed/pending and none syncing
  ///   - upToDate   → all up-to-date
  static Future<SyncStatus?> getReceiverStatus(
      String receiverDeviceId) async {
    final list = await loadForReceiver(receiverDeviceId);
    if (list.isEmpty) return null;
    if (list.any((r) => r.status == SyncStatus.syncing)) {
      return SyncStatus.syncing;
    }
    if (list.any((r) =>
        r.status == SyncStatus.failed || r.status == SyncStatus.pending)) {
      return SyncStatus.failed;
    }
    return SyncStatus.upToDate;
  }

  // ── Private ───────────────────────────────────────────────────────────────

  static Future<void> _persist(
      String receiverDeviceId, List<SyncRegistration> list) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      '$_prefix$receiverDeviceId',
      jsonEncode(list.map((r) => r.toJson()).toList()),
    );
  }
}
