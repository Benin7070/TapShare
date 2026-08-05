import 'dart:io';

import 'package:flutter/foundation.dart';
import '../../../domain/entities/shared_file.dart';
import '../../ble/ble_handshake_service.dart';
import '../transfer_engine_factory.dart';
import 'transfer_strategy.dart';

class LocalLanStrategy implements TransferStrategy {
  final TransferEngine _transferEngine;

  LocalLanStrategy({
    required TransferEngine transferEngine,
  }) : _transferEngine = transferEngine;

  @override
  String get strategyName => 'LOCAL LAN';

  @override
  Future<bool> checkRequirements({String? targetLanIp}) async {
    // If there is no valid LAN IP on either the sender or receiver side, we skip LOCAL LAN instantly.
    if (targetLanIp == null ||
        targetLanIp.isEmpty ||
        targetLanIp == '127.0.0.1' ||
        targetLanIp == '0.0.0.0') {
      debugPrint(
        '[TapShare-RT] [LOCAL-LAN] No valid LAN IP available (Wi-Fi/Hotspot off), skipping LAN strategy.',
      );
      return false;
    }
    return true;
  }

  @override
  Future<HandshakeResponsePayload?> prepareReceiver({
    required Directory saveDirectory,
    required int port,
    Uint8List? sessionKey,
  }) async {
    // Start TCP server
    final boundPort = await _transferEngine.startServer(
      port: port,
      saveDirectory: saveDirectory,
      sessionKey: sessionKey,
    );
    debugPrint(
      '[TapShare-RT] [LOCAL-LAN] TCP server started on port $boundPort. Waiting for LAN connection...',
    );

    // Wait up to 10 seconds for the sender to connect over LAN (sender will retry)
    final lanConnected = await _transferEngine.waitForConnection(
      const Duration(milliseconds: 10000),
    );

    if (lanConnected) {
      debugPrint(
        '[TapShare-RT] [LOCAL-LAN] LAN Connection established! Bypassing further strategies.',
      );
      return null; // Signals that LAN connection was successful, bypass broadcast
    }

    // If we timed out, throw an error to signal failure so the manager tries the next strategy.
    debugPrint('[TapShare-RT] [LOCAL-LAN] LAN Connection timed out.');
    throw Exception('LAN timeout');
  }

  @override
  Future<bool> sendFile({
    required SharedFile file,
    required HandshakeResponsePayload peerNetwork,
    Uint8List? sessionKey,
  }) async {
    bool success = false;
    for (int attempt = 1; attempt <= 4; attempt++) {
      debugPrint(
        '[TapShare-RT] [LOCAL-LAN] Attempting LAN transfer to ${peerNetwork.hostIp}:${peerNetwork.port} (Attempt $attempt/4)...',
      );

      try {
        success = await _transferEngine.sendFile(
          hostIp: peerNetwork.hostIp,
          port: peerNetwork.port,
          file: file,
          sessionKey: sessionKey,
        );
      } catch (e) {
        debugPrint('[TapShare-RT] [LOCAL-LAN] Attempt $attempt failed: $e');
      }

      if (success) break;

      if (attempt < 4) {
        debugPrint('[TapShare-RT] [LOCAL-LAN] Retrying in 2 seconds...');
        await Future.delayed(const Duration(seconds: 2));
      }
    }

    if (success) {
      debugPrint('[TapShare-RT] [LOCAL-LAN] LAN Transfer successful!');
      return true;
    } else {
      debugPrint(
        '[TapShare-RT] [LOCAL-LAN] LAN Transfer failed (unreachable).',
      );
      return false;
    }
  }

  @override
  Future<void> cleanup() async {
    // TCP Engine is shared, so we don't fully destroy it unless needed,
    // but the strategy could stop the server if it failed.
  }
}
