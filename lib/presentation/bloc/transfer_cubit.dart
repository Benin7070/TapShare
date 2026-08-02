import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:network_info_plus/network_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import '../../data/repositories/transfer_history_repository.dart';
import '../../domain/entities/shared_file.dart';
import '../../domain/entities/transfer_history_item.dart';
import '../../domain/entities/transfer_progress.dart';
import '../../data/services/profile_service.dart';
import '../../platform/ble/ble_handshake_service.dart';
import '../../platform/ble/ble_proximity_service.dart';
import '../../platform/transfer/file_transfer_service.dart';
import '../../platform/wifi/wifi_direct_service.dart';
import '../../platform/service/notification_service.dart';
import '../../platform/service/tapshare_foreground_service.dart';
import 'package:flutter/widgets.dart';
import 'transfer_state.dart';

/// Well-known port used by TapShare TCP transfers.
/// Both sender and receiver use this constant so no runtime exchange is needed.
const int kTapSharePort = 8888;

/// Standard WiFi Direct Group Owner IP on Android.
const String kWifiDirectGoIp = '192.168.49.1';

/// Cubit managing end-to-end state for BLE tap proximity, WiFi Direct P2P,
/// high-speed TCP streaming, and Hive history logging.
class TransferCubit extends Cubit<TransferState> {
  final BleProximityService _proximityService;
  final FileTransferService _fileTransferService;
  final BleHandshakeService _handshakeService;
  final TransferHistoryRepository _historyRepository;

  StreamSubscription<TransferProgress>? _progressSub;
  StreamSubscription? _tapSub;
  StreamSubscription? _receiverTapSub;
  double _speedSum = 0.0;
  int _speedCount = 0;
  double _currentMaxSpeed = 0.0;
  bool _wasForegroundServiceRunning = false;

  TransferCubit({
    BleProximityService? proximityService,
    FileTransferService? fileTransferService,
    BleHandshakeService? handshakeService,
    TransferHistoryRepository? historyRepository,
  })  : _proximityService = proximityService ?? BleProximityService(),
        _fileTransferService = fileTransferService ?? FileTransferService(),
        _handshakeService = handshakeService ?? BleHandshakeService(),
        _historyRepository = historyRepository ?? TransferHistoryRepository(),
        super(const TransferState()) {
    _listenToProgressStream();
  }

