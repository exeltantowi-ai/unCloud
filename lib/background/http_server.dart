// lib/background/http_server_service.dart
// Versi HTTP-only: Tanpa TCP socket, full REST-like server.
// HP1 berfungsi sebagai server HTTP yang menyediakan endpoint /ping, /folders, dan /files.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:disk_space_plus/disk_space_plus.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:image/image.dart';
import 'package:mime/mime.dart';
import 'package:path/path.dart' as p;
import 'package:uncloud_app/components/session.dart';
import 'package:uncloud_app/helper/helper.dart';
import 'package:uncloud_app/platform/platform_service_factory.dart';

// ── Upload session state ────────────────────────────────────────────────────
class _UploadSession {
  final String sessionId;
  final Map<String, String> tokens; // fileId → token
  final String sub;
  final String dest;
  bool cancelled = false;

  _UploadSession({
    required this.sessionId,
    required this.tokens,
    required this.sub,
    required this.dest,
  });
}

// ── Simple unique-ID helper (no package needed) ──────────────────────────────
String _newId() =>
    DateTime.now().microsecondsSinceEpoch.toRadixString(36) +
    (DateTime.now().hashCode ^ Object.hash(Object(), Object()))
        .abs()
        .toRadixString(36);

class HttpServerHandler extends TaskHandler {
  HttpServer? _httpServer;
  late int _port;
  String _googleID = '';
  String _deviceId = '';
  String _sdCardPath = ''; // empty string means no SD card
  final Map<String, _UploadSession> _sessions = {};

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    // Ambil argumen dari startService (mis. "PORT:50505")
    final args = await FlutterForegroundTask.getData<String>(key: 'args');
    final parsed = (args ?? '').split(':');
    _port = parsed.length == 2 ? int.tryParse(parsed[1]) ?? 50505 : 50505;

    // Read Google ID passed from main isolate
    _googleID =
        await FlutterForegroundTask.getData<String>(key: 'googleID') ?? '';
    // Fallback to SharedPreferences if not passed explicitly
    if (_googleID.isEmpty) {
      _googleID = await Preference.getGoogleID();
    }

    // Read device identity and SD card path saved before service start
    _deviceId =
        await FlutterForegroundTask.getData<String>(key: 'deviceId') ?? '';
    _sdCardPath =
        await FlutterForegroundTask.getData<String>(key: 'sdCardPath') ?? '';

    await _startHttpServer();

