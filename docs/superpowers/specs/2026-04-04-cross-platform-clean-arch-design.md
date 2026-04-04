# Cross-Platform Clean Architecture — Design Spec

**Date:** 2026-04-04
**Status:** Approved by user

---

## Problem

The unCloud Flutter app runs on Android only due to:
1. Hardcoded Android file paths (`/storage/emulated/0/Uncloud`) scattered across 5+ files
2. `flutter_foreground_task` — background server launcher (Android/iOS only, no Windows/Linux)
3. `device_info_plus` used only for `androidInfo.id` — no fallback for other platforms
4. `DiskSpacePlus` storage queries — no Windows/Linux equivalent
5. `Platform.isAndroid` guards that fall through to `'Unsupported platform'`

The app also has no structural separation between domain logic, data access, presentation, and platform-specific code. All concerns are mixed in large `StatefulWidget` state classes.

---

## Goals

1. **Cross-platform shape:** Introduce a `lib/platform/` abstraction layer so platform-specific code is isolated. iOS, Windows, Linux stub implementations compile and run; actual platform support (iOS background server, Windows service) is separate future work.
2. **Clean Architecture layout:** Reorganize files into `domain/`, `data/`, `presentation/`, `platform/` directories.
3. **Latest packages:** Upgrade all dependencies to current latest versions.
4. **Developer documentation:** Add inline comments to all non-trivial functions explaining purpose, parameters, return values, side effects, and business rules.
5. **Zero behavior change:** Every existing flow, UI interaction, bug fix, and data format is preserved exactly.

---

## Non-Goals

- iOS background server (flutter_foreground_task replacement for iOS) — stub only
- Windows service / system tray — stub only
- Repository pattern / Use Cases / Dependency Injection — separate future migration
- State management refactor (Riverpod/BLoC) — separate future migration
- Any change to upload/download flows, UDP discovery, mode switching, auth flow behavior

---

## Architecture

### New folder layout

```
lib/
  domain/
    entities/               ← pure Dart data classes, no Flutter imports
      saved_session.dart    (moved from lib/model/)
      storage_info.dart     (moved from lib/model/)
      dashboard_connection.dart (moved from lib/model/)
      login.dart            (moved from lib/model/)

  data/
    services/               ← static-method service classes (data access)
      discovery_service.dart      (moved from lib/services/)
      saved_session_service.dart  (moved from lib/services/)
      storage_info_service.dart   (moved from lib/services/, modified)
      sync_service.dart           (moved from lib/services/)

  presentation/             ← StatefulWidget screens and state
    dashboard/
      dashboard.dart        (moved from lib/dashboard/, modified)
    file_manager/
      file_manager.dart     (moved from lib/file_manager/)
      file_manager_sub.dart (moved from lib/file_manager/)
    login/
      login.dart            (moved from lib/login/, modified for google_sign_in v7)

  platform/                 ← NEW: platform abstraction layer
    i_platform_service.dart           abstract interface
    platform_service_factory.dart     runtime factory (Platform.isAndroid → AndroidPlatformService)
    android/
      android_platform_service.dart   real implementation (code extracted from helper.dart etc.)
    ios/
      ios_platform_service.dart       stub (path_provider, hostname, UUID)
    windows/
      windows_platform_service.dart   stub
    linux/
      linux_platform_service.dart     stub

  background/               ← NOT MOVED (isolate entry points must stay here)
    http_server.dart        ← one line modified (thumbnail path fix)
    server_service.dart     ← untouched
    foreground_helper.dart  ← untouched (wrapped by AndroidPlatformService, not replaced)

  components/               ← UNTOUCHED (imported by too many files to move safely)
    constant.dart
    session.dart
    shared.dart

  helper/                   ← MODIFIED (not moved): remove platform-specific code, route through IPlatformService
    helper.dart
    message.dart

  network/                  ← UNTOUCHED (dead code)
    connection_service.dart

  main.dart                 ← UNTOUCHED (PlatformServiceFactory is lazy; no init call needed)
```

**Why `background/` is untouched:** `server_service.dart` contains `startCallback`, the isolate entry point registered with `flutter_foreground_task`. The package identifies it by the Dart VM entry point annotation `@pragma('vm:entry-point')`. Moving the file would not break registration (the annotation is package-relative), but touching these files introduces risk with zero reward — the isolate boundary is a correctness invariant.

