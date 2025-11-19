import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:uncloud_app/background/foreground_helper.dart';
import 'package:uncloud_app/components/session.dart';
import 'package:uncloud_app/components/shared.dart';
import 'package:uncloud_app/file_manager/file_manager.dart';
import 'package:uncloud_app/helper/helper.dart';
import 'package:uncloud_app/model/dashboard_connection.dart';
import 'package:uncloud_app/login/login.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:http/http.dart' as http;

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

Timer? _checkClientTimer;

class _DashboardScreenState extends State<DashboardScreen> {
  String userName = "";
  String email = "";
  String? ipAddress = "";
  String deviceName = '';
  int selectedIndex = 1;
  String imei = '';
  List<Map<String, dynamic>> storagedevices = [];
  String token = ""; // pastikan key sesuai
  WebSocketChannel? channel;
  bool _isReconnecting = false;
  int _retryAttempt = 0;

  void bindData() async {
    userName = await Preference.getUserName();
    email = await Preference.getEmail();
    token = await Preference.getToken();
    ipAddress = await getLocalIpAddress();
    loadStorage();
    setState(() {});
  }

  void _retryReconnect() async {
    if (_isReconnecting) return;

    _isReconnecting = true;
    _retryAttempt++;

    final delay = Duration(seconds: (_retryAttempt > 5) ? 5 : _retryAttempt);

    await Future.delayed(delay);

    _isReconnecting = false;
    _connectWebSocket();
  }

  void _connectWebSocket() async {
    if (await isExpired(token)) {
      Preference.setPreferenceLogin("", "", "", "", "");

      if (!context.mounted) return;
      Navigator.pushReplacement(
          context, MaterialPageRoute(builder: (_) => const LoginScreen()));
      return;
    }
    channel = WebSocketChannel.connect(Uri.parse(await wsUrl()));

    // Optional: listen messages
    channel!.stream.listen((message) {
      final data = jsonDecode(message);
      final operation = data['operation'];

      if (operation == 'INSERT') {
        // insert ke storageDevices
        storagedevices.add({
          'id': data['id'],
          'ip': data['ip_server'],
          'port': data['port'],
          'deviceName': data['device_name'],
        });
      } else if (operation == 'DELETE') {
        // hapus berdasarkan id
        final id = data['id'];

        storagedevices.removeWhere((item) => item['id'] == id);
      }

      setState(() {}); // Refresh UI
    }, onDone: () {
      _retryReconnect();
    }, onError: (error) {
      _retryReconnect();
    });
  }

  Future<void> reconnect() async {
    if (storagedevices.isEmpty) return;

    await Future.wait(
      storagedevices.map((d) async {
        final ip = d['ip'];
        final imeiAddress = d['imei'];
        final port = d['port'];
        final googleID = getGoogleId(await Preference.getToken());

        if (imei == imeiAddress) {
          selectedIndex = 0;
        }

        final uri = Uri.parse('http://$ip:$port/ping?sub=$googleID');

        try {
          final res = await http.get(uri).timeout(const Duration(seconds: 10));

          if (res.statusCode == 200) {
            Map<String, dynamic>? info;

            try {
              final body = res.body.trim();
              if (body.isNotEmpty && body.startsWith('{')) {
                info = jsonDecode(body) as Map<String, dynamic>;
                final freeSpace = (info['freeSpace'] as num?)?.toDouble();
                final totalSpace = (info['totalSpace'] as num?)?.toDouble();

                d['freeSpace'] = freeSpace;
                d['totalSpace'] = totalSpace;
              }
            } catch (_) {}

            // update existing item
            d['status'] = 'connected';
            d['disconnect'] = false;
            d['lastSeen'] = DateTime.now().toIso8601String();
            if (info != null) d['info'] = info;

            return;
          } else {
            if (imei == imeiAddress) {
              generateLocalConnection(port);
            }
          }
        } catch (_) {
          // ignore
        }

        // fallback failed -> mark disconnected
        d['status'] = 'disconnected';
        d['disconnect'] = true;
        d['freeSpace'] = 0.0;
        d['totalSpace'] = 0.0;
        d['lastSeen'] = DateTime.now().toIso8601String();
      }),
    );

    setState(() {});
  }

