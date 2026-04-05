// lib/presentation/file_manager/sync_folder_page.dart
//
// UI for the "File Synchronization" folder on the Sender side.
// Lists registered sync folders with their status (checkmark / X).
// Allows adding a new local folder via directory picker.
// Shows a rotating sync icon in the header while sync is in progress.
// Runs a 15-second local diff check to detect new/modified files.

import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'package:uncloud_app/components/session.dart';
import 'package:uncloud_app/data/services/saved_session_service.dart';
import 'package:uncloud_app/data/services/sender_sync_service.dart';
import 'package:uncloud_app/data/services/sync_registration_service.dart';
import 'package:uncloud_app/domain/entities/sync_registration.dart';
import 'package:uncloud_app/helper/helper.dart';

class SyncFolderPage extends StatefulWidget {
  final String receiverDeviceId;
  final String receiverIp;
  final int receiverPort;

  const SyncFolderPage({
    super.key,
    required this.receiverDeviceId,
    required this.receiverIp,
    required this.receiverPort,
  });

  @override
  State<SyncFolderPage> createState() => _SyncFolderPageState();
}

class _SyncFolderPageState extends State<SyncFolderPage>
    with SingleTickerProviderStateMixin {
  List<SyncRegistration> _registrations = [];
  bool _isSyncing = false;
  String _receiverName = 'Receiver';

  late final AnimationController _rotateController;
  Timer? _statusCheckTimer;

  @override
  void initState() {
    super.initState();
    _rotateController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    );
    _loadRegistrations();
    _loadReceiverName();
    // Periodically check if local folders have new/modified files
    _statusCheckTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => _checkForChanges(),
    );
  }

  @override
  void dispose() {
    _statusCheckTimer?.cancel();
    _rotateController.dispose();
    super.dispose();
  }

  Future<void> _loadReceiverName() async {
    final sessions = await SavedSessionService.loadAll();
    final matches =
        sessions.where((s) => s.deviceId == widget.receiverDeviceId);
    if (matches.isNotEmpty && mounted) {
      setState(() => _receiverName = matches.first.deviceName);
    }
  }

  Future<void> _loadRegistrations() async {
    final list = await SyncRegistrationService.loadForReceiver(
        widget.receiverDeviceId);
    if (mounted) setState(() => _registrations = list);
  }

  /// Lightweight 15-second local diff: marks upToDate folders as pending
  /// when new or modified files are detected in the local folder.
  Future<void> _checkForChanges() async {
    if (_isSyncing) return;
    bool anyChanged = false;
    for (final reg in List<SyncRegistration>.from(_registrations)) {
      if (reg.status != SyncStatus.upToDate) continue;
      final hasChanges = await SenderSyncService.checkHasChanges(reg);
      if (hasChanges) {
        await SyncRegistrationService.updateStatus(
          widget.receiverDeviceId,
          reg.id,
          SyncStatus.pending,
          lastError: 'New files detected — tap ↺ to sync',
        );
        anyChanged = true;
      }
    }
    if (anyChanged && mounted) await _loadRegistrations();
  }

  // ── Add folder ─────────────────────────────────────────────────────────────

  Future<void> _pickAndRegisterFolder() async {
    final path = await FilePicker.platform.getDirectoryPath();
    if (path == null) return;

    final folderName = p.basename(path);

    // Prevent duplicates
    final existing = _registrations.any((r) => r.localFolderPath == path);
    if (existing) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content:
                  Text('"$folderName" is already registered for sync')),
        );
      }
      return;
    }

    final reg = SyncRegistration(
      id: SyncRegistration.generateId(),
      receiverDeviceId: widget.receiverDeviceId,
      localFolderPath: path,
      localFolderName: folderName,
      registeredAt: DateTime.now().toIso8601String(),
      status: SyncStatus.pending,
    );

    await SyncRegistrationService.save(reg);
    await _loadRegistrations();

    // Kick off an immediate sync for the new folder
    _syncFolder(reg);
  }

  // ── Sync ──────────────────────────────────────────────────────────────────

  Future<void> _syncAll() async {
    if (_isSyncing) return;
    setState(() => _isSyncing = true);
    _rotateController.repeat();

    try {
      final googleId = await Preference.getGoogleID();
      await SenderSyncService.syncAllForReceiver(
        receiverDeviceId: widget.receiverDeviceId,
        receiverIp: widget.receiverIp,
        receiverPort: widget.receiverPort,
        googleId: googleId,
      );
    } finally {
      await _loadRegistrations();
      if (mounted) {
        setState(() => _isSyncing = false);
        _rotateController.stop();
        _rotateController.reset();
      }
    }
  }

  Future<void> _syncFolder(SyncRegistration reg) async {
    if (_isSyncing) return;
    setState(() => _isSyncing = true);
    _rotateController.repeat();

    try {
      final googleId = await Preference.getGoogleID();
      final result = await SenderSyncService.syncRegistration(
        registration: reg,
        receiverIp: widget.receiverIp,
        receiverPort: widget.receiverPort,
        googleId: googleId,
      );

      final newStatus =
          result.isSuccess ? SyncStatus.upToDate : SyncStatus.failed;
      await SyncRegistrationService.updateStatus(
        widget.receiverDeviceId,
        reg.id,
        newStatus,
        lastError: result.error,
        lastSyncAt: DateTime.now().toIso8601String(),
      );
    } finally {
      await _loadRegistrations();
      if (mounted) {
        setState(() => _isSyncing = false);
        _rotateController.stop();
        _rotateController.reset();
      }
    }
  }

  // ── View receiver's synced folder content ─────────────────────────────────

  Future<void> _viewReceiverContent(SyncRegistration reg) async {
    final googleId = await Preference.getGoogleID();
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ReceiverFolderViewPage(
          receiverIp: widget.receiverIp,
          receiverPort: widget.receiverPort,
          folderName: reg.localFolderName,
          receiverName: _receiverName,
          googleId: googleId,
        ),
      ),
    );
  }

  // ── Delete ────────────────────────────────────────────────────────────────

  Future<void> _deleteRegistration(SyncRegistration reg) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove sync?'),
        content: Text(
            'Stop syncing "${reg.localFolderName}" to this device?\n\nFiles already synced will remain on the receiver.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Remove',
                  style: TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (confirmed != true) return;

    await SenderSyncService.deleteRegistration(
        widget.receiverDeviceId, reg.id);
    await _loadRegistrations();
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back),
                    onPressed: () => Navigator.pop(context),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'File Synchronization',
                          style: TextStyle(
                              fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                        Text(
                          _isSyncing
                              ? 'Syncing…'
                              : '${_registrations.length} folder(s)',
                          style: const TextStyle(
                              fontSize: 12, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                  // Rotating sync icon — tapping retries all failed
                  GestureDetector(
                    onTap: _syncAll,
                    child: AnimatedBuilder(
                      animation: _rotateController,
                      builder: (_, child) => Transform.rotate(
                        angle: _rotateController.value * 6.2832,
                        child: child,
                      ),
                      child: Icon(
                        Icons.sync,
                        size: 28,
                        color: _isSyncing
                            ? Colors.blue
                            : _registrations.any((r) =>
                                    r.status == SyncStatus.failed ||
                                    r.status == SyncStatus.pending)
                                ? Colors.red
                                : Colors.green,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),

            // Info banner
            Container(
              margin: const EdgeInsets.all(12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.blue.shade50,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.blue.shade200),
              ),
              child: const Row(
                children: [
                  Icon(Icons.info_outline, color: Colors.blue, size: 18),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Tap + to choose a folder from your phone to sync to this device.',
                      style: TextStyle(fontSize: 12, color: Colors.blue),
                    ),
                  ),
                ],
              ),
            ),

            // Folder list
            Expanded(
              child: _registrations.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.sync_disabled,
                              size: 56, color: Colors.grey.shade300),
                          const SizedBox(height: 12),
                          const Text('No folders registered yet.',
                              style: TextStyle(color: Colors.grey)),
                          const SizedBox(height: 4),
                          const Text('Tap + to add one.',
                              style: TextStyle(color: Colors.grey)),
                        ],
                      ),
                    )
                  : ListView.separated(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 12),
                      itemCount: _registrations.length,
                      separatorBuilder: (_, __) =>
                          const Divider(height: 1),
                      itemBuilder: (context, i) {
                        final reg = _registrations[i];
                        return _SyncFolderTile(
                          registration: reg,
                          isSyncing: _isSyncing &&
                              reg.status == SyncStatus.syncing,
                          onRetry: () => _syncFolder(reg),
                          onDelete: () => _deleteRegistration(reg),
                          onViewContent: () => _viewReceiverContent(reg),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        heroTag: 'syncAddBtn',
        backgroundColor: Colors.white,
        onPressed: _pickAndRegisterFolder,
        tooltip: 'Choose folder to sync',
        child: const Icon(Icons.add, color: Colors.blue),
      ),
    );
  }
}

