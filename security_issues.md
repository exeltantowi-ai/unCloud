# unCloud — Issue Registry

Tracks all findings from the codebase audit (2026-04-02) and deep architecture analysis.
Each issue has a permanent ID so references stay stable even after status changes.

**Statuses:**
- `[ ] Not Fixed` — open, not yet addressed
- `[x] Fixed` — resolved and verified
- `[~] No Longer Applicable` — requirement changed, risk accepted, or issue superseded

**Severity levels:** CRITICAL · HIGH · MEDIUM · LOW

---

## How to Use This File

1. When you fix an issue, change its status to `[x] Fixed` and add a note with the commit or PR.
2. If a requirement changes and the issue no longer applies, change to `[~] No Longer Applicable` with a reason.
3. New issues found later should be appended with the next available ID (`SEC-031`, `ARCH-010`, etc.).
4. Do not delete rows — keep the history intact.

---

## Part 1 — Security Issues

| ID | Severity | Status | File | Issue |
|----|----------|--------|------|-------|
| SEC-001 | CRITICAL | `[ ] Not Fixed` | [lib/components/constant.dart:3-5](lib/components/constant.dart#L3-L5) | Backend hardcoded as plain HTTP (`103.94.239.107:3000`). All traffic (tokens, paths) unencrypted. MITM trivial. **Fix:** HTTPS + WSS + env-based config. |
| SEC-002 | CRITICAL | `[ ] Not Fixed` | [lib/components/session.dart:6-20](lib/components/session.dart#L6-L20) | JWT access token and refresh token stored plaintext in `SharedPreferences`. Rooted device = stolen tokens. **Fix:** Replace with `flutter_secure_storage` (Android Keystore). |
| SEC-003 | CRITICAL | `[ ] Not Fixed` | [lib/login/login.dart:20-22](lib/login/login.dart#L20-L22) | Google OAuth `serverClientId` hardcoded in source and committed to Git history. **Fix:** Rotate this Client ID immediately. Move credential to backend or environment variable. |
| SEC-004 | CRITICAL | `[ ] Not Fixed` | [lib/background/http_server.dart:183-221](lib/background/http_server.dart#L183-L221) | `/thumbnail` endpoint accepts raw path param without calling `resolveUnderUncloud()`. Path traversal attack possible (e.g. `../../../data/data/...`). **Fix:** Pass all path params through `resolveUnderUncloud()` before any file access. |
| SEC-005 | CRITICAL | `[ ] Not Fixed` | [lib/background/http_server.dart:72-95](lib/background/http_server.dart#L72-L95) | `/ping` endpoint authenticates only via `?sub=googleID` query param — trivially guessable. Returns device IP, port, free/total disk space. **Fix:** Require `Authorization: Bearer <token>` header and validate JWT on all endpoints. |
| SEC-006 | CRITICAL | `[ ] Not Fixed` | [lib/background/http_server.dart:340-365](lib/background/http_server.dart#L340-L365) | `req.response.close()` called inside the multipart upload loop. First file closes the response; second file in a multi-file upload causes a crash. **Fix:** Move `response.close()` outside the loop. |
| SEC-007 | CRITICAL | `[ ] Not Fixed` | [lib/helper/helper.dart:47-51](lib/helper/helper.dart#L47-L51) | WebSocket URL includes JWT token as plaintext query param (`ws://host/ws?token=...`). Token visible in proxy logs and server access logs. **Fix:** Use `wss://` and pass token in `Authorization` header. |
| SEC-008 | CRITICAL | `[ ] Not Fixed` | [lib/components/session.dart:6-14](lib/components/session.dart#L6-L14) | `setPreferenceLogin()` is declared `void async`. Callers do not await it. `SharedPreferences.setString()` may not complete before the next read, causing stale/empty token reads on startup. **Fix:** Return `Future<void>`, await all call sites. |
| SEC-009 | HIGH | `[ ] Not Fixed` | [lib/model/dashboard_connection.dart:28-54](lib/model/dashboard_connection.dart#L28-L54) | HTTP calls do not handle `401 Unauthorized`. Expired token causes `jsonDecode()` on error HTML → crash. No automatic token refresh pathway. **Fix:** Intercept 401, call `LoginModel.refresh()`, retry original request. |
| SEC-010 | HIGH | `[ ] Not Fixed` | [lib/helper/helper.dart:80-88](lib/helper/helper.dart#L80-L88) | `generateRandomString()` uses `Random()` (clock-seeded, predictable). Not suitable for security-adjacent values. **Fix:** Use `Random.secure()`. |
| SEC-011 | HIGH | `[ ] Not Fixed` | [lib/background/http_server.dart:303-384](lib/background/http_server.dart#L303-L384) | POST `/upload` `sub` parameter path validation uses `startsWith(baseNorm)` after `normalize()`. Symlink attacks and double-encoded traversal sequences may bypass this. Filename sanitisation (`split('/').last`) is insufficient. **Fix:** Use `path.canonicalize()`, validate each path segment, allowlist safe filename characters. |
| SEC-012 | MEDIUM | `[ ] Not Fixed` | [android/app/build.gradle:54-60](android/app/build.gradle#L54-L60) | Release build uses `signingConfigs.debug`. Distributing a debug-signed APK exposes the debug keystore. **Fix:** Create a release keystore, configure `signingConfigs.release`. |

---

## Part 2 — Reliability & Error Handling

| ID | Severity | Status | File | Issue |
|----|----------|--------|------|-------|
| REL-001 | HIGH | `[ ] Not Fixed` | [lib/dashboard/dashboard.dart:75-76](lib/dashboard/dashboard.dart#L75-L76) | WebSocket `stream.listen` message handler calls `jsonDecode()` with no try-catch. Malformed message crashes the listener and drops all subsequent events. **Fix:** Wrap in try-catch, log and continue. |
| REL-002 | HIGH | `[ ] Not Fixed` | [lib/model/login.dart:24](lib/model/login.dart#L24) · [lib/model/login.dart:53](lib/model/login.dart#L53) · [lib/model/dashboard_connection.dart:38,74,97](lib/model/dashboard_connection.dart#L38) | `jsonDecode()` and Map casts called without try-catch throughout all model files. Specific locations: `LoginModel.login()` at [:24](lib/model/login.dart#L24) — no try/catch, crashes on any network error; `LoginModel.refresh()` at [:53](lib/model/login.dart#L53) — no try/catch; `login.dart:30-40` assumes `data['data']` key exists with no null guard. MITM-injected or malformed responses crash app. **Fix:** Wrap all JSON decode + casts in try-catch, validate response shape before accessing fields, return null/default on failure. |
| REL-003 | HIGH | `[ ] Not Fixed` | [lib/file_manager/file_manager.dart:100-143](lib/file_manager/file_manager.dart#L100-L143) | POST `/mkdir` HTTP response status code never checked. Folder creation fails silently; UI refreshes showing an empty list with no error message. Same issue in `file_manager_sub.dart:100-143`. **Fix:** Check `statusCode`, surface errors via SnackBar or dialog. |
| REL-004 | HIGH | `[ ] Not Fixed` | [lib/dashboard/dashboard.dart:88-99](lib/dashboard/dashboard.dart#L88-L99) | `_retryAttempt` counter for WebSocket reconnect never resets to zero on successful connection. After any disconnect/reconnect cycle, next failure waits at max delay immediately. **Fix:** Reset `_retryAttempt = 0` on successful `onDone`-free connection. |
| REL-005 | HIGH | `[ ] Not Fixed` | [lib/dashboard/dashboard.dart:25](lib/dashboard/dashboard.dart#L25) | `_checkClientTimer` declared as a top-level/global variable instead of an instance variable. If the widget is rebuilt, the previous timer keeps firing. **Fix:** Move inside `_DashboardScreenState` as an instance field. |
| REL-006 | HIGH | `[ ] Not Fixed` | Multiple | `context.mounted` not checked after `await` before `Navigator.push*()` / `ScaffoldMessenger.showSnackBar()` calls. Causes "setState called after dispose" errors. **Fix:** Add `if (!mounted) return;` after every `await` that precedes a context operation. |
| REL-007 | HIGH | `[ ] Not Fixed` | [lib/helper/helper.dart:53-77](lib/helper/helper.dart#L53-L77) | `getAvailablePort()` has a TOCTOU race: checks port availability, releases it, then the HTTP server tries to bind — another process can claim it in between. **Fix:** Bind and keep socket open, pass the already-bound socket to the server startup. |
| REL-008 | MEDIUM | `[ ] Not Fixed` | [lib/dashboard/dashboard.dart:63-99](lib/dashboard/dashboard.dart#L63-L99) | Two related issues: (1) Initial `WebSocketChannel.connect()` at [:63](lib/dashboard/dashboard.dart#L63) has no connection timeout — hangs indefinitely if the server is unreachable. (2) Established connection has no keepalive/heartbeat ping — stale connections survive indefinitely without being detected. **Fix:** Add `.timeout()` on the connect call; add periodic ping frames on the live connection and treat missing pong as a disconnect. |
| REL-009 | MEDIUM | `[ ] Not Fixed` | [lib/network/connection_service.dart:37](lib/network/connection_service.dart#L37) | `_tryReconnect()` creates a `Timer` with no reference stored. Cannot be cancelled on `dispose()`. Memory/timer leak. **Fix:** Store and cancel the Timer in `dispose()`. Note: this entire file may be dead code (see DC-001). |
| REL-010 | MEDIUM | `[ ] Not Fixed` | Multiple | Empty or silent catch blocks throughout the codebase swallow all exceptions — users see infinite spinners on any network failure. Full inventory: [file_manager.dart:51](lib/file_manager/file_manager.dart#L51) (`_fetchFolderList` — catch exists but empty), [file_manager.dart:140](lib/file_manager/file_manager.dart#L140) (`uploadFiles` — empty catch), [file_manager_sub.dart:131](lib/file_manager/file_manager_sub.dart#L131) (`_fetchFolderList` — empty catch), [file_manager_sub.dart:56](lib/file_manager/file_manager_sub.dart#L56) (`uploadFiles` — empty catch), [dashboard.dart:148](lib/dashboard/dashboard.dart#L148) (`reconnect` — silent catch hides all ping failures), [dashboard.dart:377](lib/dashboard/dashboard.dart#L377) (`loadStorage` — silent catch), [helper.dart:313](lib/helper/helper.dart#L313) (`downloadFile` — empty catch, download fails silently with no user feedback). **Fix:** Log errors at minimum; surface meaningful error state to UI via SnackBar or retry dialog. |
| REL-011 | HIGH | `[ ] Not Fixed` | [lib/file_manager/file_manager.dart:140](lib/file_manager/file_manager.dart#L140) | Multipart upload `http.MultipartRequest` has no timeout. On a large file or slow/congested LAN the upload hangs indefinitely with no cancellation path — the spinner never resolves. Same pattern in `file_manager_sub.dart:56`. **Fix:** Wrap request in `.timeout(Duration(seconds: N))`; expose a cancel button on the upload progress UI. |

---

## Part 3 — Architecture Violations

| ID | Severity | Status | File | Violation |
|----|----------|--------|------|-----------|
| ARCH-001 | CRITICAL | `[ ] Not Fixed` | [lib/dashboard/dashboard.dart](lib/dashboard/dashboard.dart) | HTTP calls made directly inside `StatefulWidget` state methods — zero repository or service layer. Specific violations: `http.get()` in `reconnect()` at [:119](lib/dashboard/dashboard.dart#L119), `http.get()` in `loadStorage()` at [:344](lib/dashboard/dashboard.dart#L344), `_connectWebSocket()` lives in widget state at [:63](lib/dashboard/dashboard.dart#L63). Business logic, network I/O, and UI rendering coexist in the same class. |
| ARCH-002 | CRITICAL | `[ ] Not Fixed` | [lib/file_manager/file_manager.dart](lib/file_manager/file_manager.dart) · [lib/file_manager/file_manager_sub.dart](lib/file_manager/file_manager_sub.dart) | Same as ARCH-001. Specific violations: `http.get()` in `_fetchFolderList()` at [file_manager.dart:51](lib/file_manager/file_manager.dart#L51), multipart upload directly in widget state at [file_manager.dart:140](lib/file_manager/file_manager.dart#L140), same copy-pasted at [file_manager_sub.dart:131](lib/file_manager/file_manager_sub.dart#L131). Filtering, sorting, and state mutation all inside `build()` at [file_manager.dart:158-479](lib/file_manager/file_manager.dart#L158-L479). |
| ARCH-003 | HIGH | `[ ] Not Fixed` | [lib/model/login.dart:16-42](lib/model/login.dart#L16-L42) · [lib/model/dashboard_connection.dart](lib/model/dashboard_connection.dart) | Model classes contain static HTTP methods — `LoginModel.login()` at [:16-42](lib/model/login.dart#L16-L42) is a static HTTP call with no abstraction layer; `DashboardConnection.getDashboardConnection()` follows the same pattern. Models are not data containers; they act as both DTO and API client in the same class — violating single responsibility. |
| ARCH-004 | HIGH | `[ ] Not Fixed` | [lib/dashboard/dashboard.dart](lib/dashboard/dashboard.dart) | `_DashboardScreenState` is a God Class (~858 LoC, ~39 instance variables). State at [:27-39](lib/dashboard/dashboard.dart#L27-L39) mixes auth concerns (`token`, `email`, `googleID`) with UI state (`storagedevices`, `selectedIndex`) in the same class. `build()` alone is ~365 lines. Responsibilities: device list, WebSocket lifecycle, 5-second ping timer, server start/stop, mode switching, device status updates, token management — all in one widget. |
| ARCH-005 | HIGH | `[ ] Not Fixed` | [lib/file_manager/file_manager.dart](lib/file_manager/file_manager.dart) · [lib/file_manager/file_manager_sub.dart](lib/file_manager/file_manager_sub.dart) | Two files sharing ~94% identical code (~524 vs ~525 LoC). Method-level duplication: `uploadFiles()` 100%, `ImagePreviewScreen` 100%, `_pickAndUploadFiles()` 95%, `_showCreateFolderDialog()` 95%, `build()` 90% (~300 lines). `SubFolderListPage` should take `sub` as a parameter and reuse `FolderListPage` — not copy-paste it. Any fix must be applied to both files manually. |
| ARCH-006 | HIGH | `[ ] Not Fixed` | [lib/components/shared.dart](lib/components/shared.dart) | Token refresh (`isExpired()`) must be called manually before every sensitive network call. No HTTP interceptor or middleware layer. Trivially easy to forget, causing silent 401 failures mid-flow. |
| ARCH-007 | MEDIUM | `[ ] Not Fixed` | Whole codebase | No state management solution (Provider, Riverpod, BLoC, GetX). All state managed via raw `setState()`. Prevents testability and makes state sharing between widgets ad-hoc. |
| ARCH-008 | MEDIUM | `[ ] Not Fixed` | Whole codebase | No unit test or widget test infrastructure. Zero test files found. Untestable architecture (logic in widgets) compounds this. |
| ARCH-009 | MEDIUM | `[ ] Not Fixed` | [lib/background/http_server.dart](lib/background/http_server.dart) | `_handleRequests()` is a single function (~376 lines) containing a giant `if/else if` chain for 8 endpoints. All request parsing, path validation, file I/O, and response writing coexist. Should be split into per-endpoint handlers. |

---

## Part 4 — Dead Code & Unused Dependencies

| ID | Severity | Status | Location | Issue |
|----|----------|--------|----------|-------|
| DC-001 | MEDIUM | `[ ] Not Fixed` | [lib/network/connection_service.dart](lib/network/connection_service.dart) | Entire file (`PersistentSocketClient` class, 112 LoC) is never imported or instantiated anywhere. Pure dead code. **Fix:** Delete the file. |
| DC-002 | LOW | `[ ] Not Fixed` | [lib/background/http_server.dart:120-149](lib/background/http_server.dart#L120-L149) | POST `/client-info` endpoint is implemented in the HTTP server but no client code ever sends a request to it. Dead server endpoint. **Fix:** Remove or implement the client side. |
| DC-003 | LOW | `[ ] Not Fixed` | [pubspec.yaml](pubspec.yaml) | `open_file: ^3.3.2` declared as dependency but never imported in any `.dart` file. **Fix:** Remove from `pubspec.yaml`. |
| DC-004 | LOW | `[ ] Not Fixed` | [pubspec.yaml](pubspec.yaml) | `cupertino_icons: ^1.0.2` declared but never imported. iOS boilerplate leftover. **Fix:** Remove from `pubspec.yaml`. |
| DC-005 | LOW | `[ ] Not Fixed` | [android/app/src/main/AndroidManifest.xml](android/app/src/main/AndroidManifest.xml) | `BLUETOOTH`, `BLUETOOTH_ADMIN`, `BLUETOOTH_CONNECT`, `BLUETOOTH_SCAN`, `CAMERA`, `VIBRATE`, `RECEIVE_BOOT_COMPLETED` permissions declared. No corresponding code uses them. **Fix:** Remove unused permissions to reduce attack surface and Play Store scrutiny. |
| DC-006 | LOW | `[ ] Not Fixed` | [lib/helper/helper.dart:307,314](lib/helper/helper.dart#L307) | Commented-out `print()` debug statements left in production code. **Fix:** Remove or replace with proper logging. |
| DC-007 | LOW | `[ ] Not Fixed` | [pubspec.yaml](pubspec.yaml) | Both `http` and `dio` are listed as dependencies and used for different operations (`http` for REST calls, `dio` for file download). Using two HTTP libraries adds maintenance overhead. **Fix:** Standardise on one (recommend `dio` — has interceptor support needed for token refresh). |
| DC-008 | LOW | `[ ] Not Fixed` | [lib/login/login.dart:149-163](lib/login/login.dart#L149-L163) | Apple sign-in button is a commented-out code block. Dead UI code that will never run. Adds noise and suggests incomplete feature work. **Fix:** Delete the commented block entirely. |
| DC-009 | LOW | `[ ] Not Fixed` | [lib/background/http_server.dart:36](lib/background/http_server.dart#L36) | `onEvent()` is an empty override stub — the method body is blank, never used, and never called. **Fix:** Delete the override. |

---

## Part 5 — Observability & Build

| ID | Severity | Status | Location | Issue |
|----|----------|--------|----------|-------|
| OBS-001 | MEDIUM | `[ ] Not Fixed` | Whole codebase | No crash reporting, no structured logging, no analytics. Cannot diagnose production failures or detect attacks. **Fix:** Integrate Sentry or Firebase Crashlytics; add `dart:developer` log calls at all error boundaries. |
| OBS-002 | MEDIUM | `[ ] Not Fixed` | Whole codebase | Magic numbers used throughout for durations and port ranges: `Duration(seconds: 5)` (ping), `Duration(seconds: 2)` (timeout), `Duration(seconds: 10)` (reconnect), ports `1024–65535`. **Fix:** Extract to named constants in `constant.dart`. |
| OBS-003 | MEDIUM | `[ ] Not Fixed` | [lib/login/login.dart:26-27](lib/login/login.dart#L26-L27) | `signInSilently()` called in two places: `initState()` and `_signInWithGoogle()`. Potential race condition on app start. **Fix:** Call only once, in `initState()`, and handle result. |

---

## Summary

| Category | Critical | High | Medium | Low | Total |
|----------|----------|------|--------|-----|-------|
| Security | 8 | 3 | 1 | — | **12** |
| Reliability | — | 8 | 3 | — | **11** |
| Architecture | 2 | 4 | 3 | — | **9** |
| Dead Code | — | — | 1 | 8 | **9** |
| Observability/Build | — | — | 3 | — | **3** |
| **Total** | **10** | **15** | **11** | **8** | **44** |

**Not Fixed:** 44 · **Fixed:** 0 · **No Longer Applicable:** 0

---

## Changelog

| Date | ID | Change |
|------|----|--------|
| 2026-04-02 | ALL | Initial registry created from audit + deep analysis |
| 2026-04-02 | REL-011, DC-008, DC-009 | Added 3 new issues from PDF audit report (upload timeout, Apple sign-in dead code, onEvent stub) |
| 2026-04-02 | ARCH-001, ARCH-002, ARCH-003, ARCH-004, ARCH-005 | Enriched with exact line numbers from PDF audit |
| 2026-04-02 | REL-002, REL-008, REL-010 | Merged complementary detail from PDF (login.dart line refs, WS connect timeout, full empty-catch inventory) |
