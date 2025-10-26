import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:uncloud_app/helper/helper.dart';

class SubFolderListPage extends StatefulWidget {
  final String ip;
  final int port;
  final String sub;
  const SubFolderListPage({
    super.key,
    required this.ip,
    required this.port,
    required this.sub,
  });

  @override
  State<SubFolderListPage> createState() => _SubFolderListPageState();
}

class _SubFolderListPageState extends State<SubFolderListPage> {
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _folderNameController = TextEditingController();
  List<Map<String, dynamic>> _folders = [];
  String _searchQuery = '';
  bool _isLoading = false;
  String ip = "";
  String sub = "";
  int port = 0;

  @override
  void initState() {
    super.initState();
    ip = widget.ip;
    port = widget.port;
    sub = widget.sub;
    _searchController.addListener(() => setState(() {}));
    _fetchFolderList();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> uploadFiles(String ip, int port, List<String> filePaths,
      {String? sub}) async {
    final uri = Uri.parse(
      'http://$ip:$port/upload${sub == null || sub.isEmpty ? '' : '?sub=${Uri.encodeComponent(sub)}'}',
    );

    final req = http.MultipartRequest('POST', uri);

    for (final path in filePaths) {
      req.files.add(await http.MultipartFile.fromPath('files', path));
    }

    final resp = await req.send();
    final body = await resp.stream.bytesToString();
    if (resp.statusCode == 200) {
      debugPrint('✅ Uploaded: $body');
      _fetchFolderList();
    } else {
      debugPrint('❌ Upload failed: ${resp.statusCode} $body');
    }
  }

  Future<void> _pickAndUploadFiles() async {
    final result = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (result != null) {
      final paths = result.files
          .where((f) => f.path != null)
          .map((f) => f.path!)
          .toList();
      await uploadFiles(ip, port, paths, sub: sub);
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
                    body: jsonEncode({'fullPath': "$sub/$folderName"}),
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

  Future<void> _fetchFolderList() async {
    setState(() => _isLoading = true);
    try {
      final url = 'http://$ip:$port/folders/sub?sub=/$sub';
      final response = await http.get(Uri.parse(url));

      if (response.statusCode == 200) {
        final List<Map<String, dynamic>> data =
            (jsonDecode(response.body) as List)
                .map((e) => Map<String, dynamic>.from(e as Map))
                .toList();
        setState(() {
          _folders = data
              .map((e) => {
                    'name': e['name']?.toString() ?? '',
                    'date': formatDate(e['modified']),
                    'type': e['type']?.toString() ?? '',
                    'path': e['path']?.toString() ?? ''
                  })
              .toList();
        });
      } else {
        debugPrint('Failed to load folder list: ${response.statusCode}');
      }
    } catch (e) {
      debugPrint('Error fetching folders: $e');
    } finally {
      setState(() => _isLoading = false);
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
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 8),
              child: Row(
                children: [
                  Text('Name', style: TextStyle(fontWeight: FontWeight.bold)),
                  Spacer(),
                  Icon(Icons.grid_view, size: 18, color: Colors.black54),
                ],
              ),
            ),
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
                              return ListTile(
                                onTap: () {
                                  if (folder['type'] == 'image') {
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
                                          sub: '$sub/${folder['name']}',
                                        ),
                                      ),
                                    );
                                  } else if (folder['type'] == 'file') {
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
                                trailing: IconButton(
                                  icon: const Icon(Icons.more_vert,
                                      color: Colors.black54),
                                  onPressed: () {},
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
