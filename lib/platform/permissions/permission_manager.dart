import 'dart:io';
import 'package:permission_handler/permission_handler.dart';

/// Helper utility for requesting and checking required runtime permissions.
class PermissionManager {
  PermissionManager._();

  /// Requests all required permissions for BLE discovery, advertising, and WiFi Direct.
  /// Returns a tuple: (isGranted, isPermanentlyDenied)
  static Future<(bool, bool)> requestAllPermissions() async {
    if (Platform.isAndroid) {
      final permissions = [
        Permission.bluetoothScan,
        Permission.bluetoothAdvertise,
        Permission.bluetoothConnect,
        Permission.location,
        Permission.nearbyWifiDevices,
        Permission.notification,
      ];

      final statuses = await permissions.request();

      bool allGranted = true;
      bool permanentlyDenied = false;

      for (final p in permissions) {
        if (statuses[p]?.isPermanentlyDenied ?? false) {
          permanentlyDenied = true;
          allGranted = false;
        } else if (statuses[p]?.isGranted != true) {
          allGranted = false;
        }
      }

      return (allGranted, permanentlyDenied);
    } else if (Platform.isIOS) {
      final permissions = [
        Permission.bluetooth,
        Permission.locationWhenInUse,
      ];

      final statuses = await permissions.request();
      
      bool allGranted = true;
      bool permanentlyDenied = false;

      for (final p in permissions) {
        if (statuses[p]?.isPermanentlyDenied ?? false) {
          permanentlyDenied = true;
          allGranted = false;
        } else if (statuses[p]?.isGranted != true) {
          allGranted = false;
        }
      }
      
      return (allGranted, permanentlyDenied);
    }

    return (false, false);
  }

  /// Opens the system settings so the user can manually enable permissions.
  static Future<bool> openSettings() async {
    return await openAppSettings();
  }

  /// Checks if minimum required permissions are currently granted.
  static Future<bool> arePermissionsGranted() async {
    if (Platform.isAndroid) {
      final scan = await Permission.bluetoothScan.isGranted;
      final advertise = await Permission.bluetoothAdvertise.isGranted;
      final connect = await Permission.bluetoothConnect.isGranted;
      final location = await Permission.location.isGranted;
      return scan && advertise && connect && location;
    } else if (Platform.isIOS) {
      return await Permission.bluetooth.isGranted;
    }
    return false;
  }
}
