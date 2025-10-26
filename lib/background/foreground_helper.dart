// lib/background/foreground_helper.dart
import 'package:flutter/foundation.dart';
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

  static Future<void> startServerService({required int port}) async {
    // simpan argumen agar bisa diambil di handler (onStart)
    await FlutterForegroundTask.saveData(key: 'args', value: 'PORT:$port');

    // start service (return Future<bool>)
    await FlutterForegroundTask.startService(
      notificationTitle: 'unCloud starting…',
      notificationText: 'Preparing local server',
      callback: startCallback, // entry point task
    );
  }

  static Future<void> stopService() async {
    final stopped = await FlutterForegroundTask.stopService();
    // ignore: unrelated_type_equality_checks
    if (stopped == true) {
      debugPrint('🛑 Foreground service stopped');
    }
  }
}
