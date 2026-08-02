import 'package:equatable/equatable.dart';
import 'nearby_device.dart';

/// Triggered when RSSI smoothed value crosses touchRssiThreshold (-40 dBm).
class TapEvent extends Equatable {
  final NearbyDevice device;
  final DateTime timestamp;

  const TapEvent({
    required this.device,
    required this.timestamp,
  });

  @override
  List<Object?> get props => [device, timestamp];
}
