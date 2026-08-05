import 'dart:typed_data';
import 'package:equatable/equatable.dart';

enum DevicePlatform { android, ios, unknown }

/// Represents a peer device discovered via Bluetooth Low Energy (BLE).
class NearbyDevice extends Equatable {
  final String deviceId;
  final String deviceName;
  final int rssi;
  final double smoothedRssi;
  final DevicePlatform platform;
  final Uint8List? manufacturerData;

  const NearbyDevice({
    required this.deviceId,
    required this.deviceName,
    required this.rssi,
    required this.smoothedRssi,
    this.platform = DevicePlatform.unknown,
    this.manufacturerData,
  });

  @override
  List<Object?> get props => [
    deviceId,
    deviceName,
    rssi,
    smoothedRssi,
    platform,
    manufacturerData,
  ];
}
