import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../../domain/entities/shared_file.dart';
import '../../domain/entities/transfer_progress.dart';
import 'tcp_transfer_engine.dart';
import 'quic_transfer_engine.dart';

abstract class TransferEngine {
  Stream<TransferProgress> get progressStream;
  bool get isTransferring;

  Future<int> startServer({
    int port = 8888,
    required Directory saveDirectory,
    Uint8List? sessionKey,
  });

  Future<bool> sendFile({
    required String hostIp,
    int port = 8888,
    required SharedFile file,
    Uint8List? sessionKey,
  });

  Future<bool> waitForConnection(Duration timeout);

  Future<void> stopServer();
  void dispose();
}

class TransferEngineFactory {
  static const String protocol = String.fromEnvironment('TRANSFER_PROTOCOL', defaultValue: 'QUIC');

  static dynamic createEngine() {
    if (protocol.toUpperCase() == 'QUIC') {
      return QuicTransferEngine();
    } else {
      return TcpTransferEngine();
    }
  }
}
