import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:uncloud_app/components/session.dart';
import 'package:uncloud_app/dashboard/dashboard.dart';
import 'package:uncloud_app/dashboard/scan_qr.dart';
import 'package:uncloud_app/dashboard/show_qr.dart';
import 'package:uncloud_app/helper/helper.dart';
import 'package:http/http.dart' as http;

class SetupStorageScreen extends StatefulWidget {
  const SetupStorageScreen({super.key});

  @override
  State<SetupStorageScreen> createState() => SetupBackupScreenState();
}

class SetupBackupScreenState extends State<SetupStorageScreen> {
  String? _lastScan;

  Future<void> _openScanner() async {
    // buka layar scanner dan tunggu hasil
    final result = await Navigator.of(context).push<String?>(
      MaterialPageRoute(builder: (_) => const QRScannerScreen()),
    );

    if (!mounted) return;
    if (result == null) return;

    setState(() => _lastScan = result);

    // Format QR: ssid:password:port:ip
    final parts = _lastScan!.split(':');
    if (parts.length < 4) {
      debugPrint('QR tidak valid');
      return;
    }

    final ssid = parts[0];
    final password = parts[1];
    final port = int.tryParse(parts[2]) ?? 0;
    final ip = parts[3];

    debugPrint('Connect ke $ssid ($ip:$port) dengan password $password');

    // langsung tes ping ke server HP 1
    await pingServer(context, ip, port);
  }

  Future<void> pingServer(BuildContext context, String host, int port) async {
    try {
      var email = await Preference.getEmail();
      final url = Uri.parse('http://$host:$port/ping?sub=$email');
      debugPrint('🌐 Connecting to $url');
      final res = await http.get(url).timeout(const Duration(minutes: 1));

      if (res.statusCode != 200) {
        throw Exception('make sure your gmail account same for both phone');
      }

      // 1️⃣ Decode JSON dari HP1
      final decoded = jsonDecode(res.body) as Map<String, dynamic>;
      await Preference.addConnection({
        'deviceName': decoded['deviceName'] ?? 'Unknown',
        'ip': decoded['ip'] ?? host,
        'os': decoded['os'] ?? 'Unknown',
        'port': decoded['port'] ?? 'Unknown',
        'osVersion': decoded['osVersion'] ?? '',
        'timestamp': DateTime.now().toIso8601String(),
      }, "Storage_Connection");

      // 2️⃣ Kirim balik info HP2 ke server (opsional)
      Map<String, dynamic> deviceData = await buildDeviceInfo();
      deviceData['timestamp'] = DateTime.now().toIso8601String();

      // (Optional) bisa dikirim ke server lewat POST /client-info
      await http.post(
        Uri.parse('http://$host:$port/client-info'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(deviceData),
      );

      // 3️⃣ Pindah ke dashboard – server sudah dikonfirmasi hidup
      if (!context.mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const DashboardScreen()),
      );
    } catch (e) {
      debugPrint('❌ HTTP ping failed: $e');
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to connect: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Logo unCloud
              Row(
                mainAxisSize:
                    MainAxisSize.min, // supaya Row hanya selebar isi child
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  const CircleAvatar(
                    radius: 35,
                    backgroundImage:
                        AssetImage("assets/images/IconunCloud.png"),
                  ),
                  const SizedBox(width: 16), // jarak antara logo dan teks
                  Image.asset(
                    "assets/images/uncloudFont.png",
                    width: 150, // sesuaikan ukuran
                    height: 80,
                  ),
                ],
              ),
              Container(
                width:
                    MediaQuery.of(context).size.width, // sama dengan lebar teks
                height: 1, // tebal garis
                color: Colors.grey.shade400, // warna garis
              ),
              const SizedBox(height: 32),

              // Title
              const Text(
                'Setup Backup Storage',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),

              // Subtitle
              Text(
                'Please ensure you are logged in on both Devices.\nThen, select the role of the device',
                style: TextStyle(fontSize: 14, color: Colors.grey[700]),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 32),

              // Buttons
              ElevatedButton.icon(
                icon: const Icon(Icons.upload, color: Colors.white),
                label: const Text(
                  'This device as file sender',
                  style: TextStyle(color: Colors.white),
                ),
                onPressed: _openScanner,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.blue,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                ),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                icon: Icon(Icons.download, color: Colors.grey[700]),
                label: const Text('This device as backup Storage'),
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const ShowQrScreen()),
                  );
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.grey[300],
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                ),
              ),
              const SizedBox(height: 32),

              // Quick Tips
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.blue[50],
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  children: [
                    const Text(
                      'Quick Tips',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'If you have existing configuration you might need to use one of these option on the homepage',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        InkWell(
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) => const ShowQrScreen()),
                            );
                          },
                          child: const Column(
                            children: [
                              Icon(Icons.qr_code, size: 36, color: Colors.blue),
                              SizedBox(height: 4),
                              Text('Show QR Code',
                                  style: TextStyle(fontSize: 12))
                            ],
                          ),
                        ),
                        const Column(
                          children: [
                            Icon(Icons.camera_alt,
                                size: 36, color: Colors.blue),
                            SizedBox(height: 4),
                            Text('Open Camera', style: TextStyle(fontSize: 12))
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 32),

              // Advertising Placeholder
              Expanded(
                child: Container(
                  color: Colors.grey[300],
                  alignment: Alignment.center,
                  child: Text(
                    'Advertising Placement',
                    style: TextStyle(color: Colors.grey[700]),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
