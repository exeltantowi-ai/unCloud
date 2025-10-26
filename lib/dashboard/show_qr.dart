import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:uncloud_app/background/foreground_helper.dart';
import 'package:uncloud_app/dashboard/dashboard.dart';
import 'package:uncloud_app/helper/helper.dart';

Timer? _checkClientTimer;

class ShowQrScreen extends StatefulWidget {
  const ShowQrScreen({super.key});

  @override
  State<ShowQrScreen> createState() => _ShowQrScreenState();
}

class _ShowQrScreenState extends State<ShowQrScreen> {
  final TextEditingController ssidController = TextEditingController();
  final TextEditingController passwordController = TextEditingController();
  int port = 0;

  String qrData = '';

  @override
  void initState() {
    super.initState();
    _generateLocalConnection();
  }

  Future<void> _generateLocalConnection() async {
    final random = Random();
    await ForegroundHelper.init();

    final ssid = 'unCloud-${1000 + random.nextInt(9000)}';
    final password = (100000 + random.nextInt(900000)).toString();
    final portNumber = await getAvailablePort();

    // 🔹 ambil IP address dulu (async)
    final ip = await getLocalIpAddress();

    setState(() {
      ssidController.text = ssid;
      passwordController.text = password;
      port = portNumber;
      qrData = '$ssid:$password:$portNumber:$ip';
    });

    await ForegroundHelper.startServerService(port: portNumber);

    _checkClientTimer =
        Timer.periodic(const Duration(seconds: 3), (timer) async {
      final port = portNumber; // ambil port yang kamu generate tadi

      final count = await FlutterForegroundTask.getData<String>(
        key: 'client_count_$port',
      );
      final connected = int.tryParse(count ?? '0') ?? 0;

      debugPrint('🔍 Port $port | Client connected: $connected');

      if (connected > 0) {
        timer.cancel();
        if (!mounted) return;

        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => const DashboardScreen()),
        );
      }
    });
  }

  @override
  void dispose() {
    _checkClientTimer?.cancel(); // tetap stop timer untuk amankan memory leak
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: true, // boleh di-pop (balik)
      onPopInvoked: (didPop) {
        if (didPop) {
          // User benar-benar menekan tombol back
          ForegroundHelper.stopService();
        }
      },
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Logo
                Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    const CircleAvatar(
                      radius: 35,
                      backgroundImage:
                          AssetImage("assets/images/IconunCloud.png"),
                    ),
                    const SizedBox(width: 16),
                    Image.asset(
                      "assets/images/uncloudFont.png",
                      width: 150,
                      height: 80,
                    ),
                  ],
                ),
                Container(
                  width: MediaQuery.of(context).size.width,
                  height: 1,
                  color: Colors.grey.shade400,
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
                  'Scan QR Code below or connect to hotspot',
                  style: TextStyle(fontSize: 14, color: Colors.grey[700]),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 32),

                // QR Code
                qrData.isNotEmpty
                    ? Center(
                        child: QrImageView(
                          data: qrData,
                          version: QrVersions.auto,
                          size: 180.0,
                        ),
                      )
                    : const SizedBox.shrink(),
                const SizedBox(height: 32),

                // SSID Input
                Text(
                  'SSID / HOTSPOT NAME',
                  style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                ),
                const SizedBox(height: 4),
                TextField(
                  controller: ssidController,
                  readOnly: true,
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: Colors.grey[300],
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 16),
                  ),
                ),
                const SizedBox(height: 16),

                // Password Input
                Text(
                  'PASSWORD',
                  style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                ),
                const SizedBox(height: 4),
                TextField(
                  controller: passwordController,
                  readOnly: true,
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: Colors.grey[300],
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 16),
                  ),
                ),
                const SizedBox(height: 8),

                // Port
                Text(
                  'PORT: $port',
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.bold),
                  textAlign: TextAlign.center,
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
      ),
    );
  }
}
