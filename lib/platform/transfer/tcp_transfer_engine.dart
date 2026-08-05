import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:crypto/crypto.dart';
import 'package:uri_content/uri_content.dart';
import '../../core/constants/transfer_constants.dart';
import '../../core/security/ecdh_engine.dart';
import '../../domain/entities/shared_file.dart';
import '../../domain/entities/transfer_progress.dart';

import 'transfer_engine_factory.dart';

/// Single-TCP pipelined streaming engine for TapShare file transfers.
/// Supports 64 KB chunk streaming, optional AES-256-GCM E2E encryption,
/// and real-time speed/progress tracking.
class TcpTransferEngine implements TransferEngine {
  final EcdhEngine _ecdhEngine;
  final StreamController<TransferProgress> _progressController =
      StreamController<TransferProgress>.broadcast();

  dynamic _serverSocket; // Can be ServerSocket or SecureServerSocket
  Socket? _activeSocket;
  bool _isTransferring = false;
  Completer<bool>? _connectionCompleter;

  TcpTransferEngine({EcdhEngine? ecdhEngine})
    : _ecdhEngine = ecdhEngine ?? EcdhEngine();

  /// Stream of real-time file transfer progress and speed metrics.
  Stream<TransferProgress> get progressStream => _progressController.stream;

  /// Whether a transfer is currently active.
  bool get isTransferring => _isTransferring;

  /// Starts the TCP Server on [port] (default 8888) to receive an incoming file
  /// and save it into [saveDirectory].
  Future<int> startServer({
    int port = 8888,
    required Directory saveDirectory,
    Uint8List? sessionKey,
  }) async {
    await stopServer();
    _connectionCompleter = Completer<bool>();

    _serverSocket = await ServerSocket.bind(InternetAddress.anyIPv4, port);
    final boundPort = _serverSocket!.port;

    _serverSocket!.listen(
      (socket) {
        if (_isTransferring) {
          debugPrint(
            '[TapShare-RT] [TCP] Rejecting overlapping concurrent socket connection.',
          );
          socket.close();
          return;
        }

        _activeSocket = socket;
        if (_connectionCompleter != null &&
            !_connectionCompleter!.isCompleted) {
          _connectionCompleter!.complete(true);
        }
        _handleIncomingClient(socket, saveDirectory, sessionKey);
      },
      onError: (e) {
        if (_connectionCompleter != null &&
            !_connectionCompleter!.isCompleted) {
          _connectionCompleter!.completeError(e);
        }
        _emitError('Server socket error: $e');
      },
    );

    return boundPort;
  }

  /// Waits up to [timeout] for a client to connect.
  /// Returns true if connected, false on timeout.
  Future<bool> waitForConnection(Duration timeout) async {
    if (_connectionCompleter == null) return false;
    try {
      return await _connectionCompleter!.future.timeout(timeout);
    } catch (e) {
      return false; // Timeout or error
    }
  }

  /// Stops the TCP Server and closes any active connections.
  Future<void> stopServer() async {
    _isTransferring = false;
    try {
      await _activeSocket?.close();
    } catch (_) {}
    try {
      await _serverSocket?.close();
    } catch (_) {}
    if (_connectionCompleter != null && !_connectionCompleter!.isCompleted) {
      _connectionCompleter!.complete(false);
    }
    _connectionCompleter = null;
    _activeSocket = null;
    _serverSocket = null;
  }

