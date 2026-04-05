// lib/data/services/sender_sync_service.dart
//
// Core sync engine: diffs Sender's local folder against a per-registration
// manifest, then pushes new/changed files to the Receiver via HTTP.
//
// Designed to run in BOTH the main isolate (app open) and the background
// foreground-service isolate. No Flutter UI dependencies.

import 'dart:convert';
import 'dart:io';

import 'package:mime/mime.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:uncloud_app/domain/entities/sync_registration.dart';
import 'package:uncloud_app/data/services/sync_registration_service.dart';

// ── Sync result ───────────────────────────────────────────────────────────────

class SyncResult {
  final int uploaded;
  final int skipped;
  final int failed;
  final String? error;
  const SyncResult({
    this.uploaded = 0,
    this.skipped = 0,
    this.failed = 0,
    this.error,
  });
  bool get isSuccess => error == null;
}

// ── Manifest ──────────────────────────────────────────────────────────────────

// Key: sync_manifest_v2_<registrationId>
// Value: JSON map  { files: [ {name, path, modified, size} ] }

class _Manifest {
  static const _prefix = 'sync_manifest_v2_';

  static Future<Map<String, Map<String, dynamic>>> load(
      String registrationId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_prefix$registrationId');
    if (raw == null) return {};
    try {
      final obj = jsonDecode(raw) as Map<String, dynamic>;
      final files = obj['files'] as List<dynamic>? ?? [];
      return {
        for (final f in files)
          (f as Map<String, dynamic>)['name'] as String: f,
      };
    } catch (_) {
      return {};
    }
  }

  static Future<void> save(
      String registrationId, Map<String, Map<String, dynamic>> byName) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      '$_prefix$registrationId',
      jsonEncode({'files': byName.values.toList()}),
    );
  }

  static Future<void> delete(String registrationId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('$_prefix$registrationId');
  }
}

// ── Public API ────────────────────────────────────────────────────────────────

class SenderSyncService {
  // Sync destination folder on Receiver: "File Synchronization/<folderName>"
  static const syncRootFolder = 'File Synchronization';

  // ── Single registration ───────────────────────────────────────────────────

  static Future<SyncResult> syncRegistration({
    required SyncRegistration registration,
    required String receiverIp,
    required int receiverPort,
    required String googleId,
    void Function(int done, int total)? onProgress,
  }) async {
    final localDir = Directory(registration.localFolderPath);
    if (!await localDir.exists()) {
      return const SyncResult(error: 'Local folder no longer exists');
    }

    // 1. List local files (non-recursive for now)
    final localFiles = <FileSystemEntity>[];
    await for (final entity in localDir.list(followLinks: false)) {
      if (entity is File) localFiles.add(entity);
    }

    // 2. Load manifest
    final manifest = await _Manifest.load(registration.id);

    // 3. Diff — find files to upload
    final toUpload = <File>[];
    for (final entity in localFiles) {
      final file = entity as File;
      final name = p.basename(file.path);
      final stat = await file.stat();
      final mtime = stat.modified.toIso8601String();

      final known = manifest[name];
      if (known == null) {
        toUpload.add(file); // new file
      } else {
        final knownMtime = known['modified'] as String? ?? '';
        if (mtime.compareTo(knownMtime) > 0) {
          toUpload.add(file); // modified
        }
      }
    }

    if (toUpload.isEmpty) {
      return const SyncResult(skipped: 0);
    }

    // 4. Upload via /prepare-upload → /upload
    final base = 'http://$receiverIp:$receiverPort';
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 30)
      ..idleTimeout = Duration.zero;

    int uploaded = 0;
    int failed = 0;

