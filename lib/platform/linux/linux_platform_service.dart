import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'package:uncloud_app/platform/i_platform_service.dart';

/// Linux (and macOS) stub implementation of [IPlatformService].
///
/// Storage paths use $HOME or the app documents directory as a fallback.
/// Background server is NOT yet implemented on Linux/macOS.
class LinuxPlatformService implements IPlatformService {
  static const _folder = 'unCloud';
  static const _deviceUuidKey = '_device_uuid';

  /// Returns `$HOME/unCloud`, or the app documents dir as fallback.
  @override
  Future<String> getStorageBasePath() async {
    final home = Platform.environment['HOME'];
    if (home != null) return '$home/$_folder';
    final dir = await getApplicationDocumentsDirectory();
    return '${dir.path}/$_folder';
  }

  /// Returns `$HOME/Downloads/unCloud`, or app documents fallback.
  @override
  Future<String> getDownloadsPath() async {
    final home = Platform.environment['HOME'];
    if (home != null) return '$home/Downloads/$_folder';
    final dir = await getApplicationDocumentsDirectory();
    return '${dir.path}/Downloads/$_folder';
  }

  /// Always returns null — no SD card concept on Linux/macOS in this context.
  @override
  Future<String?> getSDCardPath() async => null;

  /// Returns a UUID generated on first run and persisted in SharedPreferences.
  ///
  /// Provides a stable device identity across app restarts on Linux/macOS.
  @override
  Future<String> getDeviceId() async {
    final prefs = await SharedPreferences.getInstance();
    String? id = prefs.getString(_deviceUuidKey);
    if (id == null) {
      id = const Uuid().v4();
      await prefs.setString(_deviceUuidKey, id);
    }
    return id;
  }

  /// Returns the machine hostname.
  @override
  Future<String> getDeviceName() async => Platform.localHostname;

  /// Free disk space query is not yet implemented on Linux/macOS. Returns null.
  @override
  Future<double?> getFreeDiskSpaceGB(String path) async => null;

  /// Total disk space query is not yet implemented on Linux/macOS. Returns null.
  @override
  Future<double?> getTotalDiskSpaceGB(String path) async => null;

  /// Creates the unCloud folder under $HOME.
  @override
  Future<void> ensureStorageFolders() async {
    final base = await getStorageBasePath();
    await Directory(base).create(recursive: true);
  }

  /// Linux/macOS does not require runtime storage permissions. Always returns true.
  @override
  Future<bool> requestStoragePermissions() async => true;

  /// Background server is not yet implemented on Linux/macOS. No-op.
  @override
  Future<void> startBackgroundServer({
    required int port,
    required String googleID,
    required String sdCardPath,
    required String deviceId,
  }) async {}

  /// No-op — background server is not running on Linux/macOS.
  @override
  Future<void> stopBackgroundServer() async {}

  /// Always returns false — background server is not implemented on Linux/macOS.
  @override
  Future<bool> isServerRunning() async => false;

  @override
  Future<void> startSyncService() async {}
  @override
  Future<void> stopSyncService() async {}
  @override
  Future<bool> isSyncServiceRunning() async => false;
}