  void _listenToProgressStream() {
    _progressSub = _fileTransferService.progressStream.listen((progress) async {
      if (isClosed) return;

      if (progress.status == TransferStatus.completed) {
        debugPrint(
            '[TapShare-RT] [SUCCESS-COMPLETE] Transferred "${progress.fileName}" successfully (${progress.totalBytes} bytes). Saved to ${progress.fileId}');
        
        final avgSpeed = _speedCount > 0 ? _speedSum / _speedCount : 0.0;
        
        NotificationService.showTransferComplete(fileName: progress.fileName);
        
        // Record successful transfer to Hive
        await _historyRepository.addHistoryItem(TransferHistoryItem(
          id: '${DateTime.now().millisecondsSinceEpoch}',
          fileName: progress.fileName,
          fileSizeBytes: progress.totalBytes,
          peerName: state.peerName ?? 'Unknown Device',
          timestamp: DateTime.now(),
          isIncoming: state.isReceiver,
          isSuccess: true,
          filePath: progress.fileId,
          maxSpeedMBps: _currentMaxSpeed,
          avgSpeedMBps: avgSpeed,
        ));

        if (!_wasForegroundServiceRunning) {
          await TapShareForegroundService.stop();
        }

        emit(state.copyWith(
          status: TransferStateStatus.completed,
          progress: progress,
        ));

        // Automatically return state to normal after 3.5 seconds
        Future.delayed(const Duration(milliseconds: 3500), () {
          if (!isClosed && state.status == TransferStateStatus.completed) {
            reset();
          }
        });
      } else if (progress.status == TransferStatus.failed) {
        debugPrint(
            '[TapShare-RT] [ERROR-FAILED] Transfer failed for "${progress.fileName}": ${progress.error}');
            
        final avgSpeed = _speedCount > 0 ? _speedSum / _speedCount : 0.0;
        
        NotificationService.showTransferError(
            fileName: progress.fileName, errorMsg: progress.error ?? 'Unknown error');
            
        // Record failed transfer to Hive history
        await _historyRepository.addHistoryItem(TransferHistoryItem(
          id: '${DateTime.now().millisecondsSinceEpoch}',
          fileName: progress.fileName.isNotEmpty
              ? progress.fileName
              : (state.activeFile?.name ?? 'File'),
          fileSizeBytes: progress.totalBytes,
          peerName: state.peerName ?? 'Unknown Device',
          timestamp: DateTime.now(),
          isIncoming: state.isReceiver,
          isSuccess: false,
          filePath: '',
          maxSpeedMBps: _currentMaxSpeed,
          avgSpeedMBps: avgSpeed,
        ));

        if (!_wasForegroundServiceRunning) {
          await TapShareForegroundService.stop();
        }

        emit(state.copyWith(
          status: TransferStateStatus.error,
          errorMessage: progress.error ?? 'Transfer failed',
          progress: progress,
        ));

        // Automatically rollback state to normal (idle) after 3.5 seconds
        Future.delayed(const Duration(milliseconds: 3500), () {
          if (!isClosed && state.status == TransferStateStatus.error) {
            reset();
          }
        });
      } else {
        if (progress.speedBytesPerSecond > 0) {
          final speedMBps = progress.speedBytesPerSecond / (1024 * 1024);
          if (speedMBps > _currentMaxSpeed) _currentMaxSpeed = speedMBps;
          _speedSum += speedMBps;
          _speedCount++;
        }

        NotificationService.showTransferProgress(
          fileName: progress.fileName,
          progressPercentage: (progress.progressPercentage * 100).toInt(),
          speed: progress.formattedSpeed,
          isIncoming: state.isReceiver,
        );

        debugPrint(
            '[TapShare-RT] [STREAMING] ${progress.fileName} | ${progress.formattedSpeed} | ${(progress.progressPercentage * 100).toInt()}%');
        emit(state.copyWith(
          status: TransferStateStatus.transferring,
          progress: progress,
        ));
      }
    });

    _fileTransferService.activeStrategyStream.listen((strategyName) {
      if (!isClosed && (state.status == TransferStateStatus.handshaking || state.status == TransferStateStatus.transferring)) {
        emit(state.copyWith(
          status: TransferStateStatus.transferring,
          activeTransferMode: strategyName,
        ));
      }
    });
  }

  // ─── SENDER FLOW ───────────────────────────────────────────────────

  /// Puts the app in Ready To Send state for a file selected via OS Share Sheet.
  void prepareToSendFile(SharedFile file) {
    debugPrint(
        '[TapShare-RT] [SENDER-READY] Prepared to send file "${file.name}" (${file.size} bytes)');
    _tapSub?.cancel();
    stopReceiverListening(); // Prevent sender from showing incoming request dialog

    emit(TransferState(
      status: TransferStateStatus.readyToSend,
      activeFile: file,
      isReceiver: false,
    ));

    // PRE-CHECK removed. Hardware checks are now handled at the strategy level,
    // and BLE discovery handles its own Bluetooth/Location requirements.

    // Start BLE scanning + advertising with file metadata so receiver sees name & size
    final metadataBytes = _encodeFileMetadata(file);
    _proximityService.startDiscovery(manufacturerData: metadataBytes).then((_) {
      debugPrint(
          '[TapShare-RT] [SENDER-BLE] BLE discovery + advertising started with file metadata (${file.name})');
    }).catchError((e) {
      debugPrint('[TapShare-RT] [SENDER-BLE] Failed to start discovery: $e');
    });

    _tapSub = _proximityService.tapEvents.listen((event) {
      if (state.status == TransferStateStatus.readyToSend &&
          state.activeFile != null) {
        debugPrint(
            '[TapShare-RT] [TAP-DETECTED-SENDER] 🔥 Tap with "${event.device.deviceName}" (RSSI: ${event.device.rssi} dBm)');

        // Do NOT stop BLE discovery here! Because BLE RSSI is asymmetric, the receiver might 
        // not have crossed the tap threshold yet. We must continue advertising the file metadata 
        // until the receiver acknowledges it. Duplicate events are blocked by the state change.
        _proximityService.triggerTactileFeedback();

        // Attempt to extract LAN IP from receiver if they broadcasted it (Type 0x02)
        // We removed the check that aborts if the peer has file metadata (mfg[0] == 0x02).
        // Due to BLE caching on Android, a receiver that previously acted as a sender 
        // might still appear to have file metadata in the scan results, causing legitimate 
        // sender taps to be ignored permanently.

        // Show tap animation briefly, then wait for explicit ACK
        String? receiverIp;
        final mfg = event.device.manufacturerData;
        if (mfg != null && mfg.isNotEmpty && mfg[0] == 0x02) {
          try {
            receiverIp = utf8.decode(mfg.sublist(1));
            debugPrint('[TapShare-RT] [SENDER] Extracted Receiver LAN IP: $receiverIp');
          } catch (_) {}
        }

        emit(state.copyWith(
          status: TransferStateStatus.waitingForAck,
          showTapAnimation: true,
          peerId: event.device.deviceId,
          peerName: event.device.deviceName,
          receiverLanIp: receiverIp, // Store it in state
        ));

        Future.delayed(const Duration(milliseconds: 1500), () async {
          if (isClosed) return;
          if (state.showTapAnimation) {
             emit(state.copyWith(showTapAnimation: false));
          }
          
          final isAccepted = await _proximityService.waitForAck(event.device.deviceId);
          
          if (isClosed) return;
          
          if (isAccepted) {
            emit(state.copyWith(status: TransferStateStatus.handshaking));
            _startSenderTransferFlow();
          } else {
            debugPrint('[TapShare-RT] [SENDER] Receiver rejected the transfer or timed out.');
            
            if (state.activeFile != null) {
              final historyItem = TransferHistoryItem(
                id: DateTime.now().millisecondsSinceEpoch.toString(),
                fileName: state.activeFile!.name,
                fileSizeBytes: state.activeFile!.size,
                peerName: event.device.deviceName,
                timestamp: DateTime.now(),
                isIncoming: false,
                isSuccess: false, // Indicates Failed/Rejected
                filePath: state.activeFile!.path,
              );
              _historyRepository.addHistoryItem(historyItem);
            }
            
            emit(state.copyWith(
              status: TransferStateStatus.readyToSend,
              errorMessage: 'Transfer rejected by receiver.',
            ));
            
            // Restart sender BLE discovery so they can tap again
            final metadataBytes = _encodeFileMetadata(state.activeFile!);
            _proximityService.startDiscovery(manufacturerData: metadataBytes);
          }
        });
      }
    });
  }

