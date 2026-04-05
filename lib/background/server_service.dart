import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'http_server.dart';
import 'sender_sync_handler.dart';

/// Wajib: top-level & diberi pragma agar bisa dipanggil dari isolate background.
/// Routes to the correct TaskHandler based on the 'service_mode' saved data key.
///   service_mode = 'server' → HttpServerHandler  (Receiver mode)
///   service_mode = 'sync'   → SenderSyncHandler  (Sender background sync)
@pragma('vm:entry-point')
void startCallback() {
  FlutterForegroundTask.setTaskHandler(_DispatchHandler());
}

class _DispatchHandler extends TaskHandler {
  TaskHandler? _delegate;

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    final mode =
        await FlutterForegroundTask.getData<String>(key: 'service_mode') ??
            'server';
    _delegate =
        mode == 'sync' ? SenderSyncHandler() : HttpServerHandler();
    _delegate!.onStart(timestamp, starter);
  }

  @override
  Future<void> onRepeatEvent(DateTime timestamp) async {
    _delegate?.onRepeatEvent(timestamp);
  }

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    _delegate?.onDestroy(timestamp, isTimeout);
  }
}
