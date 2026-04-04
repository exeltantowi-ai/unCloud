# CLAUDE.md — unCloud

Local-first NAS app built in Flutter. One phone/device runs an embedded HTTP server ("Receiving" mode); other devices browse, upload, and download files over LAN ("Sending" mode). No internet needed for file transfer — internet only for Google login and device registry sync via a cloud PostgreSQL backend.

**Current phase: Android.** iOS and Windows support are planned. The transfer protocol (HTTP over LAN) is already platform-agnostic. What needs platform work is the server-side (foreground service, file paths, storage APIs) and the client-side UI (permissions, path resolution).

---

## Cross-Platform Roadmap

| Feature | Android | iOS (planned) | Windows (planned) |
|---------|---------|---------------|-------------------|
| Send files (Sending mode) | ✅ | Possible — HTTP only needed | Possible — HTTP only needed |
| Receive files (server) | ✅ | Needs: background execution alternative to `flutter_foreground_task` | Needs: replace foreground service with Windows service/tray app |
| File paths | ✅ `/storage/emulated/0/Uncloud` | Needs: app sandbox (`getApplicationDocumentsDirectory`) | Needs: `%USERPROFILE%\Uncloud` or `Documents\Uncloud` |
| Storage info | ✅ `DiskSpacePlus` | Needs: iOS equivalent | Needs: Windows equivalent |
| Device identity | ✅ `androidInfo.id` | Needs: `identifierForVendor` (IDFV) | Needs: machine GUID or generated UUID |
| SD card | ✅ | N/A | External drives (future) |
| Google Sign-In | ✅ | ✅ (`google_sign_in` supports iOS) | Needs: web-based OAuth flow |
| UDP discovery | ✅ | ✅ (same `dart:io` UDP) | ✅ (same `dart:io` UDP) |

**Design principle for new code:** Keep platform-specific code isolated behind helper functions (`getStorageBasePath()`, `getDeviceId()`, etc.) so cross-platform support can be added without touching feature logic.

---

## Current Architecture (Android Phase)

**There is no Clean Architecture yet.** Do not look for repositories, use cases, or ViewModels — they don't exist. Everything currently lives directly in `StatefulWidget` state classes:

- HTTP calls are made directly inside widget state methods
- Business logic lives inside `build()` methods and state methods
- Auth state, network state, and UI state are mixed in the same class
- "Model" classes (`LoginModel`, `DashboardConnection`) use static methods that call HTTP — they are not data classes
- **Services** (`SavedSessionService`, `StorageInfoService`, `DiscoveryService`, `SyncService`) are static-method utility classes, not injected dependencies

**Planned migration to Clean Architecture (no timeline yet — do not start without explicit instruction):**

The intended target structure is:
```
lib/
  domain/
    entities/        # SavedSession, StorageInfo, DeviceInfo (pure Dart, no Flutter)
    repositories/    # Abstract interfaces: ISessionRepository, IStorageRepository
    use_cases/       # Business logic: ConnectToDevice, SyncFiles, StartServer
  data/
    repositories/    # Concrete implementations using SharedPreferences, HTTP, etc.
    sources/         # HTTP client, UDP socket, foreground service wrappers
  presentation/
    dashboard/       # DashboardScreen + state management (Riverpod/Bloc TBD)
    file_manager/    # FolderListPage, SubFolderListPage
    login/           # LoginScreen
  services/          # Keep static services as-is during transition
  platform/          # Platform adapters: AndroidStorageAdapter, IOSStorageAdapter, etc.
```

Migration strategy: introduce domain entities and repository interfaces first (no behavior change), then migrate one feature at a time. Do NOT start this refactor without explicit planning session.

When adding features **now**, follow the existing widget-state pattern unless explicitly asked to refactor.

---

## Data Flow (actual)

