import 'dart:io';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:disk_space_plus/disk_space_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:uncloud_app/background/foreground_helper.dart';
import 'package:uncloud_app/platform/i_platform_service.dart';

/// Android implementation of [IPlatformService].
///
/// All methods use Android-specific APIs:
/// - Storage paths: /storage/emulated/0 (shared external storage, accessible
///   to file managers and other apps even after app uninstall)
/// - Device ID: android.os.Build.ID (firmware build label, stable per device)
/// - Background server: flutter_foreground_task via [ForegroundHelper]
/// - Storage space: DiskSpacePlus package
/// - SD card detection: path_provider getExternalStorageDirectories
class AndroidPlatformService implements IPlatformService {
  static const _folder = 'unCloud';
  static const _internalBase = '/storage/emulated/0';

  /// Returns `/storage/emulated/0/unCloud`.
  ///
  /// Android shared external storage is used so files are accessible from
  /// other apps (file managers, media viewers) and persist after app uninstall.
  @override
  Future<String> getStorageBasePath() async => '$_internalBase/$_folder';

  /// Returns `/storage/emulated/0/Download/unCloud`.
  ///
  /// Placing downloads in the standard Downloads folder ensures they appear in
  /// the device's Downloads app and are accessible to all apps with read permission.
  @override
  Future<String> getDownloadsPath() async =>
      '$_internalBase/Download/$_folder';

  /// Returns the SD card unCloud path, or null if no SD card is mounted.
  ///
  /// Delegates to [_getSDCardBasePath] which strips the Android/data/<package>
  /// suffix from path_provider's external storage directories.
  @override
  Future<String?> getSDCardPath() async {
    final base = await _getSDCardBasePath();
    return base != null ? '$base/$_folder' : null;
  }

  /// Returns `android.os.Build.ID` — the firmware build label.
  ///
  /// This is stable across reboots and app reinstalls for a given firmware version.
  /// It is used as the deviceId in UDP discovery broadcasts and saved session keys.
  /// Does not require any special permissions (available since API 1).
  @override
  Future<String> getDeviceId() async {
    final info = await DeviceInfoPlugin().androidInfo;
    return info.id;
  }

  /// Returns `androidInfo.model` (e.g. "Samsung Galaxy S21").
  ///
  /// Shown in the dashboard and in discovery broadcasts so users can identify
  /// which device they are connecting to.
  @override
  Future<String> getDeviceName() async {
    final info = await DeviceInfoPlugin().androidInfo;
    return info.model;
  }

  /// Returns free disk space in GB for the given [path] using DiskSpacePlus.
  ///
  /// DiskSpacePlus returns MB; this method converts to GB.
  /// Returns null if the query fails (e.g. path inaccessible).
  @override
  Future<double?> getFreeDiskSpaceGB(String path) async {
    final mb = await DiskSpacePlus().getFreeDiskSpace;
    return mb != null ? mb / 1024 : null;
  }

  /// Returns total disk space in GB for the given [path] using DiskSpacePlus.
  ///
  /// DiskSpacePlus returns MB; this method converts to GB.
  /// Returns null if the query fails.
  @override
  Future<double?> getTotalDiskSpaceGB(String path) async {
    final mb = await DiskSpacePlus().getTotalDiskSpace;
    return mb != null ? mb / 1024 : null;
  }

  /// Creates the unCloud folder on internal storage and on the SD card if present.
  ///
  /// SD card folder creation failures are silently ignored — the card may be
  /// read-only or temporarily unavailable. Switches to Receiving mode call this
  /// to ensure the server has somewhere to write uploaded files.
  @override
  Future<void> ensureStorageFolders() async {
    await Directory('$_internalBase/$_folder').create(recursive: true);
    final sdBase = await _getSDCardBasePath();
    if (sdBase != null) {
      try {
        await Directory('$sdBase/$_folder').create(recursive: true);
      } catch (_) {
        // SD card may be read-only or unavailable — continue silently
      }
    }
  }

  /// Requests MANAGE_EXTERNAL_STORAGE (Android 11+) with a fallback to READ_EXTERNAL_STORAGE.
  ///
  /// Returns true if at least one permission is granted.
  /// MANAGE_EXTERNAL_STORAGE is required to access /storage/emulated/0 on Android 11+.
  /// The fallback covers READ_EXTERNAL_STORAGE for Android 10 and below.
  @override
  Future<bool> requestStoragePermissions() async {
    final manage = await Permission.manageExternalStorage.request();
    if (manage.isGranted) return true;
    final read = await Permission.storage.request();
    return read.isGranted;
  }

  /// Starts the HTTP NAS server as a foreground service via [ForegroundHelper].
  ///
  /// Saves [port], [googleID], [sdCardPath], and [deviceId] to foreground task
  /// data storage BEFORE calling startService — the isolate reads these values
  /// in its onStart() callback. Order is mandatory.
  @override
  Future<void> startBackgroundServer({
    required int port,
    required String googleID,
    required String sdCardPath,
    required String deviceId,
  }) async {
    await ForegroundHelper.init();
    await ForegroundHelper.startServerService(
      port: port,
      googleID: googleID,
      sdCardPath: sdCardPath,
      deviceId: deviceId,
    );
  }

  /// Stops the foreground service and the embedded HTTP server.
  @override
  Future<void> stopBackgroundServer() async {
    await ForegroundHelper.stopService();
  }

  /// Returns true if flutter_foreground_task reports the service as running.
  @override
  Future<bool> isServerRunning() async {
    return await FlutterForegroundTask.isRunningService;
  }

  @override
  Future<void> startSyncService() async {
    await ForegroundHelper.startSyncService();
  }

  @override
  Future<void> stopSyncService() async {
    await ForegroundHelper.stopSyncService();
  }

  @override
  Future<bool> isSyncServiceRunning() async {
    return ForegroundHelper.isSyncServiceRunning();
  }

  /// Detects the SD card root path by filtering path_provider external dirs.
  ///
  /// Android's getExternalStorageDirectories returns app-specific paths under
  /// Android/data/<package>. We strip that suffix to get the SD card root.
  /// Paths containing 'emulated' are internal storage — excluded.
  static Future<String?> _getSDCardBasePath() async {
    try {
      final dirs = await getExternalStorageDirectories();
      if (dirs == null || dirs.isEmpty) return null;
      final external =
          dirs.where((d) => !d.path.contains('emulated')).toList();
      if (external.isEmpty) return null;
      final raw = external.first.path;
      final idx = raw.indexOf('/Android');
      return idx != -1 ? raw.substring(0, idx) : null;
    } catch (_) {
      return null;
    }
  }
}
