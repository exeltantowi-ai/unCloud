import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uncloud_app/domain/entities/saved_session.dart';

class SavedSessionService {
  static const _key = 'saved_sessions';

  /// Load all saved sessions from SharedPreferences.
  static Future<List<SavedSession>> loadAll() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .map((e) => SavedSession.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// Save a new session. No-op if deviceId already exists (use update() instead).
  static Future<void> save(SavedSession session) async {
    final sessions = await loadAll();
    if (sessions.any((s) => s.deviceId == session.deviceId)) return;
    sessions.add(session);
    await _persist(sessions);
  }

  /// Refresh IP, port, and storage info after a successful ping.
  static Future<void> update(
    String deviceId, {
    String? newIP,
    int? newPort,
    double? internalFree,
    double? sdFree,
    bool? hasSDCard,
  }) async {
    final sessions = await loadAll();
    final idx = sessions.indexWhere((s) => s.deviceId == deviceId);
    if (idx == -1) return;
    final s = sessions[idx];
    sessions[idx] = SavedSession(
      deviceId: s.deviceId,
      deviceName: s.deviceName,
      lastKnownIP: newIP ?? s.lastKnownIP,
      lastKnownPort: newPort ?? s.lastKnownPort,
      lastConnectedAt: DateTime.now().toIso8601String(),
      hasSDCard: hasSDCard ?? s.hasSDCard,
      lastSDFreeSpace: sdFree ?? s.lastSDFreeSpace,
      lastInternalFreeSpace: internalFree ?? s.lastInternalFreeSpace,
    );
    await _persist(sessions);
  }

  /// Delete a saved session by deviceId (user taps trash icon).
  static Future<void> delete(String deviceId) async {
    final sessions = await loadAll();
    sessions.removeWhere((s) => s.deviceId == deviceId);
    await _persist(sessions);
  }

  /// Returns true if a device with this ID was previously saved.
  static Future<bool> isSaved(String deviceId) async {
    if (deviceId.isEmpty) return false;
    final sessions = await loadAll();
    return sessions.any((s) => s.deviceId == deviceId);
  }

  /// Serializes [sessions] to JSON and writes to SharedPreferences.
  ///
  /// Local storage write — no network call. Overwrites the entire list on each
  /// mutation (load-modify-save pattern) to keep the data consistent.
  static Future<void> _persist(List<SavedSession> sessions) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode(sessions.map((s) => s.toJson()).toList()),
    );
  }
}
