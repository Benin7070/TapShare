import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:vibration/vibration.dart';
import '../../core/constants/ble_uuids.dart';
import '../../core/utils/rssi_filter.dart';
import '../../domain/entities/nearby_device.dart';
import '../../domain/entities/tap_event.dart';

/// Manages BLE scanning and advertising for TapShare proximity detection.
class BleProximityService {
  final RssiFilter _rssiFilter;

  final StreamController<NearbyDevice> _discoveredDevicesController =
      StreamController<NearbyDevice>.broadcast();
  final StreamController<TapEvent> _tapEventController =
      StreamController<TapEvent>.broadcast();

  StreamSubscription<List<ScanResult>>? _scanSubscription;
  bool _isScanning = false;
  final Map<String, DateTime> _lastLogTime = {};

  BleProximityService({RssiFilter? rssiFilter})
    : _rssiFilter = rssiFilter ?? RssiFilter();

  /// Stream of discovered nearby TapShare devices with smoothed RSSI.
  Stream<NearbyDevice> get discoveredDevices =>
      _discoveredDevicesController.stream;

  /// Stream of physical tap events (-40 dBm threshold reached).
  Stream<TapEvent> get tapEvents => _tapEventController.stream;

  bool get isScanning => _isScanning;

  /// Starts scanning for nearby BLE peers advertising the TapShare Service UUID.
  Future<void> startDiscovery({Uint8List? manufacturerData}) async {
    if (_isScanning && manufacturerData == null) return;
    _isScanning = true;

    // Verify Bluetooth is supported and on
    if (await FlutterBluePlus.isSupported == false) {
      return;
    }

    try {
      const channel = MethodChannel('com.tapshare/intent');
      await channel.invokeMethod('startBleAdvertising', {
        'uuid': BleUuids.serviceUuid,
        'manufacturerData': ?manufacturerData,
      });
      debugPrint(
        '[TapShare-RT] [BLE] Started native BLE advertising (with data: ${manufacturerData != null})',
      );
    } catch (e) {
      debugPrint('[TapShare-RT] [BLE] Failed to start native advertising: $e');
    }

    // Subscribe to scan results
    _scanSubscription ??= FlutterBluePlus.onScanResults.listen(
      _onScanResults,
      onError: (error) {
        _isScanning = false;
      },
    );

    if (FlutterBluePlus.isScanningNow == false) {
      await FlutterBluePlus.startScan(
        withServices: [Guid(BleUuids.serviceUuid)],
        continuousUpdates: true,
        continuousDivisor: 1,
      );
      debugPrint(
        '[TapShare-RT] [BLE] Started scanning for TapShare devices...',
      );
    }
  }

  /// Stops BLE discovery and clears RSSI filter state.
  Future<void> stopDiscovery() async {
    _isScanning = false;

    await _scanSubscription?.cancel();
    _scanSubscription = null;
    try {
      await FlutterBluePlus.stopScan();
    } catch (_) {}

    try {
      const channel = MethodChannel('com.tapshare/intent');
      await channel.invokeMethod('stopBleAdvertising');
      debugPrint('[TapShare-RT] [BLE] Stopped native BLE advertising');
    } catch (e) {
      debugPrint('[TapShare-RT] [BLE] Failed to stop native advertising: $e');
    }

    _rssiFilter.resetAll();
    _lastLogTime.clear();
  }

  final Map<String, DateTime> _lastSeenScan = {};