// ── Tile widget ───────────────────────────────────────────────────────────────

class _SyncFolderTile extends StatelessWidget {
  final SyncRegistration registration;
  final bool isSyncing;
  final VoidCallback onRetry;
  final VoidCallback onDelete;
  final VoidCallback onViewContent;

  const _SyncFolderTile({
    required this.registration,
    required this.isSyncing,
    required this.onRetry,
    required this.onDelete,
    required this.onViewContent,
  });

  @override
  Widget build(BuildContext context) {
    final status = registration.status;
    final isOk = status == SyncStatus.upToDate;
    final isFailed =
        status == SyncStatus.failed || status == SyncStatus.pending;

    Widget statusIcon;
    if (isSyncing || status == SyncStatus.syncing) {
      statusIcon = const SizedBox(
        width: 20,
        height: 20,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    } else if (isOk) {
      statusIcon =
          const Icon(Icons.check_circle, color: Colors.green, size: 22);
    } else {
      statusIcon = GestureDetector(
        onTap: onRetry,
        child: const Icon(Icons.cancel, color: Colors.red, size: 22),
      );
    }

    return ListTile(
      onTap: onViewContent,
      contentPadding:
          const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      leading: Stack(
        children: [
          const Icon(Icons.folder_special, size: 42, color: Colors.amber),
          if (isFailed)
            const Positioned(
              right: 0,
              top: 0,
              child: Icon(Icons.error, size: 14, color: Colors.red),
            ),
        ],
      ),
      title: Text(registration.localFolderName,
          style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(registration.localFolderPath,
              style: const TextStyle(fontSize: 11, color: Colors.grey),
              maxLines: 1,
              overflow: TextOverflow.ellipsis),
          if (registration.lastSyncAt != null)
            Text(
              'Last sync: ${_formatDate(registration.lastSyncAt!)}',
              style: const TextStyle(fontSize: 11, color: Colors.grey),
            ),
          if (isFailed && registration.lastError != null)
            Text(
              registration.lastError!,
              style: const TextStyle(fontSize: 11, color: Colors.red),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          statusIcon,
          const SizedBox(width: 8),
          IconButton(
            icon: const Icon(Icons.delete_outline,
                color: Colors.red, size: 20),
            onPressed: onDelete,
            tooltip: 'Remove sync',
          ),
        ],
      ),
    );
  }

  String _formatDate(String iso) {
    try {
      final dt = DateTime.parse(iso).toLocal();
      return '${dt.day}/${dt.month}/${dt.year} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    } catch (_) {
      return iso;
    }
  }
}

// ── Receiver folder content viewer ────────────────────────────────────────────

/// Read-only view of the Receiver's synced folder content.
/// Fetches /folders/sub?sub=/File Synchronization/[folderName] from the Receiver.
/// Shows a soft-red banner reminding the Sender they are viewing Receiver's files.
class ReceiverFolderViewPage extends StatefulWidget {
  final String receiverIp;
  final int receiverPort;
  final String folderName;
  final String receiverName;
  final String googleId;

