// lib/background/sender_sync_handler.dart
//
// TaskHandler for the Sender's background sync foreground service.
// Runs as a background isolate via flutter_foreground_task.
// Every 5 minutes: loads saved sessions from SharedPreferences,
// pings each receiver, and syncs all registered folders.

import 'dart:convert';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:http/http.dart' as http;
import 'package:uncloud_app/components/session.dart';
import 'package:uncloud_app/data/services/saved_session_service.dart';
import 'package:uncloud_app/data/services/sender_sync_service.dart';
import 'package:uncloud_app/data/services/sync_registration_service.dart';
import 'package:uncloud_app/domain/entities/sync_registration.dart';

class SenderSyncHandler extends TaskHandler {
  bool _isSyncing = false;

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    FlutterForegroundTask.updateService(
      notificationTitle: 'unCloud Sync',
      notificationText: 'Watching your folders for changes…',
    );
    await _runSync();
  }

  @override
  Future<void> onRepeatEvent(DateTime timestamp) async {
    await _runSync();
  }

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}

  // ── Sync loop ─────────────────────────────────────────────────────────────

  Future<void> _runSync() async {
    if (_isSyncing) return;
    _isSyncing = true;

    try {
      final googleId = await Preference.getGoogleID();
      final sessions = await SavedSessionService.loadAll();
      if (sessions.isEmpty) return;

      int totalUploaded = 0;
      bool anyFailed = false;

      for (final session in sessions) {
        final regs =
            await SyncRegistrationService.loadForReceiver(session.deviceId);
        if (regs.isEmpty) continue;

        // Try to reach receiver using last known IP:port
        final ip = session.lastKnownIP;
        final port = session.lastKnownPort;
        final pingUri =
            Uri.parse('http://$ip:$port/ping?sub=${Uri.encodeComponent(googleId)}');

        bool reachable = false;
        try {
          final res =
              await http.get(pingUri).timeout(const Duration(seconds: 8));
          reachable = res.statusCode == 200;
        } catch (_) {
          reachable = false;
        }

        if (!reachable) {
          // Mark all as pending so they retry when app opens
          for (final reg in regs) {
            if (reg.status == SyncStatus.syncing) {
              await SyncRegistrationService.updateStatus(
                session.deviceId,
                reg.id,
                SyncStatus.pending,
                lastError: 'Device offline',
              );
            }
          }
          continue;
        }

        await SenderSyncService.syncAllForReceiver(
          receiverDeviceId: session.deviceId,
          receiverIp: ip,
          receiverPort: port,
          googleId: googleId,
          onFolderStatus: (name, status) {
            if (status == SyncStatus.upToDate) totalUploaded++;
            if (status == SyncStatus.failed) anyFailed = true;
          },
        );
      }

      // Update notification text
      final text = anyFailed
          ? 'Some folders failed — tap to retry'
          : totalUploaded > 0
              ? 'Synced successfully'
              : 'All folders up-to-date';
      FlutterForegroundTask.updateService(
        notificationTitle: 'unCloud Sync',
        notificationText: text,
      );

      // Notify main isolate of status change
      FlutterForegroundTask.sendDataToMain(
          jsonEncode({'event': 'sync_done', 'failed': anyFailed}));
    } catch (_) {
      // Silently ignore — will retry on next interval
    } finally {
      _isSyncing = false;
    }
  }
}