  /// Sender-side: Connect to receiver's WiFi Direct group and stream the file.
  /// The receiver is the Group Owner (GO) at 192.168.49.1:8888.
  /// We use the WiFi Direct P2P client to connect (no BLE credential exchange needed).
  Future<void> _startSenderTransferFlow() async {
    if (state.activeFile == null) return;
    final file = state.activeFile!;

    _wasForegroundServiceRunning = await TapShareForegroundService.isRunning();
    if (!_wasForegroundServiceRunning) {
      await TapShareForegroundService.start();
    }

    // Stop advertising metadata now that the handshake is fully complete
    _proximityService.stopDiscovery();

    debugPrint(
        '[TapShare-RT] [SENDER-P2P] Connecting to receiver WiFi Direct group for "${file.name}"...');

    try {
      String? targetLanIp = state.receiverLanIp;
      
      if (targetLanIp == null) {
        try {
          final gatewayIp = await NetworkInfo().getWifiGatewayIP();
          if (gatewayIp != null && gatewayIp.isNotEmpty && gatewayIp != '0.0.0.0') {
            targetLanIp = gatewayIp;
            debugPrint('[TapShare-RT] [SENDER-LAN] No broadcasted IP, but found Gateway IP: $targetLanIp');
          } else {
             // Fallback for sender if gateway is not found. Often the hotspot IP is standard.
             targetLanIp = '192.168.43.1';
             debugPrint('[TapShare-RT] [SENDER-LAN] Gateway IP missing, trying default Android Hotspot IP: 192.168.43.1');
          }
        } catch (_) {}
      }

      final deterministicSsid = WifiDirectService.generateDeterministicSsid(_handshakeService.currentSessionKey);
      final deterministicPassword = WifiDirectService.generateDeterministicPassword(_handshakeService.currentSessionKey);
      
      final peerNetwork = HandshakeResponsePayload(
        accepted: true,
        wifiSsid: deterministicSsid,
        wifiPassword: deterministicPassword,
        hostIp: kWifiDirectGoIp,
        port: kTapSharePort,
      );

      final success = await _fileTransferService.sendFileToPeer(
        file: file,
        peerNetwork: peerNetwork,
        targetLanIp: targetLanIp,
        sessionKey: _handshakeService.currentSessionKey,
      );

      if (!success && !isClosed && state.status != TransferStateStatus.completed) {
        debugPrint('[TapShare-RT] [ERROR-FAILED] All transfer strategies failed.');
        
        NotificationService.showTransferError(
            fileName: file.name, errorMsg: 'All transfer strategies failed.');
            
        final avgSpeed = _speedCount > 0 ? _speedSum / _speedCount : 0.0;
        
        await _historyRepository.addHistoryItem(TransferHistoryItem(
          id: '${DateTime.now().millisecondsSinceEpoch}',
          fileName: file.name,
          fileSizeBytes: file.size,
          peerName: state.peerName ?? 'Unknown Device',
          timestamp: DateTime.now(),
          isIncoming: false,
          isSuccess: false,
          filePath: '',
          maxSpeedMBps: _currentMaxSpeed,
          avgSpeedMBps: avgSpeed,
        ));

        if (!_wasForegroundServiceRunning) {
          await TapShareForegroundService.stop();
        }

        emit(state.copyWith(
          status: TransferStateStatus.error,
          errorMessage: 'Transfer failed. Please try again.',
        ));
        
        Future.delayed(const Duration(milliseconds: 3500), () {
          if (!isClosed && state.status == TransferStateStatus.error) {
            reset();
          }
        });
      }
    } catch (e) {
      debugPrint('[TapShare-RT] [SENDER-ERROR] $e');
      if (!isClosed) {
        if (e.toString().contains('WIFI_DISABLED') || e.toString().contains('LOCATION_DISABLED')) {
          // Gracefully revert to ready state so the user can just tap again!
          debugPrint('[TapShare-RT] [SENDER] Hardware disabled. Reverting to ready to allow retry after prompt.');
          // Restart discovery so the sender can be tapped again
          _proximityService.startDiscovery();
          emit(state.copyWith(status: TransferStateStatus.readyToSend));
          return;
        }

        emit(state.copyWith(
          status: TransferStateStatus.error,
          errorMessage: 'Connection error: $e',
        ));
      }
    }
  }

