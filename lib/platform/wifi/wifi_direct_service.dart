import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:crypto/crypto.dart';
import 'package:convert/convert.dart';
import '../ble/ble_handshake_service.dart';

/// Manages high-speed WiFi Direct groups and P2P connections for TapShare.
///
/// Uses standard Android APIs (`WifiP2pManager` & `WifiNetworkSpecifier`)
/// via a custom Native MethodChannel.
class WifiDirectService {
  static const MethodChannel _channel = MethodChannel(
    'com.tapshare/wifi_direct',
  );

  bool _isGroupCreated = false;
  bool get isGroupCreated => _isGroupCreated;

  /// Checks if Wi-Fi and Location are enabled (required for Wi-Fi Direct).
  /// If missing, prompts the user via Android Settings panel and throws PlatformException.
  Future<bool> checkHardwareState() async {
    if (!Platform.isAndroid) return true;
    try {
      final result = await _channel.invokeMethod<bool>('checkHardwareState');
      return result ?? false;
    } on PlatformException {
      rethrow; // 'WIFI_DISABLED' or 'LOCATION_DISABLED'
    } catch (_) {
      return false;
    }
  }

  /// Creates a WiFi Direct P2P group (Receiver becomes Group Owner).
  /// Uses native `WifiP2pManager.createGroup()`.
  Future<HandshakeResponsePayload> createHostNetwork({
    Uint8List? sessionKey,
    bool prefer5GHz = true,
    int port = 8888,
  }) async {
    String ssid = generateDeterministicSsid(sessionKey);
    String password = generateDeterministicPassword(sessionKey);
    String hostIp = '192.168.49.1';

    if (Platform.isAndroid) {
      try {
        debugPrint(
          '[TapShare-RT] [WIFI-GO] Invoking native createGroup (Deterministic)...',
        );
        final result = await _channel.invokeMapMethod<String, dynamic>(
          'createGroup',
          {'ssid': ssid, 'password': password},
        );

        if (result != null) {
          ssid = result['wifiSsid'] as String? ?? ssid;
          password = result['wifiPassword'] as String? ?? password;
          hostIp = result['hostIp'] as String? ?? hostIp;
        }
        _isGroupCreated = true;

        debugPrint(
          '[TapShare-RT] [WIFI-GO] Group created: SSID=$ssid, IP=$hostIp',
        );
      } catch (e) {
        debugPrint('[TapShare-RT] [WIFI-GO] Native Group creation error: $e');
        throw Exception("Failed to start Wi-Fi Direct group: $e");
      }
    } else {
      _isGroupCreated = true;
    }

    return HandshakeResponsePayload(
      accepted: true,
      wifiSsid: ssid,
      wifiPassword: password,
      hostIp: hostIp,
      port: port,
    );
  }

  /// Connects the sender to the receiver's WiFi Direct group.
  /// Uses native `WifiNetworkSpecifier` (Android 10+).
  Future<bool> connectToHostNetwork(String ssid, String password) async {
    if (!Platform.isAndroid) return true;
    if (ssid.isEmpty || password.isEmpty) return false;

    try {
      debugPrint(
        '[TapShare-RT] [WIFI-CLIENT] Connecting to network "$ssid" via native WifiNetworkSpecifier...',
      );

      final result = await _channel.invokeMethod<bool>('connectToGroup', {
        'ssid': ssid,
        'password': password,
      });

      if (result == true) {
        debugPrint(
          '[TapShare-RT] [WIFI-CLIENT] Connected to WiFi Direct group!',
        );
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('[TapShare-RT] [WIFI-CLIENT] Native connect failed: $e');
      if (e is PlatformException && e.code == 'WIFI_DISABLED') {
        rethrow; // Rethrow so FileTransferService and Cubit can handle it gracefully
      }
      return false;
    }
  }

  /// Removes any active WiFi Direct group and frees network interfaces.
  Future<void> disconnectNetwork() async {
    _isGroupCreated = false;
    if (Platform.isAndroid) {
      try {
        await _channel.invokeMethod('disconnectFromGroup');
      } catch (_) {}

      try {
        await _channel.invokeMethod('removeGroup');
      } catch (_) {}
    }
  }

  static String generateDeterministicSsid(Uint8List? sessionKey) {
    if (sessionKey != null) {
      final hash = sha256.convert(sessionKey).bytes;
      final hexHash = hex.encode(hash).toUpperCase();
      // Wi-Fi Direct requires SSID to start with DIRECT-xy-
      // We use DIRECT-TS- (TS = TapShare)
      return 'DIRECT-TS-${hexHash.substring(0, 4)}';
    }
    // Fallback if no session key (shouldn't happen in normal flow)
    final random = Random();
    final suffix = random.nextInt(9000) + 1000;
    return 'DIRECT-TS-$suffix';
  }

  static String generateDeterministicPassword(Uint8List? sessionKey) {
    if (sessionKey != null) {
      final hash = sha256.convert(sessionKey).bytes;
      final hexHash = hex.encode(hash).toUpperCase();
      // Wi-Fi Direct passwords must be 8-63 chars
      return 'TS-${hexHash.substring(4, 14)}'; // 3 + 10 = 13 chars
    }
    // Fallback if no session key
    const chars =
        'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final random = Random.secure();
    return List.generate(12, (_) => chars[random.nextInt(chars.length)]).join();
  }

  /// Releases resources.
  Future<void> dispose() async {
    await disconnectNetwork();
  }
}