**Why `components/` is untouched:** `session.dart`, `constant.dart`, `shared.dart` are imported by almost every file in the app. Moving them would change many more import lines than needed. Their current location is semantically fine ("shared components").

---

## Platform Abstraction Interface

### `IPlatformService` contract

```dart
abstract class IPlatformService {
  /// Returns the absolute path to the unCloud storage directory on this platform.
  /// Android: /storage/emulated/0/Uncloud
  /// iOS: <Documents>/Uncloud
  /// Windows: %USERPROFILE%\Documents\Uncloud
  /// Linux: ~/Uncloud
  Future<String> getStorageBasePath();

  /// Returns the absolute path for downloaded files on this platform.
  /// Android: /storage/emulated/0/Download/Uncloud
  /// iOS/Windows/Linux: <Downloads>/Uncloud
  Future<String> getDownloadsPath();

  /// Returns the SD card root path, or null if not available.
  /// Only meaningful on Android. All other platforms return null.
  Future<String?> getSDCardPath();

  /// Returns a stable unique identifier for this device+app installation.
  /// Android: android.os.Build.ID (stable build identifier)
  /// iOS: TODO — identifierForVendor
  /// Windows/Linux: generated UUID persisted in SharedPreferences
  Future<String> getDeviceId();

  /// Returns a human-readable name for this device.
  /// Android: androidInfo.device (e.g., "Moto G")
  /// iOS: iosInfo.name
  /// Windows/Linux: Platform.localHostname
  Future<String> getDeviceName();

  /// Free disk space in GB for the given path. Returns null if unavailable.
  Future<double?> getFreeDiskSpaceGB(String path);

  /// Total disk space in GB for the given path. Returns null if unavailable.
  Future<double?> getTotalDiskSpaceGB(String path);

  /// Requests necessary storage permissions. Returns true if granted.
  /// Android: requests MANAGE_EXTERNAL_STORAGE and storage.
  /// All other platforms: returns true immediately (no permissions needed).
  Future<bool> requestStoragePermissions();

  /// Starts the HTTP server as a background service.
  /// Android: delegates to ForegroundHelper (flutter_foreground_task).
  /// iOS/Windows/Linux: stub — not yet implemented.
  Future<void> startBackgroundServer({
    required int port,
    required String googleID,
    required String sdCardPath,
    required String deviceId,
  });

  /// Stops the background HTTP server.
  Future<void> stopBackgroundServer();

  /// Returns true if the background HTTP server is currently running.
  Future<bool> isServerRunning();
}
```

### Factory

```dart
class PlatformServiceFactory {
  static IPlatformService? _instance;
  static IPlatformService get instance => _instance ??= _create();

  static IPlatformService _create() {
    if (Platform.isAndroid) return AndroidPlatformService();
    if (Platform.isIOS) return IOSPlatformService();
    if (Platform.isWindows) return WindowsPlatformService();
    return LinuxPlatformService(); // also covers macOS
  }
}
```

Called lazily on first access. No explicit initialization needed in `main.dart`.

---

## Files Modified (not just moved)

### `lib/helper/helper.dart` — route platform calls through IPlatformService

- **Remove** global `final Directory uncloudBase = Directory('/storage/emulated/0/Uncloud')` (line 17) — callers now call `PlatformServiceFactory.instance.getStorageBasePath()`
- `buildDeviceInfo()` → `PlatformServiceFactory.instance.getDeviceId()` + `getDeviceName()`
- `getRootDir()` → `PlatformServiceFactory.instance.getStorageBasePath()`
- `downloadFile()` download path → `PlatformServiceFactory.instance.getDownloadsPath()`
- `ensureStoragePermission()` → `PlatformServiceFactory.instance.requestStoragePermissions()`
- All `Platform.isAndroid` guards removed from these functions

### `lib/data/services/storage_info_service.dart` — route through IPlatformService

- `queryLocal()`: DiskSpacePlus calls → `PlatformServiceFactory.instance.getFreeDiskSpaceGB()` + `getTotalDiskSpaceGB()`
- `ensureFolders()`: hardcoded path → `PlatformServiceFactory.instance.getStorageBasePath()`
- `getSDCardPath()`: SD card detection logic → `PlatformServiceFactory.instance.getSDCardPath()` (Android impl does the actual detection)
- `_internalBase` static field removed — replaced by platform service call

### `lib/presentation/dashboard/dashboard.dart` — route server lifecycle through IPlatformService

