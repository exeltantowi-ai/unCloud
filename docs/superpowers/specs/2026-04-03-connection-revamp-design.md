# unCloud Connection Revamp — Design Spec

**Date:** 2026-04-03  
**Status:** Approved

---

## Problem

Six issues identified after device testing:

1. **2GB file transfer crashes** — `http.MultipartRequest` buffers the entire file in RAM before sending. OOM on large files.
2. **UI error flash on connect** — `StorageBar` widget receives `null` for `freeSpace`/`totalSpace` when a device is discovered but not yet pinged. Type cast crash: `type 'Null' is not a subtype of type 'double'`.
3. **No storage visibility in Receiving mode** — user can't see how much space is available on the receiving phone.
4. **No saved sessions** — every connection requires rediscovery. No memory of past connections.
5. **Flat device list** — saved and new devices are mixed, no clear separation.
6. **No SD card support as destination** — `unCloud` folder only created on internal storage; SD card ignored.

---

## Approach

Modular refactor: two new focused services, targeted modifications to existing files. `dashboard.dart` stays as UI-only — data logic moves to services.

---

## Architecture

### New Files

| File | Responsibility |
|------|----------------|
| `lib/services/saved_session_service.dart` | CRUD for saved device sessions (SharedPreferences) |
| `lib/services/storage_info_service.dart` | Query local storage, ensure unCloud folders exist, parse remote storage from ping |

### Modified Files

| File | Change |
|------|--------|
| `lib/file_manager/file_manager.dart` | Replace `http.MultipartRequest` with `dio` streaming |
| `lib/background/http_server.dart` | Add IMEI + SD card fields to `/ping` response; serve SD card as upload destination |
| `lib/dashboard/dashboard.dart` | Tabs for Sending mode, storage card for Receiving mode, null-safety fix, delete icon for saved sessions |

---

## Data Models

### `SavedSession`

```dart
class SavedSession {
  final String imei;                    // stable device identifier (primary key)
  final String deviceName;
  final String lastKnownIP;
  final int lastKnownPort;
  final String lastConnectedAt;         // ISO8601
  final bool hasSDCard;
  final double? lastSDFreeSpace;        // GB, nullable
  final double? lastInternalFreeSpace;  // GB, nullable

  Map<String, dynamic> toJson() => { ... };
  factory SavedSession.fromJson(Map<String, dynamic> json) => ...;
}
```

Stored in SharedPreferences under key `'saved_sessions'` as a JSON-encoded list.

### `StorageInfo`

```dart
class StorageInfo {
  final double freeGB;
  final double totalGB;
  final String path;      // /storage/emulated/0/unCloud or /storage/XXXX/unCloud
  final bool isExternal;
}
```

In-memory only. Used by `StorageInfoService` and the dashboard UI.

### Updated Device Map (in dashboard)

```dart
{
  'imei': String,           // stable key — matched from UDP broadcast
  'ip': String,
  'port': int,
  'deviceName': String,
  'status': 'connected' | 'disconnected',
  'freeSpace': double,      // defaults to 0.0 at discovery (fixes null crash)
  'totalSpace': double,     // defaults to 0.0 at discovery
  'sdFreeSpace': double?,   // null if no SD card
  'sdTotalSpace': double?,
  'sdCardPath': String?,    // null if no SD card
  'lastSeen': String,
  'isSaved': bool,
}
```

---

## Component Design

### `SavedSessionService`

```dart
class SavedSessionService {
  static const _key = 'saved_sessions';

  static Future<List<SavedSession>> loadAll() async { ... }
  static Future<void> save(SavedSession session) async { ... }
  static Future<void> update(String imei, { String? newIP, int? newPort,
    double? internalFree, double? internalTotal,
    double? sdFree, double? sdTotal, String? sdPath }) async { ... }
  static Future<void> delete(String imei) async { ... }
  static Future<bool> isSaved(String imei) async { ... }
}
```

**Trigger points:**
- `loadAll()` — called in `dashboard.loadStorage()` on app start
- `save()` — first successful ping from a device not yet in saved sessions
- `update()` — every successful ping (keeps IP/storage info fresh)
- `delete()` — user taps trash icon on a saved session card

**Device identity:** Uses IMEI as primary key. IMEI is included in the UDP broadcast payload and in the `/ping` response. This allows saved sessions to survive IP changes from DHCP — same IMEI = same device regardless of new IP.

**Note:** Google ID is used only for authentication (verifying both phones are on the same account), not for device identity. Both phones share the same Google ID since they use the same account — IMEI is what distinguishes them.

---

### `StorageInfoService`

```dart
class StorageInfoService {
  static Future<List<StorageInfo>> queryLocal() async { ... }
  static Future<void> ensureFolders() async { ... }
  static StorageInfo? parseInternal(Map<String, dynamic> json) { ... }
  static StorageInfo? parseSD(Map<String, dynamic> json) { ... }
}
```

**Behavior:**
- `ensureFolders()` — creates `/storage/emulated/0/unCloud` and `/<sdcard>/unCloud` on app start in Receiving mode. SD card path detected via `DiskSpacePlus` (already in `pubspec.yaml`).
- `queryLocal()` — returns list of `StorageInfo`. Always includes internal; includes SD card entry only if external storage is present.
- `parseInternal` / `parseSD` — extract `StorageInfo` from `/ping` JSON response on the sender side.

---

### HTTP Server `/ping` Response Update

