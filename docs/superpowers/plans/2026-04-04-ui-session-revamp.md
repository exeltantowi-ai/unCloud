# UI & Session Revamp Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix 5 issues: wrong device widget, device list leaking into Receiving mode, missing Google-ID auth enforcement, new devices bypassing confirmation, and no upload cancel button.

**Architecture:** All changes are in three existing files. No new files. Two service changes (http_server.dart), one page change (file_manager.dart), and one large dashboard change (dashboard.dart).

**Tech Stack:** Flutter/Dart, package:http, dart:io, SharedPreferences

**Spec:** `docs/superpowers/specs/2026-04-04-ui-session-revamp-design.md`

---

## File Map

| Action | Path | What changes |
|--------|------|-------------|
| Modify | `lib/background/http_server.dart` | Auth guards on /folders, /folders/sub, /prepare-upload; partial file cleanup on cancel |
| Modify | `lib/file_manager/file_manager.dart` | Pass auth on /folders; cancel flag + ✕ button on SnackBar |
| Modify | `lib/file_manager/file_manager_sub.dart` | Pass auth on /folders/sub; pass dest to uploadFiles |
| Modify | `lib/dashboard/dashboard.dart` | Pre-ping auth filter; Receiving mode cleanup; unified device card; remove auto-save; new device confirm dialog |

---

## Task 1: Server-side auth guards

**Files:** `lib/background/http_server.dart`

- [ ] **Step 1: Add auth check to `/folders` handler**

Find:
```dart
        if (req.method == 'GET' && path == '/folders') {
          final items = await _listTopLevelFolders();
          _json(req, items);
          return;
        }
```

Replace with:
```dart
        if (req.method == 'GET' && path == '/folders') {
          final authId = req.uri.queryParameters['auth'] ?? '';
          if (_googleID.isNotEmpty && _googleID != authId) {
            _json(req, {'error': 'Invalid Email'}, status: 403);
            return;
          }
          final items = await _listTopLevelFolders();
          _json(req, items);
          return;
        }
```

- [ ] **Step 2: Add auth check to `/folders/sub` handler**

Find:
```dart
        if (req.method == 'GET' && path == '/folders/sub') {
          final qp = req.uri.queryParameters;
          final items = await _listSubLevelFolders(qp['sub'] ?? '');
          _json(req, items);
          return;
        }
```

Replace with:
```dart
        if (req.method == 'GET' && path == '/folders/sub') {
          final qp = req.uri.queryParameters;
          final authId = qp['auth'] ?? '';
          if (_googleID.isNotEmpty && _googleID != authId) {
            _json(req, {'error': 'Invalid Email'}, status: 403);
            return;
          }
          final items = await _listSubLevelFolders(qp['sub'] ?? '');
          _json(req, items);
          return;
        }
```

- [ ] **Step 3: Add auth check to `/prepare-upload` handler and partial file cleanup to `/upload`**

In the `/prepare-upload` handler, find the block after JSON parsing:
```dart
          // Reject if a session is already in progress
          final active = _sessions.values.where((s) => !s.cancelled);
```

Insert the auth check immediately before that line:
```dart
          final googleIdReq = (body['googleId'] as String?) ?? '';
          if (_googleID.isNotEmpty && _googleID != googleIdReq) {
            _json(req, {'error': 'Invalid Email'}, status: 403);
            return;
          }

          // Reject if a session is already in progress
          final active = _sessions.values.where((s) => !s.cancelled);
```

Then in the `/upload` handler, find the section after `sink.flush()` and `sink.close()`:
```dart
          final sink = File(outPath).openWrite();
          try {
            await for (final chunk in req) {
              sink.add(chunk);
            }
            await sink.flush();
          } finally {
            await sink.close();
          }

          // Remove token so it can't be reused
          session.tokens.remove(fileId);
```

Replace with:
```dart
          final sink = File(outPath).openWrite();
          try {
            await for (final chunk in req) {
              sink.add(chunk);
            }
            await sink.flush();
          } finally {
            await sink.close();
          }

          // If sender cancelled mid-stream, delete the partial file
          if (session.cancelled) {
            try { await File(outPath).delete(); } catch (_) {}
            _json(req, {'error': 'Cancelled'}, status: 409);
            return;
          }

          // Remove token so it can't be reused
          session.tokens.remove(fileId);
```

- [ ] **Step 4: Build verify**

```
cd C:\Users\exelt\Documents\Project\unCloud && C:\flutter\bin\flutter.bat build apk --debug 2>&1 | tail -8
```

