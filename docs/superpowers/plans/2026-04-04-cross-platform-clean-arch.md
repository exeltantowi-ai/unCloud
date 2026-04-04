# Cross-Platform Clean Architecture Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Restructure the unCloud Flutter codebase into a Clean Architecture layout, introduce a platform abstraction layer (`lib/platform/`) enabling iOS/Windows/Linux stubs, upgrade all packages to latest, and add developer comments to every non-trivial function.

**Architecture:** Platform-specific code (file paths, device ID, background server, storage queries) extracted behind `IPlatformService` interface with Android implementation + stubs. Files reorganized into `domain/`, `data/`, `presentation/`, `platform/`. Zero behavior change on Android.

**Tech Stack:** Flutter/Dart, google_sign_in 7.2.0, flutter_foreground_task 9.2.2, device_info_plus 12.4.0, permission_handler 12.0.1, intl 0.20.2, flutter_lints 6.0.0

**Spec:** `docs/superpowers/specs/2026-04-04-cross-platform-clean-arch-design.md`

---

## PHASE 0 — Backup & Safety Net

### Task 0: Commit, push, and tag current state

**Files:** git only

- [ ] **Step 1: Check status and commit all uncommitted changes**

```bash
cd "c:/Users/exelt/Documents/Project/unCloud"
git add -A
git commit -m "wip: pre-restructure snapshot — all current changes preserved"
```

- [ ] **Step 2: Push all 13+ unpushed commits to GitHub**

```bash
git push origin main
```

Expected: `Branch 'main' set up to track remote branch 'main' from 'origin'`

- [ ] **Step 3: Tag this commit as the restore point**

```bash
git tag v1-android-phase
git push origin v1-android-phase
```

Expected: `* [new tag] v1-android-phase -> v1-android-phase`

**Restore procedure:** If anything goes wrong at any point: `git checkout v1-android-phase`

---

## PHASE 1 — Package Upgrades

### Task 1: Update pubspec.yaml

**Files:**
- Modify: `pubspec.yaml`

- [ ] **Step 1: Update all dependency versions in pubspec.yaml**

Replace the entire `dependencies` and `dev_dependencies` section:

```yaml
dependencies:
  flutter:
    sdk: flutter

  flutter_svg: ^2.0.10+1
  google_sign_in: ^7.2.0
  shared_preferences: ^2.3.0
  device_info_plus: ^12.4.0
  flutter_foreground_task: ^9.2.2
  path_provider: ^2.1.5
  permission_handler: ^12.0.1
  intl: ^0.20.2
  mime: ^2.0.0
  image: ^4.5.4
  file_picker: ^10.0.0
  url_launcher: ^6.3.0
  path: ^1.9.0
  http: ^1.2.0
  dio: ^5.9.0
  flutter_local_notifications: ^18.0.1
  web_socket_channel: ^2.4.0
  multicast_dns: ^0.3.2
  jwt_decoder: ^2.0.1
  disk_space_plus: ^0.2.4
  uuid: ^4.5.1

dev_dependencies:
  flutter_test:
    sdk: flutter
  flutter_lints: ^6.0.0
```

Note: `cupertino_icons` and `open_file` are removed (unused). `uuid` added for non-Android device ID generation.

- [ ] **Step 2: Run pub get**

```bash
flutter pub get
```

Expected: `Resolving dependencies... Got dependencies!`

- [ ] **Step 3: Commit**

```bash
git add pubspec.yaml pubspec.lock
git commit -m "build: upgrade all dependencies to latest versions"
```

---

### Task 2: Update Android build configuration

**Files:**
- Modify: `android/app/build.gradle`
- Modify: `android/build.gradle`

- [ ] **Step 1: Read android/app/build.gradle to find current compileSdkVersion and kotlinVersion**

```bash
cat android/app/build.gradle
```

- [ ] **Step 2: Update compileSdkVersion to 35 in android/app/build.gradle**

Find the line `compileSdkVersion XX` and change to:
```groovy
compileSdkVersion 35
```

Also update `targetSdkVersion` to 35 if present.

- [ ] **Step 3: Read android/build.gradle to find current kotlin_version and AGP version**

```bash
cat android/build.gradle
```

- [ ] **Step 4: Update kotlin_version to 1.9.10 or higher in android/build.gradle**

Find `ext.kotlin_version = '...'` and set:
```groovy
ext.kotlin_version = '1.9.24'
```

- [ ] **Step 5: Verify app still builds (basic check)**

```bash
flutter build apk --debug 2>&1 | tail -20
```

Expected: `Built build/app/outputs/flutter-apk/app-debug.apk`
If Gradle errors appear about version mismatch, read the error and fix the specific version number.

- [ ] **Step 6: Commit**

```bash
git add android/
git commit -m "build: update Android compileSdk to 35, Kotlin to 1.9.24 for latest package compat"
```

---

## PHASE 2 — File Reorganization

### Task 3: Create new directory structure

**Files:**
- Create directories only

- [ ] **Step 1: Create all new directories**

```bash
mkdir -p lib/domain/entities
mkdir -p lib/data/services
mkdir -p lib/presentation/dashboard
mkdir -p lib/presentation/file_manager
mkdir -p lib/presentation/login
mkdir -p lib/platform/android
mkdir -p lib/platform/ios
mkdir -p lib/platform/windows
mkdir -p lib/platform/linux
```

- [ ] **Step 2: Verify structure**

```bash
find lib -type d | sort
```

Expected output includes all 9 new directories.

---

### Task 4: Move domain entities

**Files:**
- Move: `lib/model/*.dart` → `lib/domain/entities/*.dart`

- [ ] **Step 1: Move all model files using git mv (preserves history)**

```bash
git mv lib/model/saved_session.dart lib/domain/entities/saved_session.dart
git mv lib/model/storage_info.dart lib/domain/entities/storage_info.dart
git mv lib/model/dashboard_connection.dart lib/domain/entities/dashboard_connection.dart
git mv lib/model/login.dart lib/domain/entities/login.dart
```

- [ ] **Step 2: Fix self-imports inside each moved file**

In `lib/domain/entities/saved_session.dart`: no internal imports expected (pure data class).

In `lib/domain/entities/storage_info.dart`: no internal imports expected.

Run:
```bash
grep -rn "package:uncloud_app/model/" lib/domain/entities/
```
If any imports found, update them to `package:uncloud_app/domain/entities/`.

- [ ] **Step 3: Remove empty lib/model/ directory**

```bash
rmdir lib/model 2>/dev/null || true
```

- [ ] **Step 4: Commit**

```bash
git add -A
git commit -m "refactor: move model/ → domain/entities/ (no logic change)"
```

---

### Task 5: Move data services

**Files:**
- Move: `lib/services/*.dart` → `lib/data/services/*.dart`

- [ ] **Step 1: Move all service files**

```bash
git mv lib/services/discovery_service.dart lib/data/services/discovery_service.dart
git mv lib/services/saved_session_service.dart lib/data/services/saved_session_service.dart
git mv lib/services/storage_info_service.dart lib/data/services/storage_info_service.dart
git mv lib/services/sync_service.dart lib/data/services/sync_service.dart
```

- [ ] **Step 2: Fix internal imports in moved service files**