- `getDeviceName()` method: removes `Platform.isAndroid` guard + `androidInfo` call → `PlatformServiceFactory.instance.getDeviceId()` + `getDeviceName()`
- `generateLocalConnection()`: `ForegroundHelper.init()` + `ForegroundHelper.startServerService()` → `PlatformServiceFactory.instance.startBackgroundServer()`
- `stopService()`: `FlutterForegroundTask.stopService()` → `PlatformServiceFactory.instance.stopBackgroundServer()`
- `bindData()` server-running check: `FlutterForegroundTask.isRunningService` → `PlatformServiceFactory.instance.isServerRunning()`

### `lib/presentation/login/login.dart` — google_sign_in v7 migration

**Before (v6):**
```dart
final GoogleSignIn _googleSignIn = GoogleSignIn(scopes: ['email']);

Future<void> _handleSignIn() async {
  final user = await _googleSignIn.signIn();
  final auth = await user!.authentication;
  final idToken = auth.idToken;
  // POST to backend with idToken...
}
```

**After (v7):**
```dart
// initialize once in initState — no serverClientId needed
// (we only use idToken, not server auth code; google-services.json supplies the OAuth config on Android)
@override
void initState() {
  super.initState();
  GoogleSignIn.instance.initialize();
}

Future<void> _handleSignIn() async {
  try {
    final user = await GoogleSignIn.instance.authenticate();
    final idToken = user.authentication.idToken;
    // POST to backend with idToken — unchanged
  } on GoogleSignInException catch (e) {
    // GoogleSignInException replaces the null-return pattern of v6;
    // existing empty catch(_){} blocks absorb cancellation and errors
  }
}
```

User experience: identical. Google sign-in dialog still appears. The backend call is unchanged.

### `lib/background/http_server.dart` — one path fix

Line 261, `/thumbnail` fallback: replace hardcoded `'/storage/emulated/0/Uncloud/$decoded'` with `'${await PlatformServiceFactory.instance.getStorageBasePath()}/$decoded'`.

**Note:** Disk space queries in `/ping` (lines 135–136) stay as direct `DiskSpacePlus` calls — the server isolate cannot use the `PlatformServiceFactory` singleton (it runs in a separate Dart isolate with its own memory space). This is safe on Android; other platforms don't run this server yet.

---

## Package Upgrade Summary

| Package | From | To | Migration work |
|---------|------|-----|---------------|
| `flutter_foreground_task` | 8.17.0 | 9.2.2 | Kotlin 1.9.10+ in `android/build.gradle`, Gradle 8.6.0+ — no Dart code changes |
| `google_sign_in` | 6.3.0 | 7.2.0 | `login.dart` rewritten (see above) |
| `device_info_plus` | 9.1.2 | 12.4.0 | No Dart changes — `androidInfo.id` still exists |
| `permission_handler` | 11.4.0 | 12.0.1 | `compileSdkVersion 35` in `android/app/build.gradle` — no Dart changes |
| `intl` | 0.19.0 | 0.20.2 | No changes |
| `flutter_lints` | 2.0.3 | 6.0.0 | Fix new lint warnings |

---

## Developer Comments Standard

Applied to **all non-trivial functions** across all files. Rules:

1. **Every function gets:** purpose (why it exists), parameters, return value, side effects
2. **Why, not what** — explain decisions and consequences, not syntax
3. **No obvious comments** — skip trivial getters, `fromJson`/`toJson`, auto-generated code
4. **Complex algorithm blocks** — inline comment explaining the logic
5. **Service methods** (data/services/) — note whether hitting local storage (SharedPreferences) or remote (HTTP endpoint)
6. **State methods** (StatefulWidget) that call `setState()` — note which UI state changes
7. **Platform service methods** — document the business contract (what callers can rely on)

---

## Rollback Plan

Before any code changes:
```bash
git add -A
git commit -m "wip: pre-restructure snapshot"
git push origin main
git tag v1-android-phase
git push origin v1-android-phase
```

To restore: `git checkout v1-android-phase`

---

## Verification

1. `flutter analyze lib/` — zero errors after each phase
2. `flutter build apk --release` — must succeed, APK size similar to before
3. Manual smoke test on Android:
   - Login with Google → dashboard loads
   - Switch to Receiving mode → server starts, notification appears
   - Switch to Sending mode → device discovery works
   - Browse files on receiving device, upload a file
   - Download a file from receiving device
   - Mode switch back to Receiving → server restarts correctly
4. Saved sessions persist across app restart
