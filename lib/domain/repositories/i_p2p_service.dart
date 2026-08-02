import 'dart:async';
import '../entities/nearby_device.dart';
import '../entities/tap_event.dart';
import '../entities/shared_file.dart';
import '../entities/incoming_share_request.dart';

/// Abstract core interface for P2P connection, discovery, and transfer services.
abstract class IP2PService {
  /// Starts the background discovery/advertising service.
  Future<void> startService();

  /// Stops the background discovery/advertising service.
  Future<void> stopService();

  /// Stream emitting whether the background service is currently active.
  Stream<bool> get isServiceRunning;

  /// Queues a file from OS Share Intent for sending.
  void queueFile(SharedFile file);

  /// Currently queued file ready for transfer.
  SharedFile? get pendingFile;

  /// Stream of discovered nearby BLE peers.
  Stream<NearbyDevice> get discoveredDevices;

  /// Stream of proximity tap events (when RSSI crosses -40 dBm threshold).
  Stream<TapEvent> get tapDetections;

  /// Stream of incoming share requests from peers after a tap.
  Stream<IncomingShareRequest> get incomingRequests;

  /// Accepts an incoming share request from [peerId].
  Future<void> acceptShare(String peerId);

  /// Rejects an incoming share request from [peerId].
  Future<void> rejectShare(String peerId);
}