  // ─── RECEIVER FLOW ─────────────────────────────────────────────────

  /// Starts listening for incoming tap events as a receiver.
  /// Called when the user toggles the service ON without a file staged.
  Future<void> startReceiverListening() async {
    _receiverTapSub?.cancel();
    debugPrint('[TapShare-RT] [RECEIVER] Listening for incoming tap events...');

    // Try to get our local LAN IP so we can broadcast it to the sender
    Uint8List? mfgData;
    try {
      final ip = await _getLocalIpRobust();
      if (ip != null && ip.isNotEmpty) {
        final ipBytes = utf8.encode(ip);
        final buffer = Uint8List(1 + ipBytes.length);
        buffer[0] = 0x02; // Type 0x02 = Local LAN IP
        buffer.setRange(1, buffer.length, ipBytes);
        mfgData = buffer;
        debugPrint('[TapShare-RT] [RECEIVER-LAN] Broadcasting local IP: $ip');
      }
    } catch (_) {}

    _proximityService.startDiscovery(manufacturerData: mfgData).catchError((_) {});

    _receiverTapSub = _proximityService.tapEvents.listen((event) {
      if (state.status == TransferStateStatus.idle) {
        debugPrint(
            '[TapShare-RT] [TAP-DETECTED-RECEIVER] 🔥 Tap from "${event.device.deviceName}" (RSSI: ${event.device.rssi} dBm)');

        // Only trigger an incoming file transfer request if the peer is actually sending a file (has 0x01 metadata)!
        if (event.device.manufacturerData == null ||
            event.device.manufacturerData!.isEmpty ||
            event.device.manufacturerData![0] != 0x01) {
          debugPrint('[TapShare-RT] [RECEIVER] Tap detected from peer "${event.device.deviceName}" without file metadata; ignoring.');
          return;
        }

        // Stop scanning to prevent duplicate taps while processing
        _proximityService.stopDiscovery();
        _proximityService.triggerTactileFeedback();

        String fileName = 'Incoming file';
        int fileSize = 0;

        try {
          final metadata = _decodeFileMetadata(event.device.manufacturerData!);
          fileName = metadata['fileName'] as String;
          fileSize = metadata['fileSize'] as int;
          debugPrint('[TapShare-RT] [RECEIVER] Found file metadata: $fileName ($fileSize bytes)');
        } catch (e) {
          debugPrint('[TapShare-RT] [RECEIVER] Failed to decode metadata: $e');
        }

        // Show tap animation and transition to receiving request
        emit(TransferState(
          status: TransferStateStatus.receivingRequest,
          peerId: event.device.deviceId,
          peerName: event.device.deviceName,
          isReceiver: true,
          showTapAnimation: true,
          incomingSenderName: event.device.deviceName,
          incomingFileName: fileName,
          incomingFileSize: fileSize,
        ));
        
        final lifecycle = WidgetsBinding.instance.lifecycleState;
        final inForeground = lifecycle == AppLifecycleState.resumed;
                             
        if (!inForeground) {
          NotificationService.showIncomingTapNotification(
            senderName: event.device.deviceName,
            fileName: fileName,
          );
        }

        // Dismiss animation after delay
        Future.delayed(const Duration(milliseconds: 2500), () {
          if (isClosed) return;
          if (state.showTapAnimation) {
            emit(state.copyWith(showTapAnimation: false));
          }
        });
      }
    });
  }

