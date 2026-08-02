import 'dart:async';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import '../../core/constants/app_constants.dart';

/// Wraps flutter_foreground_task to manage the always-on background BLE service.
class TapShareForegroundService {
  TapShareForegroundService._();

  /// Initializes the foreground task configuration.
  static void init() {
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: AppConstants.serviceNotificationChannelId,
        channelName: AppConstants.serviceNotificationChannelName,
        channelDescription: 'Keeps TapShare ready to detect nearby taps',
        channelImportance: NotificationChannelImportance.LOW,
        priority: NotificationPriority.LOW,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: true,
        playSound: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.repeat(5000),
        autoRunOnBoot: false,
        allowWakeLock: true,
        allowWifiLock: true,
      ),
    );
  }

  /// Starts the foreground service with a persistent notification.
  static Future<ServiceRequestResult> start() async {
    if (await FlutterForegroundTask.isRunningService) {
      return FlutterForegroundTask.restartService();
    }
    return FlutterForegroundTask.startService(
      notificationTitle: AppConstants.serviceNotificationTitle,
      notificationText: AppConstants.serviceNotificationText,
      callback: startCallback,
    );
  }

  /// Stops the foreground service.
  static Future<ServiceRequestResult> stop() async {
    return FlutterForegroundTask.stopService();
  }

  /// Checks if the foreground service is currently running.
  static Future<bool> isRunning() async {
    return FlutterForegroundTask.isRunningService;
  }
}

/// The callback function executed by flutter_foreground_task in the background isolate.
@pragma('vm:entry-point')
void startCallback() {
  FlutterForegroundTask.setTaskHandler(_TapShareTaskHandler());
}

class _TapShareTaskHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    // BLE discovery and advertising hooks will attach here
  }

  @override
  void onRepeatEvent(DateTime timestamp) {
    // Periodic health check or keep-alive heartbeat
  }

  @override
  Future<void> onDestroy(DateTime timestamp) async {
    // Cleanup BLE resources when service is stopped
  }
}
