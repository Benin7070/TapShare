import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uri_content/uri_content.dart';
import '../../domain/entities/shared_file.dart';
import '../../domain/entities/transfer_progress.dart';
import '../../src/rust/api/quic.dart';

import 'transfer_engine_factory.dart';

class QuicTransferEngine implements TransferEngine {
  final StreamController<TransferProgress> _progressController =
      StreamController<TransferProgress>.broadcast();
  bool _isTransferring = false;
  DateTime? _transferStartTime;
  
  @override
  Stream<TransferProgress> get progressStream => _progressController.stream;
  
  @override
  bool get isTransferring => _isTransferring;
  
  @override
  Future<int> startServer({
    int port = 8888,
    required Directory saveDirectory,
    Uint8List? sessionKey,
  }) async {
    _isTransferring = true;
    _transferStartTime = null;
    
    final targetDir = Directory('${saveDirectory.path}/TapShare');
    if (!await targetDir.exists()) {
      await targetDir.create(recursive: true);
    }
    
    final stream = startQuicServer(
      port: port,
      saveDirectory: targetDir.path,
      sessionKey: sessionKey,
    );
    
    stream.listen((msg) {
      _emitProgressMsg(msg);
    }, onError: (e) {
      _emitError(e.toString());
    });
    
    return port;
  }
  
  @override
  Future<bool> sendFile({
    required String hostIp,
    int port = 8888,
    required SharedFile file,
    Uint8List? sessionKey,
  }) async {
    if (_isTransferring) return false;
    _isTransferring = true;
    _transferStartTime = null;
    
    final fileName = file.name;
    final fileId = file.contentUri ?? file.path;
    
    String resolvedPath = file.path;
    ServerSocket? localServer;
    
    // True zero-copy: resolve content URI directly into a local TCP stream for Rust
    if (resolvedPath.isEmpty && file.contentUri != null) {
      try {
        localServer = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        final localPort = localServer.port;
        resolvedPath = 'tcp://127.0.0.1:$localPort|${file.size}';
        
        // Accept one connection from Rust and pipe the content stream directly to it
        localServer.listen((Socket client) async {
          try {
            final uriStream = UriContent().getContentStream(Uri.parse(file.contentUri!));
            await uriStream.cast<List<int>>().pipe(client);
          } catch (e) {
            debugPrint('[TapShare-RT] Error in zero-copy stream: $e');
          } finally {
            await client.close();
            await localServer?.close();
            localServer = null;
          }
        });
      } catch (e) {
        _emitError('Failed to start zero-copy stream: $e');
        _isTransferring = false;
        await localServer?.close();
        return false;
      }
    }
    
    final stream = sendFileQuic(
      hostIp: hostIp,
      port: port,
      filePath: resolvedPath,
      fileName: fileName,
      fileId: fileId,
      sessionKey: sessionKey,
    );
    
    final completer = Completer<bool>();
    
    void cleanupZeroCopy() {
      if (localServer != null) {
        localServer!.close().catchError((_) {});
        localServer = null;
      }
    }
    
    stream.listen((msg) {
      _emitProgressMsg(msg);
      if (msg.status == "completed") {
        cleanupZeroCopy();
        if (!completer.isCompleted) completer.complete(true);
      } else if (msg.status == "failed") {
        cleanupZeroCopy();
        if (!completer.isCompleted) completer.complete(false);
      }
    }, onError: (e) {
      cleanupZeroCopy();
      _emitError(e.toString());
      if (!completer.isCompleted) completer.complete(false);
    }, onDone: () {
      cleanupZeroCopy();
      if (!completer.isCompleted) {
        _emitError("Transfer stream closed unexpectedly.");
        completer.complete(false);
      }
    });
    
    return completer.future;
  }

  @override
  Future<bool> waitForConnection(Duration timeout) async {
    // FFI server connects immediately / waits natively. For QUIC we can just assume true 
    // or implement a real ping in Rust. For now, return true.
    return true;
  }
  
  @override
  Future<void> stopServer() async {
    stopQuicServer();
    _isTransferring = false;
  }
  
  void _emitProgressMsg(TransferProgressMsg msg) {
    if (!_isTransferring) return;

    if (_transferStartTime == null && msg.bytesTransferred > BigInt.zero) {
      _transferStartTime = DateTime.now();
    }
    
    final elapsedSeconds = _transferStartTime != null 
        ? DateTime.now().difference(_transferStartTime!).inMilliseconds / 1000.0
        : 0.0;
        
    final speed = elapsedSeconds > 0 
        ? (msg.bytesTransferred.toDouble() / elapsedSeconds)
        : 0.0;

    _progressController.add(TransferProgress(
      fileId: msg.fileId,
      fileName: msg.fileName,
      totalBytes: msg.totalBytes.toInt(),
      bytesTransferred: msg.bytesTransferred.toInt(),
      speedBytesPerSecond: speed,
      status: _mapStatus(msg.status),
      error: msg.error,
    ));
    if (msg.status == "completed" || msg.status == "failed") {
      _isTransferring = false;
    }
  }

  void _emitError(String message) {
    if (!_progressController.isClosed) {
      _progressController.add(TransferProgress(
        fileId: '',
        fileName: '',
        totalBytes: 0,
        status: TransferStatus.failed,
        error: message,
      ));
    }
    _isTransferring = false;
  }
  
  TransferStatus _mapStatus(String status) {
     switch(status) {
       case "starting": return TransferStatus.connecting;
       case "transferring": return TransferStatus.transferring;
       case "completed": return TransferStatus.completed;
       case "failed": return TransferStatus.failed;
       default: return TransferStatus.connecting;
     }
  }
  
  @override
  void dispose() {
    stopServer();
    _progressController.close();
  }
}
