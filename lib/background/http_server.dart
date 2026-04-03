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

class HttpServerHandler extends TaskHandler {
  HttpServer? _httpServer;
  late int _port;
  String _googleID = '';
  String _deviceId = '';
  String _sdCardPath = ''; // empty string means no SD card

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
  Future<void> onDestroy(DateTime timestamp) async {
    await _httpServer?.close();
  }

  Future<void> _startHttpServer() async {
    await _httpServer?.close(force: true);
    _httpServer = await HttpServer.bind(InternetAddress.anyIPv4, _port);
    unawaited(_handleRequests());
  }

  Future<void> _handleRequests() async {
    if (_httpServer == null) return;

    await for (final req in _httpServer!) {
      try {
        _addCors(req);
        final path = req.uri.path;

        // ───────────────────────────────
        // 🧩 OPTIONS (preflight)
        // ───────────────────────────────
        if (req.method == 'OPTIONS') {
          req.response.statusCode = HttpStatus.noContent;
          await req.response.close();
          continue;
        }

        // ───────────────────────────────
        // 🔹 GET /ping → info server
        // ───────────────────────────────
        if (req.method == 'GET' && path == '/ping') {
          final qp = req.uri.queryParameters;

          var googleIDConnect = qp['sub'] ?? '';
          if (_googleID.isNotEmpty && _googleID != googleIDConnect) {
            _json(req, {'error': 'Invalid Email'}, status: 403);
            continue;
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
          continue;
        }

        // ───────────────────────────────
        // 🔹 GET /folders → list root folders
        // ───────────────────────────────
        if (req.method == 'GET' && path == '/folders') {
          final items = await _listTopLevelFolders();
          _json(req, items);
          continue;
        }

        // ───────────────────────────────
        // 🔹 GET /folders/sub?sub=FolderName → list subfolders
        // ───────────────────────────────
        if (req.method == 'GET' && path == '/folders/sub') {
          final qp = req.uri.queryParameters;
          final items = await _listSubLevelFolders(qp['sub'] ?? '');
          _json(req, items);
          continue;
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
            continue;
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
          continue;
        }

        // ───────────────────────────────
        // 🔹 GET /image?path=... → full image stream
        // ───────────────────────────────
        if (req.method == 'GET' && path == '/image') {
          final qp = req.uri.queryParameters;
          final pathParam = qp['path'];

          if (pathParam == null || pathParam.isEmpty) {
            _json(req, {'error': 'Missing query parameter: path'}, status: 400);
            continue;
          }

          final file = await resolveUnderUncloud(pathParam);
          if (file == null) {
            _json(req, {'error': 'File not found or invalid path'},
                status: 404);
            continue;
          }

          final mime = lookupMimeType(file.path) ?? 'application/octet-stream';
          _addCors(req);
          req.response
            ..statusCode = 200
            ..headers.contentType = ContentType.parse(mime);
          await req.response.addStream(file.openRead());
          await req.response.close();
          continue;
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
            continue;
          }

          final decoded = Uri.decodeComponent(pathParam);
          final file = decoded.startsWith('/storage/')
              ? File(decoded)
              : File('/storage/emulated/0/Uncloud/$decoded');

          if (!await file.exists()) {
            _json(req, {'error': 'File not found'}, status: 404);
            continue;
          }

          final bytes = await file.readAsBytes();
          final img = decodeImage(bytes);
          if (img == null) {
            _json(req, {'error': 'Invalid image'}, status: 415);
            continue;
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
          continue;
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
            continue;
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
            continue;
          }

          final targetDir = await resolveUnderUncloudDir(targetRelPath);
          if (targetDir == null) {
            _json(req, {'error': 'Invalid target path'}, status: 400);

            await req.response.close();
            continue;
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
            continue;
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
            continue;
          } catch (e) {
            _json(req,
                {'error': 'Failed to create folder', 'message': e.toString()},
                status: 500);
            await req.response.close();
            continue;
          }
        }

        // ───────────────────────────────
        // 🔹 POST /upload?sub=Folder/Relatif
        //    Terima multiple files (multipart/form-data)
        // ───────────────────────────────
        if (req.method == 'POST' && path == '/upload') {
          final ct = req.headers.contentType;
          if (ct == null || ct.mimeType != 'multipart/form-data') {
            _json(req, {'error': 'Content-Type must be multipart/form-data'},
                status: 400);
            await req.response.close();
            continue;
          }
          final boundary = ct.parameters['boundary'];
          if (boundary == null || boundary.isEmpty) {
            _json(req, {'error': 'Missing multipart boundary'}, status: 400);

            await req.response.close();
            continue;
          }

          // Subfolder relatif di bawah Uncloud (opsional)
          final sub = req.uri.queryParameters['sub'] ?? '';
          final dest = req.uri.queryParameters['dest'] ?? 'internal';

          // Choose base: internal storage or SD card
          final String activeBase;
          if (dest == 'sdcard' && _sdCardPath.isNotEmpty) {
            activeBase = p.normalize(_sdCardPath);
          } else {
            activeBase = p.normalize(uncloudBase.absolute.path);
          }

          final destDirPath =
              sub.isEmpty ? activeBase : p.normalize(p.join(activeBase, sub));

          // Cegah path traversal — must stay within chosen base
          if (!destDirPath.startsWith(activeBase)) {
            _json(req, {'error': 'Invalid sub path'}, status: 400);
            await req.response.close();
            continue;
          }

          final destDir = Directory(destDirPath);
          await destDir.create(recursive: true);

          // Parse multipart parts — stream chunk-by-chunk, never buffer entire file
          final transformer = MimeMultipartTransformer(boundary);

          final saved = <Map<String, dynamic>>[];
          await for (final part in transformer.bind(req)) {
            final cd = part.headers['content-disposition'] ?? '';
            final match = RegExp(r'filename="([^"]*)"').firstMatch(cd);
            if (match == null) {
              // Bukan file (mungkin field teks) — drain dan lanjut
              await part.drain();
              await req.response.close();
              continue;
            }

            // Amankan nama file (hapus folder prefix)
            var filename = match.group(1)!.trim();
            filename = filename.split('\\').last.split('/').last;
            if (filename.isEmpty) {
              await part.drain();
              await req.response.close();
              continue;
            }

            final outPath = p.normalize(p.join(destDir.path, filename));
            if (!outPath.startsWith(activeBase)) {
              await part.drain();
              await req.response.close();
              continue;
            }

            final file = File(outPath);
            final sink = file.openWrite();
            await part.pipe(sink);
            await sink.close();

            final stat = await file.stat();
            saved.add({
              'name': p.basename(outPath),
              'path': outPath,
              'size': stat.size,
              'modified': stat.modified.toIso8601String(),
              'type': 'file',
            });
          }

          _json(req, {'status': 'ok', 'saved': saved}, status: 200);
          await req.response.close();
          continue;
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
            continue;
          }

          final file = File(filePath);
          if (!await file.exists()) {
            req.response.statusCode = HttpStatus.notFound;
            req.response.write('File not found');
            await req.response.close();
            continue;
          }

          // 🔹 deteksi mime type biar bisa dibuka sesuai format
          final mimeType =
              lookupMimeType(file.path) ?? 'application/octet-stream';
          req.response.headers.contentType = ContentType.parse(mimeType);
          await req.response.addStream(file.openRead());
          await req.response.close();
          continue;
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

  Future<List<Map<String, dynamic>>> _listTopLevelFolders() async {
    final Directory dir = await getRootDir("");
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
