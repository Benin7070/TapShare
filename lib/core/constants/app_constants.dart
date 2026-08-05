/// Global application constants.
class AppConstants {
  AppConstants._();

  static const String appName = 'TapShare';
  static const String appTagline = 'Tap to share. Instantly.';
  static const String defaultDownloadSubDir = 'Download/TapShare';

  /// Notification Channel ID for foreground service
  static const String serviceNotificationChannelId = 'tapshare_service_channel';
  static const String serviceNotificationChannelName =
      'TapShare Background Service';
  static const String serviceNotificationTitle = '📡 TapShare Active';
  static const String serviceNotificationText =
      'Ready to send and receive files via tap';
}
