import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:mime/mime.dart';
import 'package:uncloud_app/presentation/file_manager/file_manager_sub.dart';
import 'package:uncloud_app/presentation/file_manager/sync_folder_page.dart';
import 'package:uncloud_app/components/session.dart';
import 'package:uncloud_app/data/services/sync_registration_service.dart';
import 'package:uncloud_app/domain/entities/sync_registration.dart';
import 'package:uncloud_app/helper/helper.dart';

// ── Upload progress snapshot ─────────────────────────────────────────────────
class _UploadProgress {
  final int filesDone;
  final int filesTotal;
  final String currentFileName;
  final double totalFraction; // 0.0 → 1.0 weighted by bytes
  const _UploadProgress(this.filesDone, this.filesTotal, this.currentFileName, this.totalFraction);
}

// ── Semaphore for concurrency limiting ──────────────────────────────────────
class _Semaphore {
  final int maxCount;
  int _count = 0;
  final _queue = <Completer<void>>[];

  _Semaphore(this.maxCount);

  Future<void> acquire() async {
    if (_count < maxCount) {
      _count++;
      return;
    }
    final c = Completer<void>();
    _queue.add(c);
    await c.future;
  }

  void release() {
    if (_queue.isNotEmpty) {
      _queue.removeAt(0).complete();
    } else {
      _count--;
    }
  }
}

class FolderListPage extends StatefulWidget {
  final String ip;
  final int port;
  final String dest; // 'internal' or 'sdcard'
  final String receiverDeviceId;
  const FolderListPage({
    super.key,
    required this.ip,
    required this.port,
    required this.receiverDeviceId,
    this.dest = 'internal',
  });

  @override
  State<FolderListPage> createState() => _FolderListPageState();
}

