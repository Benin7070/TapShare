import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../../../domain/entities/shared_file.dart';
import '../../ble/ble_handshake_service.dart';
import '../../wifi/wifi_direct_service.dart';
import '../transfer_engine_factory.dart';
import 'transfer_strategy.dart';

class WifiDirectStrategy implements TransferStrategy {
  final TransferEngine _transferEngine;
  final WifiDirectService _wifiDirectService;

  WifiDirectStrategy({
    required TransferEngine transferEngine,
    required WifiDirectService wifiDirectService,
  })  : _transferEngine = transferEngine,
        _wifiDirectService = wifiDirectService;

  @override
  String get strategyName => 'WI-FI DIRECT';

  @override
  Future<bool> checkRequirements({String? targetLanIp}) async {
    // Check if hardware allows Wi-Fi Direct (Wi-Fi and Location ON).
    try {
      await _wifiDirectService.checkHardwareState();
      return true;
    } on PlatformException catch (e) {
      debugPrint(
        '[TapShare-RT] [WI-FI DIRECT] Hardware check failed: ${e.code}',
      );
      // Rethrow WIFI_DISABLED/LOCATION_DISABLED so the cubit can prompt the user
      if (e.code == 'WIFI_DISABLED' || e.code == 'LOCATION_DISABLED') {
        rethrow;
      }
      return false;
    } catch (e) {
      debugPrint(
        '[TapShare-RT] [WI-FI DIRECT] Unknown Hardware check error: $e',
      );
      return false;
    }
  }

  @override
  Future<HandshakeResponsePayload?> prepareReceiver({
    required Directory saveDirectory,
    required int port,
    Uint8List? sessionKey,
  }) async {
    debugPrint('[TapShare-RT] [WI-FI DIRECT] Creating Wi-Fi Direct GO...');

    final hostInfo = await _wifiDirectService.createHostNetwork(
      sessionKey: sessionKey,
      prefer5GHz: true,
      port: port,
    );

    debugPrint(
      '[TapShare-RT] [WI-FI DIRECT] GO ready: ${hostInfo.wifiSsid} @ ${hostInfo.hostIp}:${hostInfo.port}',
    );

    // Start TCP/QUIC server on the receiver side
    final boundPort = await _transferEngine.startServer(
      port: port,
      saveDirectory: saveDirectory,
      sessionKey: sessionKey,
    );
    debugPrint(
      '[TapShare-RT] [WI-FI DIRECT] Server started on port $boundPort.',
    );

    return HandshakeResponsePayload(
      accepted: true,
      wifiSsid: hostInfo.wifiSsid,
      wifiPassword: hostInfo.wifiPassword,
      hostIp: hostInfo.hostIp,
      port: hostInfo.port,
    );
  }

  @override
  Future<bool> sendFile({
    required SharedFile file,
    required HandshakeResponsePayload peerNetwork,
    Uint8List? sessionKey,
  }) async {
    bool connected = false;

    for (int p2pAttempt = 1; p2pAttempt <= 3; p2pAttempt++) {
      debugPrint(
        '[TapShare-RT] [WI-FI DIRECT] Connecting to GO (Attempt $p2pAttempt/3)...',
      );
      try {
        connected = await _wifiDirectService.connectToHostNetwork(
          peerNetwork.wifiSsid,
          peerNetwork.wifiPassword,
        );
      } on PlatformException catch (e) {
        if (e.code == 'WIFI_DISABLED') {
          rethrow; // Bubble up
        }
      }
      if (connected) break;
      debugPrint(
        '[TapShare-RT] [WI-FI DIRECT] P2P Attempt $p2pAttempt failed, retrying in 3 seconds...',
      );
      await Future.delayed(const Duration(seconds: 3));
    }

    if (!connected) {
      debugPrint(
        '[TapShare-RT] [WI-FI DIRECT] Failed to connect to GO after retries',
      );
      return false;
    }

    debugPrint('[TapShare-RT] [WI-FI DIRECT] Network ready! Starting transfer...');
    await Future.delayed(const Duration(seconds: 2));

    final success = await _transferEngine.sendFile(
      hostIp: peerNetwork.hostIp,
      port: peerNetwork.port,
      file: file,
      sessionKey: sessionKey,
    );

    return success;
  }

  @override
  Future<void> cleanup() async {
    // Wi-Fi direct connections can be canceled here if needed
  }
}