Expected: `BUILD SUCCESSFUL`. Fix any errors before continuing.

---

## Task 2: Client passes auth on folder requests

**Files:** `lib/file_manager/file_manager.dart`, `lib/file_manager/file_manager_sub.dart`

- [ ] **Step 1: Add `_googleId` field and fetch in `FolderListPage` initState**

In `_FolderListPageState`, add the field after existing fields:
```dart
  String ip = "";
  int port = 0;
  String _googleId = '';    // NEW
```

In `initState()`, find:
```dart
    ip = widget.ip;
    port = widget.port;
    _searchController.addListener(() => setState(() {}));
    _fetchFolderList();
```

Replace with:
```dart
    ip = widget.ip;
    port = widget.port;
    _searchController.addListener(() => setState(() {}));
    Preference.getGoogleID().then((id) {
      _googleId = id;
      _fetchFolderList();
    });
```

- [ ] **Step 2: Pass `?auth=` on `/folders` request in `_fetchFolderList()`**

Find:
```dart
      final url = 'http://$ip:$port/folders';
      final response = await http.get(Uri.parse(url));
```

Replace with:
```dart
      final url = 'http://$ip:$port/folders?auth=${Uri.encodeComponent(_googleId)}';
      final response = await http.get(Uri.parse(url));
```

- [ ] **Step 3: Pass `googleId` in `/prepare-upload` body in `uploadFiles()`**

Find:
```dart
      final prepBody = jsonEncode({'files': fileEntries, 'sub': sub ?? '', 'dest': dest});
```

Replace with:
```dart
      final prepBody = jsonEncode({'files': fileEntries, 'sub': sub ?? '', 'dest': dest, 'googleId': _googleId});
```

- [ ] **Step 4: Add auth to `SubFolderListPage` in `file_manager_sub.dart`**

In `_SubFolderListPageState`, add field:
```dart
  String sub = "";
  int port = 0;
  String _googleId = '';    // NEW
```

In `initState()`, find:
```dart
    ip = widget.ip;
    port = widget.port;
    sub = widget.sub;
    _searchController.addListener(() => setState(() {}));
    _fetchFolderList();
```

Replace with:
```dart
    ip = widget.ip;
    port = widget.port;
    sub = widget.sub;
    _searchController.addListener(() => setState(() {}));
    Preference.getGoogleID().then((id) {
      _googleId = id;
      _fetchFolderList();
    });
```

Then find `_fetchFolderList` in `file_manager_sub.dart` and add auth param to the URL. Search for `http.get` in that file and update the URL to include `&auth=${Uri.encodeComponent(_googleId)}`.

- [ ] **Step 5: Build verify**

```
cd C:\Users\exelt\Documents\Project\unCloud && C:\flutter\bin\flutter.bat build apk --debug 2>&1 | tail -8
```

Expected: `BUILD SUCCESSFUL`.

---

## Task 3: Auth pre-ping filter on UDP discovery

**Files:** `lib/dashboard/dashboard.dart`

- [ ] **Step 1: Wrap device-add logic in pre-ping check**

In `loadStorage()`, find the discovery listener block:
```dart
    DiscoveryService.discover().listen((discovered) async {
      if (!mounted) return;
      final host = discovered['host'] as String;
      final deviceId = discovered['deviceId'] as String? ?? '';
      final alreadyKnown = storagedevices.any((d) => d['ip'] == host);
      if (!alreadyKnown) {
        final isSaved = deviceId.isNotEmpty && await SavedSessionService.isSaved(deviceId);
        if (!mounted) return;
        setState(() {
          storagedevices.add({
```

Replace with:
```dart
    DiscoveryService.discover().listen((discovered) async {
      if (!mounted) return;
      final host = discovered['host'] as String;
      final port = discovered['port'] as int;
      final deviceId = discovered['deviceId'] as String? ?? '';
      final alreadyKnown = storagedevices.any((d) => d['ip'] == host);
      if (!alreadyKnown) {
        // Pre-ping: verify same Google account before showing device
        final googleID = await Preference.getGoogleID();
        try {
          final res = await http
              .get(Uri.parse('http://$host:$port/ping?sub=${Uri.encodeComponent(googleID)}'))
              .timeout(const Duration(seconds: 3));
          if (res.statusCode != 200) return; // 403 = different account, or other error
        } catch (_) {
          return; // timeout or unreachable — discard silently
        }
        final isSaved = deviceId.isNotEmpty && await SavedSessionService.isSaved(deviceId);
        if (!mounted) return;
        setState(() {
          storagedevices.add({
```

