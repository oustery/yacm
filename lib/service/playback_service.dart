import 'package:flutter_foreground_task/flutter_foreground_task.dart';

/// Foreground service wiring (flutter_foreground_task 8.x API). The service
/// only holds a persistent notification with the file name and a "Стоп"
/// button while the player streams/buffers in background.

@pragma('vm:entry-point')
void playbackServiceCallback() {
  FlutterForegroundTask.setTaskHandler(PlaybackTaskHandler());
}

class PlaybackTaskHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {}

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp) async {}

  @override
  void onReceiveData(Object data) {}

  @override
  void onNotificationButtonPressed(String id) {
    if (id == 'yacm_stop') {
      FlutterForegroundTask.stopService();
    }
  }

  @override
  void onNotificationPressed() {}

  @override
  void onNotificationDismissed() {}
}

class PlaybackService {
  const PlaybackService._();

  static const int _serviceId = 256;
  static bool _initialized = false;

  static void _ensureInit() {
    if (_initialized) {
      return;
    }
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'yacm_playback',
        channelName: 'YACM — стриминг',
        channelDescription:
            'Уведомление показывается, пока YACM стримит видео или буферизует',
        onlyAlertOnce: true,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: false,
        playSound: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
      ),
    );
    _initialized = true;
  }

  /// Starts (or updates) the foreground service notification.
  static Future<void> start(String fileName) async {
    _ensureInit();
    if (await FlutterForegroundTask.isRunningService) {
      await FlutterForegroundTask.updateService(
        notificationTitle: 'YACM',
        notificationText: fileName,
      );
      return;
    }
    await FlutterForegroundTask.startService(
      serviceId: _serviceId,
      notificationTitle: 'YACM',
      notificationText: fileName,
      notificationButtons: const [
        NotificationButton(id: 'yacm_stop', text: 'Стоп'),
      ],
      callback: playbackServiceCallback,
    );
  }

  static Future<void> stop() async {
    if (await FlutterForegroundTask.isRunningService) {
      await FlutterForegroundTask.stopService();
    }
  }
}
