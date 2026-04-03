import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:uncloud_app/background/foreground_helper.dart';
import 'package:uncloud_app/components/session.dart';
import 'package:uncloud_app/file_manager/file_manager.dart';
import 'package:uncloud_app/helper/helper.dart';
import 'package:uncloud_app/login/login.dart';
import 'package:http/http.dart' as http;
import 'package:uncloud_app/services/discovery_service.dart';
import 'package:uncloud_app/services/storage_info_service.dart';
import 'package:uncloud_app/services/saved_session_service.dart';
import 'package:uncloud_app/model/saved_session.dart';
import 'package:uncloud_app/model/storage_info.dart';
import 'package:uncloud_app/services/sync_service.dart';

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
  List<StorageInfo> _localStorageInfo = [];
  List<SavedSession> _savedSessions = [];
  int _sendingTabIndex = 1; // 0 = Saved Sessions, 1 = New Devices

  void bindData() async {
    userName = await Preference.getUserName();
    email = await Preference.getEmail();
    ipAddress = await getLocalIpAddress();
    loadStorage();
    final wasServing = await Preference.getIsServerMode();
    if (wasServing) {
      final lastPort = await Preference.getLastServerPort();
      await generateLocalConnection(lastPort);
      final info = await StorageInfoService.queryLocal();
      if (mounted) setState(() => _localStorageInfo = info);
    }
    setState(() {});
  }


  Future<void> reconnect() async {
    if (storagedevices.isEmpty) return;

    await Future.wait(
      storagedevices.map((d) async {
        final ip = d['ip'];
        final imeiAddress = d['imei'];
        final port = d['port'];
        final googleID = await Preference.getGoogleID();
        final wasDisconnected = d['disconnect'] == true;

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

                d['freeSpace'] = freeSpace ?? 0.0;
                d['totalSpace'] = totalSpace ?? 0.0;
              }
            } catch (_) {}

            // update existing item
            d['status'] = 'connected';
            d['disconnect'] = false;
            d['lastSeen'] = DateTime.now().toIso8601String();
            if (info != null) {
              d['info'] = info;
              d['sdCardPath'] = info['sdCardPath'];
            }

            // Save/update session for Sending tab
            final deviceId = d['deviceId'] as String? ?? '';
            if (deviceId.isNotEmpty) {
              final alreadySaved = await SavedSessionService.isSaved(deviceId);
              if (!alreadySaved) {
                await SavedSessionService.save(SavedSession(
                  deviceId: deviceId,
                  deviceName: d['deviceName'] as String? ?? 'Unknown',
                  lastKnownIP: d['ip'] as String,
                  lastKnownPort: d['port'] as int,
                  lastConnectedAt: DateTime.now().toIso8601String(),
                  hasSDCard: d['sdCardPath'] != null,
                  lastSDFreeSpace: d['sdFreeSpace'] as double?,
                  lastInternalFreeSpace: d['freeSpace'] as double?,
                ));
              } else {
                await SavedSessionService.update(
                  deviceId,
                  newIP: d['ip'] as String,
                  newPort: d['port'] as int,
                  internalFree: d['freeSpace'] as double?,
                  sdFree: d['sdFreeSpace'] as double?,
                  hasSDCard: d['sdCardPath'] != null,
                );
              }
              d['isSaved'] = true;
              final updated = await SavedSessionService.loadAll();
              if (mounted) setState(() => _savedSessions = updated);
            }

            // Trigger auto-sync when device comes back online
            if (wasDisconnected && imei != imeiAddress) {
              SyncService.syncDevice(device: d);
            }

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
      final googleID = await Preference.getGoogleID();
      await ForegroundHelper.startServerService(port: port, googleID: googleID);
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
    _checkClientTimer?.cancel();
    DiscoveryService.stopDiscovery();
    super.dispose();
  }

  Future<void> generateLocalConnection(int port) async {
    await ForegroundHelper.init();

    if (port == 0) {
      port = await getAvailablePort();
    }

    final googleID = await Preference.getGoogleID();
    await StorageInfoService.ensureFolders();
    final sdCardPath = await StorageInfoService.getSDCardPath() ?? '';
    await ForegroundHelper.startServerService(
      port: port,
      googleID: googleID,
      sdCardPath: sdCardPath,
      deviceId: imei,
    );
    await Preference.setServerMode(true, port: port);
    await DiscoveryService.advertise(port: port, deviceName: deviceName, deviceId: imei);

    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Connection Berhasil dibuat')),
    );
    reconnect();
  }

  Future<void> stopService() async {
    await Preference.setServerMode(false);
    DiscoveryService.stopAdvertising();
    await FlutterForegroundTask.stopService();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Connection Berhasil ditutup')),
    );
  }

  Widget _buildStorageCard() {
    if (_localStorageInfo.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.green.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.green.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'AVAILABLE STORAGE',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: Colors.green.shade700,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 8),
          for (final info in _localStorageInfo) ...[
            _buildStorageRow(info),
            const SizedBox(height: 6),
          ],
        ],
      ),
    );
  }

  Widget _buildStorageRow(StorageInfo info) {
    final label = info.isExternal ? 'SD Card' : 'Internal Storage';
    final freeStr = '${info.freeGB.toStringAsFixed(1)} GB free';
    final fraction = info.usedFraction.clamp(0.0, 1.0);
    final color = info.isExternal ? Colors.blue.shade600 : Colors.green.shade600;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: const TextStyle(fontSize: 11)),
            Text(freeStr,
                style: TextStyle(
                    fontSize: 11, fontWeight: FontWeight.w600, color: color)),
          ],
        ),
        const SizedBox(height: 2),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(
            value: fraction,
            backgroundColor: color.withValues(alpha: 0.2),
            color: color,
            minHeight: 5,
          ),
        ),
        const SizedBox(height: 1),
        Text(
          '${info.usedGB.toStringAsFixed(1)} / ${info.totalGB.toStringAsFixed(1)} GB used',
          style: const TextStyle(fontSize: 9, color: Colors.grey),
        ),
      ],
    );
  }

  String _formatDate(String iso) {
    try {
      final dt = DateTime.parse(iso);
      final diff = DateTime.now().difference(dt);
      if (diff.inDays == 0) return 'today';
      if (diff.inDays == 1) return 'yesterday';
      return '${diff.inDays} days ago';
    } catch (_) {
      return '';
    }
  }

  Widget _buildSavedSessionsTab() {
    final onlineIds = storagedevices
        .where((d) => d['disconnect'] == false)
        .map((d) => d['deviceId'] as String? ?? '')
        .toSet();

    if (_savedSessions.isEmpty) {
      return const Center(
        child: Text(
          'No saved sessions yet.\nConnect to a device to save it.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.grey),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(8),
      itemCount: _savedSessions.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (context, i) {
        final session = _savedSessions[i];
        final isOnline = onlineIds.contains(session.deviceId);
        final liveDevice = storagedevices.firstWhere(
          (d) => d['deviceId'] == session.deviceId,
          orElse: () => {},
        );
        return ListTile(
          leading: Stack(
            children: [
              const Icon(Icons.phone_android, size: 32),
              Positioned(
                right: 0,
                bottom: 0,
                child: Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: isOnline ? Colors.green : Colors.grey,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 1.5),
                  ),
                ),
              ),
            ],
          ),
          title: Text(
            session.deviceName,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: isOnline ? Colors.black87 : Colors.grey,
            ),
          ),
          subtitle: Text(
            isOnline
                ? '${(liveDevice['freeSpace'] as double? ?? session.lastInternalFreeSpace ?? 0).toStringAsFixed(1)} GB free'
                : 'Last seen ${_formatDate(session.lastConnectedAt)}',
            style: TextStyle(
              fontSize: 12,
              color: isOnline ? Colors.green.shade700 : Colors.grey,
            ),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: isOnline ? Colors.green.shade50 : Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  isOnline ? 'Online' : 'Offline',
                  style: TextStyle(
                    fontSize: 11,
                    color: isOnline ? Colors.green.shade700 : Colors.grey,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                icon: const Icon(Icons.delete_outline, color: Colors.red, size: 20),
                tooltip: 'Remove saved session',
                onPressed: () async {
                  await SavedSessionService.delete(session.deviceId);
                  final updated = await SavedSessionService.loadAll();
                  setState(() {
                    _savedSessions = updated;
                    if (_savedSessions.isEmpty) _sendingTabIndex = 1;
                  });
                },
              ),
            ],
          ),
          onTap: isOnline
              ? () => _handleSavedSessionTap(session, liveDevice)
              : () {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                    content: Text(
                        'Device not on this WiFi. Ask them to open unCloud on the same network.'),
                  ));
                },
        );
      },
    );
  }

  Widget _buildNewDevicesTab() {
    final newDevices = storagedevices.where((d) => d['isSaved'] != true).toList();

    if (newDevices.isEmpty) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(strokeWidth: 2),
            SizedBox(height: 12),
            Text('Scanning for devices…', style: TextStyle(color: Colors.grey)),
          ],
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(8),
      itemCount: newDevices.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (context, i) {
        final d = newDevices[i];
        final ip = (d['ip'] ?? '-').toString();
        final port = d['port'] as int? ?? 0;
        return ListTile(
          leading: const Icon(Icons.phone_android),
          title: Text(d['deviceName'] as String? ?? 'Unknown'),
          subtitle: Text(
            '${(d['freeSpace'] as double? ?? 0).toStringAsFixed(1)} GB free',
            style: const TextStyle(fontSize: 12),
          ),
          trailing: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.orange.shade50,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Text('New',
                style: TextStyle(fontSize: 11, color: Colors.deepOrange)),
          ),
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => FolderListPage(ip: ip, port: port),
              ),
            );
          },
        );
      },
    );
  }

  void _handleSavedSessionTap(SavedSession session, Map<String, dynamic> liveDevice) {
    final sdCardPath = liveDevice['sdCardPath'] as String?;
    final ip = (liveDevice['ip'] ?? '').toString();
    final port = liveDevice['port'] as int? ?? 0;

    if (sdCardPath != null && sdCardPath.isNotEmpty) {
      _showStoragePicker(
        session: session,
        ip: ip,
        port: port,
        internalFree: liveDevice['freeSpace'] as double? ?? 0.0,
        internalTotal: liveDevice['totalSpace'] as double? ?? 0.0,
        sdFree: liveDevice['sdFreeSpace'] as double? ?? 0.0,
        sdTotal: liveDevice['sdTotalSpace'] as double? ?? 0.0,
        sdCardPath: sdCardPath,
      );
    } else {
      _openFolderBrowser(ip: ip, port: port, dest: 'internal');
    }
  }

  void _showStoragePicker({
    required SavedSession session,
    required String ip,
    required int port,
    required double internalFree,
    required double internalTotal,
    required double sdFree,
    required double sdTotal,
    required String sdCardPath,
  }) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Send to ${session.deviceName}',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            const Text('Choose destination storage:',
                style: TextStyle(color: Colors.grey)),
            const SizedBox(height: 12),
            _storagePickerTile(
              icon: Icons.phone_android,
              label: 'Internal Storage',
              freeGB: internalFree,
              totalGB: internalTotal,
              isLastUsed: !session.hasSDCard,
              color: Colors.blue.shade700,
              onTap: () {
                Navigator.pop(ctx);
                _openFolderBrowser(ip: ip, port: port, dest: 'internal');
              },
            ),
            const SizedBox(height: 8),
            _storagePickerTile(
              icon: Icons.sd_card,
              label: 'SD Card',
              freeGB: sdFree,
              totalGB: sdTotal,
              isLastUsed: session.hasSDCard,
              color: Colors.green.shade700,
              onTap: () {
                Navigator.pop(ctx);
                _openFolderBrowser(ip: ip, port: port, dest: 'sdcard');
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Widget _storagePickerTile({
    required IconData icon,
    required String label,
    required double freeGB,
    required double totalGB,
    required bool isLastUsed,
    required Color color,
    required VoidCallback onTap,
  }) {
    final fraction = totalGB > 0 ? (totalGB - freeGB) / totalGB : 0.0;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          border: Border.all(
              color: isLastUsed ? color : Colors.grey.shade300,
              width: isLastUsed ? 1.5 : 1),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(icon, color: color),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(label,
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                      if (isLastUsed) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text('Last used',
                              style: TextStyle(fontSize: 10, color: color)),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 4),
                  LinearProgressIndicator(
                    value: fraction.clamp(0.0, 1.0),
                    backgroundColor: Colors.grey.shade200,
                    color: color,
                    minHeight: 4,
                  ),
                  const SizedBox(height: 2),
                  Text('${freeGB.toStringAsFixed(1)} GB free',
                      style:
                          const TextStyle(fontSize: 11, color: Colors.grey)),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: Colors.grey),
          ],
        ),
      ),
    );
  }

  void _openFolderBrowser({
    required String ip,
    required int port,
    required String dest,
  }) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => FolderListPage(ip: ip, port: port, dest: dest),
      ),
    );
  }

  Future<void> loadStorage() async {
    // Load saved sessions and set smart default tab
    final sessions = await SavedSessionService.loadAll();
    if (mounted) {
      setState(() {
        _savedSessions = sessions;
        _sendingTabIndex = sessions.isEmpty ? 1 : 0;
      });
    }

    // Show cached device list immediately
    final cached = await Preference.getStorageConnection();
    if (cached.isNotEmpty && mounted) {
      setState(() {
        storagedevices = cached;
      });
    }

    // Merge mDNS-discovered devices (LAN-only, no cloud needed)
    DiscoveryService.discover().listen((discovered) async {
      if (!mounted) return;
      final host = discovered['host'] as String;
      final deviceId = discovered['deviceId'] as String? ?? '';
      final alreadyKnown = storagedevices.any((d) => d['ip'] == host);
      if (!alreadyKnown) {
        final isSaved = deviceId.isNotEmpty && await SavedSessionService.isSaved(deviceId);
        if (!mounted) return;
        setState(() {
          storagedevices.add({
            'ip': host,
            'port': discovered['port'],
            'deviceName': discovered['deviceName'],
            'deviceId': deviceId,
            'isSaved': isSaved,
            'status': 'connected',
            'disconnect': false,
            'freeSpace': 0.0,
            'totalSpace': 0.0,
            'sdCardPath': null,
          });
        });
      }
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
                              StorageInfoService.queryLocal().then((info) {
                                if (mounted) setState(() => _localStorageInfo = info);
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
              if (selectedIndex == 0) _buildStorageCard(),
              const SizedBox(height: 20),
              if (selectedIndex == 1) ...[
                DefaultTabController(
                  length: 2,
                  initialIndex: _sendingTabIndex,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TabBar(
                        onTap: (i) => setState(() => _sendingTabIndex = i),
                        tabs: [
                          Tab(
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.star, size: 14),
                                const SizedBox(width: 4),
                                Text('Saved (${_savedSessions.length})'),
                              ],
                            ),
                          ),
                          const Tab(
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.search, size: 14),
                                SizedBox(width: 4),
                                Text('New Devices'),
                              ],
                            ),
                          ),
                        ],
                      ),
                      SizedBox(
                        height: 320,
                        child: TabBarView(
                          physics: const NeverScrollableScrollPhysics(),
                          children: [
                            _buildSavedSessionsTab(),
                            _buildNewDevicesTab(),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ] else ...[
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
                                      isConnected && (d['totalSpace'] as double? ?? 0.0) > 0
                                          ? StorageBar(
                                              freeSpace: d['freeSpace'] as double? ?? 0.0,
                                              totalSpace: d['totalSpace'] as double? ?? 0.0,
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
              ],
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
