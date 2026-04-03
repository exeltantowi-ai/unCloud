import 'dart:io';
import 'dart:math';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:uncloud_app/components/constant.dart';
import 'package:uncloud_app/components/session.dart';
import 'package:uncloud_app/main.dart';
import 'package:url_launcher/url_launcher_string.dart';

final Directory uncloudBase = Directory('/storage/emulated/0/Uncloud');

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

Future<Map<String, dynamic>> buildDeviceInfo() async {
  late final DeviceInfoPlugin deviceInfo;

  deviceInfo = DeviceInfoPlugin();
  if (Platform.isAndroid) {
    final info = await deviceInfo.androidInfo;
    return {
      'deviceName': info.model,
      'manufacturer': info.manufacturer,
      'brand': info.brand,
      'os': 'Android',
      'osVersion': info.version.release,
      'deviceId': info.id, // Android ID — stable, no special permissions
    };
  } else if (Platform.isIOS) {
    final info = await deviceInfo.iosInfo;
    return {
      'deviceName': info.name,
      'model': info.model,
      'os': 'iOS',
      'osVersion': info.systemVersion,
    };
  }
  return {'deviceName': Platform.localHostname, 'os': Platform.operatingSystem};
}

Future<Directory> getRootDir(String sub) async {
  // ⚠️ Android: pakai shared storage /storage/emulated/0/Uncloud
  if (Platform.isAndroid) {
    final external = Directory('/storage/emulated/0/Uncloud$sub');
    try {
      if (!await external.exists()) {
        await external.create(recursive: true);
      }
      return external;
    } catch (_) {
      // Kalau gagal (izin/akses), fallback ke app documents
    }
  }

  // iOS / fallback
  try {
    final dir = await getApplicationDocumentsDirectory();
    return dir;
  } catch (_) {
    return Directory.systemTemp.createTemp('uncloud');
  }
}

Future<Directory> getRootDirDownload() async {
  // ⚠️ Android: pakai shared storage /storage/emulated/0/Uncloud
  if (Platform.isAndroid) {
    final external = Directory('/storage/emulated/0/Download/Uncloud');
    try {
      if (!await external.exists()) {
        await external.create(recursive: true);
      }
      return external;
    } catch (_) {
      // Kalau gagal (izin/akses), fallback ke app documents
    }
  }

  // iOS / fallback
  try {
    final dir = await getApplicationDocumentsDirectory();
    return dir;
  } catch (_) {
    return Directory.systemTemp.createTemp('uncloud');
  }
}

Future<bool> ensureStoragePermission() async {
  if (Platform.isAndroid) {
    // Untuk Android 11+ bila pakai MANAGE_EXTERNAL_STORAGE:
    final manage = await Permission.manageExternalStorage.request();
    if (manage.isGranted) return true;

    // Atau fallback minta read (dan write untuk <30)
    final read = await Permission.storage.request(); // covers READ on <33
    return read.isGranted;
  }
  return true;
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