In `lib/data/services/storage_info_service.dart`, fix:
```dart
// BEFORE:
import '../model/storage_info.dart';
// AFTER:
import 'package:uncloud_app/domain/entities/storage_info.dart';
```

In `lib/data/services/saved_session_service.dart`, fix:
```dart
// BEFORE:
import '../model/saved_session.dart';  // or however it's imported
// AFTER:
import 'package:uncloud_app/domain/entities/saved_session.dart';
```

In `lib/data/services/sync_service.dart`, fix any model imports:
```dart
// BEFORE (any model import):
import 'package:uncloud_app/model/saved_session.dart';
// AFTER:
import 'package:uncloud_app/domain/entities/saved_session.dart';
```

Run to check:
```bash
grep -rn "package:uncloud_app/model\|../model" lib/data/services/
```
All should be resolved.

- [ ] **Step 3: Remove empty lib/services/ directory**

```bash
rmdir lib/services 2>/dev/null || true
```

- [ ] **Step 4: Commit**

```bash
git add -A
git commit -m "refactor: move services/ → data/services/ (no logic change)"
```

---

### Task 6: Move presentation files

**Files:**
- Move: `lib/dashboard/dashboard.dart` → `lib/presentation/dashboard/dashboard.dart`
- Move: `lib/file_manager/file_manager.dart` → `lib/presentation/file_manager/file_manager.dart`
- Move: `lib/file_manager/file_manager_sub.dart` → `lib/presentation/file_manager/file_manager_sub.dart`
- Move: `lib/login/login.dart` → `lib/presentation/login/login.dart`

- [ ] **Step 1: Move presentation files**

```bash
git mv lib/dashboard/dashboard.dart lib/presentation/dashboard/dashboard.dart
git mv lib/file_manager/file_manager.dart lib/presentation/file_manager/file_manager.dart
git mv lib/file_manager/file_manager_sub.dart lib/presentation/file_manager/file_manager_sub.dart
git mv lib/login/login.dart lib/presentation/login/login.dart
```

- [ ] **Step 2: Remove empty source directories**

```bash
rmdir lib/dashboard lib/file_manager lib/login 2>/dev/null || true
```

- [ ] **Step 3: Commit**

```bash
git add -A
git commit -m "refactor: move presentation files to presentation/ layer (no logic change)"
```

---

### Task 7: Update all imports across the codebase

**Files:**
- Modify: all files that import the moved modules

This task updates every `package:uncloud_app/model/`, `package:uncloud_app/services/`, `package:uncloud_app/dashboard/`, `package:uncloud_app/login/`, `package:uncloud_app/file_manager/` import to its new path.

- [ ] **Step 1: Find all files with stale imports**

```bash
grep -rln "package:uncloud_app/model/\|package:uncloud_app/services/\|package:uncloud_app/dashboard/\|package:uncloud_app/login/\|package:uncloud_app/file_manager/" lib/
```

Note every file returned.

- [ ] **Step 2: Update lib/background/http_server.dart imports**

In `lib/background/http_server.dart`, find and replace all model/service imports:
```dart
// IF present, change any:
import 'package:uncloud_app/model/storage_info.dart';
// TO:
import 'package:uncloud_app/domain/entities/storage_info.dart';

import 'package:uncloud_app/model/saved_session.dart';
// TO:
import 'package:uncloud_app/domain/entities/saved_session.dart';
```

- [ ] **Step 3: Update lib/main.dart imports**

```dart
// BEFORE:
import 'package:uncloud_app/dashboard/dashboard.dart';
import 'package:uncloud_app/login/login.dart';
// AFTER:
import 'package:uncloud_app/presentation/dashboard/dashboard.dart';
import 'package:uncloud_app/presentation/login/login.dart';
```

- [ ] **Step 4: Update lib/presentation/login/login.dart imports**

```dart
// BEFORE:
import 'package:uncloud_app/dashboard/dashboard.dart';
// AFTER:
import 'package:uncloud_app/presentation/dashboard/dashboard.dart';
```

- [ ] **Step 5: Update lib/presentation/dashboard/dashboard.dart imports**

Replace all stale imports:
```dart
// models:
import 'package:uncloud_app/domain/entities/saved_session.dart';
import 'package:uncloud_app/domain/entities/storage_info.dart';
import 'package:uncloud_app/domain/entities/dashboard_connection.dart';

// services:
import 'package:uncloud_app/data/services/discovery_service.dart';
import 'package:uncloud_app/data/services/saved_session_service.dart';
import 'package:uncloud_app/data/services/storage_info_service.dart';
import 'package:uncloud_app/data/services/sync_service.dart';

// file manager navigation:
import 'package:uncloud_app/presentation/file_manager/file_manager.dart';
import 'package:uncloud_app/presentation/file_manager/file_manager_sub.dart';
```

- [ ] **Step 6: Update lib/presentation/file_manager/file_manager.dart imports**

Any reference to model or services:
```dart
import 'package:uncloud_app/domain/entities/...';      // if any
import 'package:uncloud_app/data/services/...';        // if any
import 'package:uncloud_app/presentation/file_manager/file_manager_sub.dart';  // if navigating to sub
```

- [ ] **Step 7: Update lib/presentation/file_manager/file_manager_sub.dart imports**

Same pattern — update any model/services imports.

- [ ] **Step 8: Update lib/helper/helper.dart imports**

Update any model or services imports if present.

- [ ] **Step 9: Update lib/components/session.dart imports**

```bash
grep -n "package:uncloud_app/model/" lib/components/session.dart
```
Fix any found.

- [ ] **Step 10: Verify NO stale imports remain**

```bash
grep -rn "package:uncloud_app/model/\|package:uncloud_app/services/\|package:uncloud_app/dashboard/\|package:uncloud_app/login/\|package:uncloud_app/file_manager/" lib/
```

Expected: zero results.

- [ ] **Step 11: Run flutter analyze to confirm no import errors**

```bash
flutter analyze lib/ 2>&1 | grep -E "error|Error"
```

Expected: zero errors. Fix any that appear before proceeding.

- [ ] **Step 12: Commit**

```bash
git add -A
git commit -m "refactor: update all import paths to new directory structure"
```

---

## PHASE 3 — Platform Abstraction Layer

### Task 8: Create IPlatformService interface

**Files:**
- Create: `lib/platform/i_platform_service.dart`

- [ ] **Step 1: Create the abstract interface**

Write `lib/platform/i_platform_service.dart`:

```dart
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
  /// Android: `/storage/emulated/0/Uncloud`
  /// iOS:     `<Documents>/Uncloud`
  /// Windows: `%USERPROFILE%\Documents\Uncloud`
  /// Linux:   `~/Uncloud`
  ///
  /// The directory is not guaranteed to exist; call [ensureStorageFolders] to create it.
  Future<String> getStorageBasePath();

  /// Returns the absolute path for files downloaded by this device.
  ///
  /// Android: `/storage/emulated/0/Download/Uncloud`
  /// Others:  `<Downloads>/Uncloud`
  Future<String> getDownloadsPath();

  /// Returns the SD card sub-path for unCloud, or null if no SD card present.
  ///
  /// Only meaningful on Android. All other platforms return null.
  Future<String?> getSDCardPath();

  /// Returns a stable identifier unique to this device+app installation.
  ///
  /// Android:      `android.os.Build.ID` (firmware build label — stable per device/firmware)
  /// iOS:          generated UUID persisted in SharedPreferences (TODO: identifierForVendor)
  /// Windows/Linux: generated UUID persisted in SharedPreferences
  ///
  /// Used as the deviceId in UDP discovery broadcasts and saved session keys.
  Future<String> getDeviceId();

  /// Returns a human-readable name for this device.
  ///
  /// Android: `androidInfo.device` (e.g. "OnePlus 9 Pro")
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
  /// [port]     The TCP port the HTTP server will listen on.
  /// [googleID] Google account ID used to verify incoming requests.
  /// [sdCardPath] SD card path for file routing on Android.
  /// [deviceId] This device's unique ID, broadcast in /ping responses.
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
}
```

