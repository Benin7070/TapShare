import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:pointycastle/export.dart';

import '../../core/security/ecdh_engine.dart';

/// Data class representing an encrypted handshake request sent from sender to receiver.
class HandshakeRequestPayload {
  final String senderName;
  final String fileName;
  final int fileSize;
  final String sessionCode;

  const HandshakeRequestPayload({
    required this.senderName,
    required this.fileName,
    required this.fileSize,
    required this.sessionCode,
  });

  Map<String, dynamic> toJson() => {
    'senderName': senderName,
    'fileName': fileName,
    'fileSize': fileSize,
    'sessionCode': sessionCode,
  };

  factory HandshakeRequestPayload.fromJson(Map<String, dynamic> json) {
    return HandshakeRequestPayload(
      senderName: json['senderName'] as String? ?? 'Unknown Device',
      fileName: json['fileName'] as String? ?? 'shared_file',
      fileSize: (json['fileSize'] as num?)?.toInt() ?? 0,
      sessionCode: json['sessionCode'] as String? ?? '0000',
    );
  }
}

/// Data class representing the encrypted response from receiver back to sender.
class HandshakeResponsePayload {
  final bool accepted;
  final String wifiSsid;
  final String wifiPassword;
  final String hostIp;
  final int port;

  const HandshakeResponsePayload({
    required this.accepted,
    required this.wifiSsid,
    required this.wifiPassword,
    required this.hostIp,
    required this.port,
  });

  Map<String, dynamic> toJson() => {
    'accepted': accepted,
    'wifiSsid': wifiSsid,
    'wifiPassword': wifiPassword,
    'hostIp': hostIp,
    'port': port,
  };

  factory HandshakeResponsePayload.fromJson(Map<String, dynamic> json) {
    return HandshakeResponsePayload(
      accepted: json['accepted'] as bool? ?? false,
      wifiSsid: json['wifiSsid'] as String? ?? '',
      wifiPassword: json['wifiPassword'] as String? ?? '',
      hostIp: json['hostIp'] as String? ?? '192.168.49.1',
      port: (json['port'] as num?)?.toInt() ?? 8888,
    );
  }
}

/// Service handling cryptographic ECDH key exchange and encrypted handshake
/// protocol between sender and receiver.
class BleHandshakeService {
  final EcdhEngine _ecdhEngine;
  AsymmetricKeyPair<ECPublicKey, ECPrivateKey>? _keyPair;
  Uint8List? _currentSessionKey;

  final StreamController<HandshakeRequestPayload> _incomingRequestsController =
      StreamController<HandshakeRequestPayload>.broadcast();

  BleHandshakeService({EcdhEngine? ecdhEngine})
    : _ecdhEngine = ecdhEngine ?? EcdhEngine();

  Stream<HandshakeRequestPayload> get incomingRequests =>
      _incomingRequestsController.stream;

  Uint8List? get currentSessionKey => _currentSessionKey;

  /// Generates ephemeral ECDH key pair for a new sharing session.
  /// Returns uncompressed 65-byte public key bytes to share over BLE GATT.
  Uint8List initializeSession() {
    _keyPair = _ecdhEngine.generateKeyPair();
    return _ecdhEngine.exportPublicKey(_keyPair!.publicKey);
  }

  /// Establishes the 32-byte AES-256 session key given the peer's public key bytes.
  void establishSessionKey(Uint8List peerPublicKeyBytes) {
    if (_keyPair == null) {
      throw StateError(
        'Call initializeSession() before establishing session key.',
      );
    }
    final peerPubKey = _ecdhEngine.importPublicKey(peerPublicKeyBytes);
    final sharedSecret = _ecdhEngine.computeSharedSecret(
      _keyPair!.privateKey,
      peerPubKey,
    );

    _currentSessionKey = _ecdhEngine.deriveSessionKey(sharedSecret);
  }

  /// Encrypts [requestPayload] using the active session key.
  Uint8List prepareSenderRequest(HandshakeRequestPayload requestPayload) {
    _ensureSessionKey();
    final plaintext = Uint8List.fromList(
      utf8.encode(jsonEncode(requestPayload.toJson())),
    );
    return _ecdhEngine.encryptAesGcm(plaintext, _currentSessionKey!);
  }

  /// Decrypts an incoming encrypted request using the active session key.
  HandshakeRequestPayload processIncomingRequest(
    Uint8List encryptedRequestBytes,
  ) {
    _ensureSessionKey();
    final decryptedBytes = _ecdhEngine.decryptAesGcm(
      encryptedRequestBytes,
      _currentSessionKey!,
    );
    final jsonMap =
        jsonDecode(utf8.decode(decryptedBytes)) as Map<String, dynamic>;

    final payload = HandshakeRequestPayload.fromJson(jsonMap);
    _incomingRequestsController.add(payload);
    return payload;
  }

  /// Encrypts the [responsePayload] using the active session key.
  Uint8List prepareHandshakeResponse(HandshakeResponsePayload responsePayload) {
    _ensureSessionKey();
    final plaintext = Uint8List.fromList(
      utf8.encode(jsonEncode(responsePayload.toJson())),
    );
    return _ecdhEngine.encryptAesGcm(plaintext, _currentSessionKey!);
  }

  /// Decrypts the response received from the receiver.
  HandshakeResponsePayload processIncomingResponse(
    Uint8List encryptedResponseBytes,
  ) {
    _ensureSessionKey();
    final decryptedBytes = _ecdhEngine.decryptAesGcm(
      encryptedResponseBytes,
      _currentSessionKey!,
    );
    final jsonMap =
        jsonDecode(utf8.decode(decryptedBytes)) as Map<String, dynamic>;

    return HandshakeResponsePayload.fromJson(jsonMap);
  }

  void _ensureSessionKey() {
    if (_currentSessionKey == null) {
      throw StateError(
        'No active session key. Call establishSessionKey() first.',
      );
    }
  }

  /// Clears active cryptographic session keys.
  void clearSession() {
    _keyPair = null;
    _currentSessionKey = null;
  }

  void dispose() {
    _incomingRequestsController.close();
  }
}