  Future<void> ensureServerRunning(int port) async {
    port = port;

    // 1) kalau service tidak jalan, start
    final running = await FlutterForegroundTask.isRunningService;
    if (running != true) {
      await ForegroundHelper.init();
      await ForegroundHelper.startServerService(port: port);
      return;
    }

    // 2) service jalan tapi HTTP server tidak respon -> restart ringan
    final alive = await isServerAlive(port);
    if (!alive) {
      // kalau ada API stop, pakai ini:
      // await ForegroundHelper.stopServerService();
      // await Future.delayed(const Duration(milliseconds: 300));
      await ForegroundHelper.startServerService(port: port);
    }
  }

  Future<void> getDeviceName() async {
    final deviceInfo = DeviceInfoPlugin();
    String name = 'Unknown';

    try {
      if (Platform.isAndroid) {
        final androidInfo = await deviceInfo.androidInfo;
        // Aman walau null
        name = androidInfo.device;
        imei = androidInfo.id;
      } else {
        name = 'Unsupported platform';
      }
    } catch (e) {
      // Print error untuk debug
      name = 'Failed to get device info';
    }

    if (mounted) {
      setState(() {
        deviceName = name;
      });
    }
  }

  @override
  void initState() {
    bindData();
    getDeviceName();
    _checkClientTimer?.cancel();

    _checkClientTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) async {
        await reconnect();
      },
    );
    super.initState();
  }

  @override
  void dispose() {
    if (channel != null) {
      channel!.sink.close();
    }
    _checkClientTimer?.cancel();
    super.dispose();
  }

  Future<void> generateLocalConnection(int port) async {
    if (await isExpired(token)) {
      Preference.setPreferenceLogin("", "", "", "", "");

      if (!context.mounted) return;
      Navigator.pushReplacement(
          context, MaterialPageRoute(builder: (_) => const LoginScreen()));
      return;
    }

    await ForegroundHelper.init();

    if (port == 0) {
      port = await getAvailablePort();
    }

    await ForegroundHelper.startServerService(port: port);

    var ipdAddress = await getLocalIpAddress();
    DashboardConnection reqDashboard = DashboardConnection(
        id: 0,
        ipServer: ipdAddress!,
        port: port,
        imei: imei,
        deviceName: deviceName,
        createdDate: "",
        updatedDate: null,
        userID: "");
    DashboardConnection.deleteDashboardConnection(reqDashboard)
        .then((resultMessage) {
      if (resultMessage == "") {
        DashboardConnection.createDashboardConnection(reqDashboard)
            .then((result) async {
          if (result == "") {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Connection Berhasil dibuat')),
            );
            reconnect();
          } else {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Connection gagal')),
            );
            await FlutterForegroundTask.stopService();
          }
        });
      }
    });
  }

  Future<void> stopService() async {
    if (await isExpired(token)) {
      Preference.setPreferenceLogin("", "", "", "", "");

      if (!context.mounted) return;
      Navigator.pushReplacement(
          context, MaterialPageRoute(builder: (_) => const LoginScreen()));
      return;
    }

    DashboardConnection reqDashboard = DashboardConnection(
        id: 0,
        ipServer: "",
        port: 0,
        imei: imei,
        deviceName: deviceName,
        createdDate: "",
        updatedDate: null,
        userID: "");
    DashboardConnection.deleteDashboardConnection(reqDashboard)
        .then((result) async {
      if (result == "") {
        await FlutterForegroundTask.stopService();
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Connection Berhasil ditutup')),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Gagal menutup connection')),
        );
      }
    });
  }

  Future<void> loadStorage() async {
    if (await isExpired(token)) {
      Preference.setPreferenceLogin("", "", "", "", "");

      if (!context.mounted) return;
      Navigator.pushReplacement(
          context, MaterialPageRoute(builder: (_) => const LoginScreen()));
      return;
    }

    final data = await DashboardConnection.getDashboardConnection();

    // cek koneksi semua device paralel
    final List<Map<String, dynamic>> checked = await Future.wait(
      data.map((d) async {
        final ip = d.ipServer;
        final imeiAddress = d.imei;
        final port = d.port;
        final googleID = getGoogleId(await Preference.getToken());

        if (imei == imeiAddress) {
          selectedIndex = 0;
        }

        final uri = Uri.parse('http://$ip:$port/ping?sub=$googleID');
        try {
          final res = await http.get(uri).timeout(const Duration(seconds: 10));
          if (res.statusCode == 200) {
            Map<String, dynamic>? info;
            double? freeSpace = 0.0;
            double? totalSpace = 0.0;
            try {
              final body = res.body.trim();
              if (body.isNotEmpty && body.startsWith('{')) {
                info = jsonDecode(body) as Map<String, dynamic>;

                freeSpace = (info['freeSpace'] as num?)?.toDouble();
                totalSpace = (info['totalSpace'] as num?)?.toDouble();
              }
            } catch (_) {/* ignore parse error */}

            return {
              'id': d.id,
              'ip': d.ipServer,
              'freeSpace': freeSpace,
              'totalSpace': totalSpace,
              'port': d.port,
              'imei': d.imei,
              'deviceName': d.deviceName,
              'status': 'connected',
              'disconnect': false,
              'lastSeen': DateTime.now().toIso8601String(),
              if (info != null) 'info': info, // opsional simpan info /ping
            };
          } else {
            if (imei == imeiAddress) {
              generateLocalConnection(port);
            }
          }
        } catch (_) {
          // timeout / network error jatuh ke bawah
        }

        // gagal -> tandai disconnect
        return {
          'id': d.id,
          'ip': d.ipServer,
          'freeSpace': 0.0,
          'totalSpace': 0.0,
          'port': d.port,
          'imei': d.imei,
          'deviceName': d.deviceName,
          'status': 'disconnected',
          'disconnect': true,
          'lastSeen': DateTime.now().toIso8601String(),
        };
      }),
    );

    if (!mounted) return;
    setState(() {
      storagedevices = checked;

      _connectWebSocket();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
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
              const SizedBox(height: 20),
              Text(
                'Hi $userName',
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const Text('Here is your overview'),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey.shade300),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(deviceName,
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    Text(email),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.green.shade100,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Text("Normal User"),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.all(2.0),
                child: Row(
                  children: [
                    Flexible(
                      flex: 1,
                      child: _DashboardButton(
                        onTap: () {},
                        icon: Image.asset("assets/images/learnunCloud.png"),
                        label: 'Learn unCloud',
                      ),
                    ),
                    Flexible(
                      flex: 1,
                      child: _DashboardButton(
                        onTap: () {},
                        icon: Image.asset("assets/images/support.png"),
                        label: 'Support',
                      ),
                    ),
                    Flexible(
                      flex: 1,
                      child: _DashboardButton(
                        onTap: () {
                          Preference.setPreferenceLogin("", "", "", "", "");

                          Navigator.pushReplacement(
                              context,
                              MaterialPageRoute(
                                  builder: (_) => const LoginScreen()));
                        },
                        icon: Image.asset("assets/images/logout.png"),
                        label: 'Logout',
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                    color: Colors.blue[100], // biru tua
                    borderRadius:
                        BorderRadius.circular(12)), // sedikit border radius
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "Choose Device Role",
                      style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          color: Colors.blue[800]),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      "Devices only can be synchronized when logged in to same Gmail Account",
                      style: TextStyle(color: Colors.black, fontSize: 12),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            onTap: () {
                              setState(() {
                                if (selectedIndex == 1) {
                                  generateLocalConnection(0);
                                }
                                selectedIndex = 0;
                              });
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              decoration: BoxDecoration(
                                color: selectedIndex == 0
                                    ? Colors.blue
                                    : Colors.white,
                                borderRadius: const BorderRadius.only(
                                  topLeft: Radius.circular(30),
                                  bottomLeft: Radius.circular(30),
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                "Receiving File",
                                style: TextStyle(
                                  color: selectedIndex == 0
                                      ? Colors.white
                                      : Colors.black87,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: GestureDetector(
                            onTap: () {
                              setState(() {
                                if (selectedIndex == 0) {
                                  stopService();
                                }
                                selectedIndex = 1;
                              });
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              decoration: BoxDecoration(
                                color: selectedIndex == 1
                                    ? Colors.blue
                                    : Colors.white,
                                borderRadius: const BorderRadius.only(
                                  topRight: Radius.circular(30),
                                  bottomRight: Radius.circular(30),
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                "Sending File",
                                style: TextStyle(
                                  color: selectedIndex == 1
                                      ? Colors.white
                                      : Colors.black87,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              const Row(
                mainAxisAlignment: MainAxisAlignment.start,
                children: [
                  Text("List of available devices",
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  Spacer(),
                  Icon(Icons.sort),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.grey.shade400),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    children: [
                      storagedevices.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.all(16),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.devices_other,
                                      color: Colors.grey[500]),
                                  const SizedBox(width: 8),
                                  Text('Belum ada perangkat tersimpan',
                                      style:
                                          TextStyle(color: Colors.grey[600])),
                                ],
                              ),
                            )
                          : ListView.separated(
                              shrinkWrap: true,
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              itemCount: storagedevices.length,
                              separatorBuilder: (_, __) => Divider(
                                  height: 1, color: Colors.grey.shade300),
                              itemBuilder: (context, i) {
                                final d = storagedevices[i];
                                final name =
                                    (d['deviceName'] ?? 'Unknown').toString();
                                final ip = (d['ip'] ?? '-').toString();
                                final port = (d['port'] ?? '-').toString();
                                final isConnected = d['disconnect'] == false;

                                return ListTile(
                                  contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 4),
                                  leading: Stack(
                                    children: [
                                      const Icon(Icons.phone_android,
                                          size: 36, color: Colors.black87),
                                      Positioned(
                                        right: 0,
                                        bottom: 0,
                                        child: Container(
                                          width: 12,
                                          height: 12,
                                          decoration: BoxDecoration(
                                            color: isConnected
                                                ? Colors.green
                                                : Colors.red,
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                                color: Colors.white, width: 2),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  title: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(name,
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w600)),
                                      Row(
                                        children: [
                                          Container(
                                            margin:
                                                const EdgeInsets.only(top: 2),
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 8, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: isConnected
                                                  ? Colors.green.shade50
                                                  : Colors.red.shade50,
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                              border: Border.all(
                                                color: isConnected
                                                    ? Colors.green
                                                    : Colors.red,
                                                width: 1,
                                              ),
                                            ),
                                            child: Text(
                                              isConnected
                                                  ? 'Online'
                                                  : 'Offline',
                                              style: TextStyle(
                                                color: isConnected
                                                    ? Colors.green[800]
                                                    : Colors.red[800],
                                                fontSize: 12,
                                                fontWeight: FontWeight.w500,
                                              ),
                                            ),
                                          ),
                                          const Spacer(),
                                          Text(
                                            isConnected
                                                ? 'Internal Storage'
                                                : '',
                                            style: const TextStyle(
                                              color: Colors.black,
                                              fontSize: 12,
                                            ),
                                          )
                                        ],
                                      ),
                                      isConnected
                                          ? StorageBar(
                                              freeSpace: d['freeSpace'],
                                              totalSpace: d['totalSpace'],
                                            )
                                          : const SizedBox()
                                    ],
                                  ),
                                  onTap: isConnected && selectedIndex == 1
                                      ? () {
                                          Navigator.push(
                                            context,
                                            MaterialPageRoute(
                                              builder: (_) => FolderListPage(
                                                ip: ip,
                                                port: int.tryParse(port) ?? 0,
                                              ),
                                            ),
                                          );
                                        }
                                      : null,
                                );
                              },
                            ),
                    ],
                  )),
              const SizedBox(height: 30),
            ],
          ),
        ),
      ),
    );
  }
}

class StorageBar extends StatelessWidget {
  final double freeSpace; // dalam GB
  final double totalSpace; // dalam GB

  const StorageBar({
    super.key,
    required this.freeSpace,
    required this.totalSpace,
  });

  String formatGB(double value) => "${(value / 1024).toStringAsFixed(2)} GB";

  @override
  Widget build(BuildContext context) {
    final used = totalSpace - freeSpace;
    final percent = used / totalSpace;

    debugPrint(freeSpace.toString());
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: LinearProgressIndicator(
              value: percent,
              minHeight: 14,
              valueColor: AlwaysStoppedAnimation<Color>(Colors.blue.shade300),
              backgroundColor: Colors.grey[300],
            ),
          ),
          Text(
            "${formatGB(used)} / ${formatGB(totalSpace)} used "
            "(${((1 - percent) * 100).toStringAsFixed(1)}% free)",
            style: TextStyle(fontSize: 12, color: Colors.grey[600]),
          ),
        ],
      ),
    );
  }
}

class _DashboardButton extends StatelessWidget {
  final Widget icon;
  final String label;
  final Function() onTap;

  const _DashboardButton(
      {required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: SizedBox(
        width: 80,
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Colors.black26),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: 23,
                  maxHeight: 23,
                ),
                child: icon,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}