  const ReceiverFolderViewPage({
    super.key,
    required this.receiverIp,
    required this.receiverPort,
    required this.folderName,
    required this.receiverName,
    required this.googleId,
  });

  @override
  State<ReceiverFolderViewPage> createState() =>
      _ReceiverFolderViewPageState();
}

class _ReceiverFolderViewPageState extends State<ReceiverFolderViewPage> {
  List<Map<String, dynamic>> _files = [];
  bool _isLoading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _fetchFiles();
  }

  Future<void> _fetchFiles() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final subPath =
          '/File Synchronization/${widget.folderName}';
      final url =
          'http://${widget.receiverIp}:${widget.receiverPort}/folders/sub'
          '?sub=${Uri.encodeComponent(subPath)}'
          '&auth=${Uri.encodeComponent(widget.googleId)}';
      final response =
          await http.get(Uri.parse(url)).timeout(const Duration(seconds: 10));
      if (response.statusCode == 200) {
        final List<dynamic> data = jsonDecode(response.body) as List;
        setState(() {
          _files = data
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
        });
      } else {
        setState(() => _error = 'Server returned ${response.statusCode}');
      }
    } catch (e) {
      setState(() => _error = 'Could not reach ${widget.receiverName}');
    } finally {
      setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back),
                    onPressed: () => Navigator.pop(context),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.folderName,
                          style: const TextStyle(
                              fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                        Text(
                          '${_files.length} item(s) on receiver',
                          style: const TextStyle(
                              fontSize: 12, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                  // Refresh button
                  IconButton(
                    icon: const Icon(Icons.refresh),
                    onPressed: _fetchFiles,
                    tooltip: 'Refresh',
                  ),
                ],
              ),
            ),
            const Divider(height: 1),

            // Receiver content warning banner
            Container(
              margin: const EdgeInsets.fromLTRB(12, 12, 12, 4),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.red.shade50,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.red.shade200),
              ),
              child: Row(
                children: [
                  Icon(Icons.info_outline,
                      color: Colors.red.shade400, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Showing synced content from ${widget.receiverName} — '
                      'these files are on the Receiver\'s device, not your phone.',
                      style: TextStyle(
                          fontSize: 12, color: Colors.red.shade700),
                    ),
                  ),
                ],
              ),
            ),

            // File list
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.wifi_off,
                                  size: 48,
                                  color: Colors.grey.shade400),
                              const SizedBox(height: 12),
                              Text(_error!,
                                  style: const TextStyle(
                                      color: Colors.grey)),
                              const SizedBox(height: 8),
                              TextButton(
                                onPressed: _fetchFiles,
                                child: const Text('Retry'),
                              ),
                            ],
                          ),
                        )
                      : _files.isEmpty
                          ? Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.folder_open,
                                      size: 56,
                                      color: Colors.grey.shade300),
                                  const SizedBox(height: 12),
                                  const Text('No files synced yet.',
                                      style:
                                          TextStyle(color: Colors.grey)),
                                ],
                              ),
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.all(12),
                              itemCount: _files.length,
                              separatorBuilder: (_, __) =>
                                  const Divider(height: 1),
                              itemBuilder: (context, i) {
                                final f = _files[i];
                                final isFolder = f['type'] == 'folder';
                                final name =
                                    f['name'] as String? ?? '';
                                final modified =
                                    f['modified'] as String? ?? '';
                                return ListTile(
                                  contentPadding:
                                      const EdgeInsets.symmetric(
                                          horizontal: 4),
                                  leading: Icon(
                                    isFolder
                                        ? Icons.folder
                                        : Icons.insert_drive_file,
                                    color: isFolder
                                        ? Colors.amber
                                        : Colors.grey,
                                    size: 36,
                                  ),
                                  title: Text(name,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w500)),
                                  subtitle: Text(
                                    formatDate(modified),
                                    style: const TextStyle(
                                        fontSize: 11,
                                        color: Colors.grey),
                                  ),
                                );
                              },
                            ),
            ),
          ],
        ),
      ),
    );
  }
}
