import 'dart:async';
import 'dart:convert';
import 'dart:io';

class PersistentSocketClient {
  PersistentSocketClient._();
  static final PersistentSocketClient instance = PersistentSocketClient._();

  Socket? _socket;
  StreamSubscription<List<int>>? _sub;
  Timer? _heartbeat;
  final _messageCtrl = StreamController<String>.broadcast();
  final _connCtrl = StreamController<bool>.broadcast();

  String? _host;
  int? _port;
  bool get isConnected => _socket != null;

  Stream<String> get messages => _messageCtrl.stream;
  Stream<bool> get connectionChanges => _connCtrl.stream;

  Future<void> connect(String host, int port,
      {Duration timeout = const Duration(seconds: 5)}) async {
    // kalau sudah konek ke host/port yang sama, skip
    if (_socket != null && _host == host && _port == port) return;

    await close();

    _host = host;
    _port = port;

    final sock = await Socket.connect(host, port, timeout: timeout);
    _socket = sock;
    _connCtrl.add(true);

    // listen sekali: semua payload masuk ke stream messages
    _sub = sock.listen((data) {
      final s = utf8.decode(data);
      _messageCtrl.add(s);
    }, onDone: () {
      _connCtrl.add(false);
      _cleanup();
      // Optional: auto-reconnect ringan
      _tryReconnect();
    }, onError: (e) {
      _connCtrl.add(false);
      _cleanup();
      _tryReconnect();
    });

    // start heartbeat tiap 15 detik supaya koneksi tetap hidup
    _heartbeat = Timer.periodic(const Duration(seconds: 15), (_) {
      try {
        _socket?.write('ping');
        _socket?.flush();
      } catch (_) {}
    });
  }

  Future<void> sendString(String s) async {
    final sock = _socket;
    if (sock == null) throw StateError('Socket not connected');
    sock.write(s);
    await sock.flush();
  }

  Future<void> sendJson(Map<String, dynamic> json) =>
      sendString(jsonEncode(json));

  Future<void> close() async {
    _heartbeat?.cancel();
    _heartbeat = null;
    await _sub?.cancel();
    _sub = null;
    try {
      await _socket?.flush();
      _socket?.destroy();
    } catch (_) {}
    _socket = null;
    _connCtrl.add(false);
  }

  void _cleanup() {
    _heartbeat?.cancel();
    _heartbeat = null;
    _sub?.cancel();
    _sub = null;
    try {
      _socket?.destroy();
    } catch (_) {}
    _socket = null;
  }

  void _tryReconnect() {
    // Optional auto-reconnect sederhana (3x percobaan)
    final host = _host;
    final port = _port;
    if (host == null || port == null) return;
    int attempts = 0;
    Timer.periodic(const Duration(seconds: 3), (t) async {
      if (isConnected || attempts >= 3) {
        t.cancel();
        return;
      }
      attempts++;
      try {
        await connect(host, port);
        t.cancel();
      } catch (_) {}
    });
  }
}