**Current response:**
```json
{ "freeSpace": 14.2, "totalSpace": 40.0 }
```

**Updated response:**
```json
{
  "freeSpace": 14.2,
  "totalSpace": 40.0,
  "imei": "352ABC...",
  "deviceName": "Infinix-X6855",
  "sdCardPath": "/storage/1A2B-3C4D/unCloud",
  "sdFreeSpace": 58.3,
  "sdTotalSpace": 64.0
}
```

`sdCardPath` is `null` if no SD card is present. The sender uses this field to decide whether to show the storage picker or navigate directly to the folder browser.

**`/upload` endpoint update — add `dest` parameter:**

The current `/upload?sub=` param is a subfolder relative to internal storage only (`/storage/emulated/0/Uncloud`). To support SD card as destination, add a `dest` query param:

- `dest=internal` (default) — writes to `/storage/emulated/0/Uncloud/<sub>`
- `dest=sdcard` — writes to `/<sdCardPath>/<sub>`

The server validates that the resolved path starts with the correct base (internal or SD card unCloud folder) to prevent path traversal. The sender passes `dest=sdcard` when the user selects SD card in the storage picker.

**UDP broadcast payload update:**

```json
{ "service": "uncloud", "port": 50505, "deviceName": "Infinix-X6855", "imei": "352ABC..." }
```

IMEI added so the sender can match discovered devices to saved sessions without needing to ping first.

---

### Large File Fix — `file_manager.dart`

Replace:
```dart
// BEFORE: loads entire file into RAM — crashes on 2GB
final req = http.MultipartRequest('POST', uri);
req.files.add(await http.MultipartFile.fromPath('files', path));
await req.send().timeout(const Duration(minutes: 30));
```

With:
```dart
// AFTER: streams from disk — no RAM spike
final dio = Dio();
final formData = FormData.fromMap({
  'files': [
    for (final path in filePaths)
      await MultipartFile.fromFile(path, filename: path.split('/').last),
  ],
});
await dio.post(uri.toString(), data: formData,
  options: Options(
    sendTimeout: const Duration(minutes: 30),
    receiveTimeout: const Duration(minutes: 30),
  ),
);
```

`dio` is already declared in `pubspec.yaml` — no new dependency.

---

## Dashboard UI Changes

### Null Crash Fix

All devices initialized with `freeSpace: 0.0` and `totalSpace: 0.0` at discovery time. `StorageBar` never receives null.

### Receiving Mode

When toggled to Receiving File:
1. `StorageInfoService.ensureFolders()` runs (creates SD card folder if needed)
2. `StorageInfoService.queryLocal()` runs
3. Storage card renders below the role toggle:
   - Internal storage bar (always shown)
   - SD card bar (only if external storage present)
   - Progress bar shows used/free
4. Status line: "Broadcasting · Waiting for sender…"

### Sending Mode — Tabbed Layout

Two tabs replace the current flat device list:

**Saved Sessions tab:**
- Lists all `SavedSession` entries
- Online (IMEI matched via UDP broadcast) = full color + "Online" badge
- Offline = greyed out + "Offline" badge
- Trash icon button (right side) to delete session — no swipe to avoid accidents
- Default: this tab is selected if `savedSessions.isNotEmpty`

**New Devices tab:**
- Lists devices discovered via UDP that are NOT in saved sessions (matched by IMEI)
- Scanning indicator while no devices found
- Default: this tab is selected if `savedSessions.isEmpty`

**Tapping an online device:**
- From Saved Sessions: if `sdCardPath != null` → show storage picker (Internal / SD Card); else → go straight to folder browser
- From New Devices: go straight to folder browser; save session on first successful ping

**Tapping an offline saved device:**
- Show snackbar: "Device not on this WiFi. Ask them to open unCloud on the same network."

---

## Error Handling

| Scenario | Handling |
|----------|----------|
| SD card detected but folder creation fails | Log error, continue without SD card option |
| Ping times out for saved session | Mark as offline, keep in saved list |
| `dio` upload fails mid-transfer | Show snackbar with error, do not mark session as failed |
| IMEI not available on device | Fall back to device name + IP as composite key |
| User deletes all saved sessions | Default to New Devices tab |

---

## Verification

1. **Large file fix** — send a 2GB file from Phone B to Phone A. App should not crash. Monitor memory usage during transfer (should stay flat, not spike to 2GB).
2. **Null crash fix** — toggle to Sending mode on Phone B while Phone A starts advertising. The device list should appear without any red error screen.
3. **Receiving storage card** — toggle Phone A to Receiving mode. Storage card should show internal free space. If SD card is inserted, second bar should appear.
4. **SD card folder** — check `/storage/<sdcard>/unCloud/` exists after Phone A first runs in Receiving mode with SD card inserted.
5. **Saved sessions** — connect Phone B to Phone A successfully. Kill app on both. Reopen Phone B → Saved Sessions tab should show Phone A.
6. **DHCP resilience** — reconnect Phone A to WiFi (new IP). Phone B should still find Phone A in Saved Sessions tab as Online.
7. **Delete session** — tap trash icon on a saved session. It should be removed and not reappear on next app start.
8. **Smart tab default** — fresh install (no saved sessions): Sending mode defaults to New Devices tab. After one saved session: defaults to Saved Sessions tab.
9. **Storage picker** — saved session device with SD card: tapping shows picker. Without SD card: goes straight to folder browser.