- [ ] **Step 2: Commit**

```bash
git add lib/platform/i_platform_service.dart
git commit -m "feat(platform): add IPlatformService abstract interface"
```

---

### Task 9: Create AndroidPlatformService

**Files:**
- Create: `lib/platform/android/android_platform_service.dart`

This extracts existing Android-specific code from `helper.dart`, `storage_info_service.dart`, and `dashboard.dart`. The code is moved, not rewritten.

- [ ] **Step 1: Write AndroidPlatformService**

Create `lib/platform/android/android_platform_service.dart`:

```dart
import 'dart:io';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:disk_space_plus/disk_space_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:uncloud_app/background/foreground_helper.dart';
import 'package:uncloud_app/platform/i_platform_service.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

/// Android implementation of [IPlatformService].
///
/// All methods use Android-specific APIs:
/// - Storage paths: /storage/emulated/0 (shared external storage)
/// - Device ID: android.os.Build.ID (firmware build identifier)
/// - Background server: flutter_foreground_task via [ForegroundHelper]
/// - Storage space: DiskSpacePlus package
/// - SD card: path_provider getExternalStorageDirectories
class AndroidPlatformService implements IPlatformService {
  static const _folder = 'unCloud';
  static const _internalBase = '/storage/emulated/0';

  /// Returns `/storage/emulated/0/Uncloud`.
  ///
  /// Android shared external storage is used so files are accessible from
  /// other apps (file managers, media viewers) and remain after app uninstall.
  @override
  Future<String> getStorageBasePath() async => '$_internalBase/$_folder';

  /// Returns `/storage/emulated/0/Download/Uncloud`.
  ///
  /// The standard Downloads folder ensures downloaded files appear in the
  /// device's Downloads app and are accessible to all apps with read permission.
  @override
  Future<String> getDownloadsPath() async => '$_internalBase/Download/$_folder';

  /// Detects and returns the SD card unCloud path, or null if no SD card.
  ///
  /// Uses path_provider's getExternalStorageDirectories which returns
  /// [internal emulated, sd card entries...]. Filters out emulated entries,
  /// then strips the Android/data/<package> suffix to get the SD card root.
  @override
  Future<String?> getSDCardPath() async {
    final base = await _getSDCardBasePath();
    return base != null ? '$base/$_folder' : null;
  }

  /// Returns this device's Android Build ID as the device identifier.
  ///
  /// Uses `androidInfo.id` (android.os.Build.ID), a firmware build label
  /// (e.g. "SP2A.220305.012"). Stable across reboots; resets only on
  /// firmware update. Used as the deviceId in UDP discovery and saved sessions.
  @override
  Future<String> getDeviceId() async {
    final info = await DeviceInfoPlugin().androidInfo;
    return info.id;
  }

  /// Returns the device model name (e.g. "Pixel 6", "SM-G991B").
  ///
  /// Uses androidInfo.device which maps to android.os.Build.DEVICE.
  /// Displayed in the Sending mode device list and saved sessions.
  @override
  Future<String> getDeviceName() async {
    final info = await DeviceInfoPlugin().androidInfo;
    return info.device;
  }

  /// Returns free disk space in GB using DiskSpacePlus.
  ///
  /// [path] is unused on Android — DiskSpacePlus always reports the primary
  /// external storage. Returns null if the query fails.
  @override
  Future<double?> getFreeDiskSpaceGB(String path) async {
    final mb = await DiskSpacePlus().getFreeDiskSpace;
    return mb != null ? mb / 1024 : null;
  }

  /// Returns total disk space in GB using DiskSpacePlus.
  ///
  /// See [getFreeDiskSpaceGB] for platform notes.
  @override
  Future<double?> getTotalDiskSpaceGB(String path) async {
    final mb = await DiskSpacePlus().getTotalDiskSpace;
    return mb != null ? mb / 1024 : null;
  }

  /// Creates the unCloud storage folders if they don't exist.
  ///
  /// Always creates internal storage folder. Also creates the SD card folder
  /// if an SD card is present — failures are swallowed since the SD card
  /// may be read-only or temporarily unavailable.
  @override
  Future<void> ensureStorageFolders() async {
    await Directory('$_internalBase/$_folder').create(recursive: true);
    final sdPath = await _getSDCardBasePath();
    if (sdPath != null) {
      try {
        await Directory('$sdPath/$_folder').create(recursive: true);
      } catch (_) {
        // SD card may be read-only or temporarily unavailable — continue
      }
    }
  }

  /// Requests MANAGE_EXTERNAL_STORAGE (Android 11+) or storage permission (<11).
  ///
  /// MANAGE_EXTERNAL_STORAGE allows reading/writing to /storage/emulated/0
  /// without per-file consent. Falls back to the legacy storage permission
  /// if MANAGE_EXTERNAL_STORAGE is denied (covers Android <11 and some ROMs).
  @override
  Future<bool> requestStoragePermissions() async {
    final manage = await Permission.manageExternalStorage.request();
    if (manage.isGranted) return true;
    final read = await Permission.storage.request();
    return read.isGranted;
  }

  /// Starts the HTTP NAS server via flutter_foreground_task.
  ///
  /// Delegates to [ForegroundHelper.startServerService] which:
  /// 1. Saves all parameters to persistent storage (FlutterForegroundTask.saveData)
  /// 2. Starts a foreground service with a persistent notification
  /// 3. Launches [HttpServerHandler] in a background isolate
  ///
  /// The foreground service keeps the process alive even when the app is backgrounded.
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

  /// Stops the foreground service, killing the HTTP server isolate.
  @override
  Future<void> stopBackgroundServer() async {
    await ForegroundHelper.stopService();
  }

  /// Returns true if the flutter_foreground_task service is currently running.
  ///
  /// Checked on app resume to restore Receiving mode UI if the server survived
  /// an app restart (autoRunOnBoot is enabled in ForegroundHelper.init).
  @override
  Future<bool> isServerRunning() async {
    return FlutterForegroundTask.isRunningService;
  }

  /// Detects SD card root path by filtering path_provider external directories.
  ///
  /// Android's getExternalStorageDirectories returns the internal emulated
  /// storage first, followed by real external (SD card) entries. We filter out
  /// anything containing 'emulated', then strip the Android/data/<package>
  /// app-private suffix to get the actual SD card mount point.
  Future<String?> _getSDCardBasePath() async {
    try {
      final dirs = await getExternalStorageDirectories();
      if (dirs == null || dirs.isEmpty) return null;
      final external = dirs.where((d) => !d.path.contains('emulated')).toList();
      if (external.isEmpty) return null;
      final raw = external.first.path;
      final idx = raw.indexOf('/Android');
      return idx != -1 ? raw.substring(0, idx) : null;
    } catch (_) {
      return null;
    }
  }
}
```

