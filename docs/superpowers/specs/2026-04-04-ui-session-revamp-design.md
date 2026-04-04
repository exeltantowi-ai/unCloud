# UI & Session Revamp Design

**Date:** 2026-04-04  
**Status:** Approved

## Goal

Fix 5 issues discovered during live testing: wrong device widget in Sending mode, device list leaking into Receiving mode, missing Google-account authentication enforcement, new devices bypassing the New Devices tab, and no way to cancel an in-progress upload.

---

## Scope

Five targeted changes to `dashboard.dart`, `http_server.dart`, and `file_manager.dart`. No new files needed. No architectural changes outside these three files.

---

## Section 1 — Unified device card widget

### Problem
The Saved Sessions tab uses a plain `ListTile` that displays `freeSpace` (which is in MB from `/ping`) directly as if it were GB, producing values like "54166.7 GB free". The New Devices tab uses a different plain `ListTile`. Neither matches the rich V2413-style widget shown in Receiving mode.

### Design
Extract a single private method `_buildDeviceCard()` used by both the Saved Sessions tab and the New Devices tab. The widget structure:

- Leading: `Icons.phone_android` (size 36) + green/grey dot (12px, white border)
- Title: device name, bold
- Subtitle row: Online/Offline badge (bordered pill) + "Internal Storage" label
- StorageBar: shown only when online AND `totalSpace > 0`
- Trailing (Saved tab): delete icon (red `Icons.delete_outline`)
- Trailing (New Devices tab): orange "New" badge + "Tap to connect" label

**Unit fix:** `freeSpace` and `totalSpace` from `/ping` are in MB (DiskSpacePlus returns MB). Divide by 1024 when storing into `storagedevices` map and when reading from saved sessions. Apply consistently everywhere these values are displayed.

**Offline saved device:** greyed out phone icon, Offline badge, no StorageBar. No "Last seen" text — removed entirely.

---

## Section 2 — Receiving mode: storage card only

### Problem
When `selectedIndex == 0` (Receiving File), `build()` renders `_buildStorageCard()` AND the full "List of available devices" section including all discovered remote devices. Remote devices should never appear in Receiving mode.

### Design
In `build()`, the `else` branch (Receiving mode, `selectedIndex == 0`) renders **only** `_buildStorageCard()`. The "List of available devices" header, sort icon, and device `ListView` are removed from this branch entirely.

`_buildStorageCard()` already handles both internal and external (SD card) storage rows. When the device has an SD card, both rows are shown with their respective progress bars.

---

## Section 3 — Authentication: hide different-account devices

### Problem
UDP discovery broadcasts to all devices on WiFi regardless of Google account. A device with a different Google ID appears in the sender's list. The receiver's `/ping` returns 403, but the client doesn't check this — the device briefly appears disconnected rather than being hidden.

Additionally, `/folders` and `/prepare-upload` have no Google ID check, meaning a sender who knows the IP:port can still browse folders and upload files.

### Design

**Pre-ping filter on discovery:**  
In `loadStorage()`, the UDP discovery listener does a quick ping before adding a device to `storagedevices`. If the ping returns 403 or throws, the device is silently discarded — never added to the list. If it returns 200, the device is added normally.

```
UDP discover → pre-ping /ping?sub=<googleID>
  200 → add to storagedevices
  403 → discard (different account)
  error/timeout → discard (unreachable)
```

**Defence in depth — server side:**  
Add `googleID` check to `/folders` and `/prepare-upload` handlers in `http_server.dart`, matching the existing check in `/ping`. Both return 403 `{'error': 'Invalid Email'}` if the `sub` query parameter doesn't match `_googleID`.

The sender already passes `sub=<googleID>` on `/ping`. It must also pass `?sub=<googleID>` on `/folders` GET requests. For `/prepare-upload`, the `sub` field is already in the POST body — the server handler must read `body['sub']` and validate it against `_googleID` (same 403 response if mismatch).

The pre-ping in the discovery listener uses a 3-second timeout to avoid blocking the UI when a device is unreachable.

---

## Section 4 — New device: confirm before saving

### Problem
`reconnect()` auto-saves every device that returns a successful ping to `SavedSessionService`, regardless of whether the user has intentionally connected to it. New devices bypass the New Devices tab and appear in Saved immediately.

### Design

**Remove auto-save from `reconnect()`:**  
Delete the `SavedSessionService.save()` / `SavedSessionService.update()` block from `reconnect()`. Sessions are only saved via explicit user action.

**Confirmation dialog on tap (New Devices tab):**  
When the user taps a device in the New Devices tab, show an `AlertDialog`:

```
Connect to <deviceName>?
[device info card: name + free space]

[Cancel]  [Save & Connect]
```

On "Save & Connect":
1. `SavedSessionService.save(session)` — persist the session
2. Set `d['isSaved'] = true` in `storagedevices`
3. Refresh `_savedSessions`
4. Open `FolderListPage` (or storage picker if SD card)

On "Cancel": dialog dismisses, device stays in New Devices tab, nothing saved.

**`reconnect()` still updates IP/port for already-saved sessions** (via `SavedSessionService.update()`) — DHCP resilience is preserved. Only the auto-save for *new* devices is removed.

---

## Section 5 — Cancel upload

### Problem
No way to stop an in-progress upload. The SnackBar shows progress but has no cancel affordance.

### Design

**Sender-side cancellation flag:**  
Add `bool _cancelled = false` to `_FolderListPageState`. The upload chunk generator checks this flag on each iteration and stops yielding if true. The outer upload loop also checks the flag between files.

**SnackBar ✕ button:**  
Add a circular ✕ icon button on the right side of the SnackBar progress bar (white `Icons.close`, 24px, semi-transparent background):

```
[ 2 / 3  video.mp4          67%  ✕ ]
[ ████████████████░░░░░░░░░░░░░   ]
```

Tapping ✕:
1. Sets `_cancelled = true`
2. Dismisses the SnackBar
3. Shows a brief "Upload cancelled" SnackBar

**Receiver-side cleanup:**  
The receiver writes directly to the final filename (no temp file). When the sender cancels, the sequence is:

1. Sender calls `POST /cancel?sessionId=<sessionId>` — sets `session.cancelled = true`
2. Sender stops the chunk generator — HTTP stream closes
3. Receiver's `/upload` handler: after `await for` loop ends, check `if (session.cancelled)` and delete the partial file from disk

---

## Files changed

| File | Changes |
|------|---------|
| `lib/dashboard/dashboard.dart` | Extract `_buildDeviceCard()`; fix unit conversion; Receiving mode renders storage card only; pre-ping filter in discovery listener; remove auto-save from `reconnect()`; new device confirm dialog |
| `lib/background/http_server.dart` | Add Google ID check to `/folders` and `/prepare-upload`; receiver cleans up partial file on aborted upload |
| `lib/file_manager/file_manager.dart` | Pass `sub=<googleID>` on `/folders` and `/prepare-upload` requests; add `_cancelled` flag + ✕ button to upload SnackBar |

---

## Out of scope

- SD card upload destination picker (already implemented in previous session)
- Tabbed Sending mode structure (already implemented)
- Saved session persistence model (already implemented)
