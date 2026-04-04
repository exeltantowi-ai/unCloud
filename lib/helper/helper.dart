import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:http/http.dart' as http;
import 'package:uncloud_app/components/constant.dart';
import 'package:uncloud_app/components/session.dart';
import 'package:uncloud_app/main.dart';
import 'package:uncloud_app/platform/platform_service_factory.dart';
import 'package:url_launcher/url_launcher_string.dart';

/// Lazily-resolved unCloud base directory for the current platform.
/// Used by path-sandbox helpers [resolveUnderUncloud] and [resolveUnderUncloudDir].
/// Callers that need the path string should use PlatformServiceFactory directly.
Directory get uncloudBase =>
    Directory(_uncloudBasePath ?? '/storage/emulated/0/unCloud');
String? _uncloudBasePath;

/// Warms the [uncloudBase] cache. Called at app startup or mode switch.
/// Not strictly required — helpers fall back to the Android default if not called.
Future<void> initUncloudBasePath() async {
  _uncloudBasePath =
      await PlatformServiceFactory.instance.getStorageBasePath();
}

/// Resolves [inputPath] to a File that must exist inside the unCloud storage root.
///
/// Accepts relative or absolute paths. Returns null if:
/// - the path is empty
/// - the normalized path escapes the unCloud base directory (path traversal guard)
/// - the file does not exist on disk
///
/// Used by the HTTP server to validate client-supplied file paths before serving.
Future<File?> resolveUnderUncloud(String inputPath) async {
  final p0 = inputPath.trim();
  if (p0.isEmpty) return null;

  final candidate =
      p.isAbsolute(p0) ? File(p0) : File(p.join(uncloudBase.path, p0));
  final base = p.normalize(uncloudBase.absolute.path);
  final target = p.normalize(candidate.absolute.path);

  if (!target.startsWith(base)) return null; // reject paths outside unCloud
  if (!await candidate.exists()) return null;
  return candidate;
}

/// Resolves [inputPath] to a Directory that must be inside the unCloud storage root.
///
/// Accepts relative (recommended) or absolute paths. Returns null if the
/// normalized path escapes the unCloud base directory (path traversal guard).
/// Does NOT check whether the directory actually exists.
Future<Directory?> resolveUnderUncloudDir(String inputPath) async {
  final normalized = p.normalize(
    p.isAbsolute(inputPath) ? inputPath : p.join(uncloudBase.path, inputPath),
  );

  final base = p.normalize(uncloudBase.absolute.path);
  if (!normalized.startsWith(base)) {
    return null; // reject paths outside unCloud
  }
  return Directory(normalized);
}

/// Returns the WebSocket URL for the cloud backend using the stored JWT token.
///
/// Remote call to cloud backend. Token is read from SharedPreferences.
Future<String> wsUrl() async {
  String token = await Preference.getToken();
  return 'ws://$webSocket/ws?token=$token';
}

/// Finds a random TCP port in the range 1024–65535 that is not currently in use.
///
/// Binds and immediately closes a ServerSocket to test availability.
/// Used when entering Receiving mode to pick a port for the HTTP server.
Future<int> getAvailablePort() async {
  final random = Random();
  int port = random.nextInt(65535 - 1024) + 1024;
  while (!await _isPortAvailable(port)) {
    port = random.nextInt(65535 - 1024) + 1024;
  }
  return port;
}

/// Returns true if [port] is available to bind on all IPv4 interfaces.
Future<bool> _isPortAvailable(int port) async {
  try {
    final server = await ServerSocket.bind(InternetAddress.anyIPv4, port);
    await server.close();
    return true;
  } catch (_) {
    return false;
  }
}

/// Generates a cryptographically weak random alphanumeric string of [length] chars.
///
/// Used for session IDs and cancel tokens in upload flows.
String generateRandomString(int length) {
  const characters =
      'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
  final random = Random();
  return List.generate(length, (_) => characters[random.nextInt(characters.length)]).join();
}

/// Returns the first non-loopback IPv4 address of this device, or "Unknown IP".
///
/// Used to display the local IP in the Receiving mode connection card so users
/// on other devices know which address to connect to (though discovery is
/// automatic via UDP — this is informational only).
Future<String?> getLocalIpAddress() async {
  final interfaces = await NetworkInterface.list(
    type: InternetAddressType.IPv4,
    includeLoopback: false,
  );
  try {
    return interfaces
        .expand((interface) => interface.addresses)
        .firstWhere((addr) => !addr.isLoopback)
        .address;
  } catch (_) {
    return "Unknown IP";
  }
}

/// Returns platform-specific device identity and metadata.
///
/// Delegates to [PlatformServiceFactory] so platform detection is centralised.
/// Returns a map with at minimum 'deviceId' and 'deviceName' keys.
Future<Map<String, dynamic>> buildDeviceInfo() async {
  final svc = PlatformServiceFactory.instance;
  final id = await svc.getDeviceId();
  final name = await svc.getDeviceName();
  return {
    'deviceId': id,
    'deviceName': name,
    'os': Platform.operatingSystem,
  };
}

/// Returns the unCloud storage directory for [sub] path on the current platform.
///
/// Creates the directory if it does not exist. Falls back to a temp dir if
/// directory creation fails (e.g. permissions not yet granted).
Future<Directory> getRootDir(String sub) async {
  try {
    final base = await PlatformServiceFactory.instance.getStorageBasePath();
    final dir = Directory('$base$sub');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  } catch (_) {
    return Directory.systemTemp.createTempSync('uncloud');
  }
}