```
App launch
  → SharedPreferences (Preference class) — read token/email
  → if logged in → DashboardScreen, else → LoginScreen

Login
  → Google Sign-In → idToken
  → POST cloud/v1/login → access_token + refresh_token
  → store in SharedPreferences (plaintext)
  → navigate to DashboardScreen

Dashboard load (bindData + loadStorage)
  → Preference.getToken() + getEmail() + getGoogleID()
  → isExpired(token) → if expired: POST /v1/refresh, else continue
  → if wasServing == true: set selectedIndex=0 immediately, then restart server
  → DiscoveryService.discover() — UDP broadcast listener on port 50506
    → each incoming UDP packet: pre-ping HTTP /ping to verify same Google account
    → skip own device (deviceId == imei)
    → add to storagedevices list with isSaved flag
  → Timer.periodic(5s) → reconnect() — pings all known devices, updates status

Mode switching
  → Receiving File (selectedIndex=0):
      generateLocalConnection() → stop UDP discover → start ForegroundTask HTTP server
      → DiscoveryService.advertise() — UDP broadcast every 3s
      → StorageInfoService.ensureFolders() — create /storage/emulated/0/Uncloud
      → sdCardPath + deviceId saved so server can read in isolate
  → Sending File (selectedIndex=1):
      stopService() → stop advertise → stop ForegroundTask → stopDiscovery() → clear storagedevices
      → loadStorage() → restart UDP discover listener

File browsing (Sending mode)
  → Saved Sessions tab: devices previously connected (deviceId stored in SharedPreferences)
    → online/offline badge based on current storagedevices ping status
    → tap online device → storage picker if SD card present, else go direct
    → tap offline device → snackbar "not on this WiFi"
    → trash icon → SavedSessionService.delete()
  → New Devices tab: devices discovered via UDP not yet in saved sessions
    → tap → _showNewDeviceConfirmDialog() → Save & Connect
  → FolderListPage(deviceIp, devicePort, dest: 'internal'|'sdcard')
  → GET http://device_ip:port/folders → file list
  → tap subfolder → SubFolderListPage (same flow, /folders/sub endpoint)
  → upload: Dio chunked multipart POST /upload?dest=internal|sdcard
    → 4 MB chunks streamed from disk (no RAM buffering)
    → progress SnackBar with ✕ cancel button → POST /cancel?sessionId=
  → download: Dio GET /file → /storage/emulated/0/Download/Uncloud

Server mode (Receiving mode)
  → ForegroundHelper.startServerService(port, googleID, sdCardPath, deviceId)
  → launches HttpServerHandler in background isolate via flutter_foreground_task
  → registers IP+port+IMEI to cloud backend (POST /v1/dashboard)
  → serves all file endpoints until stopped
  → /ping response includes: freeSpace, totalSpace, deviceId, sdCardPath, sdFreeSpace, sdTotalSpace
  → /upload accepts dest=sdcard query param to write to SD card

Auto-sync
  → When a known device comes back online (wasDisconnected → connected):
      SyncService.syncDevice() — fetches /folders, diffs against local manifest,
      downloads new/modified files to /storage/emulated/0/Download/Uncloud
```

---

## Critical Files

| File | What it does |
|------|-------------|
| `lib/background/http_server.dart` | **The NAS server.** All file endpoints: `/ping`, `/folders`, `/folders/sub`, `/upload`, `/file`, `/image`, `/thumbnail`, `/mkdir`, `/cancel`. Runs as a foreground service isolate. `/ping` returns deviceId + SD card fields. `/upload` accepts `dest=sdcard`. |
| `lib/dashboard/dashboard.dart` | App hub. Mode switching (Receiving/Sending), device discovery, 5s ping timer, server start/stop, tabbed Sending UI (Saved Sessions / New Devices), storage card for Receiving mode. ~900 LOC. |
| `lib/components/constant.dart` | All hardcoded config: backend IP `103.94.239.107`, ports 3000/3001, API prefix `/v1`. Change backend here. |
| `lib/components/session.dart` | All reads/writes of JWT tokens and user data via SharedPreferences. Touch this for any auth storage change. |
| `lib/helper/helper.dart` | Core utilities: path sandbox validation, port discovery, local IP detection, file download via Dio, token refresh trigger, file type detection. `buildDeviceInfo()` returns `deviceId` (Android ID). |
| `lib/file_manager/file_manager.dart` | Root folder browser. ~560 LOC. Upload via Dio chunked streaming. Supports `dest` param (internal/sdcard). Cancel upload via `_cancelUpload()`. |
| `lib/file_manager/file_manager_sub.dart` | Subfolder browser. **~94% identical to file_manager.dart.** Still uses old `http.MultipartRequest` for upload — NOT yet upgraded to Dio streaming. |
| `lib/components/shared.dart` | JWT decode helpers + `isExpired()` — call this before any API call to ensure token is fresh. |
| `lib/services/discovery_service.dart` | UDP broadcast for device discovery. `advertise()` = Receiving mode, broadcasts on port 50506 every 3s. `discover()` = Sending mode, listens on port 50506. Both include `deviceId` in payload. |
| `lib/services/saved_session_service.dart` | CRUD for saved device sessions in SharedPreferences (`saved_sessions` key). Keyed by `deviceId` (Android ID). |
| `lib/services/storage_info_service.dart` | Queries local storage (DiskSpacePlus), detects SD card via path_provider, ensures unCloud folders exist, parses storage info from /ping response. Android-specific paths. |
| `lib/services/sync_service.dart` | Auto-sync on reconnect. Fetches remote file list, diffs against local manifest (SharedPreferences), downloads new/modified files. Called from `reconnect()` when a device transitions offline→online. |
| `lib/model/saved_session.dart` | Data class: deviceId, deviceName, lastKnownIP, lastKnownPort, lastConnectedAt, hasSDCard, lastSDFreeSpace, lastInternalFreeSpace. JSON serializable. |
| `lib/model/storage_info.dart` | Data class: freeGB, totalGB, path, isExternal. Computed: usedGB, usedFraction. |
| `lib/background/foreground_helper.dart` | Wraps `flutter_foreground_task`. `startServerService()` accepts port, googleID, sdCardPath, deviceId — all saved via `saveData()` before `startService()`. Android-only. |

