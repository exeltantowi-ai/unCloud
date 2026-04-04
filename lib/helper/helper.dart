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

Future<File?> resolveUnderUncloud(String inputPath) async {
  // Terima path relatif atau absolut; normalisasi & cegah path traversal
  final p0 = inputPath.trim();
  if (p0.isEmpty) return null;

  final candidate =
      p.isAbsolute(p0) ? File(p0) : File(p.join(uncloudBase.path, p0));
  final base = p.normalize(uncloudBase.absolute.path);
  final target = p.normalize(candidate.absolute.path);

  if (!target.startsWith(base)) return null; // tolak path di luar Uncloud
  if (!await candidate.exists()) return null;
  return candidate;
}

Future<Directory?> resolveUnderUncloudDir(String inputPath) async {
  // Menerima path relatif (disarankan) atau absolut
  final normalized = p.normalize(
    p.isAbsolute(inputPath) ? inputPath : p.join(uncloudBase.path, inputPath),
  );

  final base = p.normalize(uncloudBase.absolute.path);
  if (!normalized.startsWith(base)) {
    return null; // tolak path di luar Uncloud
  }
  return Directory(normalized);
}

Future<String> wsUrl() async {
  String token = await Preference.getToken();

  return 'ws://$webSocket/ws?token=$token';
}

Future<int> getAvailablePort() async {
  final random = Random();
  int port =
      random.nextInt(65535 - 1024) + 1024; // Rentang port yang valid 1024-65535

  // Cek apakah port tersedia
  bool portAvailable = await _isPortAvailable(port);

  // Jika port tidak tersedia, coba port lainnya
  while (!portAvailable) {
    port = random.nextInt(65535 - 1024) + 1024;
    portAvailable = await _isPortAvailable(port);
  }

  return port;
}

Future<bool> _isPortAvailable(int port) async {
  try {
    final server = await ServerSocket.bind(InternetAddress.anyIPv4, port);
    await server.close();
    return true; // Port tersedia
  } catch (e) {
    return false; // Port tidak tersedia
  }
}

String generateRandomString(int length) {
  const characters =
      'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
  Random random = Random();

  return List.generate(length, (index) {
    return characters[random.nextInt(characters.length)];
  }).join();
}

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

Future<bool> isServerAlive(int port) async {
  final uri = Uri.parse('http://127.0.0.1:$port/ping');
  try {
    final res = await http.get(uri).timeout(const Duration(seconds: 2));
    return res.statusCode == 200;
  } catch (_) {
    return false;
  }
}

String extFromPath(String path) {
  final dot = path.lastIndexOf('.');
  if (dot == -1) return '';
  return path.substring(dot).toLowerCase(); // contoh: .pdf
}

String buildFileUrl(String ip, int port, String serverPath) {
  // endpoint file mentah (silakan sesuaikan dengan server kamu)
  // misal: /file mengembalikan bytes sesuai path
  return 'http://$ip:$port/file?path=${Uri.encodeComponent(serverPath)}';
}

Future<void> openFileByType({
  required String ip,
  required int port,
  required Map<String, dynamic> folder,
}) async {
  final path = folder['path'] as String;

  // Untuk tipe lain, biar OS pilih app terbaik (PDF/Word/Video/Audio/HTML, dll)
  final fileUrl = buildFileUrl(ip, port, path);
  await launchUrlString(
    fileUrl,
    mode: LaunchMode.externalApplication, // prefer buka di app eksternal
  );
}

Future<void> downloadFile(String url, String fileName) async {
  try {
    // Dapatkan direktori penyimpanan (Downloads)
    Directory appDocDir = await getRootDirDownload();
    String savePath = "${appDocDir.path}/$fileName";
    // Gunakan Dio untuk download
    Dio dio = Dio();
    await dio.download(
      url,
      savePath,
      onReceiveProgress: (received, total) {
        // if (total != -1) {
        //   double progress = received / total * 100;
        //   print("Download progress: ${progress.toStringAsFixed(0)}%");
        // }
      },
    );

    await showDownloadNotification(fileName);
  } catch (e) {
    // print("Gagal download: $e");
  }
}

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
