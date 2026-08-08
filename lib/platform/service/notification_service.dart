import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import '../../core/constants/app_constants.dart';

/// Background action handler for when a notification button is tapped while app is in background.
@pragma('vm:entry-point')
void notificationTapBackground(NotificationResponse notificationResponse) {
  NotificationService.handleNotificationAction(notificationResponse);
}

class NotificationService {
  static final FlutterLocalNotificationsPlugin _flutterLocalNotificationsPlugin = FlutterLocalNotificationsPlugin();
  
  // Stream to broadcast notification actions (e.g. 'ACCEPT', 'REJECT')
  static final StreamController<String> _actionStreamController = StreamController<String>.broadcast();
  static Stream<String> get actionStream => _actionStreamController.stream;

  static void handleNotificationAction(NotificationResponse response) {
    final actionId = response.actionId;
    debugPrint(
      '[TapShare-RT] [NOTIFICATION] Action received: $actionId',
    );
    if (actionId != null) {
      _actionStreamController.add(actionId);
    }
  }

  static Future<void> init() async {
    const AndroidInitializationSettings initializationSettingsAndroid =
        AndroidInitializationSettings('@drawable/ic_notification');

    // Request permissions for Android 13+
    _flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.requestNotificationsPermission();

    const InitializationSettings initializationSettings =
        InitializationSettings(android: initializationSettingsAndroid);

    await _flutterLocalNotificationsPlugin.initialize(
      initializationSettings,
      onDidReceiveNotificationResponse: (response) {
        handleNotificationAction(response);
      },
      onDidReceiveBackgroundNotificationResponse: notificationTapBackground,
    );

    // Listen to overlay actions
    FlutterOverlayWindow.overlayListener.listen((event) {
      if (event == 'ACCEPT' || event == 'REJECT') {
        _actionStreamController.add(event as String);
      }
    });
  }

  static Future<void> showIncomingTapNotification({
    required String senderName,
    required String fileName,
  }) async {
    const AndroidNotificationDetails androidNotificationDetails =
        AndroidNotificationDetails(
          '${AppConstants.serviceNotificationChannelId}_high',
          '${AppConstants.serviceNotificationChannelName} Priority',
          channelDescription:
              'Heads-up notifications for incoming TapShare requests',
          importance: Importance.max,
          priority: Priority.high,
          ticker: 'Incoming file request',
          actions: [
            AndroidNotificationAction(
              'ACCEPT',
              'Accept',
              showsUserInterface: true, // Brings app to foreground
            ),
            AndroidNotificationAction(
              'REJECT',
              'Reject',
              showsUserInterface: false, // Stays in background
            ),
          ],
        );

    const NotificationDetails notificationDetails = NotificationDetails(
      android: androidNotificationDetails,
    );

    await _flutterLocalNotificationsPlugin.show(
      1001, // Notification ID
      'Incoming File from $senderName',
      fileName,
      notificationDetails,
      payload: 'INCOMING_REQUEST',
    );
  }

  static Future<void> dismissIncomingTapNotification() async {
    await _flutterLocalNotificationsPlugin.cancel(1001);
  }

  static Future<void> showTransferProgress({
    required String fileName,
    required int progressPercentage,
    required String speed,
    required bool isIncoming,
  }) async {
    final title = isIncoming ? 'Receiving: $fileName' : 'Sending: $fileName';

    const AndroidNotificationDetails androidPlatformChannelSpecifics =
        AndroidNotificationDetails(
          '${AppConstants.serviceNotificationChannelId}_transfer',
          'File Transfers',
          channelDescription: 'Shows progress of TapShare file transfers',
          importance: Importance.low,
          priority: Priority.low,
          showProgress: true,
          maxProgress: 100,
          icon: '@mipmap/ic_launcher',
          onlyAlertOnce: true,
          ongoing: true,
          autoCancel: false,
        );

    // Dynamic progress is added to the specifics
    final specificsWithProgress = AndroidNotificationDetails(
      androidPlatformChannelSpecifics.channelId,
      androidPlatformChannelSpecifics.channelName,
      channelDescription: androidPlatformChannelSpecifics.channelDescription,
      importance: androidPlatformChannelSpecifics.importance,
      priority: androidPlatformChannelSpecifics.priority,
      showProgress: androidPlatformChannelSpecifics.showProgress,
      maxProgress: androidPlatformChannelSpecifics.maxProgress,
      progress: progressPercentage,
      icon: androidPlatformChannelSpecifics.icon,
      onlyAlertOnce: androidPlatformChannelSpecifics.onlyAlertOnce,
      ongoing: androidPlatformChannelSpecifics.ongoing,
      autoCancel: androidPlatformChannelSpecifics.autoCancel,
    );

    final NotificationDetails platformChannelSpecifics = NotificationDetails(
      android: specificsWithProgress,
    );

    await _flutterLocalNotificationsPlugin.show(
      888, // Transfer Notification ID
      title,
      speed,
      platformChannelSpecifics,
    );
  }

  static Future<void> showTransferComplete({required String fileName}) async {
    const AndroidNotificationDetails androidPlatformChannelSpecifics =
        AndroidNotificationDetails(
          '${AppConstants.serviceNotificationChannelId}_transfer',
          'File Transfers',
          channelDescription: 'Shows progress of TapShare file transfers',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
          icon: '@mipmap/ic_launcher',
          autoCancel: true,
        );

    const NotificationDetails platformChannelSpecifics = NotificationDetails(
      android: androidPlatformChannelSpecifics,
    );

    await _flutterLocalNotificationsPlugin.show(
      888,
      'Transfer Complete \u2713',
      'Successfully transferred $fileName',
      platformChannelSpecifics,
    );
  }

  static Future<void> showTransferError({
    required String fileName,
    required String errorMsg,
  }) async {
    const AndroidNotificationDetails androidPlatformChannelSpecifics =
        AndroidNotificationDetails(
          '${AppConstants.serviceNotificationChannelId}_transfer',
          'File Transfers',
          channelDescription: 'Shows progress of TapShare file transfers',
          importance: Importance.high,
          priority: Priority.high,
          icon: '@mipmap/ic_launcher',
          autoCancel: true,
        );

    const NotificationDetails platformChannelSpecifics = NotificationDetails(
      android: androidPlatformChannelSpecifics,
    );

    await _flutterLocalNotificationsPlugin.show(
      888,
      'Transfer Failed \u274C',
      'Failed to transfer $fileName',
      platformChannelSpecifics,
    );
  }

  static Future<void> cancelTransferNotification() async {
    await _flutterLocalNotificationsPlugin.cancel(888);
  }
}