/// Returns the unCloud downloads directory on the current platform.
///
/// Creates the directory if it does not exist. Falls back to a temp dir on failure.
Future<Directory> getRootDirDownload() async {
  try {
    final path = await PlatformServiceFactory.instance.getDownloadsPath();
    final dir = Directory(path);
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  } catch (_) {
    return Directory.systemTemp.createTempSync('uncloud_dl');
  }
}

/// Requests storage permissions required by the current platform.
///
/// Delegates to [PlatformServiceFactory]. Android requests MANAGE_EXTERNAL_STORAGE
/// with a READ_EXTERNAL_STORAGE fallback. All other platforms return true immediately.
Future<bool> ensureStoragePermission() async {
  return PlatformServiceFactory.instance.requestStoragePermissions();
}

String formatDate(dynamic isoString) {
  if (isoString == null || isoString == '') return 'Unknown Date';
  try {
    final dt = DateTime.parse(isoString.toString());
    return DateFormat('dd MMM yyyy').format(dt);
  } catch (_) {
    return 'Unknown Date';
  }
}

bool isDocumentFile(String ext) {
  const allowedExtensions = [
    '.pdf',
    '.doc',
    '.docx',
    '.txt',
    '.rtf',
    '.odt',
    '.tex',
    '.md',
    '.xls',
    '.xlsx',
    '.csv',
    '.tsv',
    '.ppt',
    '.pptx',
    '.odp',
    '.html',
    '.htm',
    '.epub',
    '.mobi',
    '.xps',
    '.pages',
    '.mp4',
    '.mkv',
    '.avi',
    '.mov',
    '.wmv',
    '.flv',
    '.webm',
    '.mpeg',
    '.mpg',
    '.3gp',
    '.m4v',
    '.ts',
    '.vob',
    '.ogv',
    '.f4v',
    '.mp3',
    '.wav',
    '.m4a',
    '.aac',
    '.flac',
    '.ogg',
    '.oga',
    '.wma',
    '.alac',
    '.aiff',
    '.amr',
    '.opus',
    '.mid',
    '.midi',
    '.caf',
  ];

  return allowedExtensions.contains(ext.toLowerCase());
}

/// Pings the local HTTP server at [port] to check if it is responding.
///
/// Hits http://127.0.0.1:[port]/ping with a 2-second timeout.
/// Used by [ensureServerRunning] to detect a unresponsive server that is still
/// registered as running in the foreground task manager.
Future<bool> isServerAlive(int port) async {
  final uri = Uri.parse('http://127.0.0.1:$port/ping');
  try {
    final res = await http.get(uri).timeout(const Duration(seconds: 2));
    return res.statusCode == 200;
  } catch (_) {
    return false;
  }
}

/// Extracts the lowercase file extension from [path], including the dot.
///
/// Returns empty string if [path] has no extension. Example: `/foo/bar.PDF` → `.pdf`.
String extFromPath(String path) {
  final dot = path.lastIndexOf('.');
  if (dot == -1) return '';
  return path.substring(dot).toLowerCase();
}

/// Builds the raw-file download URL for a file at [serverPath] on [ip]:[port].
///
/// Uses the `/file` endpoint which streams file bytes without requiring auth.
/// The caller is responsible for ensuring the user is connected to the right device.
String buildFileUrl(String ip, int port, String serverPath) {
  return 'http://$ip:$port/file?path=${Uri.encodeComponent(serverPath)}';
}

/// Opens a file from a remote unCloud server using the device's preferred app.
///
/// Builds a `/file` URL and passes it to the OS via [launchUrlString] with
/// [LaunchMode.externalApplication] so the OS picks the best viewer (PDF reader,
/// video player, etc.). The server streams the bytes; no local copy is saved.
Future<void> openFileByType({
  required String ip,
  required int port,
  required Map<String, dynamic> folder,
}) async {
  final path = folder['path'] as String;
  final fileUrl = buildFileUrl(ip, port, path);
  await launchUrlString(fileUrl, mode: LaunchMode.externalApplication);
}

/// Downloads a file from [url] and saves it to the platform downloads directory.
///
/// Uses Dio for streaming download (avoids loading the entire file into RAM).
/// Shows a system notification via [showDownloadNotification] on completion.
/// Errors are silently swallowed — the UI shows no feedback on failure.
Future<void> downloadFile(String url, String fileName) async {
  try {
    final appDocDir = await getRootDirDownload();
    final savePath = '${appDocDir.path}/$fileName';
    await Dio().download(url, savePath);
    await showDownloadNotification(fileName);
  } catch (_) {}
}

/// Shows a system notification indicating that [fileName] has finished downloading.
///
/// Uses the flutter_local_notifications plugin with the 'download_channel' channel.
/// Notification ID is always 0 — subsequent downloads overwrite the previous notification.
Future<void> showDownloadNotification(String fileName) async {
  const AndroidNotificationDetails androidPlatformChannelSpecifics =
      AndroidNotificationDetails(
    'download_channel', // id unik
    'Download Notifications',
    channelDescription: 'Notifikasi saat file selesai diunduh',
    importance: Importance.max,
    priority: Priority.high,
    showWhen: false,
  );

  const NotificationDetails platformChannelSpecifics =
      NotificationDetails(android: androidPlatformChannelSpecifics);

  await flutterLocalNotificationsPlugin.show(
    0, // id notifikasi
    'Download selesai ✅',
    'File "$fileName" berhasil diunduh',
    platformChannelSpecifics,
  );
}
