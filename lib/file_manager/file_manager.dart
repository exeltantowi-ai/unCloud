import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:uncloud_app/file_manager/file_manager_sub.dart';
import 'package:uncloud_app/helper/helper.dart';

class FolderListPage extends StatefulWidget {
  final String ip;
  final int port;
  final String dest; // 'internal' or 'sdcard'
  const FolderListPage({
    super.key,
    required this.ip,
    required this.port,
    this.dest = 'internal',
  });

  @override
  State<FolderListPage> createState() => _FolderListPageState();
}

class _FolderListPageState extends State<FolderListPage> {
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _folderNameController = TextEditingController();
  List<Map<String, dynamic>> _folders = [];
  int selectedCount = 0;
  bool checkFile = false;
  String _searchQuery = '';
  bool _isLoading = false;
  String ip = "";
  int port = 0;

  @override
  void initState() {
    super.initState();
    ip = widget.ip;
    port = widget.port;
    _searchController.addListener(() => setState(() {}));
    _fetchFolderList();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _fetchFolderList() async {
    setState(() => _isLoading = true);
    try {
      final url = 'http://$ip:$port/folders';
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

  Future<void> uploadFiles(String ip, int port, List<String> filePaths,
      {String? sub, String dest = 'internal'}) async {
    // Build query string
    final params = <String>[];
    if (sub != null && sub.isNotEmpty) {
      params.add('sub=${Uri.encodeComponent(sub)}');
    }
    if (dest == 'sdcard') params.add('dest=sdcard');
    final query = params.isEmpty ? '' : '?${params.join('&')}';
    final url = 'http://$ip:$port/upload$query';

    try {
      final dio = Dio();
      final formData = FormData.fromMap({
        'files': [
          for (final path in filePaths)
            await MultipartFile.fromFile(
              path,
              filename: path.split('/').last,
            ),
        ],
      });

      final resp = await dio.post(
        url,
        data: formData,
        options: Options(
          sendTimeout: const Duration(minutes: 30),
          receiveTimeout: const Duration(minutes: 30),
        ),
      );

      if (resp.statusCode == 200 && mounted) {
        _fetchFolderList();
      }
    } on DioException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Upload failed: ${e.message}')),
        );
      }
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
                                  onTap: () {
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
                                    if (folder['type'] == 'image') {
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
