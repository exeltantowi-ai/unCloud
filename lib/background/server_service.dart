import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'http_server.dart';

/// Wajib: top-level & diberi pragma agar bisa dipanggil dari isolate background.
@pragma('vm:entry-point')
void startCallback() {
  FlutterForegroundTask.setTaskHandler(HttpServerHandler());
}