    FlutterForegroundTask.updateService(
      notificationTitle: 'unCloud running',
      notificationText: 'Listening on HTTP port $_port',
    );
  }

  // Diperlukan oleh TaskHandler (boleh kosong jika tidak dipakai)
  Future<void> onEvent(DateTime timestamp) async {}

  @override
  Future<void> onRepeatEvent(DateTime timestamp) async {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    await _httpServer?.close();
  }

  Future<void> _startHttpServer() async {
    await _httpServer?.close(force: true);
    _httpServer = await HttpServer.bind(InternetAddress.anyIPv4, _port);
    unawaited(_handleRequests());
  }

  Future<void> _handleRequests() async {
    if (_httpServer == null) return;
    // Accept requests concurrently — each request is dispatched as its own async task.
    // Critical for large uploads: the accept loop must not block on individual requests.
    await for (final req in _httpServer!) {
      unawaited(_handleOneRequest(req));
    }
  }

  Future<void> _handleOneRequest(HttpRequest req) async {
    try {
      _addCors(req);
        final path = req.uri.path;

        // ───────────────────────────────
        // 🧩 OPTIONS (preflight)
        // ───────────────────────────────
        if (req.method == 'OPTIONS') {
          req.response.statusCode = HttpStatus.noContent;
          await req.response.close();
          return;
        }

        // ───────────────────────────────
        // 🔹 GET /ping → info server
        // ───────────────────────────────
        if (req.method == 'GET' && path == '/ping') {
          final qp = req.uri.queryParameters;

          var googleIDConnect = qp['sub'] ?? '';
          if (_googleID.isNotEmpty && _googleID != googleIDConnect) {
            _json(req, {'error': 'Invalid Email'}, status: 403);
            return;
          }

          await FlutterForegroundTask.saveData(
            key: 'client_count_$_port',
            value: "1",
          );

          final info = await buildDeviceInfo();
          double? freeSpace = await DiskSpacePlus().getFreeDiskSpace;
          double? totalSpace = await DiskSpacePlus().getTotalDiskSpace;
          info['ip'] = await getLocalIpAddress();
          info['port'] = _port;
          info['freeSpace'] = freeSpace;
          info['totalSpace'] = totalSpace;
          info['deviceId'] = _deviceId;
          info['sdCardPath'] =
              _sdCardPath.isNotEmpty ? _sdCardPath : null;
          // SD card space: not available from DiskSpacePlus in isolate;
          // sender uses sdCardPath presence to show picker, space shown from cached data
          info['sdFreeSpace'] = null;
          info['sdTotalSpace'] = null;
          _json(req, info);
          return;
        }

        // ───────────────────────────────
        // 🔹 GET /folders → list root folders
        // ───────────────────────────────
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

        // ───────────────────────────────
        // 🔹 GET /folders/sub?sub=FolderName → list subfolders
        // ───────────────────────────────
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

        // ───────────────────────────────
        // 🔹 POST /client-info → save device info from HP2
        // ───────────────────────────────
        if (req.method == 'POST' && path == '/client-info') {
          final bodyStr = await utf8.decoder.bind(req).join();

          Map<String, dynamic> data;
          try {
            data = jsonDecode(bodyStr) as Map<String, dynamic>;
          } catch (_) {
            _json(req, {'error': 'Invalid JSON'}, status: 400);
            return;
          }

          // Tambahkan metadata
          data['ip'] = req.connectionInfo?.remoteAddress.address ??
              data['ip'] ??
              '0.0.0.0';
          data['timestamp'] = DateTime.now().toIso8601String();

          await Preference.addConnection({
            'deviceName': data['deviceName'] ?? 'Unknown',
            'ip': data['ip'],
            'port': _port,
            'port_server': _port,
            'os': data['os'] ?? 'Unknown',
            'osVersion': data['osVersion'] ?? '',
            'timestamp': data['timestamp'],
          }, "Client_Connection");

          _json(req, {'status': 'ok', 'message': 'Client info saved'});
          return;
        }

        // ───────────────────────────────
        // 🔹 GET /image?path=... → full image stream
        // ───────────────────────────────
        if (req.method == 'GET' && path == '/image') {
          final qp = req.uri.queryParameters;
          final pathParam = qp['path'];

          if (pathParam == null || pathParam.isEmpty) {
            _json(req, {'error': 'Missing query parameter: path'}, status: 400);
            return;
          }

          final file = await resolveUnderUncloud(pathParam);
          if (file == null) {
            _json(req, {'error': 'File not found or invalid path'},
                status: 404);
            return;
          }

          final mime = lookupMimeType(file.path) ?? 'application/octet-stream';
          _addCors(req);
          req.response
            ..statusCode = 200
            ..headers.contentType = ContentType.parse(mime);
          await req.response.addStream(file.openRead());
          await req.response.close();
          return;
        }

        // ───────────────────────────────
        // 🔹 GET /thumbnail?path=...&w=320&h=320 → compressed preview
        // ───────────────────────────────
        if (req.method == 'GET' && path == '/thumbnail') {
          final qp = req.uri.queryParameters;
          final pathParam = qp['path'];
          final w = int.tryParse(qp['w'] ?? '320') ?? 320;
          final h = int.tryParse(qp['h'] ?? '320') ?? 320;

          if (pathParam == null || pathParam.isEmpty) {
            _json(req, {'error': 'Missing path'}, status: 400);
            return;
          }

          final decoded = Uri.decodeComponent(pathParam);
          final basePath =
              await PlatformServiceFactory.instance.getStorageBasePath();
          final file = decoded.startsWith('/storage/')
              ? File(decoded)
              : File('$basePath/$decoded');

          if (!await file.exists()) {
            _json(req, {'error': 'File not found'}, status: 404);
            return;
          }

          final bytes = await file.readAsBytes();
          final img = decodeImage(bytes);
          if (img == null) {
            _json(req, {'error': 'Invalid image'}, status: 415);
            return;
          }

          final thumb =
              copyResize(img, width: w, height: h, maintainAspect: true);
          final out = encodeJpg(thumb, quality: 80);

          _addCors(req);
          req.response
            ..statusCode = 200
            ..headers.contentType = ContentType('image', 'jpeg')
            ..add(out);
          await req.response.close();
          return;
        }

        // ───────────────────────────────
        // 🔹 POST /POST/mkdir → create folder
        // ───────────────────────────────
        if (req.method == 'POST' && path == '/mkdir') {
          // 1) { "fullPath": "Album/Wisuda/Baru" }
          final bodyStr = await utf8.decoder.bind(req).join();
          Map<String, dynamic> data;
          try {
            data = jsonDecode(bodyStr) as Map<String, dynamic>;
          } catch (_) {
            _json(req, {'error': 'Invalid JSON'}, status: 400);

            await req.response.close();
            return;
          }

          final fullPath = (data['fullPath'] as String?)?.trim();

          String? targetRelPath;
          if (fullPath != null && fullPath.isNotEmpty) {
            targetRelPath =
                fullPath; // relatif dari Uncloud atau absolut, akan dinormalisasi
          } else {
            _json(req, {'error': 'Provide "fullPath" or ("path"+"name")'},
                status: 400);

            await req.response.close();
            return;
          }

          final targetDir = await resolveUnderUncloudDir(targetRelPath);
          if (targetDir == null) {
            _json(req, {'error': 'Invalid target path'}, status: 400);

            await req.response.close();
            return;
          }

          if (await targetDir.exists()) {
            _json(
                req,
                {
                  'status': 'exists',
                  'path': targetDir.path,
                  'name': p.basename(targetDir.path),
                },
                status: 409);
            await req.response.close();
            return;
          }

          try {
            final created = await targetDir.create(recursive: true);
            final stat = await created.stat();
            _json(
                req,
                {
                  'status': 'created',
                  'path': created.path,
                  'name': p.basename(created.path),
                  'modified': stat.modified.toIso8601String(),
                  'type': 'folder',
                },
                status: 201);
            await req.response.close();
            return;
          } catch (e) {
            _json(req,
                {'error': 'Failed to create folder', 'message': e.toString()},
                status: 500);
            await req.response.close();
            return;
          }
        }

        // ───────────────────────────────────────────────────────────────────
        // 🔹 POST /prepare-upload
        //    Phase 1: sender announces files, receiver issues session + tokens
        // ───────────────────────────────────────────────────────────────────
        if (req.method == 'POST' && path == '/prepare-upload') {
          final bodyStr = await utf8.decoder.bind(req).join();
          Map<String, dynamic> body;
          try {
            body = jsonDecode(bodyStr) as Map<String, dynamic>;
          } catch (_) {
            _json(req, {'error': 'Invalid JSON'}, status: 400);
            return;
          }

          final googleIdReq = (body['googleId'] as String?) ?? '';
          if (_googleID.isNotEmpty && _googleID != googleIdReq) {
            _json(req, {'error': 'Invalid Email'}, status: 403);
            return;
          }

          // Reject if a session is already in progress
          final active = _sessions.values.where((s) => !s.cancelled);
          if (active.isNotEmpty) {
            _json(req, {'error': 'Receiver busy'}, status: 409);
            return;
          }

          final files = (body['files'] as List?)
              ?.map((e) => e as Map<String, dynamic>)
              .toList() ?? [];
          if (files.isEmpty) {
            _json(req, {'error': 'No files declared'}, status: 400);
            return;
          }

          final sub = (body['sub'] as String?) ?? '';
          final dest = (body['dest'] as String?) ?? 'internal';
          final sessionId = _newId();
          final tokens = <String, String>{};
          for (final f in files) {
            final fileId = f['fileId'] as String? ?? _newId();
            tokens[fileId] = _newId();
          }

          _sessions[sessionId] = _UploadSession(
            sessionId: sessionId,
            tokens: tokens,
            sub: sub,
            dest: dest,
          );

          _json(req, {'sessionId': sessionId, 'tokens': tokens});
          return;
        }

        // ───────────────────────────────────────────────────────────────────
        // 🔹 POST /upload?sessionId=&fileId=&token=
        //    Phase 2: raw binary body, one request per file — zero RAM buffer
        // ───────────────────────────────────────────────────────────────────
        if (req.method == 'POST' && path == '/upload') {
          final qp = req.uri.queryParameters;
          final sessionId = qp['sessionId'] ?? '';
          final fileId = qp['fileId'] ?? '';
          final token = qp['token'] ?? '';

          final session = _sessions[sessionId];
          if (session == null || session.cancelled) {
            _json(req, {'error': 'Invalid or expired session'}, status: 403);
            return;
          }
          if (session.tokens[fileId] != token) {
            _json(req, {'error': 'Invalid token'}, status: 403);
            return;
          }

          // Resolve destination directory
          final String activeBase;
          if (session.dest == 'sdcard' && _sdCardPath.isNotEmpty) {
            activeBase = p.normalize(_sdCardPath);
          } else {
            activeBase = p.normalize(uncloudBase.absolute.path);
          }
          final destDirPath = session.sub.isEmpty
              ? activeBase
              : p.normalize(p.join(activeBase, session.sub));
          if (!destDirPath.startsWith(activeBase)) {
            _json(req, {'error': 'Invalid sub path'}, status: 400);
            return;
          }
          await Directory(destDirPath).create(recursive: true);

          // Sanitise filename from Content-Disposition or fileId
          var filename = req.headers.value('x-file-name') ?? fileId;
          try {
            filename = Uri.decodeComponent(filename);
          } catch (_) {}
          filename = filename.split('\\').last.split('/').last;
          if (filename.isEmpty) filename = fileId;

          final outPath = p.normalize(p.join(destDirPath, filename));
          if (!outPath.startsWith(activeBase)) {
            _json(req, {'error': 'Invalid filename'}, status: 400);
            return;
          }

          // Stream bytes directly from request to disk.
          // IOSink.add() is non-blocking — each chunk is handed to the OS
          // kernel immediately without awaiting the write. Internal storage
          // writes at 100-500 MB/s while LAN delivers at 10-50 MB/s, so the
          // disk always outpaces the network. No OOM risk, and the TCP receive
          // window stays open at full speed.
          // (Awaiting each write, e.g. RandomAccessFile.writeFrom, would block
          // the chunk-read loop and halve throughput on fast WiFi.)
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
          if (session.tokens.isEmpty) _sessions.remove(sessionId);

          _json(req, {'status': 'ok'});
          return;
        }

        // ───────────────────────────────────────────────────────────────────
        // 🔹 POST /cancel?sessionId=
        // ───────────────────────────────────────────────────────────────────
        if (req.method == 'POST' && path == '/cancel') {
          final sessionId = req.uri.queryParameters['sessionId'] ?? '';
          final session = _sessions[sessionId];
          if (session != null) {
            session.cancelled = true;
            _sessions.remove(sessionId);
          }
          _json(req, {'status': 'cancelled'});
          return;
        }

        // ───────────────────────────────
        // 🔹 GET /file?path=
        //    Terima files (multipart/form-data)
        // ───────────────────────────────
        if (req.method == 'GET' && path == '/file') {
          final filePath = req.uri.queryParameters['path'];
          if (filePath == null) {
            req.response.statusCode = HttpStatus.badRequest;
            req.response.write('Missing path');
            await req.response.close();
            return;
          }

          final file = File(filePath);
          if (!await file.exists()) {
            req.response.statusCode = HttpStatus.notFound;
            req.response.write('File not found');
            await req.response.close();
            return;
          }

          // 🔹 deteksi mime type biar bisa dibuka sesuai format
          final mimeType =
              lookupMimeType(file.path) ?? 'application/octet-stream';
          req.response.headers.contentType = ContentType.parse(mimeType);
          await req.response.addStream(file.openRead());
          await req.response.close();
          return;
        }

        // ───────────────────────────────
        // ❌ Default 404
        // ───────────────────────────────
        _json(req, {'error': 'Not Found', 'path': path}, status: 404);
      } catch (e) {
        _json(
          req,
          {'error': 'Internal Server Error', 'message': e.toString()},
          status: 500,
        );
      }
  }

  void _addCors(HttpRequest req) {
    req.response.headers.add('Access-Control-Allow-Origin', '*');
    req.response.headers.add('Access-Control-Allow-Methods',
        'GET, POST, OPTIONS'); // ← pastikan POST ada
    req.response.headers
        .add('Access-Control-Allow-Headers', 'Origin, Content-Type, Accept');
  }

  void _json(HttpRequest req, Object body, {int status = 200}) {
    req.response.statusCode = status;
    req.response.headers.contentType = ContentType.json;
    req.response.write(jsonEncode(body));
    req.response.close();
  }

  static const _syncFolderName = 'File Synchronization';

  Future<List<Map<String, dynamic>>> _listTopLevelFolders() async {
    final Directory dir = await getRootDir("");
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    // Ensure the sync folder exists on the Receiver
    final syncDir = Directory('${dir.path}/$_syncFolderName');
    if (!await syncDir.exists()) {
      await syncDir.create(recursive: true);
    }

    final List<Map<String, dynamic>> result = [];

    await for (final entity in dir.list(followLinks: false)) {
      final name = p.basename(entity.path);
      // Skip the sync folder here — we prepend it manually below
      if (name == _syncFolderName) continue;

      final stat = await entity.stat();

      if (entity is Directory) {
        result.add({
          'name': name,
          'modified': stat.modified.toIso8601String(),
          'path': entity.path,
          'type': 'folder',
          'locked': false,
        });
      } else if (entity is File) {
        final ext = p.extension(entity.path).toLowerCase();
        if (['.jpg', '.jpeg', '.png', '.webp', '.gif'].contains(ext)) {
          result.add({
            'name': name,
            'modified': stat.modified.toIso8601String(),
            'path': entity.path,
            'type': 'image',
            'size': stat.size,
          });
        } else if (isDocumentFile(ext)) {
          result.add({
            'name': name,
            'modified': stat.modified.toIso8601String(),
            'path': entity.path,
            'type': 'file',
            'size': stat.size,
          });
        }
      }
    }

    // Sort user folders by most-recently modified
    result.sort(
      (a, b) => (b['modified'] as String).compareTo(a['modified'] as String),
    );

    // Prepend the locked "File Synchronization" folder
    final syncStat = await syncDir.stat();
    result.insert(0, {
      'name': _syncFolderName,
      'modified': syncStat.modified.toIso8601String(),
      'path': syncDir.path,
      'type': 'folder',
      'locked': true, // client uses this to disable rename/delete
    });

    return result;
  }

  Future<List<Map<String, dynamic>>> _listSubLevelFolders(String sub) async {
    final Directory dir = await getRootDir(sub);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    final List<Map<String, dynamic>> result = [];

    await for (final entity in dir.list(followLinks: false)) {
      final stat = await entity.stat();

      if (entity is Directory) {
        // Tambahkan folder
        result.add({
          'name': p.basename(entity.path),
          'modified': stat.modified.toIso8601String(),
          'path': entity.path,
          'type': 'folder',
        });
      } else if (entity is File) {
        // Tambahkan hanya gambar
        final ext = p.extension(entity.path).toLowerCase();
        if (['.jpg', '.jpeg', '.png', '.webp', '.gif'].contains(ext)) {
          result.add({
            'name': p.basename(entity.path),
            'modified': stat.modified.toIso8601String(),
            'path': entity.path,
            'type': 'image',
            'size': stat.size,
          });
        } else if (isDocumentFile(ext)) {
          result.add({
            'name': p.basename(entity.path),
            'modified': stat.modified.toIso8601String(),
            'path': entity.path,
            'type': 'file',
            'size': stat.size,
          });
        }
      }
    }

    // Urutkan berdasarkan tanggal modified terbaru
    result.sort(
      (a, b) => (b['modified'] as String).compareTo(a['modified'] as String),
    );

    return result;
  }

  // Entry-point untuk mendaftarkan handler saat service dimulai.
  // Pastikan referensinya dipakai di pengaturan ForegroundTask kalian.
  @pragma('vm:entry-point')
  static void startCallback() {
    FlutterForegroundTask.setTaskHandler(HttpServerHandler());
  }
}
