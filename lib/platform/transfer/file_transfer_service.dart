import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../domain/entities/shared_file.dart';
import '../../domain/entities/transfer_progress.dart';
import '../ble/ble_handshake_service.dart';
import '../wifi/wifi_direct_service.dart';
import 'transfer_engine_factory.dart';
import 'strategies/transfer_strategy.dart';
import 'strategies/local_lan_strategy.dart';
import 'strategies/wifi_direct_strategy.dart';

/// Service orchestrating the ordered execution of Transfer Strategies.
class FileTransferService {
  final WifiDirectService _wifiDirectService;
  final TransferEngine _transferEngine;
  final StreamController<TransferProgress> _progressController =
      StreamController<TransferProgress>.broadcast();

  StreamSubscription<TransferProgress>? _engineProgressSub;
  late final List<TransferStrategy> _strategies;

  /// Emits the active strategy name whenever a transfer successfully establishes connection.
  final StreamController<String> _activeStrategyController =
      StreamController<String>.broadcast();
  Stream<String> get activeStrategyStream => _activeStrategyController.stream;

  FileTransferService({
    WifiDirectService? wifiDirectService,
    TransferEngine? transferEngine,
  }) : _wifiDirectService = wifiDirectService ?? WifiDirectService(),
       _transferEngine = transferEngine ?? TransferEngineFactory.createEngine() {
    _strategies = [
      LocalLanStrategy(transferEngine: _transferEngine),
      WifiDirectStrategy(
        transferEngine: _transferEngine,
        wifiDirectService: _wifiDirectService,
      ),
    ];

    _engineProgressSub = _transferEngine.progressStream.listen((progress) {
      _progressController.add(progress);
    });
  }

  /// Stream of real-time transfer progress from the underlying engine.
  Stream<TransferProgress> get progressStream => _progressController.stream;

  bool get isTransferring => _transferEngine.isTransferring;

  /// [RECEIVER] Iterates through strategies and prepares the receiver host.
  /// If a strategy successfully prepares, it returns the payload (for broadcast).
  /// If a strategy bypasses the broadcast (e.g. LAN completes), it returns null.
  Future<HandshakeResponsePayload?> prepareReceiverHost({
    required Directory saveDirectory,
    Uint8List? sessionKey,
    int port = 8888,
    String? receiverLanIp,
  }) async {
    for (final strategy in _strategies) {
      debugPrint(
        '[TapShare-RT] [TRANSFER] Evaluating strategy: ${strategy.strategyName}',
      );

      try {
        final supported = await strategy.checkRequirements(
          targetLanIp: receiverLanIp,
        );
        if (!supported) continue;
      } on PlatformException catch (e) {
        if (e.code == 'WIFI_DISABLED' || e.code == 'LOCATION_DISABLED') {
          rethrow; // Bubble up so the cubit can prompt the user
        }
        debugPrint(
          '[TapShare-RT] [TRANSFER] Strategy ${strategy.strategyName} requirements failed: $e',
        );
        continue;
      } catch (e) {
        debugPrint(
          '[TapShare-RT] [TRANSFER] Strategy ${strategy.strategyName} requirements failed: $e',
        );
        continue;
      }

      try {
        final payload = await strategy.prepareReceiver(
          saveDirectory: saveDirectory,
          port: port,
          sessionKey: sessionKey,
        );
        _activeStrategyController.add(strategy.strategyName);
        return payload;
      } catch (e) {
        debugPrint(
          '[TapShare-RT] [TRANSFER] Strategy ${strategy.strategyName} prepare failed: $e. Moving to next strategy...',
        );
        await strategy.cleanup();
      }
    }

    throw Exception('All transfer strategies failed to prepare.');
  }

  /// [SENDER] Iterates through strategies and attempts to send the file.
  Future<bool> sendFileToPeer({
    required SharedFile file,
    HandshakeResponsePayload? peerNetwork,
    String? targetLanIp,
    Uint8List? sessionKey,
  }) async {
    for (final strategy in _strategies) {
      debugPrint(
        '[TapShare-RT] [TRANSFER] Evaluating strategy: ${strategy.strategyName}',
      );

      try {
        final supported = await strategy.checkRequirements(
          targetLanIp: targetLanIp,
        );
        if (!supported) continue;
      } on PlatformException catch (e) {
        if (e.code == 'WIFI_DISABLED' || e.code == 'LOCATION_DISABLED') {
          rethrow;
        }
        debugPrint(
          '[TapShare-RT] [TRANSFER] Strategy ${strategy.strategyName} requirements failed: $e',
        );
        continue;
      } catch (e) {
        debugPrint(
          '[TapShare-RT] [TRANSFER] Strategy ${strategy.strategyName} requirements failed: $e',
        );
        continue;
      }

      // If the strategy is LAN, we dynamically build the payload using targetLanIp.
      // If the strategy is Wi-Fi Direct, we MUST have a peerNetwork payload from the BLE broadcast.
      HandshakeResponsePayload activePayload;
      if (strategy.strategyName == 'LOCAL LAN') {
        if (targetLanIp == null) {
          debugPrint(
            '[TapShare-RT] [TRANSFER] Skipping LOCAL LAN because no target IP is available.',
          );
          continue;
        }
        activePayload = HandshakeResponsePayload(
          accepted: true,
          wifiSsid: 'LOCAL_LAN',
          wifiPassword: '',
          hostIp: targetLanIp,
          port: 8888,
        );
      } else {
        if (peerNetwork == null) {
          debugPrint(
            '[TapShare-RT] [TRANSFER] Skipping ${strategy.strategyName} because no peer network info was received.',
          );
          continue;
        }
        activePayload = peerNetwork;
      }

      try {
        final success = await strategy.sendFile(
          file: file,
          peerNetwork: activePayload,
          sessionKey: sessionKey,
        );

        if (success) {
          _activeStrategyController.add(strategy.strategyName);
          return true;
        }
      } catch (e) {
        debugPrint(
          '[TapShare-RT] [TRANSFER] Strategy ${strategy.strategyName} transfer failed: $e. Moving to next strategy...',
        );
        await strategy.cleanup();
      }
    }

    debugPrint('[TapShare-RT] [TRANSFER] All transfer strategies failed.');
    return false;
  }

  /// Cancels any ongoing transfer, shuts down the TCP engine, and cleans up strategies.
  Future<void> cancelTransfer() async {
    await _transferEngine.stopServer();
    for (final strategy in _strategies) {
      await strategy.cleanup();
    }
  }

  void dispose() {
    _engineProgressSub?.cancel();
    _progressController.close();
    _activeStrategyController.close();
    cancelTransfer();
    _transferEngine.dispose();
    _wifiDirectService.dispose();
  }
}