(The closing of the `storagedevices.add({...})` block and `setState` remain unchanged — only the opening is modified.)

- [ ] **Step 2: Build verify**

```
cd C:\Users\exelt\Documents\Project\unCloud && C:\flutter\bin\flutter.bat build apk --debug 2>&1 | tail -8
```

Expected: `BUILD SUCCESSFUL`.

---

## Task 4: Receiving mode — hide device list

**Files:** `lib/dashboard/dashboard.dart`

- [ ] **Step 1: Remove the `else` device-list branch from `build()`**

In `build()`, find the block that starts with:
```dart
              if (selectedIndex == 1) ...[
```
and ends with the matching `] else ...[` block containing `'List of available devices'`.

The entire `else` branch — from `] else ...[` through the closing `],` — must be deleted. After this change, the layout inside the `Column` for `selectedIndex == 0` shows only `_buildStorageCard()` (already at line 917). Nothing else.

The `build()` column children should end like this after the edit:
```dart
              if (selectedIndex == 0) _buildStorageCard(),
              const SizedBox(height: 20),
              if (selectedIndex == 1) ...[
                DefaultTabController(
                  // ... tabs ...
                ),
              ],
              // ← nothing here for selectedIndex == 0
            ],
          ),
        ),
      ),
    );
  }
```

- [ ] **Step 2: Build verify**

```
cd C:\Users\exelt\Documents\Project\unCloud && C:\flutter\bin\flutter.bat build apk --debug 2>&1 | tail -8
```

Expected: `BUILD SUCCESSFUL`.

---

## Task 5: Unified device card widget

**Files:** `lib/dashboard/dashboard.dart`

- [ ] **Step 1: Add `_buildDeviceCard()` method**

Add this private method to `_DashboardScreenState`, after the `_buildStorageRow()` method:

```dart
  Widget _buildDeviceCard({
    required String deviceName,
    required bool isOnline,
    required double freeSpaceMB,
    required double totalSpaceMB,
    bool isSaved = true,
    VoidCallback? onTap,
    VoidCallback? onDelete,
  }) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      leading: Stack(
        children: [
          const Icon(Icons.phone_android, size: 36, color: Colors.black87),
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: isOnline ? Colors.green : Colors.grey,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
              ),
            ),
          ),
        ],
      ),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(deviceName, style: const TextStyle(fontWeight: FontWeight.w600)),
          Row(
            children: [
              Container(
                margin: const EdgeInsets.only(top: 2),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: isOnline ? Colors.green.shade50 : Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isOnline ? Colors.green : Colors.grey.shade400,
                    width: 1,
                  ),
                ),
                child: Text(
                  isOnline ? 'Online' : 'Offline',
                  style: TextStyle(
                    color: isOnline ? Colors.green[800] : Colors.grey,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              if (isOnline) ...[
                const SizedBox(width: 8),
                const Text('Internal Storage',
                    style: TextStyle(color: Colors.black, fontSize: 12)),
              ],
              if (!isSaved) ...[
                const SizedBox(width: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.orange.shade50,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Text('New',
                      style: TextStyle(
                          fontSize: 11, color: Colors.deepOrange)),
                ),
              ],
            ],
          ),
          if (isOnline && totalSpaceMB > 0)
            StorageBar(freeSpace: freeSpaceMB, totalSpace: totalSpaceMB),
        ],
      ),
      trailing: isSaved && onDelete != null
          ? IconButton(
              icon: const Icon(Icons.delete_outline, color: Colors.red, size: 20),
              onPressed: onDelete,
            )
          : null,
      onTap: onTap,
    );
  }
```

- [ ] **Step 2: Rewrite `_buildSavedSessionsTab()` to use `_buildDeviceCard()`**

Replace the entire `itemBuilder` inside `_buildSavedSessionsTab()` ListView.separated with:

```dart
      itemBuilder: (context, i) {
        final session = _savedSessions[i];
        final liveDevice = storagedevices.firstWhere(
          (d) => d['deviceId'] == session.deviceId,
          orElse: () => {},
        );
        final isOnline = liveDevice.isNotEmpty && liveDevice['disconnect'] == false;
        return _buildDeviceCard(
          deviceName: session.deviceName,
          isOnline: isOnline,
          freeSpaceMB: (liveDevice['freeSpace'] as double? ?? 0.0),
          totalSpaceMB: (liveDevice['totalSpace'] as double? ?? 0.0),
          isSaved: true,
          onTap: isOnline
              ? () => _handleSavedSessionTap(session, liveDevice)
              : () => ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                    content: Text(
                        'Device not on this WiFi. Ask them to open unCloud on the same network.'),
                  )),
          onDelete: () async {
            await SavedSessionService.delete(session.deviceId);
            final updated = await SavedSessionService.loadAll();
            setState(() {
              _savedSessions = updated;
              if (_savedSessions.isEmpty) _sendingTabIndex = 1;
            });
          },
        );
      },
```

