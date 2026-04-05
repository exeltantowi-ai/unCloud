import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:uncloud_app/components/session.dart';
import 'package:uncloud_app/platform/platform_service_factory.dart';
import 'package:uncloud_app/presentation/file_manager/file_manager.dart';
import 'package:uncloud_app/helper/helper.dart';
import 'package:uncloud_app/presentation/login/login.dart';
import 'package:http/http.dart' as http;
import 'package:uncloud_app/data/services/discovery_service.dart';
import 'package:uncloud_app/data/services/storage_info_service.dart';
import 'package:uncloud_app/data/services/saved_session_service.dart';
import 'package:uncloud_app/domain/entities/saved_session.dart';
import 'package:uncloud_app/domain/entities/storage_info.dart';
import 'package:uncloud_app/data/services/sender_sync_service.dart';
import 'package:uncloud_app/data/services/sync_registration_service.dart';
import 'package:uncloud_app/domain/entities/sync_registration.dart';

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
  Map<String, SyncStatus?> _syncStatuses = {};
  int _sendingTabIndex = 1; // 0 = Saved Sessions, 1 = New Devices

  void bindData() async {
    userName = await Preference.getUserName();
    email = await Preference.getEmail();
    ipAddress = await getLocalIpAddress();
    final wasServing = await Preference.getIsServerMode();
    // Fix 4: set selectedIndex BEFORE loadStorage() so the UI is correct immediately
    if (wasServing && mounted) setState(() => selectedIndex = 0);
    loadStorage();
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

            // Update session if already saved (do NOT auto-save new devices)
            final deviceId = d['deviceId'] as String? ?? '';
            if (deviceId.isNotEmpty) {
              final alreadySaved = await SavedSessionService.isSaved(deviceId);
              d['isSaved'] = alreadySaved;
              if (alreadySaved) {
                await SavedSessionService.update(
                  deviceId,
                  newIP: d['ip'] as String,
                  newPort: d['port'] as int,
                  internalFree: d['freeSpace'] as double?,
                  sdFree: d['sdFreeSpace'] as double?,
                  hasSDCard: d['sdCardPath'] != null,
                );
                final updated = await SavedSessionService.loadAll();
                if (mounted) setState(() => _savedSessions = updated);
              }
            }

            // Trigger auto-sync when device comes back online
            if (wasDisconnected && imei != imeiAddress) {
              final deviceId = d['deviceId'] as String? ?? '';
              if (deviceId.isNotEmpty) {
                SenderSyncService.syncAllForReceiver(
                  receiverDeviceId: deviceId,
                  receiverIp: ip as String,
                  receiverPort: port as int,
                  googleId: googleID,
                );
              }
            }

            return;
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

  /// Ensures the background HTTP server is running on the given [port].
  ///
  /// Starts the server if not running. If it is running but the HTTP endpoint
  /// is not responding, performs a lightweight restart. Delegates to
  /// [PlatformServiceFactory] so the mechanism is platform-specific.
  Future<void> ensureServerRunning(int port) async {
    final svc = PlatformServiceFactory.instance;
    final running = await svc.isServerRunning();
    if (!running) {
      final googleID = await Preference.getGoogleID();
      final sdCardPath = await StorageInfoService.getSDCardPath() ?? '';
      await svc.startBackgroundServer(
        port: port,
        googleID: googleID,
        sdCardPath: sdCardPath,
        deviceId: imei,
      );
      return;
    }

    // Service is running but HTTP endpoint may be unresponsive — light restart
    final alive = await isServerAlive(port);
    if (!alive) {
      final googleID = await Preference.getGoogleID();
      final sdCardPath = await StorageInfoService.getSDCardPath() ?? '';
      await svc.startBackgroundServer(
        port: port,
        googleID: googleID,
        sdCardPath: sdCardPath,
        deviceId: imei,
      );
    }
  }

  /// Fetches device name and ID from the platform service.
  ///
  /// Sets [deviceName] and [imei] state fields. [imei] is used as the deviceId
  /// in UDP discovery packets and saved session keys. Triggers a UI rebuild via
  /// setState so the dashboard header reflects the actual device name.
  Future<void> getDeviceName() async {
    try {
      final svc = PlatformServiceFactory.instance;
      final name = await svc.getDeviceName();
      final id = await svc.getDeviceId();
      if (mounted) {
        setState(() {
          deviceName = name;
          imei = id;
        });
      }
    } catch (_) {
      if (mounted) setState(() => deviceName = 'Unknown Device');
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

  /// Starts the local NAS server and enters Receiving mode.
  ///
  /// Picks a random available port if [port] is 0. Stops UDP discovery listener
  /// (Receiving mode does not scan for peers), ensures storage folders exist,
  /// starts the background server via [PlatformServiceFactory], saves server mode
  /// state, and begins UDP advertising so other devices can discover this one.
  Future<void> generateLocalConnection(int port) async {
    if (port == 0) {
      port = await getAvailablePort();
    }

    // Fix 2 & 3: stop discovery listener — Receiving mode doesn't scan for peers
    DiscoveryService.stopDiscovery();

    final googleID = await Preference.getGoogleID();
    await StorageInfoService.ensureFolders();
    final sdCardPath = await StorageInfoService.getSDCardPath() ?? '';
    await PlatformServiceFactory.instance.startBackgroundServer(
      port: port,
      googleID: googleID,
      sdCardPath: sdCardPath,
      deviceId: imei,
    );
    await Preference.setServerMode(true, port: port);
    await DiscoveryService.advertise(port: port, deviceName: deviceName, deviceId: imei);

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Connection Berhasil dibuat')),
    );
  }

  /// Stops the background server and exits Receiving mode.
  ///
  /// Clears server mode preference, stops UDP advertising, and delegates server
  /// teardown to [PlatformServiceFactory].
  Future<void> stopService() async {
    await Preference.setServerMode(false);
    DiscoveryService.stopAdvertising();
    await PlatformServiceFactory.instance.stopBackgroundServer();
    // Fix 1: clear stale device list so reconnect() doesn't operate on ghost entries
    // Fix 3: stop UDP discovery listener — not needed while in Receiving mode
    DiscoveryService.stopDiscovery();
    if (mounted) setState(() => storagedevices = []);
    if (!mounted) return;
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

  Widget _buildDeviceCard({
    required String deviceName,
    required bool isOnline,
    required double freeSpaceMB,
    required double totalSpaceMB,
    bool isSaved = true,
    SyncStatus? syncStatus,
    VoidCallback? onTap,
    VoidCallback? onDelete,
  }) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      leading: Stack(
        children: [
          const Icon(Icons.phone_android, size: 36, color: Colors.black87),
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: isOnline ? Colors.green : Colors.grey,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
              ),
            ),
          ),
        ],
      ),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(deviceName, style: const TextStyle(fontWeight: FontWeight.w600)),
          Row(
            children: [
              Container(
                margin: const EdgeInsets.only(top: 2),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: isOnline ? Colors.green.shade50 : Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isOnline ? Colors.green : Colors.grey.shade400,
                    width: 1,
                  ),
                ),
                child: Text(
                  isOnline ? 'Online' : 'Offline',
                  style: TextStyle(
                    color: isOnline ? Colors.green[800] : Colors.grey,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              if (isOnline) ...[
                const SizedBox(width: 8),
                const Text('Internal Storage',
                    style: TextStyle(color: Colors.black, fontSize: 12)),
              ],
              if (!isSaved) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.orange.shade50,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Text('New',
                      style: TextStyle(fontSize: 11, color: Colors.deepOrange)),
                ),
              ],
              if (isSaved && syncStatus != null) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: syncStatus == SyncStatus.upToDate
                        ? Colors.green.shade50
                        : Colors.red.shade50,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: syncStatus == SyncStatus.upToDate
                          ? Colors.green.shade300
                          : Colors.red.shade300,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        syncStatus == SyncStatus.upToDate
                            ? Icons.check_circle
                            : syncStatus == SyncStatus.syncing
                                ? Icons.sync
                                : Icons.error_outline,
                        size: 10,
                        color: syncStatus == SyncStatus.upToDate
                            ? Colors.green
                            : Colors.red,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        syncStatus == SyncStatus.upToDate
                            ? 'Synced'
                            : syncStatus == SyncStatus.syncing
                                ? 'Syncing'
                                : 'Sync needed',
                        style: TextStyle(
                          fontSize: 10,
                          color: syncStatus == SyncStatus.upToDate
                              ? Colors.green[800]
                              : Colors.red[800],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
          if (isOnline && totalSpaceMB > 0)
            StorageBar(freeSpace: freeSpaceMB, totalSpace: totalSpaceMB),
        ],
      ),
      trailing: isSaved && onDelete != null
          ? IconButton(
              icon: const Icon(Icons.delete_outline, color: Colors.red, size: 20),
              onPressed: onDelete,
            )
          : null,
      onTap: onTap,
    );
  }

  Widget _buildSavedSessionsTab() {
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
        final liveDevice = storagedevices.firstWhere(
          (d) => d['deviceId'] == session.deviceId,
          orElse: () => {},
        );
        final isOnline = liveDevice.isNotEmpty && liveDevice['disconnect'] == false;
        return _buildDeviceCard(
          deviceName: session.deviceName,
          isOnline: isOnline,
          freeSpaceMB: liveDevice['freeSpace'] as double? ?? 0.0,
          totalSpaceMB: liveDevice['totalSpace'] as double? ?? 0.0,
          isSaved: true,
          syncStatus: _syncStatuses[session.deviceId],
          onTap: isOnline
              ? () => _handleSavedSessionTap(session, liveDevice)
              : () => ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                    content: Text(
                        'Device not on this WiFi. Ask them to open unCloud on the same network.'),
                  )),
          onDelete: () async {
            await SavedSessionService.delete(session.deviceId);
            final updated = await SavedSessionService.loadAll();
            setState(() {
              _savedSessions = updated;
              if (_savedSessions.isEmpty) _sendingTabIndex = 1;
            });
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
        return _buildDeviceCard(
          deviceName: d['deviceName'] as String? ?? 'Unknown',
          isOnline: d['disconnect'] == false,
          freeSpaceMB: d['freeSpace'] as double? ?? 0.0,
          totalSpaceMB: d['totalSpace'] as double? ?? 0.0,
          isSaved: false,
          onTap: () => _showNewDeviceConfirmDialog(d),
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
        receiverDeviceId: session.deviceId,
      );
    } else {
      _openFolderBrowser(ip: ip, port: port, dest: 'internal', receiverDeviceId: session.deviceId);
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
    String receiverDeviceId = '',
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
                _openFolderBrowser(ip: ip, port: port, dest: 'internal', receiverDeviceId: receiverDeviceId);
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
                _openFolderBrowser(ip: ip, port: port, dest: 'sdcard', receiverDeviceId: receiverDeviceId);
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
    String receiverDeviceId = '',
  }) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => FolderListPage(
          ip: ip,
          port: port,
          dest: dest,
          receiverDeviceId: receiverDeviceId,
        ),
      ),
    );
  }

  void _showNewDeviceConfirmDialog(Map<String, dynamic> d) {
    final deviceName = d['deviceName'] as String? ?? 'Unknown';
    final ip = (d['ip'] ?? '').toString();
    final port = d['port'] as int? ?? 0;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Connect to $deviceName?'),
        content: const Text(
          'Save this device to your sessions and open the file browser?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.of(ctx).pop();
              final deviceId = d['deviceId'] as String? ?? '';
              if (deviceId.isNotEmpty) {
                await SavedSessionService.save(SavedSession(
                  deviceId: deviceId,
                  deviceName: deviceName,
                  lastKnownIP: ip,
                  lastKnownPort: port,
                  lastConnectedAt: DateTime.now().toIso8601String(),
                  hasSDCard: d['sdCardPath'] != null,
                  lastSDFreeSpace: d['sdFreeSpace'] as double?,
                  lastInternalFreeSpace: d['freeSpace'] as double?,
                ));
                d['isSaved'] = true;
                final updated = await SavedSessionService.loadAll();
                if (mounted) {
                  setState(() {
                    _savedSessions = updated;
                    _sendingTabIndex = 0;
                  });
                }
              }
              if (mounted) {
                _openFolderBrowser(
                  ip: ip,
                  port: port,
                  dest: 'internal',
                  receiverDeviceId: d['deviceId'] as String? ?? '',
                );
              }
            },
            child: const Text('Save & Connect'),
          ),
        ],
      ),
    );
  }

  Future<void> _refreshSyncStatuses(List<SavedSession> sessions) async {
    final statuses = <String, SyncStatus?>{};
    for (final s in sessions) {
      statuses[s.deviceId] =
          await SyncRegistrationService.getReceiverStatus(s.deviceId);
    }
    if (mounted) setState(() => _syncStatuses = statuses);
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
    _refreshSyncStatuses(sessions);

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
      final port = discovered['port'] as int;
      final deviceId = discovered['deviceId'] as String? ?? '';
      // Skip own device — we broadcast and also receive our own UDP packets
      if (deviceId.isNotEmpty && deviceId == imei) return;
      final alreadyKnown = storagedevices.any((d) => d['ip'] == host);
      if (!alreadyKnown) {
        // Pre-ping: verify same Google account before showing device
        final googleID = await Preference.getGoogleID();
        try {
          final res = await http
              .get(Uri.parse('http://$host:$port/ping?sub=${Uri.encodeComponent(googleID)}'))
              .timeout(const Duration(seconds: 3));
          if (res.statusCode != 200) return; // 403 = different account
        } catch (_) {
          return; // timeout or unreachable — discard silently
        }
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
                            onTap: () async {
                              if (selectedIndex == 1) {
                                // Stop Sender sync service before becoming Receiver
                                await PlatformServiceFactory.instance.stopSyncService();
                                await generateLocalConnection(0);
                              }
                              if (mounted) setState(() => selectedIndex = 0);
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
                            onTap: () async {
                              if (selectedIndex == 0) {
                                await stopService();
                                // Fix 2: restart UDP discovery now that we're in Sending mode
                                // await so _sendingTabIndex is set before DefaultTabController is created
                                await loadStorage();
                                // Start background sync service for Sender
                                await PlatformServiceFactory.instance.startSyncService();
                              }
                              if (mounted) setState(() => selectedIndex = 1);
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