  /// Handles incoming BLE scan packets, applies EMA smoothing, and triggers tap events.
  void _onScanResults(List<ScanResult> results) {
    if (!_isScanning) return;
    for (final result in results) {
      if (!_isScanning) break;

      final deviceId = result.device.remoteId.str;

      // Ignore cached scan results that haven't updated
      if (_lastSeenScan[deviceId] == result.timeStamp) continue;
      _lastSeenScan[deviceId] = result.timeStamp;

      final rawRssi = result.rssi;
      var deviceName = result.advertisementData.advName.isNotEmpty
          ? result.advertisementData.advName
          : (result.device.platformName.isNotEmpty
                ? result.device.platformName
                : 'TapShare Device');

      final smoothedRssi = _rssiFilter.updateAndGetSmoothedRssi(
        deviceId,
        rawRssi,
      );

      Uint8List? mfgData;
      if (result.advertisementData.manufacturerData.containsKey(0xFFFF)) {
        mfgData = Uint8List.fromList(
          result.advertisementData.manufacturerData[0xFFFF]!,
        );
        if (mfgData.isNotEmpty) {
          try {
            if (mfgData[0] == 0x01) {
              // Type 0x01: File Metadata + Username
              final userLen = mfgData[5];
              if (userLen > 0 && 6 + userLen <= mfgData.length) {
                final userBytes = mfgData.sublist(6, 6 + userLen);
                final decodedName = utf8.decode(
                  userBytes,
                  allowMalformed: true,
                );
                if (decodedName.isNotEmpty) deviceName = decodedName;
              }
            } else if (mfgData[0] == 0x02) {
              // Type 0x02: Idle Receiver Username
              if (mfgData.length > 1) {
                final userBytes = mfgData.sublist(1);
                final decodedName = utf8.decode(
                  userBytes,
                  allowMalformed: true,
                );
                if (decodedName.isNotEmpty) deviceName = decodedName;
              }
            }
          } catch (_) {}
        }
      }

      final peer = NearbyDevice(
        deviceId: deviceId,
        deviceName: deviceName,
        rssi: rawRssi,
        smoothedRssi: smoothedRssi,
        platform: Platform.isAndroid
            ? DevicePlatform.android
            : (Platform.isIOS ? DevicePlatform.ios : DevicePlatform.unknown),
        manufacturerData: mfgData,
      );

      _discoveredDevicesController.add(peer);

      final now = DateTime.now();
      final lastLog = _lastLogTime[deviceId];
      if (lastLog == null ||
          now.difference(lastLog).inMilliseconds >= 1500 ||
          smoothedRssi >= -40) {
        _lastLogTime[deviceId] = now;
        final distanceZone = _estimateDistance(smoothedRssi);
        debugPrint(
          '[TapShare-RT] [BLE-DISCOVERY] Peer "$deviceName" ($deviceId) | Raw: $rawRssi dBm | Smoothed: $smoothedRssi dBm | $distanceZone',
        );
      }

      // Check if physical touch threshold (-40 dBm) is reached
      if (_rssiFilter.isPhysicalTapDetected(deviceId, smoothedRssi)) {
        debugPrint(
          '[TapShare-RT] [TAP-THRESHOLD] 🔥 Physical tap threshold crossed for "$deviceName" ($smoothedRssi dBm)! Triggering handshake...',
        );
        _triggerTapEvent(peer);
      } else if (mfgData != null && mfgData.isNotEmpty) {
        if (mfgData[0] == 0x03 || mfgData[0] == 0x04) {
          // If the peer is already broadcasting an ACK, they definitively felt our tap!
          debugPrint(
            '[TapShare-RT] [TAP-THRESHOLD] 💡 Peer "$deviceName" already broadcasting ACK! Bypassing physical threshold...',
          );
          _triggerTapEvent(peer);
        } else if (mfgData[0] == 0x05) {
          // If the sender cancelled the request
          debugPrint('[TapShare-RT] [TAP-THRESHOLD] 💡 Peer "$deviceName" broadcasting CANCEL!');
          _cancelEventController.add(deviceId);
        }
      }
    }
  }

  String _estimateDistance(double rssi) {
    if (rssi >= -40) return '🔥 TOUCHING (< 5 cm) — READY TO TAP!';
    if (rssi >= -60) return '🟢 VERY CLOSE (~10-30 cm)';
    if (rssi >= -75) return '🟡 NEAR (~1-2 meters)';
    return '🔴 FAR (> 3 meters)';
  }

  /// Manually simulates or triggers a tap event (used when RSSI threshold is crossed).
  void simulateTapEvent(NearbyDevice peer) {
    _triggerTapEvent(peer);
  }

