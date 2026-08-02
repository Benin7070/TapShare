import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart' as crypto;
import 'package:pointycastle/export.dart';

/// Handles Ephemeral Elliptic Curve Diffie-Hellman (ECDH P-256) key generation,
/// public key serialization/deserialization, shared secret agreement, and
/// AES-256-GCM authenticated encryption for TapShare.
class EcdhEngine {
  final ECDomainParameters _domainParams = ECDomainParameters('secp256r1');

  /// Generates a new ephemeral ECDH key pair on curve secp256r1 (P-256).
  AsymmetricKeyPair<ECPublicKey, ECPrivateKey> generateKeyPair() {
    final keyParams = ECKeyGeneratorParameters(_domainParams);
    final random = _getSecureRandom();
    final generator = ECKeyGenerator();
    generator.init(ParametersWithRandom(keyParams, random));

    final pair = generator.generateKeyPair();
    return AsymmetricKeyPair<ECPublicKey, ECPrivateKey>(
      pair.publicKey as ECPublicKey,
      pair.privateKey as ECPrivateKey,
    );
  }

  /// Exports an [ECPublicKey] to 65-byte uncompressed X9.62 format (0x04 || X || Y).
  Uint8List exportPublicKey(ECPublicKey key) {
    return key.Q!.getEncoded(false);
  }

  /// Imports an uncompressed 65-byte public key payload into an [ECPublicKey].
  ECPublicKey importPublicKey(Uint8List uncompressedBytes) {
    final point = _domainParams.curve.decodePoint(uncompressedBytes);
    return ECPublicKey(point, _domainParams);
  }

  /// Computes the ECDH shared secret from our [privateKey] and peer's [peerPublicKey].
  Uint8List computeSharedSecret(
    ECPrivateKey privateKey,
    ECPublicKey peerPublicKey,
  ) {
    final agreement = ECDHBasicAgreement();
    agreement.init(privateKey);
    final bigIntSecret = agreement.calculateAgreement(peerPublicKey);
    return _bigIntTo32Bytes(bigIntSecret);
  }

  /// Derives a 32-byte AES-256 session key by hashing the shared secret with SHA-256.
  Uint8List deriveSessionKey(Uint8List sharedSecret) {
    final digest = crypto.sha256.convert(sharedSecret);
    return Uint8List.fromList(digest.bytes);
  }

  /// Encrypts [plaintext] using AES-256-GCM with a random 12-byte IV.
  /// Returns: IV (12 bytes) || Ciphertext || Tag (16 bytes).
  Uint8List encryptAesGcm(Uint8List plaintext, Uint8List key) {
    final iv = _generateRandomSeed(12);
    final cipher = GCMBlockCipher(AESEngine());
    final params = AEADParameters(KeyParameter(key), 128, iv, Uint8List(0));
    cipher.init(true, params);

    final ciphertext = cipher.process(plaintext);
    final result = Uint8List(12 + ciphertext.length);
    result.setRange(0, 12, iv);
    result.setRange(12, result.length, ciphertext);
    return result;
  }

  /// Decrypts a payload formatted as IV (12 bytes) || Ciphertext || Tag (16 bytes).
  Uint8List decryptAesGcm(Uint8List encryptedPayload, Uint8List key) {
    if (encryptedPayload.length < 28) {
      throw ArgumentError('Invalid payload length for AES-GCM (min 28 bytes)');
    }
    final iv = encryptedPayload.sublist(0, 12);
    final ciphertext = encryptedPayload.sublist(12);

    final cipher = GCMBlockCipher(AESEngine());
    final params = AEADParameters(KeyParameter(key), 128, iv, Uint8List(0));
    cipher.init(false, params);

    return cipher.process(ciphertext);
  }

  SecureRandom _getSecureRandom() {
    final secureRandom = SecureRandom('Fortuna')
      ..seed(KeyParameter(_generateRandomSeed(32)));
    return secureRandom;
  }

  Uint8List _generateRandomSeed(int length) {
    final random = Random.secure();
    return Uint8List.fromList(
      List<int>.generate(length, (_) => random.nextInt(256)),
    );
  }

  Uint8List _bigIntTo32Bytes(BigInt number) {
    var bytes = _bigIntToBytes(number);
    if (bytes.length > 32) {
      bytes = bytes.sublist(bytes.length - 32);
    } else if (bytes.length < 32) {
      final padded = Uint8List(32);
      padded.setRange(32 - bytes.length, 32, bytes);
      return padded;
    }
    return bytes;
  }

  Uint8List _bigIntToBytes(BigInt number) {
    var hex = number.toRadixString(16);
    if (hex.length % 2 != 0) {
      hex = '0$hex';
    }
    final length = hex.length ~/ 2;
    final result = Uint8List(length);
    for (var i = 0; i < length; i++) {
      result[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return result;
  }
}