  /// Stops listening for incoming tap events.
  void stopReceiverListening() {
    _receiverTapSub?.cancel();
    _receiverTapSub = null;
  }

  /// User accepted the incoming file transfer on the receiver side.
  /// Creates WiFi Direct group (GO) + TCP server on well-known port.
  Future<void> acceptIncomingTransfer() async {
    debugPrint(
        '[TapShare-RT] [RECEIVER-ACCEPT] User accepted transfer from "${state.peerName}"');

    await _proximityService.sendAcceptAck();
    NotificationService.dismissIncomingTapNotification();

    _wasForegroundServiceRunning = await TapShareForegroundService.isRunning();
    if (!_wasForegroundServiceRunning) {
      await TapShareForegroundService.start();
    }

    emit(state.copyWith(status: TransferStateStatus.handshaking));

    try {
      final saveDir = await _getSaveDirectory();
      final localIp = await _getLocalIpRobust();

      await _fileTransferService.prepareReceiverHost(
        saveDirectory: saveDir,
        port: kTapSharePort, // Use well-known port
        sessionKey: _handshakeService.currentSessionKey,
        receiverLanIp: localIp,
      );

    } catch (e) {
      debugPrint('[TapShare-RT] [RECEIVER-ERROR] $e');
      if (!isClosed) {
        if (e.toString().contains('WIFI_DISABLED') || e.toString().contains('LOCATION_DISABLED')) {
          // Gracefully revert to listening state without an error lock
          debugPrint('[TapShare-RT] [RECEIVER] Hardware disabled. Reverting to idle to allow retry after prompt.');
          startReceiverListening(); // Restarts discovery and emits idle state
          return;
        }

        emit(state.copyWith(
          status: TransferStateStatus.error,
          errorMessage: 'Failed to prepare receiver: $e',
        ));
        Future.delayed(const Duration(milliseconds: 3500), () {
          if (!isClosed && state.status == TransferStateStatus.error) {
            startReceiverListening();
          }
        });
      }
    }
  }

  /// User rejected the incoming file transfer.
  Future<void> rejectIncomingTransfer() async {
    debugPrint(
        '[TapShare-RT] [RECEIVER-REJECT] User rejected transfer from "${state.peerName}"');

    await _proximityService.sendRejectAck();
    NotificationService.dismissIncomingTapNotification();

    // Restart discovery so we can receive other taps
    startReceiverListening();
  }

  // ─── FILE METADATA ENCODING (BLE Payload Limit 24 bytes) ───────────────

  /// Encodes Type 0x01: Sender broadcasting File Metadata + Username
  Uint8List _encodeFileMetadata(SharedFile file) {
    final username = ProfileService.username ?? 'TapShare';
    final userBytes = utf8.encode(username);
    final nameBytes = utf8.encode(file.name);
    
    final maxUserLen = userBytes.length > 9 ? 9 : userBytes.length;
    final maxFileLen = nameBytes.length > 10 ? 10 : nameBytes.length;
    
    // 1(Type) + 4(Size) + 1(UserLen) + userBytes + fileBytes
    final buffer = Uint8List(1 + 4 + 1 + maxUserLen + maxFileLen);
    buffer[0] = 0x01;
    
    final byteData = ByteData.sublistView(buffer, 1, 5);
    byteData.setUint32(0, file.size, Endian.big);
    
    buffer[5] = maxUserLen;
    buffer.setRange(6, 6 + maxUserLen, userBytes.sublist(0, maxUserLen));
    buffer.setRange(6 + maxUserLen, 6 + maxUserLen + maxFileLen, nameBytes.sublist(0, maxFileLen));
    
    return buffer;
  }