- [ ] **Step 2: Commit**

```bash
git add lib/platform/android/android_platform_service.dart
git commit -m "feat(platform): add AndroidPlatformService with extracted Android-specific code"
```

---

### Task 10: Create platform stubs (iOS, Windows, Linux)

**Files:**
- Create: `lib/platform/ios/ios_platform_service.dart`
- Create: `lib/platform/windows/windows_platform_service.dart`
- Create: `lib/platform/linux/linux_platform_service.dart`

- [ ] **Step 1: Create iOS stub**

Write `lib/platform/ios/ios_platform_service.dart`:

```dart
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'package:uncloud_app/platform/i_platform_service.dart';

/// iOS implementation stub of [IPlatformService].
///
/// Storage paths use the app's Documents directory (iOS sandbox).
/// Background server is not yet implemented (TODO: iOS background modes).
/// Device ID uses a generated UUID persisted in SharedPreferences until
/// identifierForVendor support is added via device_info_plus.
class IOSPlatformService implements IPlatformService {
  static const _folder = 'unCloud';
  static const _uuidKey = '_uncloud_device_uuid';

  @override
  Future<String> getStorageBasePath() async {
    final dir = await getApplicationDocumentsDirectory();
    return '${dir.path}/$_folder';
  }

  @override
  Future<String> getDownloadsPath() async {
    final dir = await getApplicationDocumentsDirectory();
    return '${dir.path}/Downloads/$_folder';
  }

  /// iOS has no SD card; always returns null.
  @override
  Future<String?> getSDCardPath() async => null;

  /// Generates and persists a UUID as the device identifier.
  ///
  /// TODO: Replace with device_info_plus identifierForVendor (IDFV) which is
  /// stable per vendor per device and survives app reinstalls.
  @override
  Future<String> getDeviceId() async {
    final prefs = await SharedPreferences.getInstance();
    var id = prefs.getString(_uuidKey);
    if (id == null) {
      id = const Uuid().v4();
      await prefs.setString(_uuidKey, id);
    }
    return id;
  }

  @override
  Future<String> getDeviceName() async => Platform.localHostname;

  /// iOS does not expose disk space via DiskSpacePlus; returns null.
  /// TODO: Implement using statvfs or a platform channel.
  @override
  Future<double?> getFreeDiskSpaceGB(String path) async => null;

  @override
  Future<double?> getTotalDiskSpaceGB(String path) async => null;

  @override
  Future<void> ensureStorageFolders() async {
    final base = await getStorageBasePath();
    await Directory(base).create(recursive: true);
  }

  /// iOS apps have sandboxed access — no runtime storage permission needed.
  @override
  Future<bool> requestStoragePermissions() async => true;

  /// Background server not yet implemented for iOS.
  /// TODO: Use iOS background modes or a local HTTP server without foreground service.
  @override
  Future<void> startBackgroundServer({
    required int port,
    required String googleID,
    required String sdCardPath,
    required String deviceId,
  }) async {}

  @override
  Future<void> stopBackgroundServer() async {}

  @override
  Future<bool> isServerRunning() async => false;
}
```

- [ ] **Step 2: Create Windows stub**

Write `lib/platform/windows/windows_platform_service.dart`:

```dart
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'package:uncloud_app/platform/i_platform_service.dart';

/// Windows implementation stub of [IPlatformService].
///
/// Storage paths use the user's Documents folder.
/// Background server is not yet implemented (TODO: Windows service or tray app).
class WindowsPlatformService implements IPlatformService {
  static const _folder = 'unCloud';
  static const _uuidKey = '_uncloud_device_uuid';

  @override
  Future<String> getStorageBasePath() async {
    final dir = await getApplicationDocumentsDirectory();
    return '${dir.path}\\$_folder';
  }

  @override
  Future<String> getDownloadsPath() async {
    final home = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'] ?? '';
    return '$home\\Downloads\\$_folder';
  }

  @override
  Future<String?> getSDCardPath() async => null;

  /// Uses a persisted UUID. TODO: Replace with machine GUID from registry.
  @override
  Future<String> getDeviceId() async {
    final prefs = await SharedPreferences.getInstance();
    var id = prefs.getString(_uuidKey);
    if (id == null) {
      id = const Uuid().v4();
      await prefs.setString(_uuidKey, id);
    }
    return id;
  }

  @override
  Future<String> getDeviceName() async => Platform.localHostname;

  @override
  Future<double?> getFreeDiskSpaceGB(String path) async => null;

  @override
  Future<double?> getTotalDiskSpaceGB(String path) async => null;

  @override
  Future<void> ensureStorageFolders() async {
    final base = await getStorageBasePath();
    await Directory(base).create(recursive: true);
  }

  @override
  Future<bool> requestStoragePermissions() async => true;

  @override
  Future<void> startBackgroundServer({
    required int port,
    required String googleID,
    required String sdCardPath,
    required String deviceId,
  }) async {}

  @override
  Future<void> stopBackgroundServer() async {}

  @override
  Future<bool> isServerRunning() async => false;
}
```

- [ ] **Step 3: Create Linux stub**

Write `lib/platform/linux/linux_platform_service.dart`:

```dart
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'package:uncloud_app/platform/i_platform_service.dart';

/// Linux (and macOS fallback) implementation stub of [IPlatformService].
///
/// Storage uses the XDG-compliant app documents directory.
/// Background server not yet implemented (TODO: systemd user service).
class LinuxPlatformService implements IPlatformService {
  static const _folder = 'unCloud';
  static const _uuidKey = '_uncloud_device_uuid';

  @override
  Future<String> getStorageBasePath() async {
    final dir = await getApplicationDocumentsDirectory();
    return '${dir.path}/$_folder';
  }

  @override
  Future<String> getDownloadsPath() async {
    final home = Platform.environment['HOME'] ?? '';
    return '$home/Downloads/$_folder';
  }

  @override
  Future<String?> getSDCardPath() async => null;

  @override
  Future<String> getDeviceId() async {
    final prefs = await SharedPreferences.getInstance();
    var id = prefs.getString(_uuidKey);
    if (id == null) {
      id = const Uuid().v4();
      await prefs.setString(_uuidKey, id);
    }
    return id;
  }

  @override
  Future<String> getDeviceName() async => Platform.localHostname;

  @override
  Future<double?> getFreeDiskSpaceGB(String path) async => null;

  @override
  Future<double?> getTotalDiskSpaceGB(String path) async => null;

  @override
  Future<void> ensureStorageFolders() async {
    final base = await getStorageBasePath();
    await Directory(base).create(recursive: true);
  }

  @override
  Future<bool> requestStoragePermissions() async => true;

  @override
  Future<void> startBackgroundServer({
    required int port,
    required String googleID,
    required String sdCardPath,
    required String deviceId,
  }) async {}

  @override
  Future<void> stopBackgroundServer() async {}

  @override
  Future<bool> isServerRunning() async => false;
}
```

- [ ] **Step 4: Commit**

```bash
git add lib/platform/
git commit -m "feat(platform): add iOS, Windows, Linux stub implementations of IPlatformService"
```

