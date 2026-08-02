import 'dart:io';
import 'dart:typed_data';

import '../../../domain/entities/shared_file.dart';
import '../../ble/ble_handshake_service.dart';

/// Base interface for all network transfer methods.
/// Ordered in a pipeline by [FileTransferService].
abstract class TransferStrategy {
  /// Name of the strategy (e.g. "LOCAL LAN" or "WI-FI DIRECT").
  /// Used for UI updates.
  String get strategyName;

  /// Checks if the current hardware and state requirements for this strategy are met.
  /// If it throws or returns false, the manager skips to the next strategy.
  Future<bool> checkRequirements({String? targetLanIp});

  /// [RECEIVER] Sets up the receiving network configuration.
  /// Returns a [HandshakeResponsePayload] with network info to send to the sender.
  /// If it returns null, it signals that the transfer is handled and bypassing is needed.
  Future<HandshakeResponsePayload?> prepareReceiver({
    required Directory saveDirectory,
    required int port,
    Uint8List? sessionKey,
  });

  /// [SENDER] Connects to the receiver using [peerNetwork] and sends the [file].
  /// Returns true if successful, false if it failed and should fallback.
  Future<bool> sendFile({
    required SharedFile file,
    required HandshakeResponsePayload peerNetwork,
    Uint8List? sessionKey,
  });

  /// Cleans up resources allocated by this strategy.
  Future<void> cleanup();
}
