# CLAUDE.md — unCloud

Local-first NAS app built in Flutter. One phone/device runs an embedded HTTP server ("Receiving" mode); other devices browse, upload, and download files over LAN ("Sending" mode). No internet needed for file transfer — internet is used only for Google login.

**Current phase: Android.** iOS and Windows support are planned. The transfer protocol (HTTP over LAN) is already platform-agnostic.

---

## Architecture (Clean Architecture — completed refactor)

The codebase was migrated to Clean Architecture. The structure is:

```
lib/
  background/          # Android foreground service: ForegroundHelper, HttpServerHandler, ServerService,
                       # _DispatchHandler (server_service.dart), SenderSyncHandler (sender_sync_handler.dart)
  components/          # Shared constants, helpers, session storage (Preference/SharedPreferences wrappers)
  data/
    services/          # DiscoveryService, StorageInfoService, SyncService (legacy pull-based),
                       # SavedSessionService, SenderSyncService, SyncRegistrationService
  domain/
    entities/          # DashboardConnection (dead code), LoginModel (partially dead), SavedSession,
                       # StorageInfo, SyncRegistration (new), SyncStatus enum (new)
  helper/              # Utilities: path validation, port discovery, local IP, file download (Dio), device info
  platform/            # Platform abstraction layer (see below)
  presentation/
    dashboard/         # DashboardScreen (~1100 LOC): mode switching, device discovery, 5s ping timer, server start/stop, sync badges
    file_manager/      # FolderListPage (file_manager.dart), SubFolderListPage (file_manager_sub.dart),
                       # SyncFolderPage + ReceiverFolderViewPage (sync_folder_page.dart)
    login/             # LoginScreen (Google Sign-In v7)
```

---

## Platform Abstraction Layer

`lib/platform/` contains the platform adapter system:

| File | Purpose |
|------|---------|
| `i_platform_service.dart` | Abstract interface `IPlatformService` — `startBackgroundServer()`, `stopBackgroundServer()`, `isServerRunning()`, `getDeviceId()`, `getStoragePaths()`, `startSyncService()`, `stopSyncService()`, `isSyncServiceRunning()` (Sender background sync) |
| `platform_service_factory.dart` | `PlatformServiceFactory.instance` — returns correct implementation based on `Platform.isAndroid` etc. |
| `android/android_platform_service.dart` | Android implementation — wraps `ForegroundHelper`, `DiskSpacePlus`, `android_id` |
| `ios/ios_platform_service.dart` | iOS stub — `startBackgroundServer()` is no-op with TODO |
| `windows/windows_platform_service.dart` | Windows stub — `startBackgroundServer()` is no-op with TODO |
| `linux/linux_platform_service.dart` | Linux stub — no-op |

**Rule:** Never call Android-specific APIs (`FlutterForegroundTask`, `DiskSpacePlus`, `AndroidId`) directly from presentation layer. Always go through `PlatformServiceFactory.instance`.

---

## Authentication — Current State

Google Sign-In uses **v7 (Credential Manager API)** on Android. The old backend JWT flow is **disconnected**.

### What happens at login:
1. `GoogleSignIn.instance.initialize(serverClientId: '613300497925-gm2iu8nk2cgindbc2aut4acia8641lkd.apps.googleusercontent.com')` — called in `initState()`. The `serverClientId` is the `client_type: 3` (web) client from `google-services.json`. Required by Credential Manager; without it, `authenticate()` throws immediately.
2. `GoogleSignIn.instance.attemptLightweightAuthentication()` — silent sign-in attempt on screen load.
3. On button press: `GoogleSignIn.instance.authenticate()` → account picker → `account.id` stored in SharedPreferences.
4. **No backend call is made.** `LoginModel.login()` (`POST /v1/login`) is never called.
5. Token fields stored as empty strings: `Preference.setPreferenceLogin(..., '', '', account.id)`.

### Consequence:
- `isExpired()` in `shared.dart` always returns `true` (token is `''`).
- `POST /v1/refresh` is never triggered because nothing calls `isExpired()` in active flows.
- `DashboardConnection` (GET/POST/DELETE `/v1/dashboard`) is **dead code** — not called from anywhere.
- `wsUrl()` (`ws://103.94.239.107:3001/ws`) is **dead code**.
- The cloud backend at `103.94.239.107` is effectively unused at runtime.

---

## Data Flow (actual)

