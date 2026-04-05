// lib/background/foreground_helper.dart
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'server_service.dart'; // berisi ServerTaskHandler & startCallback

class ForegroundHelper {
  static Future<void> init() async {
    // Inisialisasi opsi notifikasi & task
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'uncloud_channel',
        channelName: 'unCloud Background',
        channelDescription: 'Keeps unCloud local server running',
        channelImportance: NotificationChannelImportance.LOW,
        priority: NotificationPriority.LOW,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        // v8.17.0: eventAction & repeatEventAction wajib pakai ForegroundTaskEventAction
        eventAction: ForegroundTaskEventAction.once(),
        autoRunOnBoot: true, // izinkan auto run saat boot
        allowWakeLock: true,
        allowWifiLock: true,
      ),
    );
  }

  static Future<void> startServerService({
    required int port,
    String googleID = '',
    String sdCardPath = '',
    String deviceId = '',
  }) async {
    // simpan argumen agar bisa diambil di handler (onStart)
    await FlutterForegroundTask.saveData(key: 'args', value: 'PORT:$port');
    if (googleID.isNotEmpty) {
      await FlutterForegroundTask.saveData(key: 'googleID', value: googleID);
    }
    // Save SD card path and deviceId before starting service so onStart() can read them
    await FlutterForegroundTask.saveData(key: 'sdCardPath', value: sdCardPath);
    await FlutterForegroundTask.saveData(key: 'deviceId', value: deviceId);

    // start service (return Future<bool>)
    await FlutterForegroundTask.startService(
      notificationTitle: 'unCloud starting…',
      notificationText: 'Preparing local server',
      callback: startCallback, // entry point task
    );
  }

  static Future<void> stopService() async {
    await FlutterForegroundTask.stopService();
  }

  // ── Sender sync service ───────────────────────────────────────────────────

  static Future<void> startSyncService() async {
    await FlutterForegroundTask.saveData(
        key: 'service_mode', value: 'sync');
    await FlutterForegroundTask.startService(
      notificationTitle: 'unCloud Sync',
      notificationText: 'Starting sync…',
      callback: startCallback,
    );
  }

  static Future<void> stopSyncService() async {
    await FlutterForegroundTask.stopService();
  }

  static Future<bool> isSyncServiceRunning() async {
    return FlutterForegroundTask.isRunningService;
  }
}
