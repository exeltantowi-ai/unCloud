import 'dart:io';
import 'package:disk_space_plus/disk_space_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uncloud_app/domain/entities/storage_info.dart';

class StorageInfoService {
  static const _folder = 'unCloud';
  static const _internalBase = '/storage/emulated/0';

  /// Query this device's local storage. Always includes internal.
  /// Includes SD card entry only if external storage is detected.
  static Future<List<StorageInfo>> queryLocal() async {
    final result = <StorageInfo>[];

    // Internal storage (DiskSpacePlus returns MB)
    final freeMB = await DiskSpacePlus().getFreeDiskSpace ?? 0.0;
    final totalMB = await DiskSpacePlus().getTotalDiskSpace ?? 0.0;
    result.add(StorageInfo(
      freeGB: freeMB / 1024,
      totalGB: totalMB / 1024,
      path: '$_internalBase/$_folder',
      isExternal: false,
    ));

    // SD card — detect via path_provider external dirs
    final sdPath = await _getSDCardBasePath();
    if (sdPath != null) {
      final sdDir = Directory(sdPath);
      if (await sdDir.exists()) {
        result.add(StorageInfo(
          freeGB: 0.0, // placeholder; real values come from /ping response
          totalGB: 0.0,
          path: '$sdPath/$_folder',
          isExternal: true,
        ));
      }
    }

    return result;
  }

  /// Ensures unCloud folder exists on internal AND SD card (if present).
  /// Call this when the app switches to Receiving mode.
  static Future<void> ensureFolders() async {
    await Directory('$_internalBase/$_folder').create(recursive: true);
    final sdPath = await _getSDCardBasePath();
    if (sdPath != null) {
      try {
        await Directory('$sdPath/$_folder').create(recursive: true);
      } catch (_) {
        // SD card may be read-only or unavailable — continue silently
      }
    }
  }

  /// Returns the SD card unCloud path, or null if no SD card.
  static Future<String?> getSDCardPath() async {
    final base = await _getSDCardBasePath();
    return base != null ? '$base/$_folder' : null;
  }

  /// Parse internal StorageInfo from a /ping JSON response (sender side).
  static StorageInfo? parseInternal(Map<String, dynamic> json) {
    final free = (json['freeSpace'] as num?)?.toDouble();
    final total = (json['totalSpace'] as num?)?.toDouble();
    if (free == null || total == null) return null;
    return StorageInfo(
      freeGB: free,
      totalGB: total,
      path: '$_internalBase/$_folder',
      isExternal: false,
    );
  }

  /// Parse SD card StorageInfo from a /ping JSON response (sender side).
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

  /// Detect the SD card root path (excludes emulated internal storage).
  static Future<String?> _getSDCardBasePath() async {
    try {
      final dirs = await getExternalStorageDirectories();
      if (dirs == null || dirs.isEmpty) return null;
      // Android returns internal emulated first, then real SD card entries.
      final external =
          dirs.where((d) => !d.path.contains('emulated')).toList();
      if (external.isEmpty) return null;
      // Strip the Android/data/<package> suffix to get SD card root.
      final raw = external.first.path;
      final idx = raw.indexOf('/Android');
      return idx != -1 ? raw.substring(0, idx) : null;
    } catch (_) {
      return null;
    }
  }
}