```
App launch
  → SharedPreferences (Preference class) — read token/email/googleId
  → if googleId non-empty → DashboardScreen, else → LoginScreen

Login (lib/presentation/login/login.dart)
  → initState: GoogleSignIn.instance.initialize(serverClientId: ...)
  →            GoogleSignIn.instance.attemptLightweightAuthentication()
  → button press: GoogleSignIn.instance.authenticate()
  → account.id + displayName + email stored in SharedPreferences
  → navigate to DashboardScreen
  [No backend call]

Dashboard load (bindData + loadStorage)
  → Preference.getUserName() + getEmail() + getLocalIpAddress()
  → if wasServing == true: set selectedIndex=0, restart server
  → DiscoveryService.discover() — UDP broadcast listener on port 50506
    → each incoming UDP packet: pre-ping HTTP /ping to verify same Google account
    → skip own device (deviceId == imei)
    → add to storagedevices list with isSaved flag
  → Timer.periodic(5s) → reconnect() — pings all known devices, updates status

Mode switching
  → Receiving File (selectedIndex=0):
      generateLocalConnection() → stop UDP discover → start background server via PlatformServiceFactory
      → DiscoveryService.advertise() — UDP broadcast every 3s
      → StorageInfoService.ensureFolders() — create /storage/emulated/0/Uncloud
  → Sending File (selectedIndex=1):
      stopService() → stop advertise → stop background server → stopDiscovery() → clear storagedevices
      → loadStorage() → restart UDP discover listener

File browsing (Sending mode)
  → Saved Sessions tab: devices previously connected (stored in SharedPreferences)
    → tap online device → storage picker if SD card present, else go direct
    → tap offline device → snackbar "not on this WiFi"
  → New Devices tab: discovered via UDP, not yet saved
    → tap → confirm dialog → Save & Connect
  → FolderListPage → GET http://device_ip:port/folders
  → tap subfolder → SubFolderListPage → GET /folders/sub
  → upload: Dio chunked multipart POST /upload?dest=internal|sdcard (4 MB chunks)
  → download: Dio GET /file → /storage/emulated/0/Download/Uncloud
  → cancel upload: POST /cancel?sessionId=

Server mode (Receiving mode)
  → ForegroundHelper.startServerService(port, googleID, sdCardPath, deviceId)
  → launches HttpServerHandler in background isolate via flutter_foreground_task
  → serves all file endpoints
  → /ping returns freeSpace, totalSpace, deviceId, sdCardPath, sdFreeSpace, sdTotalSpace
  → /upload accepts dest=sdcard query param

File Synchronization (Sender → Receiver push model)
  Architecture:
    - Sender PUSHES its own local folders TO the Receiver. Receiver is passive.
    - Sync destination on Receiver: /storage/.../unCloud/File Synchronization/<folderName>
    - Manifest stored in SharedPreferences: sync_manifest_v2_<registrationId>
    - Manifest tracks {name, path, modified, size} per file for diff

  Registration (UI flow):
    → Sender taps "File Synchronization" folder in FolderListPage → SyncFolderPage
    → Sender taps + → FilePicker.platform.getDirectoryPath() → registers SyncRegistration
    → SyncRegistrationService.save() → immediate sync kicks off

  Background sync (Sender only, foreground service):
    → Mode switch to Sending → PlatformServiceFactory.startSyncService()
    → server_service.dart _DispatchHandler reads service_mode key:
        'server' → HttpServerHandler (Receiver mode)
        'sync'   → SenderSyncHandler (Sender mode)
    → SenderSyncHandler.onRepeatEvent → ping each saved session → syncAllForReceiver()
    → On Receiver reconnect after offline: auto-triggers syncAllForReceiver()

  Sync engine (SenderSyncService.syncRegistration):
    → list local files → diff vs manifest → upload new/changed via /prepare-upload + /upload
    → update manifest → update SyncRegistration status

  15-second local diff check (when SyncFolderPage is open):
    → SenderSyncService.checkHasChanges() — local only, no network
    → if new/modified files detected: status → pending (red ✗)

  Status display:
    → Dashboard saved connection badge: green "Synced" / red "Sync needed"
    → File manager header: rotating sync icon (grey=none, blue=syncing, red=failed, green=ok)
    → SyncFolderPage tile: ✓ green / ✗ red (tappable to retry) / spinner (syncing)
    → Tap tile body → ReceiverFolderViewPage (read-only view of receiver's synced folder)
```

---

## Critical Files