---

### Task 11: Create PlatformServiceFactory

**Files:**
- Create: `lib/platform/platform_service_factory.dart`

- [ ] **Step 1: Write the factory**

```dart
import 'dart:io';
import 'package:uncloud_app/platform/android/android_platform_service.dart';
import 'package:uncloud_app/platform/i_platform_service.dart';
import 'package:uncloud_app/platform/ios/ios_platform_service.dart';
import 'package:uncloud_app/platform/linux/linux_platform_service.dart';
import 'package:uncloud_app/platform/windows/windows_platform_service.dart';

/// Singleton factory that returns the correct [IPlatformService] for the
/// current runtime platform.
///
/// Access via [PlatformServiceFactory.instance]. The instance is created
/// lazily on first access — no explicit initialization needed in main().
///
/// Usage:
/// ```dart
/// final path = await PlatformServiceFactory.instance.getStorageBasePath();
/// ```
class PlatformServiceFactory {
  PlatformServiceFactory._();

  static IPlatformService? _instance;

  /// Returns the singleton [IPlatformService] for the current platform.
  ///
  /// Created once; subsequent calls return the same instance. Thread-safe
  /// in Dart's single-threaded execution model.
  static IPlatformService get instance => _instance ??= _create();

  /// Constructs the platform-appropriate implementation.
  ///
  /// Falls through to [LinuxPlatformService] for any unrecognized platform
  /// (including macOS during development).
  static IPlatformService _create() {
    if (Platform.isAndroid) return AndroidPlatformService();
    if (Platform.isIOS) return IOSPlatformService();
    if (Platform.isWindows) return WindowsPlatformService();
    return LinuxPlatformService();
  }
}
```

- [ ] **Step 2: Commit**

```bash
git add lib/platform/platform_service_factory.dart
git commit -m "feat(platform): add PlatformServiceFactory lazy singleton"
```

---

### Task 12: Modify helper.dart to use IPlatformService

**Files:**
- Modify: `lib/helper/helper.dart`

- [ ] **Step 1: Read current helper.dart to note exact function implementations**

```bash
cat lib/helper/helper.dart
```

- [ ] **Step 2: Remove global uncloudBase and replace platform-specific functions**

Replace the entire helper.dart with the cross-platform version. Key changes:

1. **Remove** `final Directory uncloudBase = Directory('/storage/emulated/0/Uncloud');` (line 17)
2. **Add** `import 'package:uncloud_app/platform/platform_service_factory.dart';`
3. **Add** these two new bridge functions for path resolution (callers of `uncloudBase` in http_server.dart use these):

```dart
/// Returns the unCloud storage base directory for this platform.
///
/// Replaces the old `uncloudBase` global which was hardcoded to
/// `/storage/emulated/0/Uncloud`. Routes through IPlatformService so
/// all platforms get the correct path.
Future<Directory> getUncloudBaseDir() async {
  final path = await PlatformServiceFactory.instance.getStorageBasePath();
  return Directory(path);
}
```

4. **Replace `resolveUnderUncloud`** — change `uncloudBase.path` to `(await PlatformServiceFactory.instance.getStorageBasePath())`:

```dart
Future<File?> resolveUnderUncloud(String inputPath) async {
  final base = await PlatformServiceFactory.instance.getStorageBasePath();
  final uncloudDir = Directory(base);
  final p0 = inputPath.trim();
  if (p0.isEmpty) return null;
  final candidate = p.isAbsolute(p0) ? File(p0) : File(p.join(uncloudDir.path, p0));
  final normalizedBase = p.normalize(uncloudDir.absolute.path);
  final normalizedTarget = p.normalize(candidate.absolute.path);
  if (!normalizedTarget.startsWith(normalizedBase)) return null;
  if (!await candidate.exists()) return null;
  return candidate;
}
```

5. **Replace `resolveUnderUncloudDir`** — same pattern using `getStorageBasePath()`.

6. **Replace `getRootDir`** — remove `Platform.isAndroid` guard, use platform service:

```dart
Future<Directory> getRootDir(String sub) async {
  final base = await PlatformServiceFactory.instance.getStorageBasePath();
  final dir = Directory('$base$sub');
  try {
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  } catch (_) {
    return Directory.systemTemp.createTempSync('uncloud');
  }
}
```

7. **Replace `getRootDirDownload`** — use `getDownloadsPath()`:

```dart
Future<Directory> getRootDirDownload() async {
  final path = await PlatformServiceFactory.instance.getDownloadsPath();
  final dir = Directory(path);
  try {
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  } catch (_) {
    return Directory.systemTemp.createTempSync('uncloud');
  }
}
```

8. **Replace `buildDeviceInfo`** — use platform service:

```dart
Future<Map<String, dynamic>> buildDeviceInfo() async {
  final deviceId = await PlatformServiceFactory.instance.getDeviceId();
  final deviceName = await PlatformServiceFactory.instance.getDeviceName();
  return {
    'deviceId': deviceId,
    'deviceName': deviceName,
    'os': Platform.operatingSystem,
  };
}
```

9. **Replace `ensureStoragePermission`** — use platform service:

```dart
Future<bool> ensureStoragePermission() async {
  return PlatformServiceFactory.instance.requestStoragePermissions();
}
```

- [ ] **Step 3: Remove unused imports from helper.dart**

Remove: `import 'package:device_info_plus/...';`, `import 'package:permission_handler/...';`
These are now only in `android_platform_service.dart`.

- [ ] **Step 4: Run flutter analyze on helper.dart specifically**

```bash
flutter analyze lib/helper/helper.dart
```

Fix any errors.

- [ ] **Step 5: Commit**

```bash
git add lib/helper/helper.dart
git commit -m "refactor(helper): replace platform-specific code with IPlatformService calls"
```

---

### Task 13: Modify storage_info_service.dart to use IPlatformService

**Files:**
- Modify: `lib/data/services/storage_info_service.dart`

- [ ] **Step 1: Replace platform-specific code in storage_info_service.dart**

Changes:
1. **Add** import: `import 'package:uncloud_app/platform/platform_service_factory.dart';`
2. **Remove** `import 'package:disk_space_plus/...';` and `import 'package:path_provider/...';`
3. **Remove** `static const _internalBase = '/storage/emulated/0';`
4. **Replace `queryLocal()`**:

```dart
static Future<List<StorageInfo>> queryLocal() async {
  final result = <StorageInfo>[];
  final basePath = await PlatformServiceFactory.instance.getStorageBasePath();
  final freeGB = await PlatformServiceFactory.instance.getFreeDiskSpaceGB(basePath);
  final totalGB = await PlatformServiceFactory.instance.getTotalDiskSpaceGB(basePath);
  result.add(StorageInfo(
    freeGB: freeGB ?? 0.0,
    totalGB: totalGB ?? 0.0,
    path: basePath,
    isExternal: false,
  ));
  final sdPath = await PlatformServiceFactory.instance.getSDCardPath();
  if (sdPath != null && await Directory(sdPath).exists()) {
    result.add(StorageInfo(
      freeGB: 0.0,
      totalGB: 0.0,
      path: sdPath,
      isExternal: true,
    ));
  }
  return result;
}
```

5. **Replace `ensureFolders()`**:

```dart
static Future<void> ensureFolders() async {
  await PlatformServiceFactory.instance.ensureStorageFolders();
}
```

6. **Replace `getSDCardPath()`**:

```dart
static Future<String?> getSDCardPath() async {
  return PlatformServiceFactory.instance.getSDCardPath();
}
```

7. **Remove `_getSDCardBasePath()`** — now lives in `AndroidPlatformService`.
8. **Keep `parseInternal()` and `parseSD()`** unchanged — these parse /ping JSON responses, platform-agnostic.

- [ ] **Step 2: Fix _internalBase references in parseInternal**

`parseInternal()` currently builds a path using `_internalBase`. Since path now comes from the server's /ping response, pass in the path from context or use an empty string. Update to use the `path` field from JSON if available, or keep the existing fallback.

- [ ] **Step 3: Verify**

```bash
flutter analyze lib/data/services/storage_info_service.dart
```

- [ ] **Step 4: Commit**

```bash
git add lib/data/services/storage_info_service.dart
git commit -m "refactor(storage): replace DiskSpacePlus/path_provider with IPlatformService"
```

---

### Task 14: Modify dashboard.dart to use IPlatformService

**Files:**
- Modify: `lib/presentation/dashboard/dashboard.dart`

- [ ] **Step 1: Add import**

```dart
import 'package:uncloud_app/platform/platform_service_factory.dart';
```

- [ ] **Step 2: Replace getDeviceName() method**

Find the `getDeviceName()` method (which uses `Platform.isAndroid` + `DeviceInfoPlugin`). Replace it to use the platform service:

```dart
/// Loads device identity from the platform layer and stores in [imei] and [deviceName].
///
/// Called in initState(). Sets [imei] (the device's unique ID used for UDP
/// self-filtering and saved session keys) and [deviceName] (displayed in
/// the Receiving mode card). Routes through IPlatformService so the same
/// code works on all platforms.
Future<void> getDeviceName() async {
  final name = await PlatformServiceFactory.instance.getDeviceName();
  final id = await PlatformServiceFactory.instance.getDeviceId();
  if (mounted) {
    setState(() {
      deviceName = name;
      imei = id;
    });
  }
}
```

- [ ] **Step 3: Replace generateLocalConnection() server start calls**

Find where `ForegroundHelper.init()` and `ForegroundHelper.startServerService()` are called. Replace with platform service:

```dart
// BEFORE:
await ForegroundHelper.init();
await ForegroundHelper.startServerService(
  port: port, googleID: googleID, sdCardPath: sdCardPath, deviceId: imei,
);

