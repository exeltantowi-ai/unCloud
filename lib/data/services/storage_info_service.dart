import 'package:uncloud_app/domain/entities/storage_info.dart';
import 'package:uncloud_app/platform/platform_service_factory.dart';

class StorageInfoService {
  /// Query this device's local storage via the platform service.
  ///
  /// Always includes an internal storage entry. Includes an SD card entry only
  /// if the platform reports one (Android only). Free/total GB for SD card are
  /// set to 0.0 — real values arrive in /ping responses from the receiving device.
  static Future<List<StorageInfo>> queryLocal() async {
    final svc = PlatformServiceFactory.instance;
    final result = <StorageInfo>[];

    final internalPath = await svc.getStorageBasePath();
    final freeGB = await svc.getFreeDiskSpaceGB(internalPath) ?? 0.0;
    final totalGB = await svc.getTotalDiskSpaceGB(internalPath) ?? 0.0;
    result.add(StorageInfo(
      freeGB: freeGB,
      totalGB: totalGB,
      path: internalPath,
      isExternal: false,
    ));

    final sdPath = await svc.getSDCardPath();
    if (sdPath != null) {
      result.add(StorageInfo(
        freeGB: 0.0, // placeholder; real values come from /ping response
        totalGB: 0.0,
        path: sdPath,
        isExternal: true,
      ));
    }

    return result;
  }

  /// Ensures unCloud folders exist on internal storage and SD card (if present).
  ///
  /// Delegates to the platform service which handles platform-specific folder
  /// creation. Call this when the app switches to Receiving mode.
  static Future<void> ensureFolders() async {
    await PlatformServiceFactory.instance.ensureStorageFolders();
  }

  /// Returns the SD card unCloud path for this device, or null if unavailable.
  ///
  /// Android: detected from external storage directories.
  /// iOS/Windows/Linux: always null.
  static Future<String?> getSDCardPath() async {
    return PlatformServiceFactory.instance.getSDCardPath();
  }

  /// Parse internal StorageInfo from a /ping JSON response (sender side).
  ///
  /// Reads 'freeSpace' and 'totalSpace' fields (in GB) from the remote device's
  /// ping response. Returns null if either field is missing.
  static StorageInfo? parseInternal(Map<String, dynamic> json) {
    final free = (json['freeSpace'] as num?)?.toDouble();
    final total = (json['totalSpace'] as num?)?.toDouble();
    if (free == null || total == null) return null;
    return StorageInfo(
      freeGB: free,
      totalGB: total,
      path: json['basePath'] as String? ?? 'internal',
      isExternal: false,
    );
  }

  /// Parse SD card StorageInfo from a /ping JSON response (sender side).
  ///
  /// Reads 'sdCardPath', 'sdFreeSpace', and 'sdTotalSpace' fields from the
  /// remote device's ping response. Returns null if sdCardPath or sdFreeSpace
  /// is absent (indicating the remote device has no SD card).
  static StorageInfo? parseSD(Map<String, dynamic> json) {
    final sdPath = json['sdCardPath'] as String?;
    final sdFree = (json['sdFreeSpace'] as num?)?.toDouble();
    final sdTotal = (json['sdTotalSpace'] as num?)?.toDouble();
    if (sdPath == null || sdFree == null) return null;
    return StorageInfo(
      freeGB: sdFree,
      totalGB: sdTotal ?? 0.0,
      path: sdPath,
      isExternal: true,
    );
  }
}
