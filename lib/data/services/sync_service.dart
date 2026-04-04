import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uncloud_app/helper/helper.dart';

class SyncService {
  static const String _manifestPrefix = 'sync_manifest_';

  /// Called after a successful ping to a device that just came online.
  /// Fetches the remote file list, diffs against local manifest,
  /// and downloads any new/modified files.
  static Future<void> syncDevice({
    required Map<String, dynamic> device, // must have ip, port, imei
  }) async {
    final ip = device['ip'] as String?;
    final port = device['port'];
    final imei = device['imei'] as String?;
    if (ip == null || port == null || imei == null) return;

    // 1. Fetch remote file list
    final uri = Uri.parse('http://$ip:$port/folders');
    List<Map<String, dynamic>> remoteFiles;
    try {
      final res = await http.get(uri).timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return;
      final body = jsonDecode(res.body) as List<dynamic>;
      remoteFiles = body.map((e) => e as Map<String, dynamic>).toList();
    } catch (_) {
      return;
    }

    // 2. Load local manifest
    final manifest = await _loadManifest(imei);
    final manifestByName = {
      for (final f in manifest['files'] as List<dynamic>)
        (f as Map<String, dynamic>)['name'] as String: f,
    };

    // 3. Diff — download files not in manifest or with newer modified date
    for (final remote in remoteFiles) {
      final type = remote['type'] as String?;
      if (type == 'folder') continue; // skip folders — only sync files

      final name = remote['name'] as String?;
      final remotePath = remote['path'] as String?;
      final remoteModified = remote['modified'] as String?;
      if (name == null || remotePath == null) continue;

      final local = manifestByName[name];
      if (local != null) {
        // Already synced — skip unless remote is newer
        final localModified = local['modified'] as String?;
        if (localModified != null &&
            remoteModified != null &&
            !remoteModified.compareTo(localModified).isNegative) {
          // Same or older — skip
          if (remoteModified == localModified) continue;
        } else {
          continue;
        }
      }

      // Download the file
      final url =
          'http://$ip:$port/image?path=${Uri.encodeComponent(remotePath)}';
      await downloadFile(url, name);

      // Update manifest entry
      manifestByName[name] = {
        'name': name,
        'path': remotePath,
        'modified': remoteModified ?? '',
        'size': remote['size'] ?? 0,
      };
    }

    // 4. Save updated manifest
    manifest['files'] = manifestByName.values.toList();
    manifest['lastSyncAt'] = DateTime.now().toIso8601String();
    await _saveManifest(imei, manifest);
  }

  /// Loads the sync manifest for [imei] from SharedPreferences.
  ///
  /// Local storage read. Returns a default empty manifest if nothing is stored
  /// or if the stored JSON is corrupt.
  static Future<Map<String, dynamic>> _loadManifest(String imei) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_manifestPrefix$imei');
    if (raw == null) return {'lastSyncAt': null, 'files': []};
    try {
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return {'lastSyncAt': null, 'files': []};
    }
  }

  /// Persists the updated sync manifest for [imei] to SharedPreferences.
  ///
  /// Local storage write. Called after each sync cycle completes.
  static Future<void> _saveManifest(
      String imei, Map<String, dynamic> manifest) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_manifestPrefix$imei', jsonEncode(manifest));
  }
}
