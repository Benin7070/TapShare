/// Custom GATT Service and Characteristic UUIDs for TapShare BLE handshake.
class BleUuids {
  BleUuids._();

  /// TapShare Custom GATT Service UUID
  static const String serviceUuid = '0000FF01-0000-1000-8000-00805F9B34FB';

  /// Characteristic for exchanging ECDH public keys (Write/Read)
  static const String ecdhPublicKey = '0000FF02-0000-1000-8000-00805F9B34FB';

  /// Characteristic for sending encrypted handshake requests (Write)
  static const String handshakeRequest = '0000FF03-0000-1000-8000-00805F9B34FB';

  /// Characteristic for receiving encrypted handshake responses (Read/Notify)
  static const String handshakeResponse =
      '0000FF04-0000-1000-8000-00805F9B34FB';

  /// Characteristic for sending file metadata and session code (Write/Notify)
  static const String fileInfo = '0000FF05-0000-1000-8000-00805F9B34FB';

  /// Characteristic for Accept/Reject responses from receiver (Write/Notify)
  static const String acceptReject = '0000FF06-0000-1000-8000-00805F9B34FB';

  /// Characteristic for real-time connection status updates (Notify)
  static const String connectionStatus = '0000FF07-0000-1000-8000-00805F9B34FB';

  /// Characteristic for reading basic device identification (Read)
  static const String deviceInfo = '0000FF08-0000-1000-8000-00805F9B34FB';
}