// AFTER:
await PlatformServiceFactory.instance.startBackgroundServer(
  port: port, googleID: googleID, sdCardPath: sdCardPath, deviceId: imei,
);
```

- [ ] **Step 4: Replace stopService() server stop call**

```dart
// BEFORE:
await FlutterForegroundTask.stopService();

// AFTER:
await PlatformServiceFactory.instance.stopBackgroundServer();
```

- [ ] **Step 5: Replace isRunningService check in bindData()**

```dart
// BEFORE:
final wasServing = FlutterForegroundTask.isRunningService;

// AFTER:
final wasServing = await PlatformServiceFactory.instance.isServerRunning();
```

- [ ] **Step 6: Remove now-unused imports from dashboard.dart**

Remove imports of `flutter_foreground_task`, `device_info_plus` if no longer referenced directly.
Keep `ForegroundHelper` import ONLY if it's still used elsewhere in dashboard.dart.

Run:
```bash
grep -n "ForegroundHelper\|FlutterForegroundTask\|DeviceInfoPlugin\|Platform.isAndroid" lib/presentation/dashboard/dashboard.dart
```
Remove any that are now unused.

- [ ] **Step 7: Verify**

```bash
flutter analyze lib/presentation/dashboard/dashboard.dart
```

- [ ] **Step 8: Commit**

```bash
git add lib/presentation/dashboard/dashboard.dart
git commit -m "refactor(dashboard): replace Android-specific calls with IPlatformService"
```

---

### Task 15: Fix http_server.dart thumbnail path

**Files:**
- Modify: `lib/background/http_server.dart`

- [ ] **Step 1: Read the thumbnail handler to find the hardcoded path (around line 261)**

```bash
sed -n '255,270p' lib/background/http_server.dart
```

- [ ] **Step 2: Add import and fix the path**

Add at top of http_server.dart:
```dart
import 'package:uncloud_app/platform/platform_service_factory.dart';
```

Find the line containing `'/storage/emulated/0/Uncloud/$decoded'` in the thumbnail handler and replace:

```dart
// BEFORE:
final filePath = '/storage/emulated/0/Uncloud/$decoded';

// AFTER:
final basePath = await PlatformServiceFactory.instance.getStorageBasePath();
final filePath = '$basePath/$decoded';
```

**Important:** The disk space queries in `/ping` (DiskSpacePlus calls) stay as-is — they run in a background isolate and cannot use the singleton from the main isolate.

- [ ] **Step 3: Verify**

```bash
flutter analyze lib/background/http_server.dart
```

- [ ] **Step 4: Commit**

```bash
git add lib/background/http_server.dart
git commit -m "fix(server): replace hardcoded Android thumbnail path with platform service"
```

---

### Task 16: Full analyze check after platform layer

- [ ] **Step 1: Run full analyze**

```bash
flutter analyze lib/
```

Expected: zero errors. If warnings appear from flutter_lints v6, note them but don't fix yet (Phase 6).

- [ ] **Step 2: Quick build check**

```bash
flutter build apk --debug 2>&1 | tail -5
```

Expected: `Built build/.../app-debug.apk`

- [ ] **Step 3: Commit if any minor fixes were needed**

```bash
git add -A
git commit -m "fix: resolve any remaining import/analyze issues post platform layer"
```

---

## PHASE 4 — google_sign_in v7 Migration

### Task 17: Migrate login.dart to google_sign_in v7

**Files:**
- Modify: `lib/presentation/login/login.dart`

- [ ] **Step 1: Read current login.dart**

Already read above. Key facts:
- Uses `GoogleSignIn(scopes: ['email', 'profile'])` instance
- Calls `_googleSignIn.disconnect()` and `_googleSignIn.signInSilently()` in initState
- `_signInWithGoogle()` calls `await _googleSignIn.signIn()` → gets `account.id`, `account.displayName`, `account.email`
- Navigates to DashboardScreen on success

- [ ] **Step 2: Rewrite login.dart for v7 API**

Replace the state class with:

```dart
class _LoginScreenState extends State<LoginScreen> {

  @override
  void initState() {
    super.initState();
    // v7: initialize the singleton before any other method.
    // No serverClientId needed — we only use account.id (Google user ID),
    // not an idToken or server auth code.
    GoogleSignIn.instance.initialize();
    // Attempt silent sign-in to restore a previous session without dialog.
    GoogleSignIn.instance.attemptLightweightAuthentication();
  }