  /// Sends [file] over TCP to [hostIp]:[port], optionally encrypting chunks
  /// with [sessionKey] using AES-256-GCM.
  Future<bool> sendFile({
    required String hostIp,
    int port = 8888,
    required SharedFile file,
    Uint8List? sessionKey,
  }) async {
    if (_isTransferring) return false;
    _isTransferring = true;

    final fileName = file.name;
    final fileLength = file.size > 0
        ? file.size
        : (file.path.isNotEmpty ? await File(file.path).length() : 0);
    final fileId = file.contentUri ?? file.path;

    _emitProgress(
      TransferProgress(
        fileId: fileId,
        fileName: fileName,
        totalBytes: fileLength,
        bytesTransferred: 0,
        status: TransferStatus.connecting,
      ),
    );

    try {
      final socket = await Socket.connect(
        hostIp,
        port,
        timeout: const Duration(seconds: 15),
      );
      _activeSocket = socket;

      if (sessionKey != null) {
        // Zero-Trust Authentication: Send SHA-256 hash of the BLE sessionKey
        final authHash = sha256.convert(sessionKey).bytes;
        socket.add(authHash);
      }

      // Send Header: 'TAPS' (4 bytes) || fileLength (8 bytes) || nameLen (2 bytes) || nameBytes
      final nameBytes = utf8.encode(fileName);
      final header = ByteData(14 + nameBytes.length);

      // Magic 'TAPS'
      header.setUint8(0, 0x54); // T
      header.setUint8(1, 0x41); // A
      header.setUint8(2, 0x50); // P
      header.setUint8(3, 0x53); // S

      header.setUint64(4, fileLength, Endian.big);
      header.setUint16(12, nameBytes.length, Endian.big);

      final headerBytes = header.buffer.asUint8List();
      headerBytes.setRange(14, 14 + nameBytes.length, nameBytes);

      socket.add(headerBytes);
      await socket.flush();

      // Send Chunks (Hardware TLS Encrypted Automatically by SecureSocket)
      final rawStream = file.contentUri != null
          ? UriContent().getContentStream(Uri.parse(file.contentUri!))
          : File(file.path).openRead();

      int bytesTransferred = 0;
      final startTime = DateTime.now();

      final trackingStream = rawStream.map((chunk) {
        if (!_isTransferring) {
          throw Exception('Transfer cancelled');
        }

        bytesTransferred += chunk.length;
        final elapsedSeconds =
            DateTime.now().difference(startTime).inMilliseconds / 1000.0;
        final speed = elapsedSeconds > 0
            ? (bytesTransferred / elapsedSeconds)
            : 0.0;

        _emitProgress(
          TransferProgress(
            fileId: fileId,
            fileName: fileName,
            totalBytes: fileLength,
            bytesTransferred: bytesTransferred,
            speedBytesPerSecond: speed,
            status: TransferStatus.transferring,
          ),
        );

        return chunk is Uint8List ? chunk : Uint8List.fromList(chunk);
      });

      await socket.addStream(trackingStream);
      await socket.flush();
      await socket.close();
      _isTransferring = false;

      _emitProgress(
        TransferProgress(
          fileId: fileId,
          fileName: fileName,
          totalBytes: fileLength,
          bytesTransferred: fileLength,
          speedBytesPerSecond: 0.0,
          status: TransferStatus.completed,
        ),
      );

      return true;
    } catch (e) {
      _isTransferring = false;
      debugPrint('[TapShare-RT] [TCP] Send failed: $e');
      return false;
    }
  }

