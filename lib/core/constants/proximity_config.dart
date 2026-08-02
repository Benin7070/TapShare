/// Configuration constants for RSSI-based proximity (tap-to-share) detection.
class ProximityConfig {
  ProximityConfig._();

  /// RSSI threshold in dBm indicating devices are physically touching (< 5 cm).
  /// Typical room RSSI is -70 dBm to -60 dBm. Near proximity is -50 dBm.
  /// -40 dBm requires physical contact or extremely close proximity.
  static const int touchRssiThreshold = -40;

  /// Exponential Moving Average (EMA) smoothing factor alpha (0.0 to 1.0).
  /// Higher values give more weight to recent readings; lower values smooth noise.
  static const double emaAlpha = 0.35;

  /// Cooldown duration to prevent duplicate tap events from multiple RSSI packets.
  static const Duration tapDebounceCooldown = Duration(seconds: 3);

  /// Maximum duration to wait for receiver to accept after tap is detected.
  static const Duration acceptTimeout = Duration(seconds: 60);

  /// Maximum duration for BLE GATT handshake after accept.
  static const Duration handshakeTimeout = Duration(seconds: 10);
}
