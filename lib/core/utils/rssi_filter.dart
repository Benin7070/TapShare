import '../constants/proximity_config.dart';

/// Implements Exponential Moving Average (EMA) smoothing for BLE RSSI values
/// and manages physical touch / tap detection with debounce cooldowns.
class RssiFilter {
  final double _alpha;
  final int _threshold;
  final Duration _cooldown;

  // Stores the latest smoothed RSSI value per device ID
  final Map<String, double> _smoothedRssiMap = {};

  // Stores the last time a tap event was triggered per device ID
  final Map<String, DateTime> _lastTapTimeMap = {};

  RssiFilter({
    double? alpha,
    int? threshold,
    Duration? cooldown,
  })  : _alpha = alpha ?? ProximityConfig.emaAlpha,
        _threshold = threshold ?? ProximityConfig.touchRssiThreshold,
        _cooldown = cooldown ?? ProximityConfig.tapDebounceCooldown;

  /// Updates the smoothed RSSI for [deviceId] with a new [rawRssi] reading
  /// using EMA: smoothed = alpha * raw + (1 - alpha) * previous.
  double updateAndGetSmoothedRssi(String deviceId, int rawRssi) {
    final prev = _smoothedRssiMap[deviceId];
    if (prev == null) {
      _smoothedRssiMap[deviceId] = rawRssi.toDouble();
      return rawRssi.toDouble();
    }
    final smoothed = _alpha * rawRssi + (1.0 - _alpha) * prev;
    _smoothedRssiMap[deviceId] = smoothed;
    return smoothed;
  }

  /// Checks if [smoothedRssi] crosses the touch threshold (-40 dBm) and respects
  /// the debounce cooldown period.
  bool isPhysicalTapDetected(String deviceId, double smoothedRssi) {
    if (smoothedRssi < _threshold) {
      return false;
    }

    final now = DateTime.now();
    final lastTapTime = _lastTapTimeMap[deviceId];
    if (lastTapTime != null && now.difference(lastTapTime) < _cooldown) {
      // Within cooldown period; ignore duplicate tap
      return false;
    }

    _lastTapTimeMap[deviceId] = now;
    return true;
  }

  /// Gets the last known smoothed RSSI for a device, or null if never seen.
  double? getSmoothedRssi(String deviceId) => _smoothedRssiMap[deviceId];

  /// Resets tracking for a specific device.
  void resetDevice(String deviceId) {
    _smoothedRssiMap.remove(deviceId);
    _lastTapTimeMap.remove(deviceId);
  }

  /// Clears all tracked devices and timestamps.
  void resetAll() {
    _smoothedRssiMap.clear();
    _lastTapTimeMap.clear();
  }
}
