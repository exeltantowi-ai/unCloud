import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'package:uncloud_app/platform/i_platform_service.dart';

/// iOS stub implementation of [IPlatformService].
///
/// File paths use the app sandbox (getApplicationDocumentsDirectory) since iOS
/// does not allow access to a shared external storage location like Android.
///
/// Background server is NOT yet implemented — iOS requires a different mechanism
/// (background fetch / local network extension). All server methods are no-ops.
class IOSPlatformService implements IPlatformService {
  static const _folder = 'unCloud';
  static const _deviceUuidKey = '_device_uuid';

  /// Returns `<Documents>/unCloud` inside the iOS app sandbox.
  @override
  Future<String> getStorageBasePath() async {
    final dir = await getApplicationDocumentsDirectory();
    return '${dir.path}/$_folder';
  }

  /// Returns `<Documents>/Downloads/unCloud` inside the iOS app sandbox.
  @override
  Future<String> getDownloadsPath() async {
    final dir = await getApplicationDocumentsDirectory();
    return '${dir.path}/Downloads/$_folder';
  }

  /// Always returns null — iOS has no SD card slot.
  @override
  Future<String?> getSDCardPath() async => null;

  /// Returns a UUID generated on first run and persisted in SharedPreferences.
  ///
  /// TODO: replace with `identifierForVendor` via device_info_plus for a more
  /// stable identifier that survives app reinstall.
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

  /// Returns the iOS device hostname.
  @override
  Future<String> getDeviceName() async => Platform.localHostname;

  /// Free disk space query is not yet implemented on iOS. Returns null.
  @override
  Future<double?> getFreeDiskSpaceGB(String path) async => null;

  /// Total disk space query is not yet implemented on iOS. Returns null.
  @override
  Future<double?> getTotalDiskSpaceGB(String path) async => null;

  /// Creates the unCloud folder in the app sandbox Documents directory.
  @override
  Future<void> ensureStorageFolders() async {
    final base = await getStorageBasePath();
    await Directory(base).create(recursive: true);
  }

  /// iOS does not require runtime storage permissions for the app sandbox.
  /// Always returns true.
  @override
  Future<bool> requestStoragePermissions() async => true;

  /// Background server is not yet implemented on iOS. No-op.
  ///
  /// TODO: implement using iOS background modes or a local network extension.
  @override
  Future<void> startBackgroundServer({
    required int port,
    required String googleID,
    required String sdCardPath,
    required String deviceId,
  }) async {}

  /// No-op — background server is not running on iOS.
  @override
  Future<void> stopBackgroundServer() async {}

  /// Always returns false — background server is not implemented on iOS.
  @override
  Future<bool> isServerRunning() async => false;

  @override
  Future<void> startSyncService() async {}
  @override
  Future<void> stopSyncService() async {}
  @override
  Future<bool> isSyncServiceRunning() async => false;
}