| File | What it does |
|------|-------------|
| `lib/background/http_server.dart` | **The NAS server.** All endpoints: `/ping`, `/folders`, `/folders/sub`, `/upload`, `/file`, `/image`, `/thumbnail`, `/mkdir`, `/cancel`. Runs in background isolate. `_listTopLevelFolders()` always prepends a locked "File Synchronization" folder (`locked: true`) before user folders. Client must preserve the `locked` field when mapping the JSON response. |
| `lib/presentation/dashboard/dashboard.dart` | App hub. Mode switching, device discovery, 5s ping timer, server start/stop, tabbed Sending UI. Sync badges per saved connection (`_syncStatuses` map). Calls `PlatformServiceFactory.startSyncService()` on Sending mode, `stopSyncService()` on Receiving mode. ~1100 LOC. |
| `lib/presentation/login/login.dart` | Google Sign-In v7 login screen. `initState()` calls `initialize(serverClientId:...)` — required for Credential Manager. |
| `lib/platform/i_platform_service.dart` | Abstract interface for all platform operations. |
| `lib/platform/platform_service_factory.dart` | Singleton factory — returns Android/iOS/Windows/Linux adapter. |
| `lib/platform/android/android_platform_service.dart` | Android adapter — wraps ForegroundHelper + DiskSpacePlus + AndroidId. |
| `lib/components/constant.dart` | Hardcoded config: backend IP `103.94.239.107`, ports 3000/3001, API prefix `/v1`. (Backend currently unused at runtime.) |
| `lib/components/session.dart` | All reads/writes of user data (googleId, email, name) via SharedPreferences. JWT token fields exist but are stored as empty strings. |
| `lib/helper/helper.dart` | Core utilities: path sandbox validation, port discovery, local IP detection, file download via Dio, device info. `buildDeviceInfo()` returns `deviceId`. |
| `lib/data/services/discovery_service.dart` | UDP broadcast. `advertise()` = Receiving mode broadcasts on port 50506 every 3s. `discover()` = Sending mode listens. |
| `lib/data/services/storage_info_service.dart` | Queries local storage (DiskSpacePlus), detects SD card, ensures unCloud folders exist, parses /ping storage fields. Android-specific. |
| `lib/data/services/sync_service.dart` | **Legacy pull-based sync (Receiver pulls from Sender). Replaced by `SenderSyncService` for the new push-based model. Do not build on this.** |
| `lib/domain/entities/sync_registration.dart` | `SyncRegistration` entity + `SyncStatus` enum (`upToDate`, `syncing`, `failed`, `pending`). Stored in SharedPreferences by `SyncRegistrationService`. |
| `lib/data/services/sync_registration_service.dart` | CRUD for `SyncRegistration` objects in SharedPreferences. Key: `sync_regs_<receiverDeviceId>`. `getReceiverStatus()` returns overall badge status for Dashboard. |
| `lib/data/services/sender_sync_service.dart` | Core sync engine. `syncRegistration()` diffs local folder vs manifest, uploads new/changed files via `/prepare-upload` + `/upload`. `checkHasChanges()` — local-only diff (no network), used by 15s timer. `syncAllForReceiver()` iterates all registrations for a device. |
| `lib/background/sender_sync_handler.dart` | `TaskHandler` for Sender background foreground service. `onRepeatEvent` pings all saved receivers, calls `SenderSyncService.syncAllForReceiver()` for reachable ones. |
| `lib/presentation/file_manager/sync_folder_page.dart` | `SyncFolderPage` — UI for the locked "File Synchronization" folder. Lists sync registrations with status icons. Runs 15s local diff timer via `SenderSyncService.checkHasChanges()`. `ReceiverFolderViewPage` — read-only view of receiver's synced folder content with soft-red warning banner. |
| `lib/data/services/saved_session_service.dart` | CRUD for saved device sessions in SharedPreferences. Keyed by `deviceId`. |
| `lib/background/foreground_helper.dart` | Wraps `flutter_foreground_task`. `startServerService()` accepts port, googleID, sdCardPath, deviceId — all saved via `saveData()` before `startService()`. Order is mandatory. Android-only. |
| `lib/domain/entities/dashboard_connection.dart` | **Dead code.** GET/POST/DELETE `/v1/dashboard` — not called from anywhere. |
| `lib/domain/entities/login.dart` | `LoginModel.login()` (`POST /v1/login`) is **never called**. `LoginModel.refresh()` exists but token is always empty so refresh never triggers. |

---

## Gotchas

**`file_manager.dart` and `file_manager_sub.dart` are near-duplicates (~94%).**
Any bug fix or feature in one almost always needs applying to both. They differ only in API endpoint (`/folders` vs `/folders/sub`) and subfolder path construction. `file_manager.dart` uses Dio streaming for upload; `file_manager_sub.dart` still uses `http.MultipartRequest`. If you touch upload in one, apply the same to the other.

**The HTTP server runs in a background isolate, not the main app.**
`http_server.dart` runs via `flutter_foreground_task`. You cannot call `HttpServerHandler` methods directly from the UI. `sdCardPath` and `deviceId` are passed via `FlutterForegroundTask.saveData()` before `startService()` — this order is mandatory.

**google_sign_in v7 requires `serverClientId` in `initialize()`.**
Without `serverClientId` (the `client_type: 3` web OAuth client ID from `google-services.json`), Credential Manager throws immediately when `authenticate()` is called — before showing the account picker. The ID is `613300497925-gm2iu8nk2cgindbc2aut4acia8641lkd.apps.googleusercontent.com`.