- [ ] **Step 3: Rewrite `_buildNewDevicesTab()` to use `_buildDeviceCard()`**

Replace the entire `itemBuilder` inside `_buildNewDevicesTab()` ListView.separated with:

```dart
      itemBuilder: (context, i) {
        final d = newDevices[i];
        return _buildDeviceCard(
          deviceName: d['deviceName'] as String? ?? 'Unknown',
          isOnline: d['disconnect'] == false,
          freeSpaceMB: d['freeSpace'] as double? ?? 0.0,
          totalSpaceMB: d['totalSpace'] as double? ?? 0.0,
          isSaved: false,
          onTap: () => _showNewDeviceConfirmDialog(d),
        );
      },
```

- [ ] **Step 4: Remove unused `_formatDate()` method**

Delete the entire `_formatDate()` method (it was only used for "Last seen" text which is now removed):
```dart
  String _formatDate(String iso) {
    try {
      final dt = DateTime.parse(iso);
      final diff = DateTime.now().difference(dt);
      if (diff.inDays == 0) return 'today';
      if (diff.inDays == 1) return 'yesterday';
      return '${diff.inDays} days ago';
    } catch (_) {
      return '';
    }
  }
```

- [ ] **Step 5: Build verify**

```
cd C:\Users\exelt\Documents\Project\unCloud && C:\flutter\bin\flutter.bat build apk --debug 2>&1 | tail -8
```

Expected: `BUILD SUCCESSFUL`.

---

## Task 6: Remove auto-save + add new device confirm dialog

**Files:** `lib/dashboard/dashboard.dart`

- [ ] **Step 1: Replace auto-save block in `reconnect()` with update-only**

Find the block in `reconnect()` that starts with:
```dart
            // Save/update session for Sending tab
            final deviceId = d['deviceId'] as String? ?? '';
            if (deviceId.isNotEmpty) {
              final alreadySaved = await SavedSessionService.isSaved(deviceId);
              if (!alreadySaved) {
                await SavedSessionService.save(SavedSession(
```

Replace the entire block (through the closing `}` of `if (deviceId.isNotEmpty)`) with:

```dart
            // Update IP/port for already-saved sessions (DHCP resilience).
            // New devices are only saved via explicit user confirmation dialog.
            final deviceId = d['deviceId'] as String? ?? '';
            if (deviceId.isNotEmpty && await SavedSessionService.isSaved(deviceId)) {
              await SavedSessionService.update(
                deviceId,
                newIP: d['ip'] as String,
                newPort: d['port'] as int,
                internalFree: d['freeSpace'] as double?,
                sdFree: d['sdFreeSpace'] as double?,
                hasSDCard: d['sdCardPath'] != null,
              );
              d['isSaved'] = true;
              final updated = await SavedSessionService.loadAll();
              if (mounted) setState(() => _savedSessions = updated);
            }
```

- [ ] **Step 2: Add `_showNewDeviceConfirmDialog()` method**

Add this method to `_DashboardScreenState`, after `_openFolderBrowser()`:

```dart
  void _showNewDeviceConfirmDialog(Map<String, dynamic> d) {
    final deviceName = d['deviceName'] as String? ?? 'Unknown';
    final ip = (d['ip'] ?? '').toString();
    final port = d['port'] as int? ?? 0;
    final freeSpaceMB = d['freeSpace'] as double? ?? 0.0;
    final deviceId = d['deviceId'] as String? ?? '';

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Connect to $deviceName?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('This device will be saved for quick access next time.'),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.grey.shade100,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  const Icon(Icons.phone_android, size: 28),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(deviceName,
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text(
                        '${(freeSpaceMB / 1024).toStringAsFixed(1)} GB free',
                        style: const TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              if (deviceId.isNotEmpty) {
                await SavedSessionService.save(SavedSession(
                  deviceId: deviceId,
                  deviceName: deviceName,
                  lastKnownIP: ip,
                  lastKnownPort: port,
                  lastConnectedAt: DateTime.now().toIso8601String(),
                  hasSDCard: d['sdCardPath'] != null,
                  lastSDFreeSpace: d['sdFreeSpace'] as double?,
                  lastInternalFreeSpace: freeSpaceMB,
                ));
                d['isSaved'] = true;
                final updated = await SavedSessionService.loadAll();
                if (mounted) {
                  setState(() {
                    _savedSessions = updated;
                    _sendingTabIndex = 0; // switch to Saved tab
                  });
                }
              }
              _openFolderBrowser(ip: ip, port: port, dest: 'internal');
            },
            child: const Text('Save & Connect'),
          ),
        ],
      ),
    );
  }
```

