import 'dart:async';
import 'dart:convert';
import 'dart:io';

class DiscoveryService {
  static const int _broadcastPort = 50506;
  static RawDatagramSocket? _advertisingSocket;
  static RawDatagramSocket? _discoverySocket;
  static Timer? _advertiseTimer;
  static StreamController<Map<String, dynamic>>? _discoveryController;

  /// Phone A (Receiver) calls this when it starts the HTTP server.
  /// Broadcasts "I am an unCloud server at [port]" via UDP every 3 seconds.
  static Future<void> advertise(
      {required int port,
      required String deviceName,
      required String deviceId}) async {
    stopAdvertising();
    try {
      _advertisingSocket =
          await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      _advertisingSocket!.broadcastEnabled = true;

      final payload = utf8.encode(jsonEncode({
        'service': 'uncloud',
        'port': port,
        'deviceName': deviceName,
        'deviceId': deviceId,
      }));

      void send() {
        try {
          _advertisingSocket?.send(
            payload,
            InternetAddress('255.255.255.255'),
            _broadcastPort,
          );
        } catch (_) {}
      }

      send(); // send immediately
      _advertiseTimer = Timer.periodic(const Duration(seconds: 3), (_) => send());
    } catch (_) {}
  }

  /// Phone B (Sender) calls this to find local unCloud servers on the same WiFi.
  /// Yields maps with keys: deviceName, port, host.
  static Stream<Map<String, dynamic>> discover() {
    _discoveryController?.close();
    _discoveryController =
        StreamController<Map<String, dynamic>>.broadcast();

    RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      _broadcastPort,
      reuseAddress: true,
    ).then((socket) {
      _discoverySocket = socket;
      socket.broadcastEnabled = true;
      socket.listen((event) {
        if (event == RawSocketEvent.read) {
          final datagram = socket.receive();
          if (datagram == null) return;
          try {
            final data =
                jsonDecode(utf8.decode(datagram.data)) as Map<String, dynamic>;
            if (data['service'] == 'uncloud') {
              _discoveryController?.add({
                'host': datagram.address.address,
                'port': data['port'],
                'deviceName': data['deviceName'] ?? 'Unknown',
                'deviceId': data['deviceId'] ?? '',
              });
            }
          } catch (_) {}
        }
      });
    }).catchError((_) {});

    return _discoveryController!.stream;
  }

  /// Stops UDP advertising and releases the advertising socket.
  ///
  /// Call this when switching out of Receiving mode or on app dispose.
  static void stopAdvertising() {
    _advertiseTimer?.cancel();
    _advertiseTimer = null;
    _advertisingSocket?.close();
    _advertisingSocket = null;
  }

  /// Stops UDP discovery and closes the discovery stream.
  ///
  /// Call this when switching to Receiving mode (no need to scan while serving)
  /// or on app dispose.
  static void stopDiscovery() {
    _discoverySocket?.close();
    _discoverySocket = null;
    _discoveryController?.close();
    _discoveryController = null;
  }
}