---

## Gotchas

**`file_manager.dart` and `file_manager_sub.dart` are near-duplicates (~94%).**
Any bug fix or feature in one almost always needs applying to both. They differ only in API endpoint (`/folders` vs `/folders/sub`) and subfolder path construction. **file_manager.dart** now uses Dio streaming for upload; **file_manager_sub.dart** still uses `http.MultipartRequest`. If you touch upload in file_manager.dart, apply the same to file_manager_sub.dart.

**The HTTP server runs in a background isolate, not the main app.**
`http_server.dart` is launched via `flutter_foreground_task` through `foreground_helper.dart` → `server_service.dart`. You cannot call `HttpServerHandler` methods directly from the UI. `sdCardPath` and `deviceId` are passed via `FlutterForegroundTask.saveData()` before `startService()` — this order is mandatory. This is Android-specific; iOS/Windows will need a different mechanism.

**Token refresh is manual, not middleware.**
`shared.dart:isExpired()` must be called explicitly before sensitive operations. There is no interceptor. If you add new API calls, call `isExpired()` first.

**All file paths are currently hardcoded to Android paths.**
`/storage/emulated/0/Uncloud` is used throughout. For cross-platform work, these must go through a platform adapter. The future home for this is `lib/platform/`. Do not add more hardcoded Android paths — use `StorageInfoService._internalBase` or a new helper.

**Mode switching resets device list.**
`stopService()` clears `storagedevices` and calls `stopDiscovery()`. Switching to Sending mode re-runs `loadStorage()` which re-opens the UDP socket. This is intentional to prevent stale ghost entries.

**Self-device filtering in UDP discovery.**
`DiscoveryService.discover()` listener skips packets where `deviceId == imei` (the phone receiving its own broadcast). This requires `imei` to be populated before `loadStorage()` is called. `getDeviceName()` is called in `initState()` — race condition possible on very slow devices.

**`SyncService` uses `device['imei']` key, but `storagedevices` maps use `deviceId`.**
`SyncService.syncDevice()` reads `device['imei']` for its manifest key, but new devices added via UDP discovery store the field as `deviceId`. Sync will silently no-op on devices added through the new discovery flow. This is a known inconsistency — fix by standardising the key to `deviceId`.

**`PersistentSocketClient` in `network/connection_service.dart` has no call sites.**
Dead code. Do not build on it.

**No error handling on most HTTP calls.**
Empty `catch (_) {}` blocks are common. Known gap, not intentional design.

**Two unused pubspec dependencies:** `open_file` and `cupertino_icons`. Neither is imported under `lib/`.

**`POST /client-info` endpoint in `http_server.dart` has no client call site.** Stub.

**Several Android permissions in `AndroidManifest.xml` have no Dart code:** `BLUETOOTH`, `BLUETOOTH_ADMIN`, `BLUETOOTH_CONNECT`, `BLUETOOTH_SCAN`, `CAMERA`, `RECEIVE_BOOT_COMPLETED`. Planned features or leftovers.

---

## Key Constants

```dart
// lib/components/constant.dart
const ip = '103.94.239.107';  // cloud backend (hardcoded)
const server = '$ip:3000';    // REST API
const webSocket = '$ip:3001'; // WebSocket
const appAPI = '/v1';
```

- Local HTTP server port: random (1024–65535), registered to cloud backend on start
- UDP discovery port: 50506 (hardcoded in `discovery_service.dart`)
- Storage path (Android): `/storage/emulated/0/Uncloud`
- Download path (Android): `/storage/emulated/0/Download/Uncloud`
- SD card path: detected at runtime via `path_provider`, stored in `StorageInfoService`
- Upload chunk size: 4 MB (`readChunkSize` in `file_manager.dart`)