- [ ] **Step 3: Build verify**

```
cd C:\Users\exelt\Documents\Project\unCloud && C:\flutter\bin\flutter.bat build apk --debug 2>&1 | tail -8
```

Expected: `BUILD SUCCESSFUL`.

---

## Task 7: Cancel upload — ✕ button + receiver cleanup

**Files:** `lib/file_manager/file_manager.dart`

- [ ] **Step 1: Add cancellation state to `_FolderListPageState`**

After the existing fields (`_isLoading`, `_searchQuery`, etc.), add:
```dart
  bool _uploadCancelled = false;
  String? _uploadSessionId;
  String? _uploadBaseUrl;
```

- [ ] **Step 2: Store sessionId + base URL after prepare-upload, reset flag at start**

In `uploadFiles()`, at the very top after `if (filePaths.isEmpty) return;`, add:
```dart
    _uploadCancelled = false;
    _uploadSessionId = null;
    _uploadBaseUrl = null;
```

After `final sessionId = prepJson['sessionId'] as String;`, add:
```dart
      _uploadSessionId = sessionId;
      _uploadBaseUrl = base;
```

- [ ] **Step 3: Check `_uploadCancelled` in chunk generator and per-file loop**

In the `countingStream` generator, find:
```dart
          const readChunkSize = 4 * 1024 * 1024; // 4 MB
          var lastUpdateMs = 0;
          final countingStream = () async* {
            final raf = await file.open();
            try {
              while (true) {
                final chunk = await raf.read(readChunkSize);
                if (chunk.isEmpty) break;
```

Replace with:
```dart
          const readChunkSize = 4 * 1024 * 1024; // 4 MB
          var lastUpdateMs = 0;
          final countingStream = () async* {
            final raf = await file.open();
            try {
              while (true) {
                if (_uploadCancelled) break;
                final chunk = await raf.read(readChunkSize);
                if (chunk.isEmpty) break;
```

Also, at the start of each per-file future (inside `fileEntries.map((entry) async {`), add a check after `await sem.acquire();`:
```dart
        await sem.acquire();
        try {
          if (_uploadCancelled) return; // skip if cancelled before we start
```

- [ ] **Step 4: Add `_cancelUpload()` method**

Add this method to `_FolderListPageState`:

```dart
  Future<void> _cancelUpload() async {
    _uploadCancelled = true;
    final sid = _uploadSessionId;
    final base = _uploadBaseUrl;
    _uploadSessionId = null;
    if (sid != null && base != null) {
      try {
        await http
            .post(Uri.parse('$base/cancel?sessionId=${Uri.encodeComponent(sid)}'))
            .timeout(const Duration(seconds: 3));
      } catch (_) {}
    }
    if (mounted) {
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Upload cancelled')),
      );
    }
  }
```

- [ ] **Step 5: Add ✕ button to SnackBar**

Find the SnackBar `content` builder. Inside the `Row` that contains the filename text and percentage, find:
```dart
                      Text(
                        '${(prog.totalFraction * 100).toStringAsFixed(0)}%',
                        style: const TextStyle(color: Colors.white70, fontSize: 12),
                      ),
```

Replace with:
```dart
                      Text(
                        '${(prog.totalFraction * 100).toStringAsFixed(0)}%',
                        style: const TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                      const SizedBox(width: 4),
                      GestureDetector(
                        onTap: _cancelUpload,
                        child: Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            color: Colors.white24,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.close,
                              color: Colors.white70, size: 16),
                        ),
                      ),
```

- [ ] **Step 6: Build APK**

```
cd C:\Users\exelt\Documents\Project\unCloud && C:\flutter\bin\flutter.bat build apk --debug 2>&1 | tail -8
```

Expected: `BUILD SUCCESSFUL`. If errors, fix before continuing.

- [ ] **Step 7: Verify APK timestamp updated**

```
ls -la "/c/Users/exelt/Documents/Project/unCloud/build/app/outputs/flutter-apk/app-debug.apk"
```

Expected: modification time is within the last few minutes.