class _FolderListPageState extends State<FolderListPage>
    with SingleTickerProviderStateMixin {
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _folderNameController = TextEditingController();
  List<Map<String, dynamic>> _folders = [];
  int selectedCount = 0;
  bool checkFile = false;
  String _searchQuery = '';
  bool _isLoading = false;
  String ip = "";
  int port = 0;
  String _googleId = '';
  bool _uploadCancelled = false;
  String _uploadSessionId = '';
  String _uploadBaseUrl = '';

  // Sync status for header icon
  SyncStatus? _syncStatus;
  late final AnimationController _syncRotateController;

  @override
  void initState() {
    super.initState();
    ip = widget.ip;
    port = widget.port;
    _syncRotateController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    );
    _searchController.addListener(() => setState(() {}));
    Preference.getGoogleID().then((id) {
      _googleId = id;
      _fetchFolderList();
    });
    _refreshSyncStatus();
  }

  Future<void> _refreshSyncStatus() async {
    if (widget.receiverDeviceId.isEmpty) return;
    final status = await SyncRegistrationService.getReceiverStatus(
        widget.receiverDeviceId);
    if (!mounted) return;
    setState(() => _syncStatus = status);
    if (status == SyncStatus.syncing) {
      _syncRotateController.repeat();
    } else {
      _syncRotateController.stop();
      _syncRotateController.reset();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _syncRotateController.dispose();
    super.dispose();
  }

  Future<void> _fetchFolderList() async {
    setState(() => _isLoading = true);
    try {
      final url = 'http://$ip:$port/folders?auth=${Uri.encodeComponent(_googleId)}';
      final response = await http.get(Uri.parse(url));

      if (response.statusCode == 200) {
        final List<Map<String, dynamic>> data =
            (jsonDecode(response.body) as List)
                .map((e) => Map<String, dynamic>.from(e as Map))
                .toList();
        setState(() {
          int id = 1;
          _folders = data
              .map((e) => {
                    'id': id++,
                    'name': e['name']?.toString() ?? '',
                    'date': formatDate(e['modified']),
                    'type': e['type']?.toString() ?? '',
                    'path': e['path']?.toString() ?? '',
                    'order': e['type']?.toString() == 'folder' ? 1 : 2,
                    'locked': e['locked'] == true,
                    'checked': false
                  })
              .toList();

          _folders.sort((a, b) => a['order'].compareTo(b['order']));
        });
      } else {}
    } finally {
      setState(() => _isLoading = false);
    }
  }

  void _showCreateFolderDialog() {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Create New Folder'),
          content: TextField(
            controller: _folderNameController,
            decoration: const InputDecoration(
              labelText: 'Enter Folder Name',
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () {
                Navigator.of(context).pop(); // Close the dialog without saving
              },
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () async {
                String folderName = _folderNameController.text;
                if (folderName.isNotEmpty) {
                  await http.post(
                    Uri.parse('http://$ip:$port/mkdir'),
                    headers: {'Content-Type': 'application/json'},
                    body: jsonEncode({'fullPath': folderName}),
                  );
                  if (!context.mounted) return;
                  setState(() {
                    _folderNameController.text = "";
                    _fetchFolderList();
                  });
                  Navigator.of(context).pop(); // Close the dialog after saving
                } else {
                  // Handle folder creation logic here
                  Navigator.of(context).pop(); // Close the dialog after saving
                  // Call your folder creation function here with the folder name
                }
              },
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _cancelUpload() async {
    _uploadCancelled = true;
    if (_uploadBaseUrl.isNotEmpty && _uploadSessionId.isNotEmpty) {
      try {
        await http.post(Uri.parse(
            '$_uploadBaseUrl/cancel?sessionId=${Uri.encodeComponent(_uploadSessionId)}'));
      } catch (_) {}
    }
  }

  Future<void> uploadFiles(String ip, int port, List<String> filePaths,
      {String? sub, String dest = 'internal'}) async {
    if (filePaths.isEmpty) return;

    _uploadCancelled = false;
    _uploadSessionId = '';
    final base = 'http://$ip:$port';
    _uploadBaseUrl = base;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 30)
      // Disable idle timeout — default 15 s would kill a mid-stream large file.
      ..idleTimeout = Duration.zero;

    ScaffoldMessengerState? messenger;
    if (mounted) messenger = ScaffoldMessenger.of(context);

    final progressNotifier = ValueNotifier<_UploadProgress>(
        const _UploadProgress(0, 1, '', 0.0));

    try {
      // ── Phase 1: announce all files, get session + tokens ──────────────
      final fileEntries = <Map<String, dynamic>>[];
      for (final path in filePaths) {
        final name = path.split('/').last;
        final size = await File(path).length();
        final mime = lookupMimeType(path) ?? 'application/octet-stream';
        final fileId = '${name.hashCode.abs()}_${size}_${DateTime.now().microsecondsSinceEpoch}';
        fileEntries.add({'fileId': fileId, 'fileName': name, 'size': size, 'mimeType': mime});
      }

      final prepReq = await client.postUrl(Uri.parse('$base/prepare-upload'));
      prepReq.headers.contentType = ContentType.json;
      final prepBody = jsonEncode({'files': fileEntries, 'sub': sub ?? '', 'dest': dest, 'googleId': _googleId});
      prepReq.contentLength = utf8.encode(prepBody).length;
      prepReq.write(prepBody);
      final prepResp = await prepReq.close();

      if (prepResp.statusCode == 409) {
        messenger?.showSnackBar(const SnackBar(content: Text('Receiver is busy — try again shortly')));
        return;
      }
      if (prepResp.statusCode != 200) {
        messenger?.showSnackBar(SnackBar(content: Text('Upload rejected (${prepResp.statusCode})')));
        return;
      }

      final prepJson = jsonDecode(await prepResp.transform(utf8.decoder).join()) as Map<String, dynamic>;
      final sessionId = prepJson['sessionId'] as String;
      _uploadSessionId = sessionId;
      final tokens = Map<String, String>.from(prepJson['tokens'] as Map);

      // ── Byte totals for overall progress ───────────────────────────────
      final totalBytes = fileEntries.fold<int>(0, (s, e) => s + (e['size'] as int));
      // sentBytes is shared across concurrent uploads; safe in Dart's single-threaded runtime.
      var sentBytes = 0;
      var doneFiles = 0;
      final totalFiles = filePaths.length;

      progressNotifier.value = _UploadProgress(0, totalFiles,
          (fileEntries.first['fileName'] as String), 0.0);

      // ── Show persistent progress SnackBar ──────────────────────────────
      if (mounted) {
        messenger?.clearSnackBars();
        messenger?.showSnackBar(SnackBar(
          duration: const Duration(hours: 1),
          content: ValueListenableBuilder<_UploadProgress>(
            valueListenable: progressNotifier,
            builder: (ctx, prog, _) {
              return Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                totalFiles > 1
                                    ? '${prog.filesDone + 1} / $totalFiles  ${prog.currentFileName}'
                                    : prog.currentFileName,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white),
                              ),
                            ),
                            Text(
                              '${(prog.totalFraction * 100).toStringAsFixed(0)}%',
                              style: const TextStyle(color: Colors.white70, fontSize: 12),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        LinearProgressIndicator(
                          value: prog.totalFraction,
                          backgroundColor: Colors.white30,
                          color: Colors.white,
                          minHeight: 4,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: () {
                      _cancelUpload();
                      messenger?.clearSnackBars();
                    },
                    child: const Icon(Icons.cancel, color: Colors.white70, size: 22),
                  ),
                ],
              );
            },
          ),
        ));
      }

      // ── Phase 2: stream each file — max 3 concurrent ───────────────────
      final sem = _Semaphore(3);

      final futures = fileEntries.map((entry) async {
        await sem.acquire();
        try {
          final fileId = entry['fileId'] as String;
          final token = tokens[fileId]!;
          final idx = fileEntries.indexOf(entry);
          final filePath = filePaths[idx];
          final file = File(filePath);
          final size = entry['size'] as int;
          final mime = entry['mimeType'] as String;
          final name = entry['fileName'] as String;

          final uri = Uri.parse('$base/upload'
              '?sessionId=${Uri.encodeComponent(sessionId)}'
              '&fileId=${Uri.encodeComponent(fileId)}'
              '&token=${Uri.encodeComponent(token)}');
          final upReq = await client.postUrl(uri);
          upReq.headers.contentType = ContentType.parse(mime);
          upReq.headers.set('x-file-name', Uri.encodeComponent(name));
          upReq.contentLength = size;

          // Read in 1 MB chunks (dart:io default is 64 KB).
          // Larger chunks = fewer Dart event-loop iterations = less overhead.
          // Byte counting + UI throttle at 100 ms intervals.
          const readChunkSize = 4 * 1024 * 1024; // 4 MB
          var lastUpdateMs = 0;
          final countingStream = () async* {
            final raf = await file.open();
            try {
              while (true) {
                if (_uploadCancelled) break;
                final chunk = await raf.read(readChunkSize);
                if (chunk.isEmpty) break;
                if (_uploadCancelled) break;
                sentBytes += chunk.length;
                final nowMs = DateTime.now().millisecondsSinceEpoch;
                if (nowMs - lastUpdateMs >= 100) {
                  lastUpdateMs = nowMs;
                  progressNotifier.value = _UploadProgress(
                    doneFiles, totalFiles, name,
                    totalBytes > 0 ? sentBytes / totalBytes : 0.0,
                  );
                }
                yield chunk;
              }
            } finally {
              await raf.close();
            }
          }();

          await upReq.addStream(countingStream);
          final upResp = await upReq.close();
          await upResp.drain<void>();

          doneFiles++;
          progressNotifier.value = _UploadProgress(
            doneFiles, totalFiles, name,
            totalBytes > 0 ? sentBytes / totalBytes : 1.0,
          );
        } finally {
          sem.release();
        }
      }).toList();

      await Future.wait(futures);

      if (mounted) {
        messenger?.clearSnackBars();
        if (!_uploadCancelled) {
          messenger?.showSnackBar(SnackBar(
              content: Text('$totalFiles file${totalFiles == 1 ? '' : 's'} uploaded')));
          _fetchFolderList();
        }
      }
    } catch (e) {
      if (mounted) {
        messenger?.clearSnackBars();
        messenger?.showSnackBar(SnackBar(content: Text('Upload failed: $e')));
      }
    } finally {
      progressNotifier.dispose();
      client.close();
    }
  }

  Future<void> _pickAndUploadFiles() async {
    final result = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (result != null) {
      final paths = result.files
          .where((f) => f.path != null)
          .map((f) => f.path!)
          .toList();
      await uploadFiles(ip, port, paths, sub: '', dest: widget.dest);
    }
  }

  @override
  Widget build(BuildContext context) {
    const hPad = 16.0;
    final filteredFolders = _folders
        .where((f) =>
            f['name']!.toLowerCase().contains(_searchQuery.toLowerCase()))
        .toList();

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      floatingActionButton: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          // 🔹 Tombol upload file
          FloatingActionButton(
            heroTag: 'uploadBtn',
            backgroundColor: Colors.white,
            onPressed: _pickAndUploadFiles,
            child: const Icon(Icons.add, color: Colors.green),
          ),
          const SizedBox(height: 12),

          // 🔹 Tombol buat folder
          FloatingActionButton(
            heroTag: 'folderBtn',
            backgroundColor: Colors.white,
            onPressed: _showCreateFolderDialog,
            child: const Icon(Icons.folder, color: Colors.blue),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: hPad, vertical: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  const CircleAvatar(
                    radius: 28,
                    backgroundImage:
                        AssetImage('assets/images/IconunCloud.png'),
                  ),
                  const SizedBox(width: 12),
                  Image.asset(
                    'assets/images/uncloudFont.png',
                    height: 42,
                    fit: BoxFit.contain,
                  ),
                  const Spacer(),
                  // Rotating sync icon — always visible when connected to a receiver
                  if (widget.receiverDeviceId.isNotEmpty)
                    GestureDetector(
                      onTap: () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => SyncFolderPage(
                              receiverDeviceId: widget.receiverDeviceId,
                              receiverIp: ip,
                              receiverPort: port,
                            ),
                          ),
                        );
                        _refreshSyncStatus();
                      },
                      child: AnimatedBuilder(
                        animation: _syncRotateController,
                        builder: (_, child) => Transform.rotate(
                          angle: _syncRotateController.value * 6.2832,
                          child: child,
                        ),
                        child: Icon(
                          Icons.sync,
                          size: 26,
                          color: _syncStatus == SyncStatus.syncing
                              ? Colors.blue
                              : _syncStatus == SyncStatus.failed
                                  ? Colors.red
                                  : _syncStatus == SyncStatus.upToDate
                                      ? Colors.green
                                      : Colors.grey,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const Divider(height: 1),
            const SizedBox(height: 16),
            checkFile
                ? Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: hPad, vertical: 8),
                    child: Row(
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(8.0),
                          child: IconButton(
                              icon: const Icon(Icons.close),
                              onPressed: () {
                                for (var folder in _folders) {
                                  folder['checked'] = false;
                                  selectedCount = 0;
                                  checkFile = false;
                                }
                                setState(() {});
                              },
                              iconSize: 30,
                              color: Colors.black54),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(8.0),
                          child: Text("$selectedCount Select",
                              style: const TextStyle(fontSize: 16)),
                        ),
                        const Spacer(),
                        Padding(
                          padding: const EdgeInsets.all(8.0),
                          child: IconButton(
                              icon: const Icon(Icons.download),
                              onPressed: () {
                                for (var folder in _folders) {
                                  if (folder['type'] != "folder" &&
                                      folder['checked']) {
                                    final fullUrl =
                                        'http://$ip:$port/image?path=${Uri.encodeComponent(folder['path'])}';

                                    downloadFile(
                                        fullUrl, folder['name'] ?? 'Image');
                                    folder['checked'] = false;
                                  }
                                }
                                selectedCount = 0;
                                checkFile = false;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                      content:
                                          Text('File Berhasil didownload')),
                                );
                                setState(() {});
                              },
                              iconSize: 30,
                              color: Colors.black54),
                        ),
                        const Padding(
                          padding: EdgeInsets.all(8.0),
                          child: Icon(Icons.delete,
                              size: 30, color: Colors.black54),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(8.0),
                          child: IconButton(
                              icon: const Icon(Icons.select_all),
                              onPressed: () {
                                int counted = 1;
                                for (var folder in _folders) {
                                  folder['checked'] = true;
                                  if (folder['type'] != "folder") {
                                    selectedCount = counted++;
                                  }
                                  checkFile = true;
                                }
                                setState(() {});
                              },
                              iconSize: 30,
                              color: Colors.black54),
                        ),
                      ],
                    ),
                  )
                : const SizedBox(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: hPad),
              child: TextField(
                controller: _searchController,
                decoration: InputDecoration(
                  hintText: 'Search',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _searchController.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _searchQuery = '');
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: Colors.white,
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
                onChanged: (value) => setState(() => _searchQuery = value),
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : filteredFolders.isEmpty
                      ? const Center(child: Text('No folders found'))
                      : RefreshIndicator(
                          onRefresh: _fetchFolderList,
                          child: ListView.separated(
                            physics: const AlwaysScrollableScrollPhysics(),
                            itemCount: filteredFolders.length,
                            separatorBuilder: (_, __) =>
                                const Divider(height: 1),
                            itemBuilder: (context, index) {
                              final folder = filteredFolders[index];
                              final thumbUrl = 'http://$ip:$port/thumbnail'
                                  '?path=${Uri.encodeComponent(folder['path'])}&w=320&h=320';
                              return Padding(
                                padding: EdgeInsets.only(
                                    bottom: filteredFolders.length == index + 1
                                        ? 150
                                        : 0),
                                child: ListTile(
                                  onTap: () async {
                                    // Locked "File Synchronization" folder
                                    if (folder['locked'] == true) {
                                      await Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) => SyncFolderPage(
                                            receiverDeviceId:
                                                widget.receiverDeviceId,
                                            receiverIp: ip,
                                            receiverPort: port,
                                          ),
                                        ),
                                      );
                                      _refreshSyncStatus();
                                      return;
                                    }
                                    if (checkFile) {
                                      if (folder['checked']) {
                                        folder['checked'] = false;
                                      } else {
                                        folder['checked'] = true;
                                      }
                                      setState(() {});
                                    } else if (folder['type'] == 'image' &&
                                        !checkFile) {
                                      final fullUrl =
                                          'http://$ip:$port/image?path=${Uri.encodeComponent(folder['path'])}';
                                      Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) => ImagePreviewScreen(
                                            imageUrl: fullUrl,
                                            title: folder['name'] ?? 'Image',
                                          ),
                                        ),
                                      );
                                    } else if (folder['type'] == 'folder') {
                                      Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) => SubFolderListPage(
                                            ip: widget.ip,
                                            port: widget.port,
                                            sub: folder['name'],
                                          ),
                                        ),
                                      );
                                    } else if (folder['type'] == 'file' &&
                                        !checkFile) {
                                      openFileByType(
                                          ip: ip, port: port, folder: folder);
                                    }
                                  },
                                  contentPadding: const EdgeInsets.symmetric(
                                      horizontal: hPad),
                                  leading: () {
                                    if (folder['locked'] == true) {
                                      return const Icon(Icons.sync,
                                          color: Colors.blue, size: 36);
                                    } else if (folder['type'] == 'image') {
                                      return Image.network(
                                        thumbUrl,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, __, ___) =>
                                            const Icon(Icons.broken_image),
                                      );
                                    } else if (folder['type'] == 'file') {
                                      return const Icon(Icons.file_open,
                                          color: Colors.black87);
                                    } else {
                                      return const Icon(Icons.folder,
                                          color: Colors.black87);
                                    }
                                  }(),
                                  title: Text(folder['name']!),
                                  subtitle: Text(folder['date']!),
                                  trailing: folder['type'] == 'folder'
                                      ? const SizedBox()
                                      : checkFile
                                          ? Checkbox(
                                              value: folder['checked'],
                                              onChanged: (value) {
                                                setState(() {
                                                  folder['checked'] = value!;
                                                  if (value) {
                                                    selectedCount++;
                                                  } else {
                                                    selectedCount--;
                                                  }
                                                });
                                              },
                                            )
                                          : PopupMenuButton<String>(
                                              icon: const Icon(Icons.more_vert,
                                                  color: Colors.black54),
                                              onSelected: (value) {
                                                if (value == 'download') {
                                                  // Contoh:
                                                  final fullUrl =
                                                      'http://$ip:$port/image?path=${Uri.encodeComponent(folder['path'])}';

                                                  downloadFile(
                                                      fullUrl,
                                                      folder['name'] ??
                                                          'Image');
                                                }
                                                if (value == 'select') {
                                                  setState(() {
                                                    checkFile = true;
                                                  });
                                                }
                                              },
                                              itemBuilder: (context) => [
                                                const PopupMenuItem(
                                                  value: 'download',
                                                  child: Row(
                                                    children: [
                                                      Icon(Icons.download,
                                                          color:
                                                              Colors.black54),
                                                      SizedBox(width: 8),
                                                      Text('Download'),
                                                    ],
                                                  ),
                                                ),
                                                const PopupMenuItem(
                                                  value: 'select',
                                                  child: Row(
                                                    children: [
                                                      Icon(Icons.check,
                                                          color:
                                                              Colors.black54),
                                                      SizedBox(width: 8),
                                                      Text('Select'),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            ),
                                ),
                              );
                            },
                          ),
                        ),
            ),
          ],
        ),
      ),
    );
  }
}

class ImagePreviewScreen extends StatelessWidget {
  final String imageUrl;
  final String title;

  const ImagePreviewScreen({
    super.key,
    required this.imageUrl,
    required this.title,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        elevation: 0,
        title: Text(title, style: const TextStyle(color: Colors.white)),
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: Center(
        child: InteractiveViewer(
          panEnabled: true,
          minScale: 0.5,
          maxScale: 5.0,
          child: Image.network(
            imageUrl,
            fit: BoxFit.contain,
            loadingBuilder: (context, child, loadingProgress) {
              if (loadingProgress == null) return child;
              return const Center(
                child: CircularProgressIndicator(color: Colors.white),
              );
            },
            errorBuilder: (_, __, ___) =>
                const Icon(Icons.broken_image, color: Colors.white),
          ),
        ),
      ),
    );
  }
}