    try {
      // sub path on receiver: "File Synchronization/<folderName>"
      final subPath = '$syncRootFolder/${registration.localFolderName}';

      // Build file entries for prepare-upload
      final fileEntries = <Map<String, dynamic>>[];
      for (final file in toUpload) {
        final name = p.basename(file.path);
        final size = await file.length();
        final mime = lookupMimeType(file.path) ?? 'application/octet-stream';
        final fileId =
            '${name.hashCode.abs()}_${size}_${DateTime.now().microsecondsSinceEpoch}';
        fileEntries.add({
          'fileId': fileId,
          'fileName': name,
          'size': size,
          'mimeType': mime,
          '_localPath': file.path, // local only, not sent to server
        });
      }

      // POST /prepare-upload
      final prepReq =
          await client.postUrl(Uri.parse('$base/prepare-upload'));
      prepReq.headers.contentType = ContentType.json;
      final prepBody = jsonEncode({
        'files': fileEntries
            .map((e) => {
                  'fileId': e['fileId'],
                  'fileName': e['fileName'],
                  'size': e['size'],
                  'mimeType': e['mimeType'],
                })
            .toList(),
        'sub': subPath,
        'dest': 'internal',
        'googleId': googleId,
      });
      prepReq.contentLength = utf8.encode(prepBody).length;
      prepReq.write(prepBody);
      final prepResp = await prepReq.close();

      if (prepResp.statusCode == 409) {
        await prepResp.drain<void>();
        return const SyncResult(error: 'Receiver busy — will retry later');
      }
      if (prepResp.statusCode != 200) {
        await prepResp.drain<void>();
        return SyncResult(
            error: 'Prepare failed (${prepResp.statusCode})');
      }

      final prepJson = jsonDecode(
              await prepResp.transform(utf8.decoder).join())
          as Map<String, dynamic>;
      final sessionId = prepJson['sessionId'] as String;
      final tokens =
          Map<String, String>.from(prepJson['tokens'] as Map);

      // Upload each file sequentially (background isolate — no concurrency needed)
      int done = 0;
      for (final entry in fileEntries) {
        final fileId = entry['fileId'] as String;
        final token = tokens[fileId];
        if (token == null) {
          failed++;
          continue;
        }

        final file = File(entry['_localPath'] as String);
        final size = entry['size'] as int;
        final mime = entry['mimeType'] as String;
        final name = entry['fileName'] as String;

        try {
          final uri = Uri.parse('$base/upload'
              '?sessionId=${Uri.encodeComponent(sessionId)}'
              '&fileId=${Uri.encodeComponent(fileId)}'
              '&token=${Uri.encodeComponent(token)}');
          final upReq = await client.postUrl(uri);
          upReq.headers.contentType = ContentType.parse(mime);
          upReq.headers.set('x-file-name', Uri.encodeComponent(name));
          upReq.contentLength = size;

          const chunkSize = 4 * 1024 * 1024; // 4 MB
          final stream = () async* {
            final raf = await file.open();
            try {
              while (true) {
                final chunk = await raf.read(chunkSize);
                if (chunk.isEmpty) break;
                yield chunk;
              }
            } finally {
              await raf.close();
            }
          }();

          await upReq.addStream(stream);
          final upResp = await upReq.close();
          await upResp.drain<void>();

          if (upResp.statusCode == 200 || upResp.statusCode == 201) {
            // Update manifest
            final stat = await file.stat();
            manifest[name] = {
              'name': name,
              'path': file.path,
              'modified': stat.modified.toIso8601String(),
              'size': stat.size,
            };
            uploaded++;
          } else {
            failed++;
          }
        } catch (_) {
          failed++;
        }

        done++;
        onProgress?.call(done, toUpload.length);
      }

      // Persist updated manifest
      await _Manifest.save(registration.id, manifest);
    } catch (e) {
      return SyncResult(error: e.toString(), failed: failed, uploaded: uploaded);
    } finally {
      client.close();
    }

    if (failed > 0 && uploaded == 0) {
      return SyncResult(
        uploaded: uploaded,
        failed: failed,
        error: '$failed file(s) failed to upload',
      );
    }
    return SyncResult(uploaded: uploaded, failed: failed);
  }

  // ── All registrations for a receiver ─────────────────────────────────────

  static Future<void> syncAllForReceiver({
    required String receiverDeviceId,
    required String receiverIp,
    required int receiverPort,
    required String googleId,
    void Function(String folderName, SyncStatus status)? onFolderStatus,
  }) async {
    final registrations =
        await SyncRegistrationService.loadForReceiver(receiverDeviceId);
    if (registrations.isEmpty) return;

    for (final reg in registrations) {
      // Mark syncing
      await SyncRegistrationService.updateStatus(
        receiverDeviceId,
        reg.id,
        SyncStatus.syncing,
      );
      onFolderStatus?.call(reg.localFolderName, SyncStatus.syncing);

      final result = await syncRegistration(
        registration: reg,
        receiverIp: receiverIp,
        receiverPort: receiverPort,
        googleId: googleId,
      );

      final newStatus =
          result.isSuccess ? SyncStatus.upToDate : SyncStatus.failed;
      await SyncRegistrationService.updateStatus(
        receiverDeviceId,
        reg.id,
        newStatus,
        lastError: result.error,
        lastSyncAt: DateTime.now().toIso8601String(),
        pendingCount: result.failed,
      );
      onFolderStatus?.call(reg.localFolderName, newStatus);
    }
  }

  // ── Cleanup ───────────────────────────────────────────────────────────────

  static Future<void> deleteRegistration(
      String receiverDeviceId, String registrationId) async {
    await SyncRegistrationService.delete(receiverDeviceId, registrationId);
    await _Manifest.delete(registrationId);
  }

  /// Lightweight local-only check: returns true if the local folder has any
  /// files that are new or modified since the last sync manifest was saved.
  ///
  /// No network calls — safe to call on a 15-second timer.
  static Future<bool> checkHasChanges(SyncRegistration registration) async {
    final localDir = Directory(registration.localFolderPath);
    if (!await localDir.exists()) return false;
    final manifest = await _Manifest.load(registration.id);
    await for (final entity in localDir.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      final stat = await entity.stat();
      final mtime = stat.modified.toIso8601String();
      final known = manifest[name];
      if (known == null) return true; // new file not yet synced
      final knownMtime = known['modified'] as String? ?? '';
      if (mtime.compareTo(knownMtime) > 0) return true; // modified since last sync
    }
    return false;
  }
}