  /// Encodes Type 0x02: Receiver broadcasting Username while idle
  Uint8List _encodeIdleUsername() {
    final username = ProfileService.username ?? 'TapShare';
    final userBytes = utf8.encode(username);
    final maxUserLen = userBytes.length > 20 ? 20 : userBytes.length;
    
    final buffer = Uint8List(1 + maxUserLen);
    buffer[0] = 0x02;
    buffer.setRange(1, 1 + maxUserLen, userBytes.sublist(0, maxUserLen));
    
    return buffer;
  }

  /// Decodes file metadata from BLE manufacturer data (type 0x01).
  Map<String, dynamic> _decodeFileMetadata(Uint8List data) {
    if (data[0] != 0x01) return {};
    int offset = 1; 
    
    final sizeData = ByteData.sublistView(data, offset, offset + 4);
    final size = sizeData.getUint32(0, Endian.big);
    offset += 4;

    final userLen = data[offset];
    offset += 1;
    
    final userBytes = data.sublist(offset, offset + userLen);
    final username = utf8.decode(userBytes, allowMalformed: true);
    offset += userLen;

    final nameBytes = data.sublist(offset);
    final fileName = utf8.decode(nameBytes, allowMalformed: true);

    return {'fileName': fileName, 'fileSize': size, 'username': username};
  }

  // ─── SHARED METHODS ────────────────────────────────────────────────

  /// Cancels an ongoing transfer and cleans up network connections.
  Future<void> cancelTransfer() async {
    await _fileTransferService.cancelTransfer();
    emit(const TransferState(status: TransferStateStatus.idle));
  }

  /// Starts BLE scanning + advertising for peer discovery.
  Future<void> startDiscovery() async {
    final mfgData = _encodeIdleUsername();
    await _proximityService.startDiscovery(manufacturerData: mfgData);
    debugPrint('[TapShare-RT] [BLE] Discovery started (scan + advertise idle username)');
  }

  /// Stops BLE scanning + advertising.
  Future<void> stopDiscovery() async {
    await _proximityService.stopDiscovery();
    debugPrint('[TapShare-RT] [BLE] Discovery stopped');
  }

  /// Dismiss tap animation manually.
  void dismissTapAnimation() {
    if (state.showTapAnimation) {
      emit(state.copyWith(showTapAnimation: false));
    }
  }

  /// Resets state to idle.
  void reset() {
    _tapSub?.cancel();
    _receiverTapSub?.cancel();
    _proximityService.stopDiscovery();
    emit(const TransferState(status: TransferStateStatus.idle));
  }

  String _formatSpeed(double bytesPerSec) {
    if (bytesPerSec > 1024 * 1024) {
      return '${(bytesPerSec / (1024 * 1024)).toStringAsFixed(1)} MB/s';
    }
    return '${(bytesPerSec / 1024).toStringAsFixed(1)} KB/s';
  }

  /// Gets the local IP address, falling back to network interfaces if `NetworkInfo` fails.
  /// Crucial for devices acting as Mobile Hotspots where `getWifiIP()` often returns null.
  Future<String?> _getLocalIpRobust() async {
    try {
      final ip = await NetworkInfo().getWifiIP();
      if (ip != null && ip.isNotEmpty && ip != '0.0.0.0') {
        return ip;
      }
    } catch (_) {}

    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLinkLocal: false,
      );
      // Prefer 192.168.* (standard local subnets and hotspots)
      for (var interface in interfaces) {
        for (var addr in interface.addresses) {
          if (!addr.isLoopback && addr.address.startsWith('192.168.')) {
            return addr.address;
          }
        }
      }
      // If no 192.168.* found, just return the first non-loopback
      for (var interface in interfaces) {
        for (var addr in interface.addresses) {
          if (!addr.isLoopback) {
            return addr.address;
          }
        }
      }
    } catch (_) {}
    return null;
  }

  Future<Directory> _getSaveDirectory() async {
    if (Platform.isAndroid) {
      return Directory('/storage/emulated/0/Download');
    }
    return await getApplicationDocumentsDirectory();
  }

  @override
  Future<void> close() {
    _progressSub?.cancel();
    _tapSub?.cancel();
    _receiverTapSub?.cancel();
    _fileTransferService.dispose();
    _proximityService.dispose();
    _handshakeService.dispose();
    return super.close();
  }
}