  Future<void> _signInWithGoogle(BuildContext context) async {
    try {
      // v7: authenticate() replaces signIn().
      // Returns a GoogleSignInAccount with .id, .displayName, .email.
      final account = await GoogleSignIn.instance.authenticate();
      Preference.setPreferenceLogin(
        account.displayName ?? account.email,
        account.email,
        '',           // no backend JWT — LAN auth uses Google ID directly
        '',
        account.id,   // Google account ID used for LAN auth verification
      );
      if (!context.mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const DashboardScreen()),
      );
    } on GoogleSignInException catch (_) {
      // GoogleSignInException replaces null-return pattern of v6.
      // Covers user cancellation and auth failures.
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Login gagal')),
      );
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Login gagal')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    // ... UI unchanged
  }
}
```

Remove the `final GoogleSignIn _googleSignIn = GoogleSignIn(scopes: ...)` field.

- [ ] **Step 3: Verify**

```bash
flutter analyze lib/presentation/login/login.dart
```

Expected: zero errors.

- [ ] **Step 4: Commit**

```bash
git add lib/presentation/login/login.dart
git commit -m "feat(auth): migrate to google_sign_in v7 API — same user experience, new singleton pattern"
```

---

### Task 18: Full verify after login migration

- [ ] **Step 1: Full analyze**

```bash
flutter analyze lib/
```

Expected: zero errors.

- [ ] **Step 2: Release build to confirm no compile issues**

```bash
flutter build apk --release 2>&1 | tail -10
```

Expected: `Built build/.../app-release.apk`

- [ ] **Step 3: Commit**

```bash
git add -A
git commit -m "build: verify clean compile after google_sign_in v7 migration"
```

---

## PHASE 5 — Developer Comments

### Comment standard (apply in all tasks below)

- **Every non-trivial function:** `/// Purpose (why it exists)`; params; return value; side effects
- **Why, not what** — explain decisions and consequences
- **Service methods** (data/services/): note `// Reads from SharedPreferences (local)` or `// Calls HTTP endpoint: GET /folders`
- **StatefulWidget setState() callers**: note `// UI: updates [fieldName] triggering rebuild of [widget description]`
- **Platform service methods**: document the contract callers rely on
- **Skip**: trivial getters, `fromJson`/`toJson`, field declarations, `build()` method itself

---

### Task 19: Comments — domain/entities/ and data/services/

**Files:**
- Modify: `lib/domain/entities/saved_session.dart`
- Modify: `lib/domain/entities/storage_info.dart`
- Modify: `lib/domain/entities/dashboard_connection.dart`
- Modify: `lib/domain/entities/login.dart`
- Modify: `lib/data/services/discovery_service.dart`
- Modify: `lib/data/services/saved_session_service.dart`
- Modify: `lib/data/services/storage_info_service.dart`
- Modify: `lib/data/services/sync_service.dart`

- [ ] **Step 1: Read each file, add comments to every non-trivial function**

For each file, read it then add comments following the standard above.

Priority comments for services:
- `SavedSessionService.loadAll()` → "Reads all sessions from SharedPreferences (local) under key 'saved_sessions'"
- `SavedSessionService.save()` → "Persists session to SharedPreferences (local). Side effect: overwrites existing entry for same deviceId"
- `DiscoveryService.advertise()` → "Broadcasts UDP packets every 3s on port 50506. Side effect: starts a periodic Timer that must be stopped via stopAdvertising()"
- `DiscoveryService.discover()` → "Opens UDP socket on port 50506. Side effect: fires callback for each incoming packet. Self-packets filtered by deviceId"
- `SyncService.syncDevice()` → "Calls HTTP GET /folders on remote device, diffs against local manifest in SharedPreferences (local), downloads new/modified files"
- `StorageInfoService.queryLocal()` → "Calls IPlatformService for disk space (platform-specific). Returns list of StorageInfo objects — always [internal, optional SD card]"

- [ ] **Step 2: Verify no logic changed**

```bash
flutter analyze lib/domain/ lib/data/
```

- [ ] **Step 3: Commit**

```bash
git add lib/domain/ lib/data/
git commit -m "docs: add developer comments to domain entities and data services"
```

---

### Task 20: Comments — platform/ layer

**Files:**
- Modify: `lib/platform/i_platform_service.dart` (already commented — verify completeness)
- Modify: `lib/platform/android/android_platform_service.dart` (already commented — verify completeness)
- Modify: `lib/platform/ios/ios_platform_service.dart`
- Modify: `lib/platform/windows/windows_platform_service.dart`
- Modify: `lib/platform/linux/linux_platform_service.dart`
- Modify: `lib/platform/platform_service_factory.dart`

- [ ] **Step 1: Review existing comments in i_platform_service.dart and android_platform_service.dart**

These were written with comments in Task 8 and 9. Verify all methods have:
- Purpose line
- Platform-specific behavior documented
- Side effects noted (e.g., startBackgroundServer starts isolate)

- [ ] **Step 2: Add class-level and method comments to stub files**

Each stub method should say:
```dart
/// iOS stub: [description of what real implementation will do].
/// Returns [safe default] until iOS background server support is added.
```

- [ ] **Step 3: Commit**

```bash
git add lib/platform/
git commit -m "docs: verify and complete developer comments on platform layer"
```

---

### Task 21: Comments — presentation/dashboard/dashboard.dart

**Files:**
- Modify: `lib/presentation/dashboard/dashboard.dart`

This is the largest file (~900 LOC). Focus comments on:

- [ ] **Step 1: Read dashboard.dart fully**

```bash
cat lib/presentation/dashboard/dashboard.dart
```

- [ ] **Step 2: Add comments to all state methods**

Key methods to document:

- `initState()` → "Initializes device identity, loads auth state, starts discovery. Side effects: starts UDP listener, starts 5s reconnect timer"
- `bindData()` → "Restores app state after launch. If wasServing=true, sets selectedIndex=0 and restarts HTTP server. UI: rebuilds entire dashboard"
- `loadStorage()` → "Starts UDP discovery listener. Calls HTTP /ping pre-check on each incoming packet to verify same Google account. UI: updates storagedevices list"
- `reconnect()` → "Called every 5s by timer. Pings all known devices and updates online/offline status. UI: updates storagedevices entries triggering badge refresh"
- `generateLocalConnection()` → "Switches to Receiving mode: stops discovery, starts background HTTP server, starts advertising UDP. UI: none (mode already set by caller)"
- `stopService()` → "Stops background server, stops advertising, clears device list. UI: clears storagedevices list, shows snackbar"
- `_showNewDeviceConfirmDialog()` → "Shows dialog to save and connect to a newly discovered device. Side effect: adds device to SavedSessionService (local SharedPreferences)"

- [ ] **Step 3: Add comments to widget builder methods**

For complex widget sections that build the device list cards, storage card, mode tabs.

- [ ] **Step 4: Verify**

```bash
flutter analyze lib/presentation/dashboard/dashboard.dart
```

- [ ] **Step 5: Commit**

```bash
git add lib/presentation/dashboard/dashboard.dart
git commit -m "docs: add developer comments to dashboard.dart state methods"
```

---

### Task 22: Comments — presentation/file_manager/ and presentation/login/

**Files:**
- Modify: `lib/presentation/file_manager/file_manager.dart`
- Modify: `lib/presentation/file_manager/file_manager_sub.dart`
- Modify: `lib/presentation/login/login.dart`

- [ ] **Step 1: Add comments to file_manager.dart key methods**

