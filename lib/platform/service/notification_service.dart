import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../../core/constants/app_constants.dart';
import '../../presentation/bloc/transfer_cubit.dart';
import '../../main.dart'; // To access the global transferCubit

/// Background action handler for when a notification button is tapped while app is in background.
@pragma('vm:entry-point')
void notificationTapBackground(NotificationResponse notificationResponse) {
  _handleNotificationAction(notificationResponse);
}

void _handleNotificationAction(NotificationResponse response) {
  final payload = response.payload;
  final actionId = response.actionId;
  debugPrint('[TapShare-RT] [NOTIFICATION] Action received: $actionId, payload: $payload');
  
  if (actionId == 'ACCEPT') {
    globalTransferCubit?.acceptIncomingTransfer();
  } else if (actionId == 'REJECT') {
    globalTransferCubit?.rejectIncomingTransfer();
  }
}

class NotificationService {
  static final FlutterLocalNotificationsPlugin _flutterLocalNotificationsPlugin = FlutterLocalNotificationsPlugin();

  static Future<void> init() async {
    const AndroidInitializationSettings initializationSettingsAndroid = AndroidInitializationSettings('@mipmap/ic_launcher');
    
    // Request permissions for Android 13+
    _flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();

    const InitializationSettings initializationSettings = InitializationSettings(
      android: initializationSettingsAndroid,
    );

    await _flutterLocalNotificationsPlugin.initialize(
      initializationSettings,
      onDidReceiveNotificationResponse: (response) {
        _handleNotificationAction(response);
      },
      onDidReceiveBackgroundNotificationResponse: notificationTapBackground,
    );
  }

  static Future<void> showIncomingTapNotification({
    required String senderName,
    required String fileName,
  }) async {
    const AndroidNotificationDetails androidNotificationDetails = AndroidNotificationDetails(
      AppConstants.serviceNotificationChannelId + '_high',
      AppConstants.serviceNotificationChannelName + ' Priority',
      channelDescription: 'Heads-up notifications for incoming TapShare requests',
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
}
