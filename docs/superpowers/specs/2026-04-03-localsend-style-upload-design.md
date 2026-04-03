# LocalSend-Style Upload — Design Spec

**Date:** 2026-04-03

## Goal

Replace the broken multipart `/upload` endpoint with a two-phase raw-binary protocol
modelled on LocalSend. Fix OOM crashes on large files, support multiple concurrent files,
add per-file progress — without changing any other feature.

---

## Problem

`dio` `FormData` buffers the entire multipart body in RAM before sending.
A 2 GB file = 2 GB RAM spike → OOM crash on Android.
The receiver already streams correctly (`part.pipe(sink)`), so the bug is 100% sender-side.

---

## Solution: Two-Phase Raw-Binary Protocol

### Phase 1 — Announce (`POST /prepare-upload`)

Sender declares all files it wants to send. Receiver allocates a session and issues
one opaque token per file.

**Request body (JSON):**
```json
{
  "files": [
    { "fileId": "uuid1", "fileName": "video.mp4", "size": 2147483648, "mimeType": "video/mp4" },
    { "fileId": "uuid2", "fileName": "photo.jpg", "size": 4096000,    "mimeType": "image/jpeg" }
  ],
  "sub": "FolderName",
  "dest": "internal"
}
```

**Response 200:**
```json
{ "sessionId": "uuid-session", "tokens": { "uuid1": "token-a", "uuid2": "token-b" } }
```

**Response 409:** receiver busy (another session in progress).

---

### Phase 2 — Stream (`POST /upload?sessionId=&fileId=&token=&sub=&dest=`)

One HTTP request per file. Raw binary body. No multipart.

Headers:
```
Content-Type: video/mp4
Content-Length: 2147483648
```
Body: raw bytes from `File.openRead()` piped directly to the socket.

**Response 200:** `{ "status": "ok" }`
**Response 403:** invalid token / session expired.

---

### Cancel (`POST /cancel?sessionId=`)

Either side can call this to abort. Server removes session from memory.

---

## File Map

| Action | File | What changes |
|--------|------|-------------|
| Modify | `lib/background/http_server.dart` | Remove multipart `/upload`; add `/prepare-upload`, `/upload` (raw), `/cancel` |
| Modify | `lib/file_manager/file_manager.dart` | Remove `dio`; replace `uploadFiles()` with two-phase `dart:io` streaming |

---

## Receiver Session State (in-memory)

```dart
class _UploadSession {
  final String sessionId;
  final Map<String, String> tokens;   // fileId → token
  final String sub;
  final String dest;
  bool cancelled = false;
}
Map<String, _UploadSession> _sessions = {};
```

Sessions are removed after all files complete or on `/cancel`.

---

## Sender Concurrency

Max 3 concurrent uploads via a simple `_Semaphore(3)` class.
Each file's upload runs in its own async task — `Future.wait(futures)` collects all.

## Progress

A `StreamTransformer` counts bytes as they pass through `File.openRead()`.
Progress is shown via a persistent `SnackBar` with `LinearProgressIndicator`.
Updates every 100 ms to avoid UI jank.