Focus on:
- `_fetchFolderList()` → "Calls HTTP GET /folders on remote device. UI: replaces _folders list, triggers list rebuild"
- `_pickAndUploadFiles()` → "Opens OS file picker, then streams selected files to remote device. Side effect: POST /upload in 4MB chunks via Dio"
- `_cancelUpload()` → "Sends POST /cancel?sessionId= to abort the in-progress upload. UI: dismisses progress snackbar"
- `uploadFiles()` → "Streams file in readChunkSize (4MB) chunks to avoid buffering entire file in RAM. Uses Dio cancel token for abort support. Side effect: POST /upload on remote device"

- [ ] **Step 2: Apply same comments to file_manager_sub.dart**

file_manager_sub.dart is 94% identical. Apply equivalent comments. Note that it uses `http.MultipartRequest` instead of Dio streaming — document this difference.

- [ ] **Step 3: Add comments to login.dart**

- `initState()` → "Initializes google_sign_in v7 singleton. Attempts lightweight (silent) re-auth to restore previous session without showing dialog"
- `_signInWithGoogle()` → "Triggers Google sign-in dialog via google_sign_in v7. Stores account.id (Google user ID) as the LAN auth identifier. Navigates to DashboardScreen on success"

- [ ] **Step 4: Verify**

```bash
flutter analyze lib/presentation/
```

- [ ] **Step 5: Commit**

```bash
git add lib/presentation/
git commit -m "docs: add developer comments to file manager and login presentation files"
```

---

### Task 23: Comments — background/, helper/, components/

**Files:**
- Modify: `lib/background/http_server.dart`
- Modify: `lib/background/foreground_helper.dart`
- Modify: `lib/background/server_service.dart`
- Modify: `lib/helper/helper.dart`
- Modify: `lib/components/session.dart`
- Modify: `lib/components/shared.dart`
- Modify: `lib/main.dart`

- [ ] **Step 1: Add comments to http_server.dart endpoint handlers**

Focus on:
- `onStart()` → "Called by flutter_foreground_task when isolate starts. Reads port/googleID/sdCardPath/deviceId from persistent storage and starts HttpServer"
- `/ping handler` → "Remote devices call this to verify connectivity and get storage info. Returns deviceId for self-filter, disk stats, sdCardPath for storage routing"
- `/upload handler` → "Receives chunked multipart file. Routes to SD card or internal based on dest param. Tracks sessionId for cancel support"
- `/cancel handler` → "Sets cancellation flag for in-progress upload identified by sessionId. Upload loop checks this flag between chunks"
- `resolveUnderUncloud()` in server context → "Path sandbox check — rejects any path that escapes the unCloud directory via traversal"

- [ ] **Step 2: Add comments to foreground_helper.dart**

- `init()` → "Configures flutter_foreground_task notification and options. Must be called before startServerService(). Android-specific."
- `startServerService()` → "Saves all server params via saveData() BEFORE calling startService() — this order is mandatory because the isolate reads these values in onStart()"

- [ ] **Step 3: Add comments to session.dart (Preference class)**

Each `get*/set*` method: note the SharedPreferences key it reads/writes.

- [ ] **Step 4: Add comments to helper.dart updated functions**

Already partially done in Task 12. Review and complete all remaining functions.

- [ ] **Step 5: Verify**

```bash
flutter analyze lib/
```

- [ ] **Step 6: Commit**

```bash
git add lib/background/ lib/helper/ lib/components/ lib/main.dart
git commit -m "docs: add developer comments to background layer, helper utilities, and session components"
```

---

## PHASE 6 — Final Verification

### Task 24: Fix flutter_lints v6 warnings

- [ ] **Step 1: Run analyze and collect all warnings**

```bash
flutter analyze lib/ 2>&1
```

- [ ] **Step 2: Fix any new lint warnings from flutter_lints v6**

Common new rules in lints v6:
- `use_super_parameters` — use `super.key` in widget constructors instead of manual `key` param
- `prefer_final_locals` — final for local variables not reassigned
- `unnecessary_constructor_name` — `.new` redundant constructors

Fix each category. Do NOT suppress warnings with `// ignore:` unless the suppression is legitimate (e.g., `use_build_context_synchronously` with proper mounted checks already in place).

- [ ] **Step 3: Run analyze again — must be clean**

```bash
flutter analyze lib/
```

Expected: 0 issues found.

- [ ] **Step 4: Commit fixes**

```bash
git add -A
git commit -m "fix: address flutter_lints v6 warnings after lint upgrade"
```

---

### Task 25: Final build and verification

- [ ] **Step 1: Full analyze**

```bash
flutter analyze lib/
```

Expected: `0 issues found`

- [ ] **Step 2: Release APK build**

```bash
flutter build apk --release
```

Expected: `Built build/app/outputs/flutter-apk/app-release.apk`

- [ ] **Step 3: Check APK size is comparable to pre-restructure**

```bash
ls -lh build/app/outputs/flutter-apk/app-release.apk
```

A significant size increase would indicate unexpected dependencies were added.

- [ ] **Step 4: Manual smoke test checklist (on Android device)**

Test each flow:
- [ ] App launches → login screen appears
- [ ] Google sign-in → dashboard loads
- [ ] Switch to Receiving mode → server starts, notification appears
- [ ] Switch to Sending mode → device discovery works (UDP)
- [ ] Discover another device running unCloud → appears in New Devices tab
- [ ] Own device does NOT appear in New Devices tab (self-filter working)
- [ ] Upload file to remote device
- [ ] Download file from remote device
- [ ] Saved sessions persist across app restart
- [ ] Mode switch vice-versa (Receiver → Sender → Receiver) works correctly

- [ ] **Step 5: Update CLAUDE.md**

Update the following sections of `CLAUDE.md`:
- Architecture section: remove "no Clean Architecture yet" — document new structure
- Critical Files table: update all file paths to new locations
- Gotchas: update any path references

- [ ] **Step 6: Final commit**

```bash
git add -A
git commit -m "docs: update CLAUDE.md for new clean architecture structure"
```

- [ ] **Step 7: Push everything**

```bash
git push origin main
```

---

## File Move Summary Reference

| Old path | New path |
|----------|---------|
| `lib/model/saved_session.dart` | `lib/domain/entities/saved_session.dart` |
| `lib/model/storage_info.dart` | `lib/domain/entities/storage_info.dart` |
| `lib/model/dashboard_connection.dart` | `lib/domain/entities/dashboard_connection.dart` |
| `lib/model/login.dart` | `lib/domain/entities/login.dart` |
| `lib/services/discovery_service.dart` | `lib/data/services/discovery_service.dart` |
| `lib/services/saved_session_service.dart` | `lib/data/services/saved_session_service.dart` |
| `lib/services/storage_info_service.dart` | `lib/data/services/storage_info_service.dart` |
| `lib/services/sync_service.dart` | `lib/data/services/sync_service.dart` |
| `lib/dashboard/dashboard.dart` | `lib/presentation/dashboard/dashboard.dart` |
| `lib/file_manager/file_manager.dart` | `lib/presentation/file_manager/file_manager.dart` |
| `lib/file_manager/file_manager_sub.dart` | `lib/presentation/file_manager/file_manager_sub.dart` |
| `lib/login/login.dart` | `lib/presentation/login/login.dart` |

**Not moved:** `lib/background/`, `lib/components/`, `lib/helper/`, `lib/network/`, `lib/main.dart`
**New files:** All of `lib/platform/` (6 new files)
