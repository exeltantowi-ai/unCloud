/// Abstract interface for all platform-specific capabilities in unCloud.
///
/// Implementations exist for each target platform. Callers import only this
/// interface and obtain the implementation via [PlatformServiceFactory].
///
/// Platforms that do not yet fully implement a method (e.g. background server
/// on iOS) return safe no-op or null values — they do not throw.
abstract class IPlatformService {
  /// Returns the absolute path to the unCloud storage root on this platform.
  ///
  /// Android: `/storage/emulated/0/unCloud`
  /// iOS:     `<Documents>/unCloud`
  /// Windows: `%USERPROFILE%\Documents\unCloud`
  /// Linux:   `~/unCloud`
  ///
  /// The directory is not guaranteed to exist; call [ensureStorageFolders] to create it.
  Future<String> getStorageBasePath();

  /// Returns the absolute path for files downloaded by this device.
  ///
  /// Android: `/storage/emulated/0/Download/unCloud`
  /// Others:  `<Documents>/Downloads/unCloud`
  Future<String> getDownloadsPath();

  /// Returns the SD card unCloud path, or null if no SD card is present.
  ///
  /// Only meaningful on Android. All other platforms return null.
  Future<String?> getSDCardPath();

  /// Returns a stable identifier unique to this device+app installation.
  ///
  /// Android:       `android.os.Build.ID` (firmware build label — stable per device/firmware)
  /// iOS:           generated UUID persisted in SharedPreferences (TODO: identifierForVendor)
  /// Windows/Linux: generated UUID persisted in SharedPreferences
  ///
  /// Used as the deviceId in UDP discovery broadcasts and saved session keys.
  Future<String> getDeviceId();

  /// Returns a human-readable name for this device.
  ///
  /// Android: `androidInfo.model` (e.g. "Samsung Galaxy S21")
  /// iOS:     `iosInfo.name`
  /// Others:  `Platform.localHostname`
  Future<String> getDeviceName();

  /// Free disk space in GB at [path]. Returns null if unavailable on this platform.
  Future<double?> getFreeDiskSpaceGB(String path);

  /// Total disk space in GB at [path]. Returns null if unavailable on this platform.
  Future<double?> getTotalDiskSpaceGB(String path);

  /// Ensures the unCloud storage folders exist (creates them if absent).
  ///
  /// Includes internal storage and, on Android, the SD card path if present.
  /// Call this when switching to Receiving mode.
  Future<void> ensureStorageFolders();

  /// Requests runtime storage permissions required on this platform.
  ///
  /// Android: requests `MANAGE_EXTERNAL_STORAGE` and `storage`.
  /// Others:  returns true immediately (OS handles access via sandboxing).
  Future<bool> requestStoragePermissions();

  /// Starts the HTTP NAS server as a background service.
  ///
  /// Android: delegates to [ForegroundHelper] via flutter_foreground_task.
  /// iOS/Windows/Linux: stub — no-op. Background server not yet implemented.
  ///
  /// [port]       The TCP port the HTTP server will listen on.
  /// [googleID]   Google account ID used to verify incoming requests.
  /// [sdCardPath] SD card path for file routing on Android.
  /// [deviceId]   This device's unique ID, broadcast in /ping responses.
  Future<void> startBackgroundServer({
    required int port,
    required String googleID,
    required String sdCardPath,
    required String deviceId,
  });

  /// Stops the background HTTP server if running.
  Future<void> stopBackgroundServer();

  /// Returns true if the background HTTP server is currently active.
  Future<bool> isServerRunning();

  /// Starts the Sender background sync foreground service.
  ///
  /// Android: uses flutter_foreground_task in 'sync' mode.
  /// iOS/Windows/Linux: stub — no-op.
  Future<void> startSyncService();

  /// Stops the Sender background sync service if running.
  Future<void> stopSyncService();

  /// Returns true if the background sync service is currently active.
  Future<bool> isSyncServiceRunning();
}