**The cloud backend is effectively unused.**
`DashboardConnection` and `LoginModel.login()` are dead code. No JWT tokens are stored or refreshed. The backend constants in `constant.dart` remain but no active flow calls them.

**All file paths are currently hardcoded to Android paths.**
`/storage/emulated/0/Uncloud` is used throughout. For cross-platform work, use `StorageInfoService._internalBase` or a new helper. Do not add more hardcoded Android paths.

**Mode switching resets device list.**
`stopService()` clears `storagedevices` and calls `stopDiscovery()`. This is intentional to prevent stale ghost entries.

**Self-device filtering in UDP discovery.**
`DiscoveryService.discover()` skips packets where `deviceId == imei`. `imei` must be populated before `loadStorage()`. `getDeviceName()` is called in `initState()` — race condition possible on very slow devices.

**Single foreground service — dispatch via `service_mode` key.**
`flutter_foreground_task` supports only one active service at a time. `server_service.dart` uses `_DispatchHandler` that reads `service_mode` from `FlutterForegroundTask.getData()` in `onStart()` and delegates to either `HttpServerHandler` (Receiver) or `SenderSyncHandler` (Sender). Always set `service_mode` via `ForegroundHelper.saveData()` before calling `startService()`.

**`_fetchFolderList()` in `file_manager.dart` must preserve the `locked` field.**
The folder map built from the server JSON response must include `'locked': e['locked'] == true`. Without this, tapping "File Synchronization" routes to the normal upload UI instead of `SyncFolderPage`. Do not strip unknown fields when mapping server folder responses.

**Sync direction: Sender pushes, Receiver is passive.**
`SenderSyncService` pushes FROM Sender's local folder TO Receiver. The old `SyncService` pulled in the opposite direction (Receiver → Sender). Do not mix the two models. `SenderSyncService` reuses the existing `/prepare-upload` + `/upload` server endpoints.

**`DefaultTabController.initialIndex` is set-once.**
`DefaultTabController(initialIndex: _sendingTabIndex)` only reads `initialIndex` when the widget is first created. If `_sendingTabIndex` changes after widget creation, the tab controller doesn't follow. Always `await loadStorage()` before `setState(() => selectedIndex = 1)` so `_sendingTabIndex` is correct when `DefaultTabController` is first built.

**`ReceiverFolderViewPage` uses `/folders/sub?sub=/File Synchronization/<folderName>`.**
This maps to `getRootDir("/File Synchronization/<folderName>")` on the Receiver. The `sub` parameter accepts nested paths — the leading `/` is required.

**`PersistentSocketClient` in `network/connection_service.dart` has no call sites.**
Dead code. Do not build on it.

**No error handling on most HTTP calls.**
Empty `catch (_) {}` blocks are common. Known gap.

**Two unused pubspec dependencies:** `open_file` and `cupertino_icons`. Neither is imported under `lib/`.

**`POST /client-info` endpoint in `http_server.dart` has no client call site.** Stub.

---

## Key Constants

```dart
// lib/components/constant.dart
const ip = '103.94.239.107';  // cloud backend — currently unused at runtime
const server = '$ip:3000';    // REST API
const webSocket = '$ip:3001'; // WebSocket
const appAPI = '/v1';
```

- Local HTTP server port: random (1024–65535)
- UDP discovery port: 50506 (hardcoded in `discovery_service.dart`)
- Storage path (Android): `/storage/emulated/0/Uncloud`
- Download path (Android): `/storage/emulated/0/Download/Uncloud`
- SD card path: detected at runtime via `path_provider`
- Upload chunk size: 4 MB (`readChunkSize` in `file_manager.dart`)

---

## Cross-Platform Roadmap

| Feature | Android | iOS (planned) | Windows (planned) |
|---------|---------|---------------|-------------------|
| Send files | ✅ | Possible — HTTP only needed | Possible — HTTP only needed |
| Receive files (server) | ✅ | Needs: background execution alternative | Needs: Windows service/tray app |
| File paths | ✅ `/storage/emulated/0/Uncloud` | Needs: `getApplicationDocumentsDirectory` | Needs: `%USERPROFILE%\Uncloud` |
| Storage info | ✅ `DiskSpacePlus` | Needs: iOS equivalent | Needs: Windows equivalent |
| Device identity | ✅ `androidInfo.id` | Needs: IDFV | Needs: machine GUID |
| Google Sign-In | ✅ (v7 Credential Manager) | ✅ (`google_sign_in` supports iOS) | Needs: web-based OAuth flow |
| UDP discovery | ✅ | ✅ (same `dart:io` UDP) | ✅ (same `dart:io` UDP) |

Platform stubs are already in place in `lib/platform/` — implement `startBackgroundServer()` per platform.