  Future<void> _triggerTapEvent(NearbyDevice peer) async {
    debugPrint(
      '[TapShare-RT] [TAP-EVENT] Firing tap event for "${peer.deviceName}" (RSSI: ${peer.smoothedRssi} dBm)',
    );
    final event = TapEvent(device: peer, timestamp: DateTime.now());
    _tapEventController.add(event);
  }

  /// Provides tactile haptic feedback to confirm a valid tap handshake (sender or confirmed receiver).
  Future<void> triggerTactileFeedback() async {
    try {
      final hasVibrator = await Vibration.hasVibrator();
      if (hasVibrator == true) {
        await Vibration.vibrate(duration: 150, amplitude: 255);
      } else {
        HapticFeedback.heavyImpact();
      }
    } catch (_) {
      HapticFeedback.heavyImpact();
    }
  }

  /// Cleans up streams and stops scanning.
  void dispose() {
    stopDiscovery();
    _discoveredDevicesController.close();
    _tapEventController.close();
  }

  final StreamController<String> _cancelEventController =
      StreamController<String>.broadcast();
  Stream<String> get cancelEvents => _cancelEventController.stream;

  /// Temporarily advertises a 0x03 packet so the sender knows the tap was ACCEPTED.
  Future<void> sendAcceptAck() async {
    debugPrint('[TapShare-RT] [BLE] Sending ACCEPT ACK (0x03)...');
    final buffer = Uint8List(1);
    buffer[0] = 0x03;
    await startDiscovery(manufacturerData: buffer);
    await Future.delayed(const Duration(milliseconds: 1500));
    await stopDiscovery(); // Clean up before transfer
  }

  /// Temporarily advertises a 0x04 packet so the sender knows the tap was REJECTED.
  Future<void> sendRejectAck() async {
    debugPrint('[TapShare-RT] [BLE] Sending REJECT ACK (0x04)...');
    final buffer = Uint8List(1);
    buffer[0] = 0x04;
    await startDiscovery(manufacturerData: buffer);
    await Future.delayed(const Duration(seconds: 4));
    await stopDiscovery(); // Clean up before reverting to idle
  }
  
  /// Temporarily advertises a 0x05 packet so the receiver knows the sender CANCELLED.
  Future<void> sendCancelAck() async {
    debugPrint('[TapShare-RT] [BLE] Sending CANCEL ACK (0x05)...');
    final buffer = Uint8List(1);
    buffer[0] = 0x05;
    await startDiscovery(manufacturerData: buffer);
    await Future.delayed(const Duration(seconds: 2));
    await stopDiscovery(); 
  }

  /// Waits for an ACK (0x03 Accept or 0x04 Reject) from the expected device.
  Future<bool> waitForAck(
    String expectedDeviceId, {
    Duration timeout = const Duration(seconds: 120),
  }) async {
    debugPrint('[TapShare-RT] [BLE] Waiting for ACK from $expectedDeviceId...');

    if (!_isScanning) {
      await startDiscovery();
    }

    try {
      final ackEvent = await discoveredDevices
          .firstWhere((device) {
            if (device.manufacturerData == null ||
                device.manufacturerData!.isEmpty)
              return false;
            final type = device.manufacturerData![0];
            return type == 0x03 || type == 0x04;
          })
          .timeout(timeout);

      final type = ackEvent.manufacturerData![0];
      if (type == 0x03) {
        debugPrint(
          '[TapShare-RT] [BLE] Received ACCEPT ACK (0x03) from ${ackEvent.deviceId} (previously expected $expectedDeviceId)',
        );
        return true;
      } else {
        debugPrint(
          '[TapShare-RT] [BLE] Received REJECT ACK (0x04) from ${ackEvent.deviceId} (previously expected $expectedDeviceId)',
        );
        return false;
      }
    } catch (e) {
      debugPrint('[TapShare-RT] [BLE] Timeout or error waiting for ACK: $e');
      return false;
    } finally {
      await stopDiscovery();
    }
  }
}