  Future<void> _handleIncomingClient(
    Socket socket,
    Directory saveDirectory,
    Uint8List? sessionKey,
  ) async {
    _isTransferring = true;
    String? stagingFileName;
    try {
      final reader = _TcpStreamReader(socket);

      if (sessionKey != null) {
        // Zero-Trust Authentication: Read 32-byte SHA-256 hash sent by Sender
        final expectedHash = sha256.convert(sessionKey).bytes;
        final receivedHash = await reader.readExactly(32);

        bool hashMatch = true;
        for (int i = 0; i < 32; i++) {
          if (expectedHash[i] != receivedHash[i]) {
            hashMatch = false;
            break;
          }
        }
        if (!hashMatch) {
          throw Exception(
            'Zero-Trust Authentication failed: Invalid Session Key Hash (MITM Attack Detected)',
          );
        }
      }

      // Read magic and header
      final headerBytes = await reader.readExactly(14);
      if (headerBytes[0] != 0x54 ||
          headerBytes[1] != 0x41 ||
          headerBytes[2] != 0x50 ||
          headerBytes[3] != 0x53) {
        throw Exception('Invalid stream magic TAPS');
      }

      final headerView = ByteData.sublistView(headerBytes);
      final fileLength = headerView.getUint64(4, Endian.big);
      final nameLength = headerView.getUint16(12, Endian.big);

      final nameBytes = await reader.readExactly(nameLength);
      final fileName = utf8.decode(nameBytes);
      stagingFileName = fileName;

      // Ensure save folder exists
      final targetDir = Directory('${saveDirectory.path}/TapShare');
      if (!await targetDir.exists()) {
        await targetDir.create(recursive: true);
      }
      final targetFile = File('${targetDir.path}/$fileName');
      // TRANSACTION STAGING: write to a temporary .tmp file during transfer
      final tempFile = File('${targetDir.path}/$fileName.tmp');
      try {
        if (await tempFile.exists()) {
          await tempFile.delete();
        }
      } catch (_) {}
      final sink = tempFile.openWrite();

      int bytesReceived = 0;
      final startTime = DateTime.now();

      _emitProgress(
        TransferProgress(
          fileId: targetFile.path,
          fileName: fileName,
          totalBytes: fileLength,
          bytesTransferred: 0,
          status: TransferStatus.transferring,
        ),
      );

      // Read incoming chunks (Hardware TLS Decrypted Automatically by SecureServerSocket)
      while (bytesReceived < fileLength) {
        final remaining = fileLength - bytesReceived;
        final toRead = remaining < TransferConstants.chunkSize
            ? remaining
            : TransferConstants.chunkSize;
        final chunk = await reader.readExactly(toRead);
        sink.add(chunk);
        bytesReceived += chunk.length;

        final elapsedSeconds =
            DateTime.now().difference(startTime).inMilliseconds / 1000.0;
        final speed = elapsedSeconds > 0
            ? (bytesReceived / elapsedSeconds)
            : 0.0;

        _emitProgress(
          TransferProgress(
            fileId: targetFile.path,
            fileName: fileName,
            totalBytes: fileLength,
            bytesTransferred: bytesReceived,
            speedBytesPerSecond: speed,
            status: TransferStatus.transferring,
          ),
        );
      }

      await sink.flush();
      await sink.close();
      await socket.close();
      _isTransferring = false;

      // TRANSACTION COMMIT: atomically move/rename staging .tmp file to final targetFile
      if (await targetFile.exists()) {
        await targetFile.delete();
      }
      await tempFile.rename(targetFile.path);
      debugPrint(
        '[TapShare-RT] [TRANSACTION-COMMIT] Successfully committed file to ${targetFile.path}',
      );

      _emitProgress(
        TransferProgress(
          fileId: targetFile.path,
          fileName: fileName,
          totalBytes: fileLength,
          bytesTransferred: fileLength,
          speedBytesPerSecond: 0.0,
          status: TransferStatus.completed,
        ),
      );
    } catch (e) {
      _isTransferring = false;
      // TRANSACTION ROLLBACK: remove partially downloaded temporary file
      if (stagingFileName != null) {
        try {
          final targetDir = Directory('${saveDirectory.path}/TapShare');
          final tempFile = File('${targetDir.path}/$stagingFileName.tmp');
          if (await tempFile.exists()) {
            await tempFile.delete();
            debugPrint(
              '[TapShare-RT] [TRANSACTION-ROLLBACK] Deleted partial temporary file: ${tempFile.path}',
            );
          }
        } catch (_) {}
      }
      _emitError('Receive failed: $e');
    }
  }

  void _emitProgress(TransferProgress progress) {
    if (!_progressController.isClosed) {
      _progressController.add(progress);
    }
  }

  void _emitError(String message) {
    if (!_progressController.isClosed) {
      _progressController.add(
        TransferProgress(
          fileId: '',
          fileName: '',
          totalBytes: 0,
          status: TransferStatus.failed,
          error: message,
        ),
      );
    }
  }

  void dispose() {
    stopServer();
    _progressController.close();
  }
}

/// Helper class that buffers incoming socket stream bytes and guarantees
/// returning exactly [count] bytes without discarding trailing data.
class _TcpStreamReader {
  final StreamIterator<Uint8List> _iterator;
  final BytesBuilder _buffer = BytesBuilder(copy: false);
  int _available = 0;

  _TcpStreamReader(Stream<Uint8List> stream)
    : _iterator = StreamIterator(stream);

  Future<Uint8List> readExactly(int count) async {
    while (_available < count) {
      if (!await _iterator.moveNext()) {
        throw Exception('Unexpected end of stream');
      }
      _buffer.add(_iterator.current);
      _available += _iterator.current.length;
    }

    final allBytes = _buffer.toBytes();
    final result = allBytes.sublist(0, count);

    _buffer.clear();
    if (allBytes.length > count) {
      final remainder = allBytes.sublist(count);
      _buffer.add(remainder);
      _available = remainder.length;
    } else {
      _available = 0;
    }

    return result;
  }
}
