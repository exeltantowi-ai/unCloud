import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:uncloud_app/background/foreground_helper.dart';
import 'package:uncloud_app/components/session.dart';
import 'package:uncloud_app/dashboard/setup_storage.dart';
import 'package:uncloud_app/file_manager/file_manager.dart';
import 'package:uncloud_app/helper/helper.dart';
import 'package:uncloud_app/login/login.dart';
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
  String deviceName = '';
  List<Map<String, dynamic>> clientdevices = [];
  List<Map<String, dynamic>> storagedevices = [];
  void bindData() async {
    userName = await Preference.getUserName();
    email = await Preference.getEmail();
    setState(() {});
  }

  Future<void> loadClient() async {
    final data = await Preference.getConnections("Client_Connection");

    // Urutkan terbaru di atas (berdasarkan timestamp)
    data.sort((a, b) => (b['timestamp'] ?? '')
        .toString()
        .compareTo((a['timestamp'] ?? '').toString()));

    // Loop tiap client di data
    for (final d in data) {
      final port = d['port'];
      if (port != null) {
        await ensureServerRunning(port);
      }
    }

    if (!mounted) return;
    setState(() {
      clientdevices = data;
    });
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

  Future<void> loadStorage() async {
    final data = await Preference.getConnections("Storage_Connection");

    // urutkan terbaru di atas (berdasarkan timestamp)
    data.sort((a, b) => (b['timestamp'] ?? '')
        .toString()
        .compareTo((a['timestamp'] ?? '').toString()));

    // cek koneksi semua device paralel
    final List<Map<String, dynamic>> checked = await Future.wait(
      data.map((d) async {
        final ip = (d['ip'] ?? d['host'] ?? '').toString();
        final port = int.tryParse('${d['port'] ?? d['httpPort'] ?? 80}') ?? 80;

        // fallback: kalau ip kosong, tandai disconnect
        if (ip.isEmpty) {
          return {
            ...d,
            'status': 'disconnected',
            'disconnect': true,
            'lastSeen': DateTime.now().toIso8601String(),
          };
        }

        final uri = Uri.parse('http://$ip:$port/ping?sub=$email');

        try {
          final res = await http.get(uri).timeout(const Duration(seconds: 10));
          if (res.statusCode == 200) {
            Map<String, dynamic>? info;
            try {
              final body = res.body.trim();
              if (body.isNotEmpty && body.startsWith('{')) {
                info = jsonDecode(body) as Map<String, dynamic>;
              }
            } catch (_) {/* ignore parse error */}

            return {
              ...d,
              'status': 'connected',
              'disconnect': false,
              'lastSeen': DateTime.now().toIso8601String(),
              if (info != null) 'info': info, // opsional simpan info /ping
            };
          }
        } catch (_) {
          // timeout / network error jatuh ke bawah
        }

        // gagal -> tandai disconnect
        return {
          ...d,
          'status': 'disconnected',
          'disconnect': true,
          'lastSeen': DateTime.now().toIso8601String(),
        };
      }),
    );

    if (!mounted) return;
    setState(() {
      storagedevices = checked;
    });
  }

  Future<void> getDeviceName() async {
    final deviceInfo = DeviceInfoPlugin();
    String name = 'Unknown';

    try {
      if (Platform.isAndroid) {
        final androidInfo = await deviceInfo.androidInfo;
        // Aman walau null
        name = androidInfo.device;
      } else if (Platform.isIOS) {
        final iosInfo = await deviceInfo.iosInfo;
        name = iosInfo.name;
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

    loadClient();
    loadStorage();
    _checkClientTimer =
        Timer.periodic(const Duration(seconds: 10), (timer) async {
      loadClient();
      loadStorage();
    });
    super.initState();
  }

  @override
  void dispose() {
    _checkClientTimer?.cancel(); // tetap stop timer untuk amankan memory leak
    super.dispose();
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
                        // const Spacer(),
                        // const Text("Next Payment: dd-mm-yyyy"),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.all(8.0),
                child: Wrap(
                  spacing: 9, // jarak horizontal antar tombol
                  runSpacing: 9, // jarak vertikal antar tombol
                  alignment: WrapAlignment.center,
                  children: [
                    _DashboardButton(
                      onTap: () {},
                      icon: Image.asset("assets/images/accountSetting.png"),
                      label: 'Account Setting',
                    ),
                    _DashboardButton(
                      onTap: () {},
                      icon: Image.asset("assets/images/learnunCloud.png"),
                      label: 'Learn unCloud',
                    ),
                    // _DashboardButton(
                    //   onTap: () {},
                    //   icon: Image.asset("assets/images/learnunCloud.png"),
                    //   label: 'Premium Feature',
                    // ),
                    _DashboardButton(
                      onTap: () {},
                      icon: Image.asset("assets/images/notification.png"),
                      label: 'Notification',
                    ),
                    // _DashboardButton(
                    //   onTap: () {},
                    //   icon: Image.asset("assets/images/notification.png"),
                    //   label: 'Reset all settings',
                    // ),
                    _DashboardButton(
                      onTap: () {},
                      icon: Image.asset("assets/images/agreement.png"),
                      label: 'Terms & Condition',
                    ),
                    _DashboardButton(
                      onTap: () {},
                      icon: Image.asset("assets/images/support.png"),
                      label: 'Support',
                    ),
                    _DashboardButton(
                      onTap: () {
                        Preference.setPreferenceLogin("", "");

                        Navigator.pushReplacement(
                            context,
                            MaterialPageRoute(
                                builder: (_) => const LoginScreen()));
                      },
                      icon: Image.asset("assets/images/logout.png"),
                      label: 'Logout',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Container(
                height: 60,
                width: double.infinity,
                color: Colors.grey.shade300,
                alignment: Alignment.center,
                child: const Text("Advertising Placement"),
              ),
              const SizedBox(height: 20),
              const Text("Storage Devices",
                  style: TextStyle(fontWeight: FontWeight.bold)),
              Row(
                children: [
                  InkWell(
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => const SetupStorageScreen()),
                        );
                      },
                      child: const Icon(Icons.add)),
                  const Spacer(),
                  Text("${storagedevices.length} Storage"),
                  const Icon(Icons.chevron_left),
                  const Icon(Icons.chevron_right),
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
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              itemCount: storagedevices.length,
                              separatorBuilder: (_, __) => Divider(
                                  height: 1, color: Colors.grey.shade300),
                              itemBuilder: (context, i) {
                                final d = storagedevices[i];
                                final name =
                                    (d['deviceName'] ?? 'Unknown').toString();
                                final ip = (d['ip'] ?? '-').toString();
                                final port = (d['port'] ?? '-').toString();
                                final os = (d['os'] ?? '-').toString();
                                final osVer = (d['osVersion'] ?? '').toString();
                                final isConnected = d['disconnect'] == false;

                                return Dismissible(
                                  key: ValueKey('storage_$ip'),
                                  direction: DismissDirection.horizontal,
                                  background: Container(
                                    color: Colors.red,
                                    alignment: Alignment.centerLeft,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 16),
                                    child: const Row(
                                      children: [
                                        Icon(Icons.delete_outline,
                                            color: Colors.white),
                                        SizedBox(width: 8),
                                        Text('Hapus',
                                            style:
                                                TextStyle(color: Colors.white)),
                                      ],
                                    ),
                                  ),
                                  onDismissed: (_) async {
                                    // Hapus dari list
                                    setState(() {
                                      storagedevices.removeWhere((e) =>
                                          (e['ip'] ?? '').toString() == ip);
                                    });
                                    // Persist ke storage
                                    await Preference.saveConnections(
                                        "Storage_Connection", storagedevices);
                                  },
                                  child: ListTile(
                                    contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 4),
                                    leading: Stack(
                                      children: [
                                        const Icon(Icons.android,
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
                                                  color: Colors.white,
                                                  width: 2),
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
                                        Container(
                                          margin: const EdgeInsets.only(top: 2),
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
                                            isConnected ? 'Online' : 'Offline',
                                            style: TextStyle(
                                              color: isConnected
                                                  ? Colors.green[800]
                                                  : Colors.red[800],
                                              fontSize: 12,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    subtitle: Text(
                                      '$ip • $os ${osVer.isNotEmpty ? "($osVer)" : ""}',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    trailing: const Icon(Icons.chevron_right),
                                    onTap: isConnected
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
                                  ),
                                );
                              },
                            ),
                    ],
                  )),
              const SizedBox(height: 20),
              const Text("Client Devices",
                  style: TextStyle(fontWeight: FontWeight.bold)),
              Row(
                children: [
                  InkWell(
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => const SetupStorageScreen()),
                        );
                      },
                      child: const Icon(Icons.add)),
                  const Spacer(),
                  Text("${clientdevices.length} Client"),
                  const Icon(Icons.chevron_left),
                  const Icon(Icons.chevron_right),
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
                      clientdevices.isEmpty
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
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              itemCount: clientdevices.length,
                              separatorBuilder: (_, __) => Divider(
                                  height: 1, color: Colors.grey.shade300),
                              itemBuilder: (context, i) {
                                final d = clientdevices[i];
                                final name =
                                    (d['deviceName'] ?? 'Unknown').toString();
                                final ip = (d['ip'] ?? '-').toString();
                                final os = (d['os'] ?? '-').toString();
                                final osVer = (d['osVersion'] ?? '').toString();

                                return Dismissible(
                                  key: ValueKey('client_$ip'),
                                  direction: DismissDirection.horizontal,
                                  background: Container(
                                    color: Colors.red,
                                    alignment: Alignment.centerLeft,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 16),
                                    child: const Row(
                                      children: [
                                        Icon(Icons.delete_outline,
                                            color: Colors.white),
                                        SizedBox(width: 8),
                                        Text('Hapus',
                                            style:
                                                TextStyle(color: Colors.white)),
                                      ],
                                    ),
                                  ),
                                  onDismissed: (_) async {
                                    // hapus dari list
                                    setState(() {
                                      clientdevices.removeWhere((e) =>
                                          (e['ip'] ?? '').toString() == ip);
                                    });

                                    // simpan ulang ke preferences
                                    await Preference.saveConnections(
                                        "Client_Connection", clientdevices);
                                  },
                                  child: ListTile(
                                    contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 4),
                                    leading: const Icon(Icons.android,
                                        size: 36, color: Colors.black87),
                                    title: Text(
                                      name,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w600),
                                    ),
                                    subtitle: Text(
                                      '$ip • $os ${osVer.isNotEmpty ? "($osVer)" : ""}',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    trailing: const Icon(Icons.chevron_right),
                                    onTap: () {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        SnackBar(
                                            content: Text('Open $name ($ip)')),
                                      );
                                    },
                                  ),
                                );
                              },
                            ),
                    ],
                  )),
              const SizedBox(height: 20),
              Container(
                height: 60,
                width: double.infinity,
                color: Colors.grey.shade300,
                alignment: Alignment.center,
                child: const Text("Advertising Placement"),
              ),
            ],
          ),
        ),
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
